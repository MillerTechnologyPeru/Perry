// System sounds play through Media when enabled. Guest blocks and run loops
// stay on this side of the bridge.

#include "PerryAudioToolbox.h"

#include <pthread.h>
#include <stddef.h>
#include <stdlib.h>

typedef void (*completion_proc)(SystemSoundID sound, void *data);

/// kAudioServicesUnsupportedPropertyError, 'pty?'.
#define UNSUPPORTED_PROPERTY 0x7074793f

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
extern OSStatus perry_sound_create(const char *, uint32_t *);
extern OSStatus perry_sound_dispose(uint32_t);
extern void perry_sound_play(uint32_t, uint8_t, completion_proc, void *);
extern OSStatus perry_sound_property(uint32_t, uint32_t, uint32_t, const void *, uint32_t *, void *);
#else
static SystemSoundID next_id = 4096;
#endif
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

struct completion {
    SystemSoundID sound;
    completion_proc proc;
    void *data;
    void *loop;
    uint64_t generation;
};
static struct completion completions[64];
static int completion_count;
static uint64_t generation;

OSStatus darwin_AudioServicesCreateSystemSoundID(const void *url, SystemSoundID *sound) DARWIN_SYMBOL(AudioServicesCreateSystemSoundID);
OSStatus darwin_AudioServicesCreateSystemSoundID(const void *url, SystemSoundID *sound) {
    if (!url || !sound) return -50; // paramErr
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    char path[4096];
    if (!perry_audio_url_path(url, path, sizeof path)) return kAudio_ParamError;
    return perry_sound_create(path, sound);
#else
    pthread_mutex_lock(&lock);
    *sound = next_id++;
    pthread_mutex_unlock(&lock);
    return 0;
#endif
}

OSStatus darwin_AudioServicesDisposeSystemSoundID(SystemSoundID sound) DARWIN_SYMBOL(AudioServicesDisposeSystemSoundID);
void darwin_AudioServicesRemoveSystemSoundCompletion(SystemSoundID sound) DARWIN_SYMBOL(AudioServicesRemoveSystemSoundCompletion);
OSStatus darwin_AudioServicesDisposeSystemSoundID(SystemSoundID sound) {
    darwin_AudioServicesRemoveSystemSoundCompletion(sound);
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    return perry_sound_dispose(sound);
#else
    return 0;
#endif
}

static void deliver(void *context) {
    struct completion *pending = context;
    bool active = false;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < completion_count; i++)
        if (completions[i].generation == pending->generation) active = true;
    pthread_mutex_unlock(&lock);
    if (active) pending->proc(pending->sound, pending->data);
    free(pending);
}

typedef struct {
    void *isa;
    uint32_t flags, reserved;
    void (*invoke)(void *);
} sound_block;

static void finished(SystemSoundID sound, void *context) {
    pthread_mutex_lock(&lock);
    struct completion found = {0};
    for (int i = 0; i < completion_count; i++)
        if (completions[i].sound == sound) found = completions[i];
    pthread_mutex_unlock(&lock);
    if (found.proc) {
        uint8_t (*perform)(void *, void (*)(void *), void *) = found.loop ?
            perry_audio_lookup("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation",
                               "_perry_CFRunLoopPerformFunction") : NULL;
        struct completion *pending = perform ? malloc(sizeof *pending) : NULL;
        if (pending) {
            *pending = found;
            if (!perform(found.loop, deliver, pending)) deliver(pending);
        } else found.proc(sound, found.data);
    }
    if (context) {
        sound_block *block = context;
        block->invoke(block);
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
        void (*release)(void *) = perry_audio_lookup("/usr/lib/libSystem.B.dylib", "__Block_release");
        if (release) release(block);
#endif
    }
}

static void play(SystemSoundID sound, uint8_t alert, void *block) {
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    void *(*copy)(void *) = perry_audio_lookup("/usr/lib/libSystem.B.dylib", "__Block_copy");
    void *kept = block && copy ? copy(block) : NULL;
    perry_sound_play(sound, alert, finished, kept);
#else
    finished(sound, block);
#endif
}

void darwin_AudioServicesPlaySystemSound(SystemSoundID sound) DARWIN_SYMBOL(AudioServicesPlaySystemSound);
void darwin_AudioServicesPlaySystemSound(SystemSoundID sound) { play(sound, 0, NULL); }

void darwin_AudioServicesPlayAlertSound(SystemSoundID sound) DARWIN_SYMBOL(AudioServicesPlayAlertSound);
void darwin_AudioServicesPlayAlertSound(SystemSoundID sound) { play(sound, 1, NULL); }

void darwin_AudioServicesPlaySystemSoundWithCompletion(SystemSoundID sound, void *block) DARWIN_SYMBOL(AudioServicesPlaySystemSoundWithCompletion);
void darwin_AudioServicesPlaySystemSoundWithCompletion(SystemSoundID sound, void *block) { play(sound, 0, block); }

void darwin_AudioServicesPlayAlertSoundWithCompletion(SystemSoundID sound, void *block) DARWIN_SYMBOL(AudioServicesPlayAlertSoundWithCompletion);
void darwin_AudioServicesPlayAlertSoundWithCompletion(SystemSoundID sound, void *block) { play(sound, 1, block); }

OSStatus darwin_AudioServicesAddSystemSoundCompletion(SystemSoundID sound, void *run_loop, void *mode, completion_proc proc, void *data)
    DARWIN_SYMBOL(AudioServicesAddSystemSoundCompletion);
OSStatus darwin_AudioServicesAddSystemSoundCompletion(SystemSoundID sound, void *run_loop, void *mode, completion_proc proc, void *data) {
    pthread_mutex_lock(&lock);
    OSStatus status = -50;
    for (int i = 0; i < completion_count; i++)
        if (completions[i].sound == sound) completions[i--] = completions[--completion_count];
    if (completion_count < 64) {
        completions[completion_count++] = (struct completion){ sound, proc, data, run_loop, ++generation };
        status = 0;
    }
    pthread_mutex_unlock(&lock);
    return status;
}

void darwin_AudioServicesRemoveSystemSoundCompletion(SystemSoundID sound) DARWIN_SYMBOL(AudioServicesRemoveSystemSoundCompletion);
void darwin_AudioServicesRemoveSystemSoundCompletion(SystemSoundID sound) {
    pthread_mutex_lock(&lock);
    for (int i = 0; i < completion_count; i++) {
        if (completions[i].sound == sound) completions[i--] = completions[--completion_count];
    }
    pthread_mutex_unlock(&lock);
}

OSStatus darwin_AudioServicesGetProperty(AudioServicesPropertyID property, uint32_t specifier_size, const void *specifier,
                                         uint32_t *size, void *data) DARWIN_SYMBOL(AudioServicesGetProperty);
OSStatus darwin_AudioServicesGetProperty(AudioServicesPropertyID property, uint32_t specifier_size, const void *specifier,
                                         uint32_t *size, void *data) {
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    return perry_sound_property(1, property, specifier_size, specifier, size, data);
#else
    return UNSUPPORTED_PROPERTY;
#endif
}

OSStatus darwin_AudioServicesSetProperty(AudioServicesPropertyID property, uint32_t specifier_size, const void *specifier,
                                         uint32_t size, const void *data) DARWIN_SYMBOL(AudioServicesSetProperty);
OSStatus darwin_AudioServicesSetProperty(AudioServicesPropertyID property, uint32_t specifier_size, const void *specifier,
                                         uint32_t size, const void *data) {
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    return perry_sound_property(2, property, specifier_size, specifier, &size, (void *)data);
#else
    return UNSUPPORTED_PROPERTY;
#endif
}

OSStatus darwin_AudioServicesGetPropertyInfo(uint32_t, uint32_t, const void *, uint32_t *, uint8_t *)
    DARWIN_SYMBOL(AudioServicesGetPropertyInfo);
OSStatus darwin_AudioServicesGetPropertyInfo(uint32_t property, uint32_t length, const void *specifier, uint32_t *size, uint8_t *writable) {
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    return perry_sound_property(0, property, length, specifier, size, writable);
#else
    return UNSUPPORTED_PROPERTY;
#endif
}
