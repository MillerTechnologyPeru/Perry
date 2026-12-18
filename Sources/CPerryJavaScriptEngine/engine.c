// See CPerryJavaScriptEngine.h. SDL3 owns the JNI environment and the activity in a Perry APK, so the Java
// virtual machine and the app's class loader (which has PerryJavaScript, where FindClass from a native thread
// has not) come from it.
#include "CPerryJavaScriptEngine.h"

#include <dlfcn.h>
#include <jni.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void *(*get_pointer_function)(void);

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static jclass engine_class;
static jmethodID start_method, create_method, evaluate_method, close_method;

static void *sdl_symbol(const char *name) {
    void *symbol = dlsym(RTLD_DEFAULT, name);
    if (!symbol) {
        void *library = dlopen("libSDL3.so", RTLD_NOW | RTLD_NOLOAD);
        if (library) symbol = dlsym(library, name);
    }
    return symbol;
}

static JNIEnv *environment(void) {
    get_pointer_function get = (get_pointer_function)sdl_symbol("SDL_GetAndroidJNIEnv");
    return get ? (JNIEnv *)get() : NULL;
}

static void say(char *reason, size_t size, const char *text) {
    if (reason && size) snprintf(reason, size, "%s", text);
}

// A Java exception as text, cleared.
static void exception_text(JNIEnv *env, char *reason, size_t size) {
    jthrowable error = (*env)->ExceptionOccurred(env);
    (*env)->ExceptionClear(env);
    say(reason, size, "a Java exception");
    if (!error) return;
    jclass throwable = (*env)->FindClass(env, "java/lang/Throwable");
    jmethodID to_string = (*env)->GetMethodID(env, throwable, "toString", "()Ljava/lang/String;");
    jstring text = (jstring)(*env)->CallObjectMethod(env, error, to_string);
    if (text && !(*env)->ExceptionCheck(env)) {
        const char *chars = (*env)->GetStringUTFChars(env, text, NULL);
        if (chars) {
            say(reason, size, chars);
            (*env)->ReleaseStringUTFChars(env, text, chars);
        }
    }
    (*env)->ExceptionClear(env);
}

bool perry_js_start(char *reason, size_t size) {
    pthread_mutex_lock(&lock);
    bool ok = false;
    JNIEnv *env = environment();
    if (env && (*env)->PushLocalFrame(env, 32) < 0) env = NULL;
    get_pointer_function get_activity = (get_pointer_function)sdl_symbol("SDL_GetAndroidActivity");
    if (!env || !get_activity) {
        say(reason, size, "no SDL activity: not running in Perry's Android app");
        goto done;
    }
    jobject activity = (jobject)get_activity();
    if (!activity) {
        say(reason, size, "no activity");
        goto done;
    }
    if (!engine_class) {
        jclass activity_class = (*env)->GetObjectClass(env, activity);
        jobject loader = (*env)->CallObjectMethod(env, activity_class,
            (*env)->GetMethodID(env, (*env)->FindClass(env, "java/lang/Class"), "getClassLoader", "()Ljava/lang/ClassLoader;"));
        jclass loader_class = (*env)->FindClass(env, "java/lang/ClassLoader");
        jmethodID load = (*env)->GetMethodID(env, loader_class, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
        jstring name = (*env)->NewStringUTF(env, "dev.perry.app.PerryJavaScript");
        jclass found = loader ? (jclass)(*env)->CallObjectMethod(env, loader, load, name) : NULL;
        if (!found || (*env)->ExceptionCheck(env)) {
            exception_text(env, reason, size);
            goto done;
        }
        engine_class = (jclass)(*env)->NewGlobalRef(env, found);
        start_method = (*env)->GetStaticMethodID(env, engine_class, "start", "(Landroid/content/Context;)Ljava/lang/String;");
        create_method = (*env)->GetStaticMethodID(env, engine_class, "create", "()I");
        evaluate_method = (*env)->GetStaticMethodID(env, engine_class, "evaluate", "(I[B)[B");
        close_method = (*env)->GetStaticMethodID(env, engine_class, "close", "(I)V");
        if (!start_method || !create_method || !evaluate_method || !close_method) {
            exception_text(env, reason, size);
            engine_class = NULL;
            goto done;
        }
    }
    jstring result = (jstring)(*env)->CallStaticObjectMethod(env, engine_class, start_method, activity);
    if ((*env)->ExceptionCheck(env)) {
        exception_text(env, reason, size);
        goto done;
    }
    const char *text = result ? (*env)->GetStringUTFChars(env, result, NULL) : NULL;
    if (text && text[0]) say(reason, size, text);
    else ok = true;
    if (text) (*env)->ReleaseStringUTFChars(env, result, text);
done:
    if (env) (*env)->PopLocalFrame(env, NULL);
    pthread_mutex_unlock(&lock);
    return ok;
}

int perry_js_create(void) {
    JNIEnv *env = environment();
    if (!env || !engine_class) return -1;
    jint id = (*env)->CallStaticIntMethod(env, engine_class, create_method);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return -1;
    }
    return id;
}

uint8_t *perry_js_evaluate(int isolate, const uint8_t *source, size_t source_length, size_t *length, char *reason, size_t size) {
    JNIEnv *env = environment();
    if (!env || !engine_class) {
        say(reason, size, "the engine is not started");
        return NULL;
    }
    if ((*env)->PushLocalFrame(env, 16) < 0) return NULL;
    uint8_t *result = NULL;
    jbyteArray input = (*env)->NewByteArray(env, (jsize)source_length);
    (*env)->SetByteArrayRegion(env, input, 0, (jsize)source_length, (const jbyte *)source);
    jbyteArray output = (jbyteArray)(*env)->CallStaticObjectMethod(env, engine_class, evaluate_method, isolate, input);
    if ((*env)->ExceptionCheck(env)) {
        exception_text(env, reason, size);
    } else if (output) {
        jsize count = (*env)->GetArrayLength(env, output);
        uint8_t *bytes = malloc((size_t)count + 1);
        (*env)->GetByteArrayRegion(env, output, 0, count, (jbyte *)bytes);
        if (count > 0 && bytes[0] == 1) {
            bytes[count] = 0;
            say(reason, size, (const char *)bytes + 1);
            free(bytes);
        } else {
            bytes[count] = 0;
            *length = (size_t)count;
            result = bytes;
        }
    }
    (*env)->PopLocalFrame(env, NULL);
    return result;
}

void perry_js_close(int isolate) {
    JNIEnv *env = environment();
    if (!env || !engine_class) return;
    (*env)->CallStaticVoidMethod(env, engine_class, close_method, isolate);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
}
