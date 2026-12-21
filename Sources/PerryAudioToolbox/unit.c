// Audio units: RemoteIO (and the other output units) played through
// GStreamer, the multichannel, stereo and 3D mixers, the format converter and
// the varispeed.
//
// An output unit that has started has a thread that renders its input bus,
// from the bus's render callback or the unit connected to it, and pushes the
// audio to GStreamer, whose limited room paces it. A mixer renders each
// input bus in the bus's own format, resamples it to the output's rate (and
// by the 3D mixer's playback rate), applies its gain and pan, and sums them.
// App callbacks are called without any lock held: render notifications
// commonly set parameters.

#include "PerryAudioToolbox.h"

#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef OSStatus (*render_callback)(void *refcon, uint32_t *flags, const AudioTimeStamp *time, uint32_t bus, uint32_t frames,
                                    AudioBufferList *data);

#include "unit_media.h"

typedef struct AudioComponentDescription {
    uint32_t componentType, componentSubType, componentManufacturer, componentFlags, componentFlagsMask;
} AudioComponentDescription;

enum kind { OUTPUT, MULTICHANNEL_MIXER, STEREO_MIXER, MIXER_3D, CONVERTER, VARISPEED, REGISTERED };

typedef struct component {
    AudioComponentDescription description;
    enum kind kind;
    const char *name;
} component;

#define APPLE FOURCC('a', 'p', 'p', 'l')
static const component components[] = {
    { { FOURCC('a', 'u', 'o', 'u'), FOURCC('r', 'i', 'o', 'c'), APPLE, 0, 0 }, OUTPUT, "AURemoteIO" },
    { { FOURCC('a', 'u', 'o', 'u'), FOURCC('v', 'p', 'i', 'o'), APPLE, 0, 0 }, OUTPUT, "AUVoiceProcessingIO" },
    { { FOURCC('a', 'u', 'o', 'u'), FOURCC('g', 'e', 'n', 'r'), APPLE, 0, 0 }, OUTPUT, "AUGenericOutput" },
    { { FOURCC('a', 'u', 'o', 'u'), FOURCC('d', 'e', 'f', ' '), APPLE, 0, 0 }, OUTPUT, "AUDefaultOutput" },
    // macOS's HAL and system outputs: the one device (hardware.c).
    { { FOURCC('a', 'u', 'o', 'u'), FOURCC('a', 'h', 'a', 'l'), APPLE, 0, 0 }, OUTPUT, "AUHAL" },
    { { FOURCC('a', 'u', 'o', 'u'), FOURCC('s', 'y', 's', ' '), APPLE, 0, 0 }, OUTPUT, "AUSystemOutput" },
    { { FOURCC('a', 'u', 'm', 'x'), FOURCC('m', 'c', 'm', 'x'), APPLE, 0, 0 }, MULTICHANNEL_MIXER, "AUMultiChannelMixer" },
    { { FOURCC('a', 'u', 'm', 'x'), FOURCC('s', 'm', 'x', 'r'), APPLE, 0, 0 }, STEREO_MIXER, "AUMixer" },
    // The matrix mixer sums its inputs as the multichannel mixer does; its
    // crosspoint levels are not applied. Wwise, which Age of Empires II mixes
    // with, makes one and used the unit it got without checking it.
    { { FOURCC('a', 'u', 'm', 'x'), FOURCC('m', 'x', 'm', 'x'), APPLE, 0, 0 }, MULTICHANNEL_MIXER, "AUMatrixMixer" },
    { { FOURCC('a', 'u', 'm', 'x'), FOURCC('3', 'd', 'e', 'm'), APPLE, 0, 0 }, MIXER_3D, "AU3DMixerEmbedded" },
    { { FOURCC('a', 'u', 'm', 'x'), FOURCC('3', 'd', 'm', 'x'), APPLE, 0, 0 }, MIXER_3D, "AU3DMixer" },
    { { FOURCC('a', 'u', 'f', 'c'), FOURCC('c', 'o', 'n', 'v'), APPLE, 0, 0 }, CONVERTER, "AUConverter" },
    { { FOURCC('a', 'u', 'f', 'c'), FOURCC('v', 'a', 'r', 'i'), APPLE, 0, 0 }, VARISPEED, "AUVarispeed" },
};
#define COMPONENT_COUNT (sizeof components / sizeof *components)

// Scopes, properties and parameters.
#define kAudioUnitScope_Global 0
#define kAudioUnitScope_Input 1
#define kAudioUnitScope_Output 2
#define kAudioUnitProperty_MakeConnection 1
#define kAudioUnitProperty_SampleRate 2
#define kAudioUnitProperty_StreamFormat 8
#define kAudioUnitProperty_ElementCount 11
#define kAudioUnitProperty_Latency 12
#define kAudioUnitProperty_MaximumFramesPerSlice 14
#define kAudioUnitProperty_LastRenderError 22
#define kAudioUnitProperty_SetRenderCallback 23
#define kAudioUnitProperty_ShouldAllocateBuffer 51
#define kAudioOutputUnitProperty_CurrentDevice 2000
#define kAudioOutputUnitProperty_EnableIO 2003
#define kAudioUnitRenderAction_PreRender (1u << 2)
#define kAudioUnitRenderAction_PostRender (1u << 3)
#define kAudioUnitRenderAction_OutputIsSilence (1u << 4)
#define kMultiChannelMixerParam_Volume 0
#define kMultiChannelMixerParam_Enable 1
#define kMultiChannelMixerParam_Pan 2
#define kStereoMixerParam_Volume 0
#define kStereoMixerParam_Pan 1
#define kVarispeedParam_PlaybackRate 0
#define kVarispeedParam_PlaybackCents 1
#define k3DMixerParam_Azimuth 0
#define k3DMixerParam_Gain 3
#define k3DMixerParam_PlaybackRate 4

#define PARAMETERS 32
#define MAX_CHANNELS 8

typedef struct bus {
    AudioStreamBasicDescription format;
    bool format_set;                        // by the program, on the input scope
    bool rate_follows_output;               // set with a sample rate of 0
    render_callback callback;
    void *refcon;
    struct unit *source;
    uint32_t source_output;
    float parameters[PARAMETERS];
    /// Resampling: the last frame of the previous slice and the next
    /// output's position after it.
    float last[MAX_CHANNELS];
    double position;
} bus;

typedef struct stored_property {
    uint32_t id, scope, element, size;
    void *value;
} stored_property;

typedef struct notification {
    render_callback proc;
    void *refcon;
} notification;

typedef struct unit {
    uint32_t magic;
    const component *component;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    void *native;
#endif
    pthread_mutex_t lock;
    bus *inputs;
    uint32_t input_count;
    AudioStreamBasicDescription output;     // the output element's format
    float output_parameters[PARAMETERS];
    float global_parameters[PARAMETERS];
    uint32_t max_frames;
    uint32_t enable_io[2];                  // input, output
    notification notifications[8];
    uint32_t notification_count;
    stored_property *stored;
    uint32_t stored_count;
    bool initialized;
    /// Scratch output buffers for AudioUnitRender callers that give none.
    void *scratch;
    size_t scratch_size;

    // Output units.
    /// The thread pushing to the pipeline runs from the first start to
    /// disposal; between a stop and the next start it pushes silence
    /// instead of rendering, so the device stays open and the stream's
    /// times keep up with the clock. `rendering` is held while it renders.
    /// Other units hold it while they mix their inputs, on `mixing_thread`.
    pthread_t thread, mixing_thread;
    pthread_mutex_t rendering;
    bool mixing;
    bool thread_started, running, stop;
    void *pipeline, *src;
    /// SDL's audio stream, when the unit plays through SDL instead.
    void *sdl;
    double sample_time;
} unit;

#define UNIT_MAGIC FOURCC('p', 'a', 'u', 'n')

static unit *valid(void *handle) {
    unit *u = handle;
    return u && u->magic == UNIT_MAGIC ? u : NULL;
}

/// Float32, non-interleaved, stereo at 44.1 kHz: the canonical format.
static AudioStreamBasicDescription canonical(void) {
    return (AudioStreamBasicDescription){
        44100, kAudioFormatLinearPCM,
        kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
        4, 1, 4, 2, 32, 0,
    };
}

static void bus_defaults(unit *u, bus *b) {
    memset(b, 0, sizeof *b);
    b->format = canonical();
    switch (u->component->kind) {
    case MULTICHANNEL_MIXER:
        b->parameters[kMultiChannelMixerParam_Volume] = 1;
        b->parameters[kMultiChannelMixerParam_Enable] = 1;
        break;
    case STEREO_MIXER:
        b->parameters[kStereoMixerParam_Volume] = 1;
        b->parameters[kStereoMixerParam_Pan] = 0.5f;
        break;
    case MIXER_3D:
        b->parameters[k3DMixerParam_PlaybackRate] = 1;
        break;
    default:
        break;
    }
}

/// A mixer may have no inputs, as games set before adding their voices;
/// the buses' storage stays, for one.
static bool set_input_count(unit *u, uint32_t count) {
    if (count > 128) return false;
    bus *inputs = realloc(u->inputs, (count ? count : 1) * sizeof *inputs);
    if (!inputs) return false;
    for (uint32_t i = u->input_count; i < count; i++) bus_defaults(u, &inputs[i]);
    u->inputs = inputs;
    u->input_count = count;
    return true;
}

// MARK: - Components

static bool matches_component(const AudioComponentDescription *d, const AudioComponentDescription *wanted) {
    return !wanted || ((!wanted->componentType || wanted->componentType == d->componentType)
        && (!wanted->componentSubType || wanted->componentSubType == d->componentSubType)
        && (!wanted->componentManufacturer || wanted->componentManufacturer == d->componentManufacturer)
        && (d->componentFlags & wanted->componentFlagsMask) == (wanted->componentFlags & wanted->componentFlagsMask));
}

// Registrations live for the process lifetime, like Media's registry.
typedef struct registration {
    component item;
    uint32_t version;
    void *native;
    struct registration *next;
} registration;

static registration *registered;
static pthread_mutex_t registry_lock = PTHREAD_MUTEX_INITIALIZER;

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
typedef void *(*component_factory)(const void *);
void *darwin_AudioComponentRegister(const AudioComponentDescription *, void *, uint32_t, component_factory)
    DARWIN_SYMBOL(AudioComponentRegister);
void *darwin_AudioComponentRegister(const AudioComponentDescription *desc, void *name, uint32_t version, component_factory factory) {
    if (!desc || !name || !factory) return NULL;
    const char *cf = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation";
    intptr_t (*length)(void *) = perry_audio_lookup(cf, "_CFStringGetLength");
    bool (*copy)(void *, char *, intptr_t, uint32_t) = perry_audio_lookup(cf, "_CFStringGetCString");
    if (!length || !copy) return NULL;
    intptr_t n = length(name);
    if (n < 0 || n > (INTPTR_MAX - 1) / 4) return NULL;
    char *text = malloc(n * 4 + 1);
    registration *entry = calloc(1, sizeof *entry);
    if (!entry || !text || !copy(name, text, n * 4 + 1, 0x08000100)) {
        free(text);
        free(entry);
        return NULL;
    }
    entry->item = (component){ *desc, REGISTERED, text };
    entry->version = version;
    entry->native = perry_media_register(desc, text, version, factory);
    pthread_mutex_lock(&registry_lock);
    registration **slot = &registered;
    while (*slot && (*slot)->version > version) slot = &(*slot)->next;
    entry->next = *slot;
    *slot = entry;
    pthread_mutex_unlock(&registry_lock);
    return &entry->item;
}
#endif

uint32_t darwin_AudioComponentCount(const AudioComponentDescription *description) DARWIN_SYMBOL(AudioComponentCount);
uint32_t darwin_AudioComponentCount(const AudioComponentDescription *description) {
    uint32_t count = 0;
    if (description) for (size_t i = 0; i < COMPONENT_COUNT; i++)
        if (matches_component(&components[i].description, description)) count++;
    pthread_mutex_lock(&registry_lock);
    for (registration *r = registered; description && r; r = r->next)
        if (matches_component(&r->item.description, description)) count++;
    pthread_mutex_unlock(&registry_lock);
    return count;
}

void *darwin_AudioComponentFindNext(const void *after, const AudioComponentDescription *description) DARWIN_SYMBOL(AudioComponentFindNext);
void *darwin_AudioComponentFindNext(const void *after, const AudioComponentDescription *description) {
    size_t start = after ? COMPONENT_COUNT + 1 : 0;
    if (after) {
        for (size_t i = 0; i < COMPONENT_COUNT; i++) if (&components[i] == after) start = i + 1;
    }
    for (size_t i = start; i < COMPONENT_COUNT; i++) {
        const AudioComponentDescription *d = &components[i].description;
        if (!matches_component(d, description)) continue;
        return (void *)&components[i];
    }
    pthread_mutex_lock(&registry_lock);
    registration *r = registered;
    if (start > COMPONENT_COUNT) {
        while (r && &r->item != after) r = r->next;
        if (r) r = r->next;
    }
    while (r && !matches_component(&r->item.description, description)) r = r->next;
    pthread_mutex_unlock(&registry_lock);
    if (r) return &r->item;
    if (description) {
        uint32_t t = description->componentType, s = description->componentSubType;
        perry_audio_warn("no audio unit '%c%c%c%c'/'%c%c%c%c'", t >> 24, t >> 16 & 0xff, t >> 8 & 0xff, t & 0xff,
                         s >> 24, s >> 16 & 0xff, s >> 8 & 0xff, s & 0xff);
    }
    return NULL;
}

static const component *valid_component(const void *c) {
    for (size_t i = 0; i < COMPONENT_COUNT; i++) if (&components[i] == c) return &components[i];
    pthread_mutex_lock(&registry_lock);
    registration *r = registered;
    while (r && &r->item != c) r = r->next;
    pthread_mutex_unlock(&registry_lock);
    return r ? &r->item : NULL;
}

OSStatus darwin_AudioComponentGetDescription(const void *c, AudioComponentDescription *description) DARWIN_SYMBOL(AudioComponentGetDescription);
OSStatus darwin_AudioComponentGetDescription(const void *c, AudioComponentDescription *description) {
    const component *found = valid_component(c);
    if (!found || !description) return kAudio_ParamError;
    *description = found->description;
    return 0;
}

OSStatus darwin_AudioComponentCopyName(const void *c, void **name) DARWIN_SYMBOL(AudioComponentCopyName);
OSStatus darwin_AudioComponentCopyName(const void *c, void **name) {
    const component *found = valid_component(c);
    if (!found || !name) return kAudio_ParamError;
    *name = NULL;
    typedef void *(*create_string)(const void *, const char *, uint32_t);
    create_string create = (create_string)perry_audio_lookup("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation",
                                                              "_CFStringCreateWithCString");
    if (!create) return kAudio_ParamError;
    char text[128];
    snprintf(text, sizeof text, "Apple: %s", found->name);
    *name = create(NULL, found->kind == REGISTERED ? found->name : text, 0x08000100); // UTF-8
    return *name ? 0 : kAudio_MemFullError;
}

OSStatus darwin_AudioComponentGetVersion(const void *c, uint32_t *version) DARWIN_SYMBOL(AudioComponentGetVersion);
OSStatus darwin_AudioComponentGetVersion(const void *c, uint32_t *version) {
    const component *found = valid_component(c);
    if (!found || !version) return kAudio_ParamError;
    // The 3D mixer's version past 2.0, which games check for before they
    // use its distance and reverb (Miles asks for more than 0x1ffff).
    if (found->kind == REGISTERED) { *version = ((const registration *)found)->version; return 0; }
    *version = found->kind == MIXER_3D ? 0x20100 : 0x10000;
    return 0;
}

OSStatus darwin_AudioComponentInstanceNew(const void *c, void **out) DARWIN_SYMBOL(AudioComponentInstanceNew);
OSStatus darwin_AudioComponentInstanceNew(const void *c, void **out) {
    const component *found = valid_component(c);
    if (!found || !out) return kAudio_ParamError;
    unit *u = calloc(1, sizeof *u);
    if (!u) return kAudio_MemFullError;
    u->magic = UNIT_MAGIC;
    u->component = found;
    pthread_mutexattr_t attributes;
    pthread_mutexattr_init(&attributes);
    pthread_mutexattr_settype(&attributes, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&u->lock, &attributes);
    pthread_mutex_init(&u->rendering, NULL);
    pthread_mutexattr_destroy(&attributes);
    u->output = canonical();
    u->max_frames = 4096;
    u->enable_io[0] = 0;
    u->enable_io[1] = 1;
    switch (found->kind) {
    case MULTICHANNEL_MIXER: u->output_parameters[kMultiChannelMixerParam_Volume] = 1; set_input_count(u, 8); break;
    case STEREO_MIXER: u->output_parameters[kStereoMixerParam_Volume] = 1; set_input_count(u, 8); break;
    case MIXER_3D: set_input_count(u, 8); break;
    case VARISPEED: u->global_parameters[kVarispeedParam_PlaybackRate] = 1; set_input_count(u, 1); break;
    default: set_input_count(u, 1); break;
    }
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (found->kind == REGISTERED) {
        OSStatus status = perry_media_registered_new(((const registration *)found)->native, u, &u->native);
        if (status || !u->native) {
            free(u->inputs);
            pthread_mutex_destroy(&u->rendering);
            pthread_mutex_destroy(&u->lock);
            free(u);
            *out = NULL;
            return status ? status : kAudio_ParamError;
        }
        *out = u;
        return 0;
    }
    // Unsupported mixer and device subtypes stay on the existing backend.
    // Both backends retain the same public unit handle for graph connections.
    if (perry_media_unit_new(&found->description, u, &u->native) == 0 && u->native) {
        uint32_t size = sizeof u->output;
        media_call(u->native, MEDIA_GET, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &u->output, &size);
        size = sizeof u->inputs[0].format;
        media_call(u->native, MEDIA_GET, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &u->inputs[0].format, &size);
    }
#endif
    perry_audio_trace("%s %p", found->name, (void *)u);
    *out = u;
    return 0;
}

/// SDL3's audio streams, when the program has SDL loaded (AppKit and UIKit
/// do): SDL plays where the desktop's other sound goes. GStreamer's
/// PulseAudio sink reads the server's formats for its sink and can't
/// start on one that lists none, as Steam's per-game audio group does.
/// PERRY_AUDIO_OUTPUT=gstreamer chooses GStreamer anyway.
typedef struct {
    bool (*init)(uint32_t flags);
    void *(*open)(uint32_t device, const void *spec, void *callback, void *context);
    bool (*resume)(void *stream);
    bool (*put)(void *stream, const void *data, int length);
    int (*queued)(void *stream);
    void (*destroy)(void *stream);
} sdl_functions;

static sdl_functions sdl_found;

static void sdl_find(void) {
    const char *choice = getenv("PERRY_AUDIO_OUTPUT");
    if (choice && strcmp(choice, "gstreamer") == 0) return;
    void *library = dlopen("libSDL3.so.0", RTLD_LAZY | RTLD_NOLOAD);
    if (!library) return;
    sdl_functions f = {
        (bool (*)(uint32_t))dlsym(library, "SDL_InitSubSystem"),
        (void *(*)(uint32_t, const void *, void *, void *))dlsym(library, "SDL_OpenAudioDeviceStream"),
        (bool (*)(void *))dlsym(library, "SDL_ResumeAudioStreamDevice"),
        (bool (*)(void *, const void *, int))dlsym(library, "SDL_PutAudioStreamData"),
        (int (*)(void *))dlsym(library, "SDL_GetAudioStreamQueued"),
        (void (*)(void *))dlsym(library, "SDL_DestroyAudioStream"),
    };
    if (f.init && f.open && f.resume && f.put && f.queued && f.destroy) sdl_found = f;
}

static const sdl_functions *sdl_audio(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, sdl_find);
    return sdl_found.open ? &sdl_found : NULL;
}

static void output_end(unit *u);

OSStatus darwin_AudioComponentInstanceDispose(void *handle) DARWIN_SYMBOL(AudioComponentInstanceDispose);
OSStatus darwin_AudioComponentInstanceDispose(void *handle) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
    OSStatus close_status = 0;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) {
        close_status = perry_media_unit_dispose(u->native);
        u->native = NULL;
    } else
#endif
    output_end(u);
    if (u->sdl) {
        sdl_audio()->destroy(u->sdl);
        u->sdl = NULL;
    }
    const perry_gst *g = perry_gst_get();
    if (g && u->pipeline) {
        if (u->src) g->object_unref(u->src);
        g->object_unref(u->pipeline);
    }
    u->magic = 0;
    for (uint32_t i = 0; i < u->stored_count; i++) free(u->stored[i].value);
    free(u->stored);
    free(u->inputs);
    free(u->scratch);
    pthread_mutex_destroy(&u->lock);
    free(u);
    return close_status;
}

void *darwin_AudioComponentInstanceGetComponent(void *handle) DARWIN_SYMBOL(AudioComponentInstanceGetComponent);
void *darwin_AudioComponentInstanceGetComponent(void *handle) {
    unit *u = valid(handle);
    return u ? (void *)u->component : NULL;
}

OSStatus darwin_AudioUnitInitialize(void *handle) DARWIN_SYMBOL(AudioUnitInitialize);
OSStatus darwin_AudioUnitInitialize(void *handle) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return media_call(u->native, MEDIA_INIT, 0, 0, 0, NULL, NULL);
#endif
    u->initialized = true;
    return 0;
}

OSStatus darwin_AudioUnitUninitialize(void *handle) DARWIN_SYMBOL(AudioUnitUninitialize);
OSStatus darwin_AudioUnitUninitialize(void *handle) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return media_call(u->native, MEDIA_UNINIT, 0, 0, 0, NULL, NULL);
#endif
    u->initialized = false;
    return 0;
}

OSStatus darwin_AudioUnitReset(void *handle, uint32_t scope, uint32_t element) DARWIN_SYMBOL(AudioUnitReset);
OSStatus darwin_AudioUnitReset(void *handle, uint32_t scope, uint32_t element) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return media_call(u->native, MEDIA_RESET, scope, element, 0, NULL, NULL);
#endif
    pthread_mutex_lock(&u->lock);
    for (uint32_t i = 0; i < u->input_count; i++) {
        memset(u->inputs[i].last, 0, sizeof u->inputs[i].last);
        u->inputs[i].position = 0;
    }
    pthread_mutex_unlock(&u->lock);
    return 0;
}

// MARK: - Rendering

typedef struct buffers {
    AudioBufferList *list;
    void *memory;
} buffers;

/// An AudioBufferList for `frames` frames of `format`, zeroed.
static bool allocate(const AudioStreamBasicDescription *format, uint32_t frames, buffers *out) {
    bool split = format->mFormatFlags & kAudioFormatFlagIsNonInterleaved;
    uint32_t count = split ? format->mChannelsPerFrame : 1;
    size_t each = (size_t)frames * format->mBytesPerFrame;
    out->list = calloc(1, sizeof(AudioBufferList) + count * sizeof(AudioBuffer));
    out->memory = calloc(count, each ? each : 1);
    if (!out->list || !out->memory) {
        free(out->list);
        free(out->memory);
        return false;
    }
    out->list->mNumberBuffers = count;
    for (uint32_t i = 0; i < count; i++) {
        out->list->mBuffers[i] = (AudioBuffer){ split ? 1 : format->mChannelsPerFrame, (uint32_t)each, (uint8_t *)out->memory + i * each };
    }
    return true;
}

static void release(buffers *b) {
    free(b->list);
    free(b->memory);
}

static OSStatus render(unit *u, uint32_t *flags, const AudioTimeStamp *time, uint32_t frames, AudioBufferList *io);

/// An input bus's audio, `frames` frames in its own format; silence if it
/// has no source.
static OSStatus pull(unit *u, uint32_t index, const AudioTimeStamp *time, uint32_t frames, AudioBufferList *io) {
    pthread_mutex_lock(&u->lock);
    bus b = u->inputs[index];
    pthread_mutex_unlock(&u->lock);
    uint32_t flags = 0;
    if (b.callback) return b.callback(b.refcon, &flags, time, index, frames, io);
    if (b.source && valid(b.source)) {
        unit *source = b.source;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
        if (source->native) {
            if (!memcmp(&source->output, &b.format, sizeof b.format))
                return perry_media_unit_render(source->native, &flags, time, b.source_output, frames, io);
            buffers rendered;
            if (!allocate(&source->output, frames, &rendered)) return kAudio_MemFullError;
            OSStatus status = perry_media_unit_render(source->native, &flags, time, b.source_output, frames, rendered.list);
            uint32_t ic = source->output.mChannelsPerFrame, oc = b.format.mChannelsPerFrame;
            float *a = malloc((size_t)frames * ic * sizeof(float)), *c = malloc((size_t)frames * oc * sizeof(float));
            if (a && c && !status) {
                perry_pcm_read(&source->output, rendered.list, 0, frames, a);
                perry_pcm_remap(a, ic, c, oc, frames);
                perry_pcm_write(&b.format, io, 0, frames, c);
            }
            free(a); free(c); release(&rendered);
            return status ? status : (a && c ? 0 : kAudio_MemFullError);
        }
#endif
        if (!memcmp(&source->output, &b.format, sizeof b.format)) return render(source, &flags, time, frames, io);
        // Different formats: render the source's, and convert.
        buffers rendered;
        if (!allocate(&source->output, frames, &rendered)) return kAudio_MemFullError;
        OSStatus status = render(source, &flags, time, frames, rendered.list);
        uint32_t in_channels = source->output.mChannelsPerFrame, out_channels = b.format.mChannelsPerFrame;
        float *a = malloc((size_t)frames * in_channels * sizeof(float)), *c = malloc((size_t)frames * out_channels * sizeof(float));
        if (a && c) {
            perry_pcm_read(&source->output, rendered.list, 0, frames, a);
            perry_pcm_remap(a, in_channels, c, out_channels, frames);
            perry_pcm_write(&b.format, io, 0, frames, c);
        }
        free(a);
        free(c);
        release(&rendered);
        return status;
    }
    return 0;   // silence: io is zeroed
}

/// Pan, as gains for the left and right channels: -1 left to 1 right, at
/// equal power.
static void pan_gains(float pan, float *left, float *right) {
    if (pan < -1) pan = -1;
    if (pan > 1) pan = 1;
    double angle = (pan + 1) * M_PI / 4;
    *left = (float)(cos(angle) * M_SQRT2);
    *right = (float)(sin(angle) * M_SQRT2);
    if (*left > 1) *left = 1;
    if (*right > 1) *right = 1;
}

/// A mixer's output: each input bus resampled, its gain and pan applied,
/// summed, and the output's gain.
static OSStatus mix(unit *u, const AudioTimeStamp *time, uint32_t frames, AudioBufferList *io) {
    const AudioStreamBasicDescription out = u->output;
    uint32_t channels = out.mChannelsPerFrame > MAX_CHANNELS ? MAX_CHANNELS : out.mChannelsPerFrame;
    float *sum = calloc((size_t)frames * out.mChannelsPerFrame, sizeof(float));
    if (!sum) return kAudio_MemFullError;
    enum kind kind = u->component->kind;
    for (uint32_t index = 0; index < u->input_count; index++) {
        pthread_mutex_lock(&u->lock);
        bus *b = &u->inputs[index];
        bool connected = b->callback || b->source;
        AudioStreamBasicDescription format = b->format;
        float volume = 1, pan = 0, rate = 1;
        bool enabled = true;
        if (kind == MULTICHANNEL_MIXER) {
            volume = b->parameters[kMultiChannelMixerParam_Volume];
            enabled = b->parameters[kMultiChannelMixerParam_Enable] != 0;
            pan = b->parameters[kMultiChannelMixerParam_Pan];
        } else if (kind == STEREO_MIXER) {
            // Pan runs from 0 to 1 here, not -1 to 1.
            volume = b->parameters[kStereoMixerParam_Volume];
            pan = b->parameters[kStereoMixerParam_Pan] * 2 - 1;
        } else if (kind == VARISPEED) {
            rate = u->global_parameters[kVarispeedParam_PlaybackRate];
            if (rate <= 0) rate = 1;
        } else if (kind == MIXER_3D) {
            volume = powf(10, b->parameters[k3DMixerParam_Gain] / 20);
            pan = sinf(b->parameters[k3DMixerParam_Azimuth] * (float)M_PI / 180);
            rate = b->parameters[k3DMixerParam_PlaybackRate];
            if (rate <= 0) rate = 1;
        }
        double step = rate * format.mSampleRate / (out.mSampleRate > 0 ? out.mSampleRate : 44100);
        double position = b->position;
        float last[MAX_CHANNELS];
        memcpy(last, b->last, sizeof last);
        pthread_mutex_unlock(&u->lock);
        if (!connected || !enabled || !perry_pcm_supported(&format)) continue;

        uint32_t needed = (uint32_t)floor(position + frames * step);
        uint32_t in_channels = format.mChannelsPerFrame > MAX_CHANNELS ? MAX_CHANNELS : format.mChannelsPerFrame;
        float *input = calloc(((size_t)needed + 1) * format.mChannelsPerFrame, sizeof(float));
        if (!input) continue;
        memcpy(input, last, in_channels * sizeof(float));
        if (needed) {
            buffers pulled;
            if (allocate(&format, needed, &pulled)) {
                OSStatus status = pull(u, index, time, needed, pulled.list);
                if (!status) perry_pcm_read(&format, pulled.list, 0, needed, input + format.mChannelsPerFrame);
                release(&pulled);
            }
        }
        // Gains for each output channel from each input channel.
        float left = 1, right = 1;
        if (channels == 2) pan_gains(pan, &left, &right);
        for (uint32_t i = 0; i < frames; i++) {
            double x = position + i * step;
            uint32_t k = (uint32_t)x;
            float t = (float)(x - k);
            if (k > needed) k = needed;
            uint32_t k1 = k + 1 > needed ? needed : k + 1;
            const float *a = input + (size_t)k * format.mChannelsPerFrame, *c = input + (size_t)k1 * format.mChannelsPerFrame;
            float frame[MAX_CHANNELS];
            for (uint32_t ch = 0; ch < in_channels; ch++) frame[ch] = a[ch] + (c[ch] - a[ch]) * t;
            float *target = sum + (size_t)i * out.mChannelsPerFrame;
            if (channels == 2) {
                float l = frame[0], r = in_channels > 1 ? frame[1] : frame[0];
                target[0] += l * volume * left;
                target[1] += r * volume * right;
            } else {
                float mapped[MAX_CHANNELS];
                perry_pcm_remap(frame, in_channels, mapped, channels, 1);
                for (uint32_t ch = 0; ch < channels; ch++) target[ch] += mapped[ch] * volume;
            }
        }
        pthread_mutex_lock(&u->lock);
        if (index < u->input_count) {
            b = &u->inputs[index];
            memcpy(b->last, input + (size_t)needed * format.mChannelsPerFrame, in_channels * sizeof(float));
            b->position = position + frames * step - needed;
        }
        pthread_mutex_unlock(&u->lock);
        free(input);
    }
    float master = 1;
    if (kind == MULTICHANNEL_MIXER) master = u->output_parameters[kMultiChannelMixerParam_Volume];
    else if (kind == STEREO_MIXER) master = u->output_parameters[kStereoMixerParam_Volume];
    else if (kind == MIXER_3D) master = powf(10, u->output_parameters[k3DMixerParam_Gain] / 20);
    if (master != 1) for (size_t i = 0; i < (size_t)frames * out.mChannelsPerFrame; i++) sum[i] *= master;
    perry_pcm_write(&out, io, 0, frames, sum);
    free(sum);
    return 0;
}

/// A unit's output, `frames` frames in its output format, between its
/// render notifications.
static OSStatus render(unit *u, uint32_t *flags, const AudioTimeStamp *time, uint32_t frames, AudioBufferList *io) {
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_unit_render(u->native, flags, time, 0, frames, io);
#endif
    pthread_mutex_lock(&u->lock);
    notification notifications[8];
    uint32_t count = u->notification_count;
    memcpy(notifications, u->notifications, count * sizeof *notifications);
    pthread_mutex_unlock(&u->lock);
    for (uint32_t i = 0; i < count; i++) {
        uint32_t pre = (flags ? *flags : 0) | kAudioUnitRenderAction_PreRender;
        notifications[i].proc(notifications[i].refcon, &pre, time, 0, frames, io);
    }
    for (uint32_t i = 0; i < io->mNumberBuffers; i++) if (io->mBuffers[i].mData) memset(io->mBuffers[i].mData, 0, io->mBuffers[i].mDataByteSize);
    OSStatus status;
    if (u->component->kind == OUTPUT) {
        // An output unit's output is its input bus 0, as the hardware gets it.
        status = pull(u, 0, time, frames, io);
    } else {
        // Held while the inputs' callbacks run, so that one taken away
        // isn't called after: an app frees what its refcon points to.
        pthread_mutex_lock(&u->rendering);
        u->mixing_thread = pthread_self();
        u->mixing = true;
        status = mix(u, time, frames, io);
        u->mixing = false;
        pthread_mutex_unlock(&u->rendering);
    }
    for (uint32_t i = 0; i < count; i++) {
        uint32_t post = (flags ? *flags : 0) | kAudioUnitRenderAction_PostRender;
        notifications[i].proc(notifications[i].refcon, &post, time, 0, frames, io);
    }
    return status;
}

OSStatus darwin_AudioUnitRender(void *handle, uint32_t *flags, const AudioTimeStamp *time, uint32_t bus_number, uint32_t frames,
                                AudioBufferList *io) DARWIN_SYMBOL(AudioUnitRender);
OSStatus darwin_AudioUnitRender(void *handle, uint32_t *flags, const AudioTimeStamp *time, uint32_t bus_number, uint32_t frames,
                                AudioBufferList *io) {
    unit *u = valid(handle);
    if (!u || !io) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_unit_render(u->native, flags, time, bus_number, frames, io);
#endif
    if (frames > u->max_frames) return -10874;     // kAudioUnitErr_TooManyFramesToProcess
    // Buffers without memory get the unit's own.
    size_t needed = (size_t)frames * u->output.mBytesPerFrame;
    for (uint32_t i = 0; i < io->mNumberBuffers; i++) {
        if (!io->mBuffers[i].mData) {
            pthread_mutex_lock(&u->lock);
            size_t total = needed * io->mNumberBuffers;
            if (u->scratch_size < total) {
                free(u->scratch);
                u->scratch = calloc(1, total);
                u->scratch_size = u->scratch ? total : 0;
            }
            pthread_mutex_unlock(&u->lock);
            if (!u->scratch) return kAudio_MemFullError;
            io->mBuffers[i].mData = (uint8_t *)u->scratch + i * needed;
            io->mBuffers[i].mDataByteSize = (uint32_t)needed;
        }
    }
    AudioTimeStamp zero = { 0 };
    return render(u, flags, time ? time : &zero, frames, io);
}

// MARK: - Output units

static uint64_t monotonic(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (uint64_t)now.tv_sec * 1000000000ull + (uint64_t)now.tv_nsec;
}

/// Render about two 512-frame slices ahead at 48 kHz. Queued audio
/// cannot be recalled when an application pauses its output unit.
#define OUTPUT_LEAD 0.025

/// Waits until the audio rendered so far, `pushed` frames at `rate` since
/// `*start`, is no more than OUTPUT_LEAD ahead of the clock. Further behind
/// than a quarter second (the sink stalled, or the process was stopped),
/// the clock starts again from here rather than being caught up in a burst.
static void output_pace(uint64_t *start, uint64_t pushed, double rate) {
    if (rate <= 0) return;
    uint64_t now = monotonic();
    double sounded = (double)(now - *start) / 1e9;
    double ahead = (double)pushed / rate - sounded - OUTPUT_LEAD;
    if (ahead < -0.25) {
        double offset = (double)pushed / rate - OUTPUT_LEAD;
        *start = offset >= 0 ? now - (uint64_t)(offset * 1e9) : now + (uint64_t)(-offset * 1e9);
        return;
    }
    if (ahead <= 0) return;
    struct timespec wait = { (time_t)ahead, (long)((ahead - (double)(time_t)ahead) * 1e9) };
    nanosleep(&wait, NULL);
}

/// What the output thread hands GStreamer: the input bus's format, as
/// interleaved floats. It renders a slice at a time, as the hardware's
/// cycle asks on iOS: past a lead of OUTPUT_LEAD, one slice per slice of
/// time, not as fast as the sink takes them. The sink takes a cycle's
/// worth at once, and rendering that in a burst ran engines that mix on
/// their own thread into a ring (Unity's FMOD) dry, which clicked at the
/// slices' joins. A sink slower than the clock still holds the thread at
/// the push.
static void *output_run(void *argument) {
    unit *u = argument;
    const perry_gst *g = perry_gst_get();
    uint32_t frames = u->max_frames < 512 ? u->max_frames : 512;
    uint64_t pushed = 0, renders = 0, start = 0;
    float loudest = 0;
    // With PERRY_TRACE_AUDIO: renders more than half a slice late, and the
    // longest gap between renders and render, since the last report.
    uint64_t last_render = 0, longest_gap = 0, longest_render = 0;
    unsigned late = 0;
    // PERRY_AUDIO_DUMP=<file>: every rendered slice, as interleaved floats
    // in the unit's format, before the sink.
    const char *dump_path = getenv("PERRY_AUDIO_DUMP");
    FILE *dump = dump_path && *dump_path ? fopen(dump_path, "wb") : NULL;
    AudioStreamBasicDescription built = canonical();
    for (;;) {
        pthread_mutex_lock(&u->lock);
        bool stop = u->stop;
        AudioStreamBasicDescription format = u->inputs[0].format;
        pthread_mutex_unlock(&u->lock);
        if (stop) break;
        if (!perry_pcm_supported(&format)) format = canonical();
        // The pipeline's caps are its first format's.
        if (pushed == 0) {
            built = format;
            start = monotonic();
        } else if (format.mSampleRate != built.mSampleRate || format.mChannelsPerFrame != built.mChannelsPerFrame) {
            format = built;
        }
        output_pace(&start, pushed, format.mSampleRate);
        uint32_t channels = format.mChannelsPerFrame;
        size_t bytes = (size_t)frames * channels * sizeof(float);
        float *samples = calloc(1, bytes);
        if (!samples) break;
        pthread_mutex_lock(&u->rendering);
        pthread_mutex_lock(&u->lock);
        bool running = u->running;
        pthread_mutex_unlock(&u->lock);
        if (running) {
            buffers io;
            if (allocate(&format, frames, &io)) {
                AudioTimeStamp time = { 0 };
                time.mSampleTime = u->sample_time;
                time.mHostTime = monotonic();
                time.mRateScalar = 1;
                time.mFlags = kAudioTimeStampSampleTimeValid | kAudioTimeStampHostTimeValid;
                uint32_t flags = 0;
                uint64_t began = time.mHostTime;
                render(u, &flags, &time, frames, io.list);
                uint64_t ended = monotonic();
                u->sample_time += frames;
                perry_pcm_read(&format, io.list, 0, frames, samples);
                for (size_t i = 0; i < (size_t)frames * channels; i++) {
                    float magnitude = samples[i] < 0 ? -samples[i] : samples[i];
                    if (magnitude > loudest) loudest = magnitude;
                }
                // How evenly the renders come: a slice's time apart, past the lead.
                double slice = (double)frames / format.mSampleRate * 1e9;
                if (last_render && (double)(began - last_render) > slice * 1.5) late++;
                if (last_render && began - last_render > longest_gap) longest_gap = began - last_render;
                if (ended - began > longest_render) longest_render = ended - began;
                last_render = began;
                if (dump) fwrite(samples, sizeof(float), (size_t)frames * channels, dump);
                if (++renders % 200 == 0) {
                    perry_audio_trace("%s: %llu renders, peak %f (%u Hz, flags %#x); %u late, longest gap %.1f ms, longest render %.1f ms",
                                      u->component->name, (unsigned long long)renders, loudest, (unsigned)format.mSampleRate,
                                      format.mFormatFlags, late, (double)longest_gap / 1e6, (double)longest_render / 1e6);
                    loudest = 0;
                    late = 0;
                    longest_gap = longest_render = 0;
                }
                release(&io);
            }
        }
        pthread_mutex_unlock(&u->rendering);
        if (u->sdl) {
            const sdl_functions *sdl = sdl_audio();
            sdl->put(u->sdl, samples, (int)bytes);
            pushed += frames;
            // The device's clock, not ours, takes the samples: hold the
            // queue to a few slices if it runs slower.
            int most = (int)(format.mSampleRate * channels * sizeof(float) / 10);
            for (int waits = 0; sdl->queued(u->sdl) > most && waits < 200; waits++) {
                struct timespec wait = { 0, 1000000 };
                nanosleep(&wait, NULL);
            }
        } else if (g && u->src) {
            void *buffer = g->buffer_new_allocate(NULL, bytes, NULL);
            if (buffer) {
                g->buffer_fill(buffer, 0, samples, bytes);
                uint64_t start = (uint64_t)((double)pushed * 1e9 / format.mSampleRate);
                pushed += frames;
                perry_gst_buffer_set_time(buffer, start, (uint64_t)((double)pushed * 1e9 / format.mSampleRate) - start);
                if (g->app_src_push_buffer(u->src, buffer) != 0) {
                    // Stopped under the push, or the pipeline failed: wait
                    // as long as the audio would have sounded.
                    struct timespec wait = { 0, (long)((double)frames * 1e9 / format.mSampleRate) };
                    nanosleep(&wait, NULL);
                }
            }
        } else {
            // Silent: as long as the audio would sound.
            struct timespec wait = { 0, (long)((double)frames * 1e9 / format.mSampleRate) };
            nanosleep(&wait, NULL);
        }
        free(samples);
    }
    if (dump) fclose(dump);
    return NULL;
}

/// An SDL stream to the default output in the unit's format.
static bool output_build_sdl(unit *u, const AudioStreamBasicDescription *format) {
    const sdl_functions *sdl = sdl_audio();
    if (!sdl || !sdl->init(0x10)) return false;    // SDL_INIT_AUDIO
    struct { uint32_t format; int channels, freq; } spec = { 0x8120, (int)format->mChannelsPerFrame, (int)format->mSampleRate };    // SDL_AUDIO_F32LE
    u->sdl = sdl->open(0xFFFFFFFFu, &spec, NULL, NULL);    // SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK
    if (!u->sdl) return false;
    sdl->resume(u->sdl);
    perry_audio_trace("%s %p: SDL, %d Hz, %d channels", u->component->name, (void *)u, spec.freq, spec.channels);
    return true;
}

/// The output for the unit's input format: SDL's, or GStreamer's pipeline.
static bool output_build(unit *u) {
    AudioStreamBasicDescription format = u->inputs[0].format;
    if (!perry_pcm_supported(&format)) format = canonical();
    if (u->sdl || u->pipeline) return true;
    if (output_build_sdl(u, &format)) return true;
    const perry_gst *g = perry_gst_get();
    if (!g) return false;
    char description[512];
    // Bound the source queue as well as the device buffer. The output
    // thread already paces these samples. A second clock in the sink can
    // discard late buffers indefinitely after a stall resets our clock.
    size_t room = (size_t)(format.mSampleRate * format.mChannelsPerFrame * 4 / 50);
    snprintf(description, sizeof description,
             "appsrc name=src format=time block=true max-bytes=%zu "
             "caps=\"audio/x-raw,format=F32LE,layout=interleaved,rate=(int)%d,channels=(int)%u\" ! "
             "audioconvert ! audioresample ! autoaudiosink name=output sync=false", room, (int)format.mSampleRate, format.mChannelsPerFrame);
    perry_audio_trace("%s %p: %s", u->component->name, (void *)u, description);
    u->pipeline = g->parse_launch(description, NULL);
    if (u->pipeline) u->src = g->bin_get_by_name(u->pipeline, "src");
    if (!u->pipeline || !u->src) {
        perry_audio_warn("%s: GStreamer can't build its pipeline; playing silently", u->component->name);
        return false;
    }
    // autoaudiosink selects its device on the transition to READY. Set
    // the buffer before format negotiation, in microseconds. Other sinks
    // (including the silent fallback) keep their own buffering policy.
    if (g->child_by_index && g->type_from_name && g->is_a && g->set_state(u->pipeline, PERRY_GST_STATE_READY)) {
        void *output = g->bin_get_by_name(u->pipeline, "output");
        void *device = output ? g->child_by_index(output, 0) : NULL;
        uintptr_t audioSink = g->type_from_name("GstAudioBaseSink");
        if (device && audioSink && g->is_a(device, audioSink))
            g->object_set(device, "buffer-time", (int64_t)30000, "latency-time", (int64_t)5000, NULL);
        if (device) g->object_unref(device);
        if (output) g->object_unref(output);
    }
    return true;
}

OSStatus darwin_AudioOutputUnitStart(void *handle) DARWIN_SYMBOL(AudioOutputUnitStart);
OSStatus darwin_AudioOutputUnitStart(void *handle) {
    unit *u = valid(handle);
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u && u->native) return media_call(u->native, MEDIA_START, 0, 0, 0, NULL, NULL);
#endif
    if (!u || u->component->kind != OUTPUT) return kAudio_ParamError;
    pthread_mutex_lock(&u->lock);
    if (u->running) { pthread_mutex_unlock(&u->lock); return 0; }
    if (!u->thread_started) {
        if (output_build(u) && u->pipeline) perry_gst_get()->set_state(u->pipeline, PERRY_GST_STATE_PLAYING);
        u->stop = false;
        u->thread_started = pthread_create(&u->thread, NULL, output_run, u) == 0;
    }
    u->running = u->thread_started;
    pthread_mutex_unlock(&u->lock);
    return u->running ? 0 : kAudio_MemFullError;
}

/// Stops rendering: once this returns, the unit's callbacks aren't called,
/// as on Darwin. The thread goes on pushing silence.
static OSStatus output_stop(unit *u) {
    pthread_mutex_lock(&u->lock);
    bool was = u->running;
    u->running = false;
    pthread_mutex_unlock(&u->lock);
    // Waits out a render under way, unless this is that render's thread.
    if (was && u->thread_started && !pthread_equal(pthread_self(), u->thread)) {
        pthread_mutex_lock(&u->rendering);
        pthread_mutex_unlock(&u->rendering);
    }
    return 0;
}

/// Ends the thread and closes the device, for disposal.
static void output_end(unit *u) {
    output_stop(u);
    pthread_mutex_lock(&u->lock);
    bool started = u->thread_started;
    u->stop = true;
    u->thread_started = false;
    pthread_t thread = u->thread;
    pthread_mutex_unlock(&u->lock);
    // Stopping the pipeline frees a push waiting for room.
    const perry_gst *g = perry_gst_get();
    if (g && u->pipeline) g->set_state(u->pipeline, PERRY_GST_STATE_NULL);
    if (!started) return;
    if (!pthread_equal(pthread_self(), thread)) pthread_join(thread, NULL);
    else pthread_detach(thread);
}

OSStatus darwin_AudioOutputUnitStop(void *handle) DARWIN_SYMBOL(AudioOutputUnitStop);
OSStatus darwin_AudioOutputUnitStop(void *handle) {
    unit *u = valid(handle);
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u && u->native) return media_call(u->native, MEDIA_STOP, 0, 0, 0, NULL, NULL);
#endif
    if (!u || u->component->kind != OUTPUT) return kAudio_ParamError;
    return output_stop(u);
}

// MARK: - Properties

static stored_property *find_stored(unit *u, uint32_t id, uint32_t scope, uint32_t element) {
    for (uint32_t i = 0; i < u->stored_count; i++) {
        stored_property *p = &u->stored[i];
        if (p->id == id && p->scope == scope && p->element == element) return p;
    }
    return NULL;
}

static OSStatus current_device_address(const unit *u, uint32_t scope, uint32_t element) {
    if (u->component->kind != OUTPUT) return kAudioUnitErr_InvalidProperty;
    if (scope != kAudioUnitScope_Global) return kAudioUnitErr_InvalidScope;
    // Some HAL clients use the device object ID as the global element.
    if (element != 0 && element != PERRY_OUTPUT_DEVICE_ID) return kAudioUnitErr_InvalidElement;
    return 0;
}

/// The property's value and size; false if the unit has none.
static bool property(unit *u, uint32_t id, uint32_t scope, uint32_t element, void *value, uint32_t *size, OSStatus *error) {
    union {
        AudioStreamBasicDescription format;
        uint32_t u32;
        double f64;
        struct { render_callback proc; void *refcon; } callback;
        struct { void *source; uint32_t output, input; } connection;
    } v;
    uint32_t length;
    const void *source = &v;
    *error = 0;
    switch (id) {
    case FOURCC('s', 'f', 'm', 't'):
    case FOURCC('f', 's', 'i', 'z'):
    case FOURCC('l', 't', 'n', 'c'):
    case FOURCC('s', 'a', 'f', 't'):
        if (u->component->kind != OUTPUT) { *error = kAudioUnitErr_InvalidProperty; return false; }
        if (element != 0) { *error = kAudioUnitErr_InvalidElement; return false; }
        *error = perry_output_device_property(id, value, size);
        return *error == 0;
    case kAudioUnitProperty_StreamFormat:
    case kAudioUnitProperty_SampleRate:
        if (scope == kAudioUnitScope_Input) {
            if (element >= u->input_count) { *error = kAudioUnitErr_InvalidElement; return false; }
            v.format = u->inputs[element].format;
        } else {
            v.format = u->output;
        }
        if (id == kAudioUnitProperty_SampleRate) { v.f64 = v.format.mSampleRate; length = 8; }
        else length = sizeof v.format;
        break;
    case kAudioUnitProperty_ElementCount:
        v.u32 = scope == kAudioUnitScope_Input ? u->input_count : 1;
        length = 4;
        break;
    case kAudioUnitProperty_MaximumFramesPerSlice: v.u32 = u->max_frames; length = 4; break;
    case kAudioUnitProperty_Latency: v.f64 = 0; length = 8; break;
    case kAudioUnitProperty_LastRenderError: v.u32 = 0; length = 4; break;
    case kAudioUnitProperty_ShouldAllocateBuffer: v.u32 = 1; length = 4; break;
    case kAudioOutputUnitProperty_CurrentDevice:
        *error = current_device_address(u, scope, element);
        if (*error) return false;
        v.u32 = PERRY_OUTPUT_DEVICE_ID;
        length = sizeof v.u32;
        break;
    case kAudioOutputUnitProperty_EnableIO: v.u32 = u->enable_io[scope == kAudioUnitScope_Input ? 0 : 1]; length = 4; break;
    case kAudioUnitProperty_SetRenderCallback:
        if (element >= u->input_count) { *error = kAudioUnitErr_InvalidElement; return false; }
        v.callback.proc = u->inputs[element].callback;
        v.callback.refcon = u->inputs[element].refcon;
        length = sizeof v.callback;
        break;
    case kAudioUnitProperty_MakeConnection:
        if (element >= u->input_count) { *error = kAudioUnitErr_InvalidElement; return false; }
        v.connection.source = u->inputs[element].source;
        v.connection.output = u->inputs[element].source_output;
        v.connection.input = element;
        length = sizeof v.connection;
        break;
    default: {
        stored_property *stored = find_stored(u, id, scope, element);
        if (!stored) { *error = kAudioUnitErr_InvalidProperty; return false; }
        source = stored->value;
        length = stored->size;
        break;
    }
    }
    if (value) {
        if (*size < length) { *error = kAudioUnitErr_InvalidPropertyValue; return false; }
        memcpy(value, source, length);
    }
    *size = length;
    return true;
}

OSStatus darwin_AudioUnitGetProperty(void *handle, uint32_t id, uint32_t scope, uint32_t element, void *value, uint32_t *size)
    DARWIN_SYMBOL(AudioUnitGetProperty);
OSStatus darwin_AudioUnitGetProperty(void *handle, uint32_t id, uint32_t scope, uint32_t element, void *value, uint32_t *size) {
    unit *u = valid(handle);
    if (!u || !value || !size) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native && id != kAudioUnitProperty_MakeConnection && id != kAudioUnitProperty_SetRenderCallback)
        return media_call(u->native, MEDIA_GET, id, scope, element, value, size);
#endif
    pthread_mutex_lock(&u->lock);
    OSStatus error;
    property(u, id, scope, element, value, size, &error);
    pthread_mutex_unlock(&u->lock);
    if (error) perry_audio_trace("%s: no property %u (scope %u, element %u)", u->component->name, id, scope, element);
    return error;
}

OSStatus darwin_AudioUnitGetPropertyInfo(void *handle, uint32_t id, uint32_t scope, uint32_t element, uint32_t *size,
                                         uint8_t *writable) DARWIN_SYMBOL(AudioUnitGetPropertyInfo);
OSStatus darwin_AudioUnitGetPropertyInfo(void *handle, uint32_t id, uint32_t scope, uint32_t element, uint32_t *size,
                                         uint8_t *writable) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native && id != kAudioUnitProperty_MakeConnection && id != kAudioUnitProperty_SetRenderCallback)
        return media_call(u->native, MEDIA_INFO, id, scope, element, size, writable);
#endif
    pthread_mutex_lock(&u->lock);
    uint32_t length = 0;
    OSStatus error;
    property(u, id, scope, element, NULL, &length, &error);
    pthread_mutex_unlock(&u->lock);
    if (size) *size = length;
    if (writable) *writable = 1;
    return error;
}

static void store(unit *u, uint32_t id, uint32_t scope, uint32_t element, const void *value, uint32_t size) {
    stored_property *p = find_stored(u, id, scope, element);
    if (!p) {
        stored_property *grown = realloc(u->stored, (u->stored_count + 1) * sizeof *grown);
        if (!grown) return;
        u->stored = grown;
        p = &u->stored[u->stored_count++];
        *p = (stored_property){ id, scope, element, 0, NULL };
    }
    void *copy = malloc(size ? size : 1);
    if (!copy) return;
    if (value) memcpy(copy, value, size);
    free(p->value);
    p->value = copy;
    p->size = size;
}

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
static OSStatus connected_input(void *refcon, uint32_t *flags, const AudioTimeStamp *time, uint32_t bus_number,
                                uint32_t frames, AudioBufferList *data) {
    (void)flags;
    return pull(refcon, bus_number, time, frames, data);
}
#endif

OSStatus darwin_AudioUnitSetProperty(void *handle, uint32_t id, uint32_t scope, uint32_t element, const void *value, uint32_t size)
    DARWIN_SYMBOL(AudioUnitSetProperty);
OSStatus darwin_AudioUnitSetProperty(void *handle, uint32_t id, uint32_t scope, uint32_t element, const void *value, uint32_t size) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native && id != kAudioUnitProperty_MakeConnection && id != kAudioUnitProperty_SetRenderCallback) {
        if (id == kAudioUnitProperty_ElementCount && scope == kAudioUnitScope_Input) {
            if (!value || size < sizeof(uint32_t)) return kAudio_ParamError;
            uint32_t count;
            memcpy(&count, value, sizeof count);
            if (count > 128) return kAudioUnitErr_InvalidPropertyValue;
            bus *replacement = calloc(count ? count : 1, sizeof *replacement);
            if (!replacement) return kAudio_MemFullError;
            OSStatus status = media_call(u->native, MEDIA_SET, id, scope, element, (void *)value, &size);
            if (status) { free(replacement); return status; }
            pthread_mutex_lock(&u->lock);
            for (uint32_t i = 0; i < count; i++) {
                if (i < u->input_count) replacement[i] = u->inputs[i];
                else bus_defaults(u, &replacement[i]);
            }
            free(u->inputs);
            u->inputs = replacement;
            u->input_count = count;
            pthread_mutex_unlock(&u->lock);
            return 0;
        }
        OSStatus status = media_call(u->native, MEDIA_SET, id, scope, element, (void *)value, &size);
        if (!status && (id == kAudioUnitProperty_StreamFormat || id == kAudioUnitProperty_SampleRate)) {
            AudioStreamBasicDescription format;
            uint32_t length = sizeof format;
            uint32_t side = scope == kAudioUnitScope_Input ? kAudioUnitScope_Input : kAudioUnitScope_Output;
            if (!media_call(u->native, MEDIA_GET, kAudioUnitProperty_StreamFormat, side, element, &format, &length)) {
                pthread_mutex_lock(&u->lock);
                if (side == kAudioUnitScope_Output) u->output = format;
                else if (element < u->input_count) u->inputs[element].format = format;
                pthread_mutex_unlock(&u->lock);
            }
        }
        return status;
    }
#endif
    OSStatus status = 0;
    bool replaced_input = false;
    pthread_mutex_lock(&u->lock);
    switch (id) {
    case kAudioUnitProperty_StreamFormat: {
        if (!value || size < sizeof(AudioStreamBasicDescription)) { status = kAudio_ParamError; break; }
        const AudioStreamBasicDescription *f = value;
        if (!perry_pcm_supported(f) || f->mSampleRate < 0) { status = kAudioUnitErr_FormatNotSupported; break; }
        // A sample rate of 0 leaves it to the unit: an input takes the
        // output's, now or when the output's is set.
        if (scope == kAudioUnitScope_Input) {
            if (element >= u->input_count) { status = kAudioUnitErr_InvalidElement; break; }
            u->inputs[element].format = *f;
            u->inputs[element].format_set = true;
            u->inputs[element].rate_follows_output = f->mSampleRate == 0;
            if (f->mSampleRate == 0) u->inputs[element].format.mSampleRate = u->output.mSampleRate;
        } else {
            double kept = u->output.mSampleRate;
            u->output = *f;
            if (f->mSampleRate == 0) u->output.mSampleRate = kept;
            for (uint32_t i = 0; i < u->input_count; i++) {
                if (u->inputs[i].rate_follows_output) u->inputs[i].format.mSampleRate = u->output.mSampleRate;
            }
            // A program that gives an output unit's element 0 a format and
            // no input format renders in that one (Resident Evil 4). Its
            // 16-bit samples with the fixed-point flags of 8.24 are written
            // interleaved, however the flags read.
            if (u->component->kind == OUTPUT && element == 0 && u->input_count > 0 && !u->inputs[0].format_set) {
                AudioStreamBasicDescription input = u->output;
                bool fixed = input.mFormatFlags & kLinearPCMFormatFlagsSampleFractionMask;
                if (fixed && input.mBitsPerChannel == 16 && (input.mFormatFlags & kAudioFormatFlagIsNonInterleaved)) {
                    input.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked;
                    input.mBytesPerFrame = input.mBytesPerPacket = 2 * input.mChannelsPerFrame;
                }
                u->inputs[0].format = input;
            }
        }
        perry_audio_trace("%s: element %u %s format %u Hz, %u channels, flags %#x, %u bits", u->component->name, element,
                          scope == kAudioUnitScope_Input ? "input" : "output", (unsigned)f->mSampleRate, f->mChannelsPerFrame,
                          f->mFormatFlags, f->mBitsPerChannel);
        break;
    }
    case kAudioUnitProperty_SampleRate:
        if (!value || size < 8) { status = kAudio_ParamError; break; }
        if (scope == kAudioUnitScope_Input && element < u->input_count) u->inputs[element].format.mSampleRate = *(const double *)value;
        else if (scope != kAudioUnitScope_Input) u->output.mSampleRate = *(const double *)value;
        else status = kAudioUnitErr_InvalidElement;
        break;
    case kAudioUnitProperty_ElementCount:
        if (!value || size < 4) { status = kAudio_ParamError; break; }
        if (scope == kAudioUnitScope_Input && u->component->kind != OUTPUT) {
            if (!set_input_count(u, *(const uint32_t *)value)) status = kAudioUnitErr_InvalidPropertyValue;
        }
        break;
    case kAudioUnitProperty_MaximumFramesPerSlice:
        if (!value || size < 4) { status = kAudio_ParamError; break; }
        u->max_frames = *(const uint32_t *)value ? *(const uint32_t *)value : 4096;
        break;
    case kAudioOutputUnitProperty_CurrentDevice: {
        status = current_device_address(u, scope, element);
        if (status) break;
        if (!value || size != sizeof(uint32_t)) { status = kAudio_ParamError; break; }
        uint32_t device;
        memcpy(&device, value, sizeof device);
        if (device != PERRY_OUTPUT_DEVICE_ID) status = kAudioUnitErr_InvalidPropertyValue;
        break;
    }
    case kAudioOutputUnitProperty_EnableIO:
        if (!value || size < 4) { status = kAudio_ParamError; break; }
        u->enable_io[scope == kAudioUnitScope_Input ? 0 : 1] = *(const uint32_t *)value;
        break;
    case kAudioUnitProperty_SetRenderCallback: {
        if (element >= u->input_count) { status = kAudioUnitErr_InvalidElement; break; }
        bus *b = &u->inputs[element];
        replaced_input = b->source || b->callback;
        // AURenderCallbackStruct: the function, then its refcon, a word each.
        if (value && size >= 2 * sizeof(void *)) {
            memcpy(&b->callback, value, sizeof b->callback);
            memcpy(&b->refcon, (const uint8_t *)value + sizeof(void *), sizeof b->refcon);
        } else {
            b->callback = NULL;
            b->refcon = NULL;
        }
        b->source = NULL;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
        if (u->native) status = perry_media_unit_callback(u->native, element, b->callback, b->refcon);
#endif
        break;
    }
    case kAudioUnitProperty_MakeConnection: {
        // AudioUnitConnection: the source unit, a word, then two 32-bit
        // numbers, its output and the input it goes to. That input is the
        // one connected, as on Darwin, whatever element is given: apps pass 0.
        uint32_t input = element;
        if (value && size >= sizeof(void *) + 8) memcpy(&input, (const uint8_t *)value + sizeof(void *) + 4, 4);
        if (input >= u->input_count) { status = kAudioUnitErr_InvalidElement; break; }
        void *requested_source = NULL;
        if (value && size >= sizeof(void *) + 8) memcpy(&requested_source, value, sizeof requested_source);
        if (requested_source && !valid(requested_source)) { status = kAudioUnitErr_NoConnection; break; }
        bus *b = &u->inputs[input];
        element = input;
        replaced_input = b->source || b->callback;
        if (value && size >= sizeof(void *) + 8) {
            void *source;
            memcpy(&source, value, sizeof source);
            b->source = valid(source);
            memcpy(&b->source_output, (const uint8_t *)value + sizeof(void *), 4);
            if (b->source) b->callback = NULL;
        } else {
            b->source = NULL;
        }
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
        if (u->native) {
            if (b->source) status = perry_media_unit_callback(u->native, element, connected_input, u);
            else if (!b->callback) status = perry_media_unit_callback(u->native, element, NULL, NULL);
        }
#endif
        break;
    }
    default:
        store(u, id, scope, element, value, size);
        break;
    }
    pthread_mutex_unlock(&u->lock);
    // An input's callback or source taken away isn't called once this
    // returns, as on Darwin: waits out a mix under way, unless this is that
    // mix's thread.
    if (replaced_input && u->component->kind != OUTPUT && !(u->mixing && pthread_equal(pthread_self(), u->mixing_thread))) {
        pthread_mutex_lock(&u->rendering);
        pthread_mutex_unlock(&u->rendering);
    }
    if (status) perry_audio_trace("%s: setting property %u (scope %u, element %u) failed: %d", u->component->name, id, scope, element, (int)status);
    return status;
}

/// Property listeners are kept by the app and never called: nothing here
/// changes a property behind its back.
OSStatus darwin_AudioUnitAddPropertyListener(void *handle, uint32_t id, void *proc, void *user) DARWIN_SYMBOL(AudioUnitAddPropertyListener);
OSStatus darwin_AudioUnitAddPropertyListener(void *handle, uint32_t id, void *proc, void *user) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_unit_hook(u->native, 0, id, proc, user, 1);
#endif
    return 0;
}

OSStatus darwin_AudioUnitRemovePropertyListenerWithUserData(void *handle, uint32_t id, void *proc, void *user)
    DARWIN_SYMBOL(AudioUnitRemovePropertyListenerWithUserData);
OSStatus darwin_AudioUnitRemovePropertyListenerWithUserData(void *handle, uint32_t id, void *proc, void *user) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_unit_hook(u->native, 0, id, proc, user, 0);
#endif
    return 0;
}

OSStatus darwin_AudioUnitRemovePropertyListener(void *handle, uint32_t id, void *proc) DARWIN_SYMBOL(AudioUnitRemovePropertyListener);
OSStatus darwin_AudioUnitRemovePropertyListener(void *handle, uint32_t id, void *proc) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_unit_remove_listeners(u->native, id, proc);
#endif
    return 0;
}

OSStatus darwin_AudioUnitAddRenderNotify(void *handle, render_callback proc, void *refcon) DARWIN_SYMBOL(AudioUnitAddRenderNotify);
OSStatus darwin_AudioUnitAddRenderNotify(void *handle, render_callback proc, void *refcon) {
    unit *u = valid(handle);
    if (!u || !proc) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_unit_hook(u->native, 1, 0, (void *)proc, refcon, 1);
#endif
    pthread_mutex_lock(&u->lock);
    OSStatus status = 0;
    if (u->notification_count < 8) u->notifications[u->notification_count++] = (notification){ proc, refcon };
    else status = kAudio_MemFullError;
    pthread_mutex_unlock(&u->lock);
    return status;
}

OSStatus darwin_AudioUnitRemoveRenderNotify(void *handle, render_callback proc, void *refcon) DARWIN_SYMBOL(AudioUnitRemoveRenderNotify);
OSStatus darwin_AudioUnitRemoveRenderNotify(void *handle, render_callback proc, void *refcon) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_unit_hook(u->native, 1, 0, (void *)proc, refcon, 0);
#endif
    pthread_mutex_lock(&u->lock);
    for (uint32_t i = 0; i < u->notification_count; i++) {
        if (u->notifications[i].proc == proc && u->notifications[i].refcon == refcon) {
            memmove(u->notifications + i, u->notifications + i + 1, (u->notification_count - i - 1) * sizeof *u->notifications);
            u->notification_count--;
            break;
        }
    }
    pthread_mutex_unlock(&u->lock);
    return 0;
}

// MARK: - Parameters

static float *parameter(unit *u, uint32_t id, uint32_t scope, uint32_t element) {
    if (id >= PARAMETERS) return NULL;
    switch (scope) {
    case kAudioUnitScope_Input: return element < u->input_count ? &u->inputs[element].parameters[id] : NULL;
    case kAudioUnitScope_Output: return &u->output_parameters[id];
    case kAudioUnitScope_Global: return &u->global_parameters[id];
    default: return NULL;
    }
}

DARWIN_FLOAT_ABI OSStatus darwin_AudioUnitSetParameter(void *handle, uint32_t id, uint32_t scope, uint32_t element, float value,
                                                         uint32_t offset)
    DARWIN_SYMBOL(AudioUnitSetParameter);
DARWIN_FLOAT_ABI OSStatus darwin_AudioUnitSetParameter(void *handle, uint32_t id, uint32_t scope, uint32_t element, float value,
                                                         uint32_t offset) {
    unit *u = valid(handle);
    if (!u) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return media_call(u->native, MEDIA_SET_PARAM, id, scope, element, &value, &offset);
#endif
    pthread_mutex_lock(&u->lock);
    float *p = parameter(u, id, scope, element);
    if (p) *p = value;
    // A varispeed's rate and its pitch in cents are one setting.
    if (p && u->component->kind == VARISPEED && scope == kAudioUnitScope_Global) {
        if (id == kVarispeedParam_PlaybackRate && value > 0) u->global_parameters[kVarispeedParam_PlaybackCents] = 1200 * log2f(value);
        else if (id == kVarispeedParam_PlaybackCents) u->global_parameters[kVarispeedParam_PlaybackRate] = powf(2, value / 1200);
    }
    pthread_mutex_unlock(&u->lock);
    if (!p) perry_audio_trace("%s: no parameter %u (scope %u, element %u)", u->component->name, id, scope, element);
    return p ? 0 : kAudioUnitErr_InvalidParameter;
}

OSStatus darwin_AudioUnitGetParameter(void *handle, uint32_t id, uint32_t scope, uint32_t element, float *value)
    DARWIN_SYMBOL(AudioUnitGetParameter);
OSStatus darwin_AudioUnitGetParameter(void *handle, uint32_t id, uint32_t scope, uint32_t element, float *value) {
    unit *u = valid(handle);
    if (!u || !value) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return media_call(u->native, MEDIA_GET_PARAM, id, scope, element, value, NULL);
#endif
    pthread_mutex_lock(&u->lock);
    float *p = parameter(u, id, scope, element);
    if (p) *value = *p;
    pthread_mutex_unlock(&u->lock);
    return p ? 0 : kAudioUnitErr_InvalidParameter;
}

OSStatus darwin_AudioUnitProcess(void *, uint32_t *, const AudioTimeStamp *, uint32_t, AudioBufferList *)
    DARWIN_SYMBOL(AudioUnitProcess);
OSStatus darwin_AudioUnitProcess(void *handle, uint32_t *flags, const AudioTimeStamp *time, uint32_t frames, AudioBufferList *io) {
    unit *u = valid(handle);
    if (!u || !time || !io) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_process(u->native, flags, time, frames, 0, NULL, 1, io);
#endif
    return -4; // unimpErr: pull-only unit
}

OSStatus darwin_AudioUnitProcessMultiple(void *, uint32_t *, const AudioTimeStamp *, uint32_t, uint32_t,
                                         const AudioBufferList **, uint32_t, AudioBufferList **)
    DARWIN_SYMBOL(AudioUnitProcessMultiple);
OSStatus darwin_AudioUnitProcessMultiple(void *handle, uint32_t *flags, const AudioTimeStamp *time, uint32_t frames,
                                         uint32_t ni, const AudioBufferList **inputs, uint32_t no, AudioBufferList **outputs) {
    unit *u = valid(handle);
    if (!u || !time || !inputs || !outputs) return kAudio_ParamError;
    for (uint32_t i = 0; i < ni; i++) if (!inputs[i]) return kAudio_ParamError;
    for (uint32_t i = 0; i < no; i++) if (!outputs[i]) return kAudio_ParamError;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_process(u->native, flags, time, frames, ni, inputs, no, outputs);
#endif
    return -4;
}

typedef struct {
    uint32_t scope, element, parameter, type;
    uint32_t payload[4];
} parameter_event;

OSStatus darwin_AudioUnitScheduleParameters(void *, const parameter_event *, uint32_t) DARWIN_SYMBOL(AudioUnitScheduleParameters);
OSStatus darwin_AudioUnitScheduleParameters(void *handle, const parameter_event *events, uint32_t count) {
    unit *u = valid(handle);
    if (!u || (!events && count)) return kAudio_ParamError;
    if (!count) return 0;
    for (uint32_t i = 0; i < count; i++)
        if (events[i].type != 1 && events[i].type != 2) return kAudioUnitErr_InvalidParameter;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_schedule(u->native, events, count);
#endif
    return -4;
}

uint8_t darwin_AudioComponentInstanceCanDo(void *, int16_t) DARWIN_SYMBOL(AudioComponentInstanceCanDo);
uint8_t darwin_AudioComponentInstanceCanDo(void *handle, int16_t selector) {
    unit *u = valid(handle);
    if (!u) return 0;
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    if (u->native) return perry_media_unit_can_do(u->native, selector);
#endif
    if (selector == 513 || selector == 514) return u->component->kind == OUTPUT;
    return (selector >= 1 && selector <= 7) || (selector >= 9 && selector <= 11)
        || (selector >= 14 && selector <= 16) || selector == 18;
}

typedef struct {
    void *isa;
    uint32_t flags, reserved;
    void (*invoke)(void *, void *, OSStatus);
} instance_block;

typedef struct {
    const void *component;
    instance_block *completion;
    void (*release)(void *);
} instantiate_request;

static void instantiate(void *context) {
    instantiate_request *request = context;
    void *instance = NULL;
    OSStatus status = darwin_AudioComponentInstanceNew(request->component, &instance);
    request->completion->invoke(request->completion, instance, status);
    request->release(request->completion);
    free(request);
}

void darwin_AudioComponentInstantiate(const void *, uint32_t, instance_block *) DARWIN_SYMBOL(AudioComponentInstantiate);
void darwin_AudioComponentInstantiate(const void *component, uint32_t options, instance_block *completion) {
    if (!completion) return;
    const char *system = "/usr/lib/libSystem.B.dylib";
    const char *dispatch = "/usr/lib/system/libdispatch.dylib";
    void *(*copy)(void *) = perry_audio_lookup(system, "__Block_copy");
    void (*release)(void *) = perry_audio_lookup(system, "__Block_release");
    void *(*global)(intptr_t, uintptr_t) = perry_audio_lookup(dispatch, "_dispatch_get_global_queue");
    void (*submit)(void *, void *, void (*)(void *)) = perry_audio_lookup(dispatch, "_dispatch_async_f");
    void *target = global ? global(0, 0) : NULL;
    if (!copy || !release || !target || !submit) {
        completion->invoke(completion, NULL, -4);
        return;
    }
    instantiate_request *request = malloc(sizeof *request);
    if (!request || !(request->completion = copy(completion))) {
        free(request);
        completion->invoke(completion, NULL, kAudio_MemFullError);
        return;
    }
    request->component = component;
    request->release = release;
    submit(target, request, instantiate);
}

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
void *perry_unit_native(void *handle) {
    unit *u = valid(handle);
    return u ? u->native : NULL;
}
#endif

static OSStatus validation_silence(void *context, uint32_t *flags, const AudioTimeStamp *time,
                                   uint32_t bus, uint32_t frames, AudioBufferList *data) {
    if (!data) return kAudio_ParamError;
    for (uint32_t i = 0; i < data->mNumberBuffers; ++i) {
        AudioBuffer *buffer = &data->mBuffers[i];
        if (buffer->mData) memset(buffer->mData, 0, buffer->mDataByteSize);
    }
    return 0;
}

// Exercise the public instance so registered plug-ins receive their guest handle.
OSStatus darwin_AudioComponentValidate(const void *, const void *, uint32_t *) DARWIN_SYMBOL(AudioComponentValidate);
OSStatus darwin_AudioComponentValidate(const void *component, const void *options, uint32_t *result) {
    enum { passed = 1, failed = 2, frames = 64 };
    if (!result || !valid_component(component)) return kAudio_ParamError;
    *result = failed;
    void *instance = NULL;
    if (darwin_AudioComponentInstanceNew(component, &instance)) return 0;

    AudioStreamBasicDescription format = {0};
    uint32_t size = sizeof format;
    buffers output;
    if (!darwin_AudioUnitInitialize(instance) &&
        !darwin_AudioUnitGetProperty(instance, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output,
                                     0, &format, &size) &&
        size == sizeof format && perry_pcm_supported(&format) && allocate(&format, frames, &output)) {
        // Generators may reject input callbacks.
        struct { render_callback proc; void *refcon; } input = {validation_silence, NULL};
        darwin_AudioUnitSetProperty(instance, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input,
                                    0, &input, sizeof input);
        AudioTimeStamp time = {.mFlags = kAudioTimeStampSampleTimeValid};
        uint32_t flags = 0;
        if (!darwin_AudioUnitRender(instance, &flags, &time, 0, frames, output.list)) *result = passed;
        release(&output);
    }
    darwin_AudioComponentInstanceDispose(instance);
    return 0;
}
