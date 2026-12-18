#include "CPerryAndroidBluetooth.h"

#include <dlfcn.h>
#include <jni.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

typedef JNIEnv *(*get_env_function)(void);
typedef jobject (*get_activity_function)(void);

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static get_env_function get_env;
static get_activity_function get_activity;
static jclass bluetooth_class;
static jmethodID command_method;

// SDL3 is loaded by the activity; its entry points find the VM and the activity.
static int load_sdl(void) {
    if (get_env && get_activity)
        return 1;
    void *sdl = dlopen("libSDL3.so", RTLD_NOW | RTLD_NOLOAD);
    if (!sdl)
        sdl = dlopen("libSDL3.so", RTLD_NOW);
    if (!sdl)
        return 0;
    get_env = (get_env_function)dlsym(sdl, "SDL_GetAndroidJNIEnv");
    get_activity = (get_activity_function)dlsym(sdl, "SDL_GetAndroidActivity");
    return get_env && get_activity;
}

// The app's class, found through the activity's loader: a thread of the process's own has only the
// system's.
static int load_class(JNIEnv *env) {
    if (bluetooth_class)
        return 1;
    jobject activity = get_activity();
    if (!activity)
        return 0;
    int found = 0;
    jclass activity_class = (*env)->GetObjectClass(env, activity);
    jmethodID get_loader = (*env)->GetMethodID(env, activity_class, "getClassLoader", "()Ljava/lang/ClassLoader;");
    jobject loader = get_loader ? (*env)->CallObjectMethod(env, activity, get_loader) : NULL;
    if (loader) {
        jclass loader_class = (*env)->GetObjectClass(env, loader);
        jmethodID load = (*env)->GetMethodID(env, loader_class, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
        jstring name = (*env)->NewStringUTF(env, "dev.perry.app.PerryBluetooth");
        jclass local = load ? (jclass)(*env)->CallObjectMethod(env, loader, load, name) : NULL;
        if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            local = NULL;
        }
        if (local) {
            jmethodID method = (*env)->GetStaticMethodID(env, local, "command", "(Ljava/lang/String;)Ljava/lang/String;");
            if (method) {
                bluetooth_class = (*env)->NewGlobalRef(env, local);
                command_method = method;
                found = 1;
            }
            (*env)->DeleteLocalRef(env, local);
        }
        (*env)->DeleteLocalRef(env, name);
        (*env)->DeleteLocalRef(env, loader_class);
        (*env)->DeleteLocalRef(env, loader);
    }
    (*env)->DeleteLocalRef(env, activity_class);
    (*env)->DeleteLocalRef(env, activity);
    return found;
}

char *perry_bluetooth_command(const char *request) {
    if (!load_sdl())
        return NULL;
    JNIEnv *env = get_env();
    if (!env)
        return NULL;
    pthread_mutex_lock(&lock);
    int ready = load_class(env);
    pthread_mutex_unlock(&lock);
    if (!ready)
        return NULL;
    jstring argument = (*env)->NewStringUTF(env, request);
    jstring reply = (jstring)(*env)->CallStaticObjectMethod(env, bluetooth_class, command_method, argument);
    (*env)->DeleteLocalRef(env, argument);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return NULL;
    }
    if (!reply)
        return NULL;
    const char *chars = (*env)->GetStringUTFChars(env, reply, NULL);
    char *copy = chars ? strdup(chars) : NULL;
    if (chars)
        (*env)->ReleaseStringUTFChars(env, reply, chars);
    (*env)->DeleteLocalRef(env, reply);
    return copy;
}
