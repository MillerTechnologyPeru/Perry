// The native side of PerryWebViews.java, in libmain.so, which the Java loads and so can look up: Perry's
// Swift (libperry.so, started by main.c) finds the three perry_webview_ functions with dlsym. Calls go to
// PerryWebViews.call, which does the work on Android's UI thread; what a page does comes back to the
// handler Swift gave, on that thread.
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef void (*perry_webview_handler)(int64_t page, int kind, const char *a, const char *b, int64_t n);

static JavaVM *vm;
static jclass webviews;
static jmethodID call_method;
static perry_webview_handler handler;

__attribute__((visibility("default"))) jint JNI_OnLoad(JavaVM *machine, void *reserved) {
    vm = machine;
    JNIEnv *env;
    if ((*machine)->GetEnv(machine, (void **)&env, JNI_VERSION_1_6) != JNI_OK)
        return JNI_VERSION_1_6;
    // Looked up while the library loads, where the app's own classes are found.
    jclass found = (*env)->FindClass(env, "dev/perry/app/PerryWebViews");
    if (!found) {
        (*env)->ExceptionClear(env);
        return JNI_VERSION_1_6;
    }
    webviews = (*env)->NewGlobalRef(env, found);
    call_method = (*env)->GetStaticMethodID(env, webviews, "call", "(IJLjava/lang/String;Ljava/lang/String;J[B)V");
    if (!call_method) {
        (*env)->ExceptionClear(env);
        webviews = NULL;
    }
    return JNI_VERSION_1_6;
}

static char *utf8(JNIEnv *env, jstring string) {
    if (!string)
        return NULL;
    const char *chars = (*env)->GetStringUTFChars(env, string, NULL);
    char *copy = chars ? strdup(chars) : NULL;
    if (chars)
        (*env)->ReleaseStringUTFChars(env, string, chars);
    return copy;
}

// PerryWebViews.event(long page, int kind, String a, String b, long n)
__attribute__((visibility("default"))) void Java_dev_perry_app_PerryWebViews_event(JNIEnv *env, jclass type, jlong page, jint kind,
                                                                                    jstring a, jstring b, jlong n) {
    if (!handler)
        return;
    char *first = utf8(env, a), *second = utf8(env, b);
    handler(page, kind, first, second, n);
    free(first);
    free(second);
}

__attribute__((visibility("default"))) int perry_webview_available(void) { return webviews != NULL; }

__attribute__((visibility("default"))) void perry_webview_set_handler(perry_webview_handler given) { handler = given; }

// A call to PerryWebViews.call, from any thread. `bytes` is optional.
__attribute__((visibility("default"))) void perry_webview_call(int op, int64_t page, const char *a, const char *b, int64_t n,
                                                                const void *bytes, size_t length) {
    if (!webviews)
        return;
    JNIEnv *env;
    int attached = 0;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
        if ((*vm)->AttachCurrentThread(vm, &env, NULL) != JNI_OK)
            return;
        attached = 1;
    }
    jstring first = a ? (*env)->NewStringUTF(env, a) : NULL;
    jstring second = b ? (*env)->NewStringUTF(env, b) : NULL;
    jbyteArray data = NULL;
    if (bytes) {
        data = (*env)->NewByteArray(env, (jsize)length);
        if (data)
            (*env)->SetByteArrayRegion(env, data, 0, (jsize)length, (const jbyte *)bytes);
    }
    (*env)->CallStaticVoidMethod(env, webviews, call_method, (jint)op, (jlong)page, first, second, (jlong)n, data);
    if ((*env)->ExceptionCheck(env))
        (*env)->ExceptionClear(env);
    if (first)
        (*env)->DeleteLocalRef(env, first);
    if (second)
        (*env)->DeleteLocalRef(env, second);
    if (data)
        (*env)->DeleteLocalRef(env, data);
    if (attached)
        (*vm)->DetachCurrentThread(vm);
}
