// QuickTime's Movie Toolbox: a GStreamer playbin decodes xRGB video frames
// that MoviesTask draws into a QuickDraw port or hands to a visual context.
// Audio plays through GStreamer. New movies use 600 time units per second.

#include "perry_interface.h"

#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define QT_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

typedef int16_t OSErr;
typedef int32_t OSStatus;
typedef unsigned char Boolean;
typedef uint32_t OSType;
typedef int32_t TimeValue;
typedef int32_t Fixed;  // 16.16

enum {
    noErr = 0, unimpErr = -4, paramErr = -50, memFullErr = -108, fnfErr = -43, invalidMovie = -2010, couldNotResolveDataRef = -2000,
    noCodecErr = -8961, cantFindHandler = -2003, propertyNotSupported = -2195,
};

#define TIME_SCALE 600

#pragma pack(push, 2)
typedef struct { int16_t top, left, bottom, right; } Rect;
typedef struct { int16_t vRefNum; int32_t parID; unsigned char name[64]; } FSSpec;
typedef struct {
    void *baseAddr;
    int16_t rowBytes;
    Rect bounds;
    int16_t pmVersion, packType;
    int32_t packSize, hRes, vRes;
    int16_t pixelType, pixelSize, cmpCount, cmpSize;
    OSType pixelFormat;
    void *pmTable, *pmExt;
} PixMap;
typedef struct {
    int32_t size;
    OSType codec;
    int32_t reserved1;
    int16_t reserved2, dataRefIndex, version, revision;
    uint32_t vendor, temporalQuality, spatialQuality;
    int16_t width, height;
    int32_t hRes, vRes, dataSize;
    int16_t frameCount;
    uint8_t name[32];
    int16_t depth, clutID;
} ImageDescription;
typedef struct { int32_t m[3][3]; } MatrixRecord;
typedef struct {
    int64_t value;     // a CompTimeValue
    int32_t scale;
    void *base;
} TimeRecord;
#pragma pack(pop)

// MARK: - The loader and Carbon

static void *(*lookup_symbol)(const char *install_name, const char *name);

__attribute__((visibility("default")))
void perry_provider_startup(const perry_startup_info *info) {
    if (info->version >= 2) lookup_symbol = info->lookup_symbol;
}

#define CARBON "/System/Library/Frameworks/Carbon.framework/Versions/A/Carbon"
#define CORE_SERVICES "/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices"
#define CORE_FOUNDATION "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation"
#define CORE_VIDEO "/System/Library/Frameworks/CoreVideo.framework/Versions/A/CoreVideo"
#define ALIAS_DATA_REF 0x616c6973u  // 'alis'

static void *carbon(const char *name) { return lookup_symbol ? lookup_symbol(CARBON, name) : NULL; }

static void *foundation(const char *name) { return lookup_symbol ? lookup_symbol(CORE_FOUNDATION, name) : NULL; }

static void *retain_cf(void *object) {
    void *(*retain)(void *) = foundation("_CFRetain");
    return object && retain ? retain(object) : NULL;
}

static void release_cf(void *object) {
    void (*release)(void *) = (void (*)(void *))foundation("_CFRelease");
    if (object && release) release(object);
}

static void warn(const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    fputs("perry: QuickTime: ", stderr);
    vfprintf(stderr, format, arguments);
    fputc('\n', stderr);
    va_end(arguments);
}

static bool tracing(void) {
    static int enabled = -1;
    if (enabled < 0) enabled = getenv("PERRY_QUICKTIME_TRACE") != NULL;
    return enabled;
}

#define TRACE(...) do { if (tracing()) warn(__VA_ARGS__); } while (0)

// Perry provides standard playback without a QuickTime Pro registration.
Boolean qt_IsQuickTimeVersionRegistered(uint32_t version) QT_SYMBOL(IsQuickTimeVersionRegistered);
Boolean qt_IsQuickTimeVersionRegistered(uint32_t version) {
    (void)version;
    return false;
}

// No QuickTime preference atoms are installed on a fresh system.
OSErr qt_GetQuickTimePreference(OSType type, void ***atoms) QT_SYMBOL(GetQuickTimePreference);
OSErr qt_GetQuickTimePreference(OSType type, void ***atoms) {
    (void)type;
    if (!atoms) return paramErr;
    *atoms = NULL;
    return fnfErr;
}

OSStatus qt_QTSetProcessProperty(OSType property_class, OSType property, uint32_t size,
                                 const void *value) QT_SYMBOL(QTSetProcessProperty);
OSStatus qt_QTSetProcessProperty(OSType property_class, OSType property, uint32_t size,
                                 const void *value) {
    if (size && !value) return paramErr;
    TRACE("unsupported process property %08x/%08x", property_class, property);
    return unimpErr;
}

// MARK: - GStreamer

enum {
    GST_STATE_NULL = 1, GST_STATE_PAUSED = 3, GST_STATE_PLAYING = 4,
    GST_FORMAT_TIME = 3,
    GST_SEEK_FLAG_FLUSH = 1, GST_SEEK_FLAG_ACCURATE = 2, GST_SEEK_TYPE_SET = 1,
    GST_MESSAGE_EOS = 1, GST_MESSAGE_ERROR = 2,
    GST_MAP_READ = 1,
};

typedef struct {
    void *memory;
    unsigned flags;
    uint8_t *data;
    size_t size, maxsize;
    void *user_data[4];
    void *padding[4];
} GstMapInfo;

static struct {
    void *(*parse_launch)(const char *, void **);
    void *(*bin_get_by_name)(void *, const char *);
    int (*set_state)(void *, int);
    int (*get_state)(void *, int *, int *, uint64_t);
    void *(*get_bus)(void *);
    void *(*bus_pop_filtered)(void *, int);
    void *(*bus_timed_pop_filtered)(void *, uint64_t, int);
    int (*message_has_name)(void *, const char *);
    void (*object_unref)(void *);
    void *(*mini_object_ref)(void *);
    void (*mini_object_unref)(void *);
    int (*buffer_map)(void *, GstMapInfo *, int);
    void (*buffer_unmap)(void *, GstMapInfo *);
    void *(*try_pull_sample)(void *, uint64_t);
    void *(*try_pull_preroll)(void *, uint64_t);
    void *(*sample_get_buffer)(void *);
    void *(*sample_get_caps)(void *);
    void *(*caps_get_structure)(void *, unsigned);
    int (*structure_get_int)(void *, const char *, int *);
    void (*object_set)(void *, const char *, ...);
    void (*object_get)(void *, const char *, ...);
    int (*query_position)(void *, int, int64_t *);
    int (*query_duration)(void *, int, int64_t *);
    int (*seek_simple)(void *, int, int, int64_t);
    int (*seek)(void *, double, int, int, int, int64_t, int, int64_t);
    char *(*filename_to_uri)(const char *, void **);
    void (*g_free)(void *);
    void (*error_free)(void *);
} gst;

static bool gst_ready;
static pthread_once_t gst_once = PTHREAD_ONCE_INIT;

static void load_gst(void) {
    void *core = dlopen("libgstreamer-1.0.so.0", RTLD_NOW | RTLD_GLOBAL);
    void *app = dlopen("libgstapp-1.0.so.0", RTLD_NOW | RTLD_GLOBAL);
    void *gobject = dlopen("libgobject-2.0.so.0", RTLD_NOW | RTLD_GLOBAL);
    void *glib = dlopen("libglib-2.0.so.0", RTLD_NOW | RTLD_GLOBAL);
    if (!core || !app || !gobject || !glib) {
        warn("GStreamer is not installed; movies don't play");
        return;
    }
    int (*init_check)(int *, char ***, void **) = (int (*)(int *, char ***, void **))dlsym(core, "gst_init_check");
#define BIND(field, library, name) if (!(*(void **)&gst.field = dlsym(library, name))) { warn("GStreamer lacks %s; movies don't play", name); return; }
    BIND(parse_launch, core, "gst_parse_launch");
    BIND(bin_get_by_name, core, "gst_bin_get_by_name");
    BIND(set_state, core, "gst_element_set_state");
    BIND(get_state, core, "gst_element_get_state");
    BIND(get_bus, core, "gst_element_get_bus");
    BIND(bus_pop_filtered, core, "gst_bus_pop_filtered");
    BIND(bus_timed_pop_filtered, core, "gst_bus_timed_pop_filtered");
    BIND(message_has_name, core, "gst_message_has_name");
    BIND(object_unref, core, "gst_object_unref");
    BIND(mini_object_ref, core, "gst_mini_object_ref");
    BIND(mini_object_unref, core, "gst_mini_object_unref");
    BIND(buffer_map, core, "gst_buffer_map");
    BIND(buffer_unmap, core, "gst_buffer_unmap");
    BIND(try_pull_sample, app, "gst_app_sink_try_pull_sample");
    BIND(try_pull_preroll, app, "gst_app_sink_try_pull_preroll");
    BIND(sample_get_buffer, core, "gst_sample_get_buffer");
    BIND(sample_get_caps, core, "gst_sample_get_caps");
    BIND(caps_get_structure, core, "gst_caps_get_structure");
    BIND(structure_get_int, core, "gst_structure_get_int");
    BIND(object_set, gobject, "g_object_set");
    BIND(object_get, gobject, "g_object_get");
    BIND(query_position, core, "gst_element_query_position");
    BIND(query_duration, core, "gst_element_query_duration");
    BIND(seek_simple, core, "gst_element_seek_simple");
    BIND(seek, core, "gst_element_seek");
    BIND(filename_to_uri, glib, "g_filename_to_uri");
    BIND(g_free, glib, "g_free");
    BIND(error_free, glib, "g_error_free");
#undef BIND
    void *error = NULL;
    if (!init_check || !init_check(NULL, NULL, &error)) {
        warn("GStreamer didn't initialize; movies don't play");
        return;
    }
    gst_ready = true;
}

static bool gst_load(void) {
    pthread_once(&gst_once, load_gst);
    return gst_ready;
}

// MARK: - Movie files

#define MAX_MOVIE_FILES 64
static char *movie_files[MAX_MOVIE_FILES];

OSErr qt_EnterMovies(void) QT_SYMBOL(EnterMovies);
OSErr qt_EnterMovies(void) { return noErr; }

void qt_ExitMovies(void) QT_SYMBOL(ExitMovies);
void qt_ExitMovies(void) {}

// Playback loads GStreamer when a movie is opened. Entering a thread
// only records the caller's nested Movie Toolbox sessions.
static _Thread_local unsigned movie_thread_sessions;
static _Thread_local OSErr movie_error, movie_sticky_error;

static void set_movie_error(OSErr error) {
    movie_error = error;
    if (!movie_sticky_error) movie_sticky_error = error;
}

OSErr qt_EnterMoviesOnThread(uint32_t flags) QT_SYMBOL(EnterMoviesOnThread);
OSErr qt_EnterMoviesOnThread(uint32_t flags) {
    (void)flags; // This provider does not use Component Manager thread modes.
    movie_thread_sessions++;
    return noErr;
}

OSErr qt_ExitMoviesOnThread(void) QT_SYMBOL(ExitMoviesOnThread);
OSErr qt_ExitMoviesOnThread(void) {
    if (!movie_thread_sessions) return paramErr;
    movie_thread_sessions--;
    return noErr;
}

OSErr qt_GetMoviesError(void) QT_SYMBOL(GetMoviesError);
OSErr qt_GetMoviesError(void) { return movie_error; }

OSErr qt_GetMoviesStickyError(void) QT_SYMBOL(GetMoviesStickyError);
OSErr qt_GetMoviesStickyError(void) { return movie_sticky_error; }

void qt_ClearMoviesStickyError(void) QT_SYMBOL(ClearMoviesStickyError);
void qt_ClearMoviesStickyError(void) { movie_sticky_error = noErr; }

// The provider has no QuickTime debug keys. Return the caller's defaults
// and report that no override was found.
Boolean qt_QTDebugKeysGetBoolean(const char *key, Boolean *value, Boolean default_value,
                                  const char *domain, OSType category) QT_SYMBOL(QTDebugKeysGetBoolean);
Boolean qt_QTDebugKeysGetBoolean(const char *key, Boolean *value, Boolean default_value,
                                  const char *domain, OSType category) {
    (void)domain; (void)category;
    set_movie_error(noErr);
    if (key && value) *value = default_value;
    return 0;
}

Boolean qt_QTDebugKeysGetString(const char *key, uint32_t capacity, char *value, const char *default_value,
                                 uint32_t flags, OSType category) QT_SYMBOL(QTDebugKeysGetString);
Boolean qt_QTDebugKeysGetString(const char *key, uint32_t capacity, char *value, const char *default_value,
                                 uint32_t flags, OSType category) {
    (void)flags; (void)category;
    set_movie_error(noErr);
    if (key && value && capacity) {
        if (!default_value) value[0] = '\0';
        else {
            size_t length = strlen(default_value);
            if (length < capacity) memmove(value, default_value, length + 1);
        }
    }
    return 0;
}

static bool path_from_file_spec(const FSSpec *spec, char path[PATH_MAX]) {
    bool (*spec_path)(const FSSpec *, char *, size_t) =
        (bool (*)(const FSSpec *, char *, size_t))carbon("carbon_spec_path");
    if (spec_path) return spec && spec_path(spec, path, PATH_MAX);
    OSErr (*make_ref)(const FSSpec *, void *) = (OSErr (*)(const FSSpec *, void *))carbon("_FSpMakeFSRef");
    int32_t (*ref_path)(const void *, char *, uint32_t) = (int32_t (*)(const void *, char *, uint32_t))carbon("_FSRefMakePath");
    uint8_t ref[80];
    return spec && make_ref && ref_path && make_ref(spec, ref) == noErr &&
        ref_path(ref, path, PATH_MAX) == noErr;
}

static bool path_from_alias(const void *alias, char path[PATH_MAX]) {
    OSErr (*resolve)(const void *, const void *, void *, uint8_t *) =
        (OSErr (*)(const void *, const void *, void *, uint8_t *))carbon("_FSResolveAlias");
    OSStatus (*ref_path)(const void *, char *, uint32_t) =
        (OSStatus (*)(const void *, char *, uint32_t))carbon("_FSRefMakePath");
    uint8_t ref[80], changed;
    return alias && resolve && ref_path && resolve(NULL, alias, ref, &changed) == noErr &&
        ref_path(ref, path, PATH_MAX) == noErr;
}

OSErr qt_QTNewDataReferenceFromFSRef(const void *ref, uint32_t flags, void **out, OSType *type)
    QT_SYMBOL(QTNewDataReferenceFromFSRef);
OSErr qt_QTNewDataReferenceFromFSRef(const void *ref, uint32_t flags, void **out, OSType *type) {
    if (!out || !type) return paramErr;
    *out = NULL;
    *type = 0;
    if (!ref || flags) return paramErr;
    OSErr (*make_alias)(const void *, void **) =
        (OSErr (*)(const void *, void **))carbon("_FSNewAliasMinimal");
    if (!make_alias) return unimpErr;
    OSErr status = make_alias(ref, out);
    if (status == noErr) *type = ALIAS_DATA_REF;
    return status;
}

OSErr qt_QTNewDataReferenceFromCFURL(const void *url, uint32_t flags, void **out, OSType *type)
    QT_SYMBOL(QTNewDataReferenceFromCFURL);
OSErr qt_QTNewDataReferenceFromCFURL(const void *url, uint32_t flags, void **out, OSType *type) {
    if (!out || !type) return paramErr;
    *out = NULL;
    *type = 0;
    if (!url || flags) return paramErr;
    typedef bool (*GetFSRef)(const void *, void *);
    GetFSRef get_ref = lookup_symbol ? (GetFSRef)lookup_symbol(CORE_FOUNDATION, "_CFURLGetFSRef") : NULL;
    uint8_t ref[80];
    if (!get_ref || !get_ref(url, ref)) return couldNotResolveDataRef;
    return qt_QTNewDataReferenceFromFSRef(ref, flags, out, type);
}

OSErr qt_QTNewDataReferenceFromFullPathCFString(const void *string, int32_t style, uint32_t flags,
                                                 void **out, OSType *type)
    QT_SYMBOL(QTNewDataReferenceFromFullPathCFString);
OSErr qt_QTNewDataReferenceFromFullPathCFString(const void *string, int32_t style, uint32_t flags,
                                                 void **out, OSType *type) {
    if (!out || !type) return paramErr;
    *out = NULL;
    *type = 0;
    if (!string || flags) return paramErr;
    // Perry's native path style uses POSIX paths.
    if (style != -1 && style != 0) return unimpErr;
    typedef bool (*GetCString)(const void *, char *, long, uint32_t);
    GetCString get_string = lookup_symbol ? (GetCString)lookup_symbol(CORE_FOUNDATION, "_CFStringGetCString") : NULL;
    OSStatus (*make_ref)(const char *, void *, uint8_t *) = carbon("_FSPathMakeRef");
    uint8_t ref[80];
    char path[PATH_MAX];
    if (!get_string || !make_ref) return unimpErr;
    if (!get_string(string, path, sizeof path, 0x08000100) || path[0] != '/') return paramErr;
    if (make_ref(path, ref, NULL) != noErr) return fnfErr;
    return qt_QTNewDataReferenceFromFSRef(ref, flags, out, type);
}

OSErr qt_QTNewAlias(const FSSpec *spec, void **alias, uint8_t minimal) QT_SYMBOL(QTNewAlias);
OSErr qt_QTNewAlias(const FSSpec *spec, void **alias, uint8_t minimal) {
    if (!spec || !alias) return paramErr;
    *alias = NULL;
    OSErr (*make_ref)(const FSSpec *, void *) = (OSErr (*)(const FSSpec *, void *))carbon("_FSpMakeFSRef");
    OSErr (*make_minimal)(const void *, void **) = (OSErr (*)(const void *, void **))carbon("_FSNewAliasMinimal");
    OSErr (*make_alias)(const void *, const void *, void **) =
        (OSErr (*)(const void *, const void *, void **))carbon("_FSNewAlias");
    uint8_t ref[80];
    if (!make_ref || !make_minimal || !make_alias) return unimpErr;
    OSErr result = make_ref(spec, ref);
    if (result != noErr) return result;
    return minimal ? make_minimal(ref, alias) : make_alias(NULL, ref, alias);
}

OSErr qt_QTNewGWorld(void **world, uint32_t format, const Rect *bounds, void *table, void *device, uint32_t flags)
    QT_SYMBOL(QTNewGWorld);
OSErr qt_QTNewGWorld(void **world, uint32_t format, const Rect *bounds, void *table, void *device, uint32_t flags) {
    if (!world || !bounds) return paramErr;
    *world = NULL;
    if (format != 0 && format != 16 && format != 32) return unimpErr;
    OSErr (*create)(void **, int16_t, const Rect *, void *, void *, uint32_t) = carbon("_NewGWorld");
    return create ? create(world, (int16_t)format, bounds, table, device, flags) : unimpErr;
}

OSErr qt_QTNewGWorldFromPtr(void **world, uint32_t format, const Rect *bounds, void *table, void *device,
                           uint32_t flags, void *pixels, long row_bytes) QT_SYMBOL(QTNewGWorldFromPtr);
OSErr qt_QTNewGWorldFromPtr(void **world, uint32_t format, const Rect *bounds, void *table, void *device,
                           uint32_t flags, void *pixels, long row_bytes) {
    typedef OSErr (*Create)(void **, uint32_t, const Rect *, void *, void *, uint32_t, void *, int32_t);
    Create create = (Create)carbon("_NewGWorldFromPtr");
    if (row_bytes <= 0 || row_bytes > INT32_MAX) return paramErr;
    return create ? create(world, format, bounds, table, device, flags, pixels, (int32_t)row_bytes) : unimpErr;
}

/// A movie file's reference number, from 1: the path it names.
OSErr qt_OpenMovieFile(const FSSpec *spec, int16_t *reference, int8_t permission) QT_SYMBOL(OpenMovieFile);
OSErr qt_OpenMovieFile(const FSSpec *spec, int16_t *reference, int8_t permission) {
    (void)permission;
    if (!spec || !reference) return paramErr;
    char path[PATH_MAX];
    if (!path_from_file_spec(spec, path)) return fnfErr;
    for (int index = 1; index < MAX_MOVIE_FILES; index++)
        if (!movie_files[index]) {
            movie_files[index] = strdup(path);
            *reference = (int16_t)index;
            TRACE("movie file %d: %s", index, path);
            return noErr;
        }
    return -42;   // tmfoErr
}

OSErr qt_CloseMovieFile(int16_t reference) QT_SYMBOL(CloseMovieFile);
OSErr qt_CloseMovieFile(int16_t reference) {
    if (reference <= 0 || reference >= MAX_MOVIE_FILES || !movie_files[reference]) return -51;   // rfNumErr
    free(movie_files[reference]);
    movie_files[reference] = NULL;
    return noErr;
}

// MARK: - Movie idling

typedef void (*TaskSoonerCallback)(TimeValue duration, uint32_t flags, void *context);
typedef struct {
    TaskSoonerCallback callback;
    int32_t scale;
    void *context;
} TaskListener;

static pthread_mutex_t task_lock = PTHREAD_MUTEX_INITIALIZER;
static TaskListener *task_listeners;
static size_t task_listener_count, playing_movie_count;

static TimeValue task_delay(int32_t scale, bool playing) {
    // While playing, poll GStreamer's frame and message queues at 60 Hz.
    return playing ? scale / 60 : scale;
}

OSErr qt_QTGetTimeUntilNextTask(TimeValue *duration, int32_t scale) QT_SYMBOL(QTGetTimeUntilNextTask);
OSErr qt_QTGetTimeUntilNextTask(TimeValue *duration, int32_t scale) {
    if (!duration || scale <= 0) return paramErr;
    pthread_mutex_lock(&task_lock);
    *duration = task_delay(scale, playing_movie_count != 0);
    pthread_mutex_unlock(&task_lock);
    return noErr;
}

OSErr qt_QTInstallNextTaskNeededSoonerCallback(TaskSoonerCallback callback, int32_t scale,
                                               uint32_t flags, void *context) QT_SYMBOL(QTInstallNextTaskNeededSoonerCallback);
OSErr qt_QTInstallNextTaskNeededSoonerCallback(TaskSoonerCallback callback, int32_t scale,
                                               uint32_t flags, void *context) {
    if (!callback || scale <= 0 || flags) return paramErr;
    pthread_mutex_lock(&task_lock);
    TaskListener *listeners = realloc(task_listeners, (task_listener_count + 1) * sizeof(*listeners));
    if (!listeners) {
        pthread_mutex_unlock(&task_lock);
        return memFullErr;
    }
    task_listeners = listeners;
    task_listeners[task_listener_count++] = (TaskListener){callback, scale, context};
    pthread_mutex_unlock(&task_lock);
    return noErr;
}

OSErr qt_QTUninstallNextTaskNeededSoonerCallback(TaskSoonerCallback callback,
                                                 void *context) QT_SYMBOL(QTUninstallNextTaskNeededSoonerCallback);
OSErr qt_QTUninstallNextTaskNeededSoonerCallback(TaskSoonerCallback callback, void *context) {
    pthread_mutex_lock(&task_lock);
    for (size_t index = 0; index < task_listener_count; index++) {
        if (task_listeners[index].callback == callback && task_listeners[index].context == context) {
            task_listener_count--;
            memmove(&task_listeners[index], &task_listeners[index + 1],
                    (task_listener_count - index) * sizeof(*task_listeners));
            if (!task_listener_count) {
                free(task_listeners);
                task_listeners = NULL;
            }
            pthread_mutex_unlock(&task_lock);
            return noErr;
        }
    }
    pthread_mutex_unlock(&task_lock);
    return paramErr;
}

TaskSoonerCallback qt_NewQTNextTaskNeededSoonerCallbackUPP(TaskSoonerCallback callback)
    QT_SYMBOL(NewQTNextTaskNeededSoonerCallbackUPP);
TaskSoonerCallback qt_NewQTNextTaskNeededSoonerCallbackUPP(TaskSoonerCallback callback) { return callback; }

void qt_DisposeQTNextTaskNeededSoonerCallbackUPP(TaskSoonerCallback callback)
    QT_SYMBOL(DisposeQTNextTaskNeededSoonerCallbackUPP);
void qt_DisposeQTNextTaskNeededSoonerCallbackUPP(TaskSoonerCallback callback) { (void)callback; }

// MARK: - Movies

struct qt_movie;
typedef struct MovieUserData MovieUserData;
static OSErr copy_user_data(const MovieUserData *source, MovieUserData **result);
OSErr qt_DisposeUserData(MovieUserData *data) QT_SYMBOL(DisposeUserData);
typedef void (*PropertyListener)(void *, OSType, OSType, void *);
typedef struct {
    OSType property_class, property;
    PropertyListener callback;
    void *context;
} MovieListener;

typedef struct {
    MovieListener *items;
    size_t count;
} PropertyListeners;

enum {
    audio_properties = 0x61756469,   // 'audi'
    visual_properties = 0x76697375,  // 'visu'
    audio_volume = 0x766f6c75,       // 'volu'
    movie_bounds = 0x6d62786f,       // 'mbxo'
};

typedef struct {
    uint32_t magic;
    struct qt_movie *movie;
    OSType type;
    int32_t id, scale;
    Fixed width, height;
    int16_t volume;
    TimeValue preload_time, preload_duration;
    int64_t offset;
    long preload_flags, default_hints;
    bool imported, enabled;
    char *media_path;
    PropertyListeners listeners;
    MovieUserData *user_data;
} MovieTrack;

#define QT_TRACK_MAGIC 0x5452414bu  // 'TRAK'

enum {
    video_media = 0x76696465,  // 'vide'
    audio_media = 0x736f756e,  // 'soun'
    text_media = 0x74657874,   // 'text'
    dv_ntsc_codec = 0x64766320, dv_pal_codec = 0x64766370,  // 'dvc ', 'dvcp'
};

typedef struct qt_movie {
    uint32_t magic;
    char *path;
    void *default_reference;
    OSType default_reference_type;
    char *content_path;    // the backing media when the movie is an excerpt
    void *pipeline, *sink;
    int width, height;
    Rect box;
    void *port;
    void *device;
    void *visual_context;
    bool playing, done, active, looping, changed;
    uint32_t change_seed;
    int16_t language;
    MatrixRecord matrix;
    float volume;
    int64_t duration;      // nanoseconds
    int64_t media_start, media_length, media_duration;
    int32_t scale;
    TimeValue poster_time, selection_start, selection_duration;
    MovieTrack **tracks;
    size_t track_count;
    int32_t last_track_id;
    OSType dv_codec;
    int32_t dv_frame_count;
    uint32_t dv_frame_bytes;
    int32_t dv_rate, dv_period;
    void *frame;           // the last sample, drawn each task
    bool fresh;
    PropertyListeners listeners;
    void *progress_proc;
    long progress_refcon;
    MovieUserData *user_data;
    struct qt_movie_controller *controllers;
} qt_movie;

typedef Boolean (*ActionFilterProc)(struct qt_movie_controller *, int16_t, void *, uint32_t, OSStatus, void *);
#pragma pack(push, 2)
typedef struct {
    uint32_t version;
    ActionFilterProc callback;
    void *context;
    uint32_t flags;
} ActionFilter;
#pragma pack(pop)

typedef struct qt_movie_controller {
    uint32_t magic;
    qt_movie *movie;
    Rect bounds;
    ActionFilter *filters;
    size_t filter_count, pending_callbacks;
    struct qt_movie_controller *next;
} qt_movie_controller;

#define QT_CONTROLLER_MAGIC 0x4d435452u  // 'MCTR'

#define QT_MOVIE_MAGIC 0x4d4f4f56u   // 'MOOV'

static qt_movie *movie_from(void *pointer) {
    qt_movie *movie = pointer;
    return movie && movie->magic == QT_MOVIE_MAGIC ? movie : NULL;
}

static bool supports_movie_property(OSType property_class, OSType property) {
    return (property_class == audio_properties && property == audio_volume) ||
           (property_class == visual_properties && property == movie_bounds);
}

static OSErr add_property_listener(PropertyListeners *list, OSType property_class, OSType property,
                                   PropertyListener callback, void *context) {
    MovieListener *listeners = realloc(list->items, (list->count + 1) * sizeof(*listeners));
    if (!listeners) return memFullErr;
    list->items = listeners;
    list->items[list->count++] = (MovieListener){property_class, property, callback, context};
    return noErr;
}

static OSErr remove_property_listener(PropertyListeners *list, OSType property_class, OSType property,
                                      PropertyListener callback, void *context) {
    for (size_t index = 0; index < list->count; index++) {
        MovieListener *listener = &list->items[index];
        if (listener->property_class == property_class && listener->property == property &&
            listener->callback == callback && listener->context == context) {
            list->count--;
            memmove(listener, listener + 1, (list->count - index) * sizeof(*listener));
            return noErr;
        }
    }
    return paramErr;
}

static void notify_property(void *owner, const PropertyListeners *list, OSType property_class, OSType property) {
    size_t count = list->count;
    MovieListener *listeners = count ? malloc(count * sizeof(*listeners)) : NULL;
    if (!listeners) return;
    // Listeners can change the registrations while handling the notification.
    memcpy(listeners, list->items, count * sizeof(*listeners));
    for (size_t index = 0; index < count; index++) {
        MovieListener listener = listeners[index];
        if (listener.property_class == property_class && listener.property == property) {
            listener.callback(owner, property_class, property, listener.context);
        }
    }
    free(listeners);
}

OSErr qt_QTAddMoviePropertyListener(qt_movie *movie, OSType property_class, OSType property,
                                     PropertyListener callback, void *context) QT_SYMBOL(QTAddMoviePropertyListener);
OSErr qt_QTAddMoviePropertyListener(qt_movie *movie, OSType property_class, OSType property,
                                     PropertyListener callback, void *context) {
    if (!(movie = movie_from(movie)) || !callback) return paramErr;
    if (!supports_movie_property(property_class, property)) return unimpErr;
    return add_property_listener(&movie->listeners, property_class, property, callback, context);
}

OSErr qt_QTRemoveMoviePropertyListener(qt_movie *movie, OSType property_class, OSType property,
                                        PropertyListener callback, void *context) QT_SYMBOL(QTRemoveMoviePropertyListener);
OSErr qt_QTRemoveMoviePropertyListener(qt_movie *movie, OSType property_class, OSType property,
                                        PropertyListener callback, void *context) {
    if (!(movie = movie_from(movie)) || !callback) return paramErr;
    if (!supports_movie_property(property_class, property)) return unimpErr;
    return remove_property_listener(&movie->listeners, property_class, property, callback, context);
}

static void notify_movie_property(qt_movie *movie, OSType property_class, OSType property) {
    notify_property(movie, &movie->listeners, property_class, property);
}

void qt_SetMovieProgressProc(qt_movie *movie, void *proc, long refcon) QT_SYMBOL(SetMovieProgressProc);
void qt_SetMovieProgressProc(qt_movie *movie, void *proc, long refcon) {
    if (!(movie = movie_from(movie))) return;
    movie->progress_proc = proc;
    movie->progress_refcon = refcon;
}

void qt_GetMovieProgressProc(qt_movie *movie, void **proc, long *refcon) QT_SYMBOL(GetMovieProgressProc);
void qt_GetMovieProgressProc(qt_movie *movie, void **proc, long *refcon) {
    if (!(movie = movie_from(movie))) return;
    if (proc) *proc = movie->progress_proc;
    if (refcon) *refcon = movie->progress_refcon;
}

static const MatrixRecord identity_matrix = {{
    {65536, 0, 0}, {0, 65536, 0}, {0, 0, 1 << 30},
}};

static qt_movie *create_movie(bool active) {
    qt_movie *movie = calloc(1, sizeof(*movie));
    if (movie) {
        movie->magic = QT_MOVIE_MAGIC;
        movie->matrix = identity_matrix;
        movie->change_seed = 1;
        movie->language = -1;
        movie->volume = 1;
        movie->scale = TIME_SCALE;
        movie->active = active;
    }
    return movie;
}

qt_movie *qt_NewMovie(int32_t flags) QT_SYMBOL(NewMovie);
qt_movie *qt_NewMovie(int32_t flags) {
    qt_movie *movie = create_movie((flags & 1) != 0);  // newMovieActive
    set_movie_error(movie ? noErr : memFullErr);
    return movie;
}

// QTKit observes transport changes through its controller's after-action
// filter, including commands sent directly to the movie's object token.
static void did_movie_action(qt_movie *movie, int16_t action, void *parameter) {
    // Snapshot the callbacks. A notification can unregister a filter or
    // dispose the controller while the remaining callbacks are pending.
    typedef struct { qt_movie_controller *controller; ActionFilter filter; } Pending;
    size_t count = 0;
    for (qt_movie_controller *c = movie->controllers; c; c = c->next) count += c->filter_count;
    if (!count) return;
    Pending *pending = calloc(count, sizeof(*pending));
    if (!pending) return;
    size_t used = 0;
    for (qt_movie_controller *c = movie->controllers; c; c = c->next) {
        for (size_t i = 0; i < c->filter_count; i++) {
            if (!(c->filters[i].flags & 2)) continue;
            pending[used++] = (Pending){c, c->filters[i]};
            c->pending_callbacks++;
        }
    }
    for (size_t i = 0; i < used; i++) {
        qt_movie_controller *c = pending[i].controller;
        ActionFilter filter = pending[i].filter;
        if (c->magic == QT_CONTROLLER_MAGIC && c->movie)
            filter.callback(c, action, parameter, 2, noErr, filter.context);
        if (!--c->pending_callbacks && !c->magic) free(c);
    }
    free(pending);
}

static void set_movie_playing(qt_movie *movie, bool playing) {
    pthread_mutex_lock(&task_lock);
    size_t count = playing && !playing_movie_count ? task_listener_count : 0;
    if (playing != movie->playing) {
        if (playing) playing_movie_count++;
        else playing_movie_count--;
        movie->playing = playing;
    }
    TaskListener *listeners = count ? malloc(count * sizeof(*listeners)) : NULL;
    if (listeners) memcpy(listeners, task_listeners, count * sizeof(*listeners));
    pthread_mutex_unlock(&task_lock);

    if (listeners) {
        for (size_t index = 0; index < count; index++) {
            TaskListener listener = listeners[index];
            listener.callback(task_delay(listener.scale, true), 0, listener.context);
        }
        free(listeners);
    }
}

/// Prerolls the movie: its pipeline paused, its first frame and size known.
static bool movie_open(qt_movie *movie) {
    if (!gst_load()) return false;
    void *error = NULL;
    char *uri = gst.filename_to_uri(movie->path, &error);
    if (!uri) return false;
    char description[PATH_MAX * 3 + 256];
    snprintf(description, sizeof description,
             "playbin uri=\"%s\" video-sink=\"videoconvert ! video/x-raw,format=xRGB ! appsink name=frames max-buffers=2 drop=true sync=true\"",
             uri);
    gst.g_free(uri);
    movie->pipeline = gst.parse_launch(description, &error);
    if (!movie->pipeline) {
        warn("can't play %s", movie->path);
        return false;
    }
    int state = 0;
    if (!gst.set_state(movie->pipeline, GST_STATE_PAUSED) ||
        !gst.get_state(movie->pipeline, &state, NULL, 5000000000ull) || state < GST_STATE_PAUSED) {
        gst.set_state(movie->pipeline, GST_STATE_NULL);
        gst.object_unref(movie->pipeline);
        movie->pipeline = NULL;
        TRACE("couldn't preroll movie %s", movie->path);
        return false;
    }
    // The frames' sink is playbin's only once it is paused: until then the
    // video sink is a property, not one of its elements.
    movie->sink = gst.bin_get_by_name(movie->pipeline, "frames");
    void *sample = movie->sink ? gst.try_pull_preroll(movie->sink, 2000000000ull) : NULL;
    if (sample) {
        void *structure = gst.caps_get_structure(gst.sample_get_caps(sample), 0);
        gst.structure_get_int(structure, "width", &movie->width);
        gst.structure_get_int(structure, "height", &movie->height);
        movie->frame = sample;
        movie->fresh = true;
    }
    int64_t duration = 0;
    if (gst.query_duration(movie->pipeline, GST_FORMAT_TIME, &duration)) {
        movie->duration = movie->media_length = movie->media_duration = duration;
    }
    movie->box = (Rect){0, 0, (int16_t)movie->height, (int16_t)movie->width};
    TRACE("movie %s: %d×%d, %.2f s", movie->path, movie->width, movie->height, movie->duration / 1e9);
    return true;
}

// The header of a trackless QuickTime movie. Multiple tracks and media
// samples require a different writer.
enum { empty_movie_size = 136 };

static void movie_word(uint8_t *bytes, uint32_t value) {
    uint32_t encoded = htonl(value);
    memcpy(bytes, &encoded, sizeof(encoded));
}

static void empty_movie_header(uint8_t bytes[empty_movie_size], int32_t scale) {
    memset(bytes, 0, empty_movie_size);
    movie_word(bytes, 20);
    memcpy(bytes + 4, "ftypqt  ", 8);
    memcpy(bytes + 16, "qt  ", 4);
    movie_word(bytes + 20, 116);
    memcpy(bytes + 24, "moov", 4);
    movie_word(bytes + 28, 108);
    memcpy(bytes + 32, "mvhd", 4);
    movie_word(bytes + 48, scale);
    movie_word(bytes + 56, 0x00010000);   // preferred playback rate
    movie_word(bytes + 60, 0x01000000);   // preferred volume followed by padding
    movie_word(bytes + 72, 0x00010000);
    movie_word(bytes + 88, 0x00010000);
    movie_word(bytes + 104, 0x40000000);  // identity matrix
    movie_word(bytes + 132, 1);           // next track ID
}

static uint32_t read_movie_word(const uint8_t *bytes) {
    uint32_t value;
    memcpy(&value, bytes, sizeof(value));
    return ntohl(value);
}

typedef struct {
    OSType type;
    off_t payload, end;
} MovieAtom;

static bool read_movie_atom(FILE *file, off_t start, off_t limit, MovieAtom *atom) {
    uint8_t header[16];
    if (limit - start < 8 || fseeko(file, start, SEEK_SET) != 0 ||
        fread(header, 1, 8, file) != 8) return false;
    uint64_t size = read_movie_word(header);
    off_t header_size = 8;
    if (size == 1) {
        if (limit - start < 16 || fread(header + 8, 1, 8, file) != 8) return false;
        size = (uint64_t)read_movie_word(header + 8) << 32 | read_movie_word(header + 12);
        header_size = 16;
    } else if (size == 0) {
        size = limit - start;
    }
    if (size < (uint64_t)header_size || size > (uint64_t)(limit - start)) return false;
    *atom = (MovieAtom){read_movie_word(header + 4), start + header_size, start + (off_t)size};
    return true;
}

static int32_t empty_movie_scale(FILE *file, off_t length) {
    int32_t scale = 0;
    bool found_movie = false;
    for (off_t start = 0; start < length;) {
        MovieAtom atom;
        if (!read_movie_atom(file, start, length, &atom)) return 0;
        start = atom.end;
        if (atom.type != 0x6d6f6f76) continue;  // 'moov'
        if (found_movie) return 0;
        found_movie = true;
        for (off_t child = atom.payload; child < atom.end;) {
            MovieAtom entry;
            if (!read_movie_atom(file, child, atom.end, &entry)) return 0;
            child = entry.end;
            if (entry.type == 0x7472616b) return 0;  // 'trak'
            if (entry.type != 0x6d766864) continue;  // 'mvhd'
            uint8_t header[32];
            if (scale || entry.end - entry.payload < 100 ||
                fread(header, 1, sizeof(header), file) != sizeof(header)) return 0;
            uint32_t value;
            if (header[0] == 0) {
                if (read_movie_word(header + 16)) return 0;
                value = read_movie_word(header + 12);
            } else if (header[0] == 1 && entry.end - entry.payload >= 112) {
                if (read_movie_word(header + 24) || read_movie_word(header + 28)) return 0;
                value = read_movie_word(header + 20);
            } else {
                return 0;
            }
            if (!value || value > INT32_MAX) return 0;
            scale = value;
        }
    }
    return scale;
}

static bool read_empty_movie(const char *path, int32_t *scale) {
    FILE *file = fopen(path, "rb");
    if (!file) return false;
    struct stat info;
    int32_t parsed_scale = fstat(fileno(file), &info) == 0 && S_ISREG(info.st_mode)
        ? empty_movie_scale(file, info.st_size) : 0;
    fclose(file);
    if (!parsed_scale) return false;
    *scale = parsed_scale;
    return true;
}

static long handle_size(const void *handle);

static OSErr open_movie_data(qt_movie **out, const void *reference, bool active) {
    // QTKit's 'coco' data handler stores the NSData object in a Handle.
    if (handle_size(reference) < (long)sizeof(void *)) return paramErr;
    const void *const *const *handle = reference;
    if (!*handle) return paramErr;
    const void *data = **handle;
    if (!data) return paramErr;
    long (*get_length)(const void *) = foundation("_CFDataGetLength");
    const void *(*get_bytes)(const void *) = foundation("_CFDataGetBytePtr");
    if (!get_length || !get_bytes) return unimpErr;
    long length = get_length(data);
    const void *bytes = get_bytes(data);
    if (length <= 0 || !bytes) return invalidMovie;
    FILE *file = fmemopen((void *)bytes, (size_t)length, "rb");
    if (!file) return memFullErr;
    int32_t scale = empty_movie_scale(file, length);
    fclose(file);
    if (!scale) return invalidMovie;
    qt_movie *movie = create_movie(active);
    if (!movie) return memFullErr;
    movie->scale = scale;
    *out = movie;
    return noErr;
}

// QTKit sends this when its wrapper closes. Provider listeners are attached
// to the Movie itself and are released when the owner disposes the Movie.
void qt_QTNotifyMovieHasClosed(qt_movie *movie) QT_SYMBOL(QTNotifyMovieHasClosed);
void qt_QTNotifyMovieHasClosed(qt_movie *movie) { (void)movie; }

void qt_DisposeMovie(qt_movie *movie) QT_SYMBOL(DisposeMovie);

static void load_dv_layout(qt_movie *movie) {
    if (movie->width != 720 || (movie->height != 480 && movie->height != 576)) return;
    FILE *file = fopen64(movie->path, "rb");
    if (!file) return;
    uint8_t header[83];
    struct stat64 info;
    bool read = fread(header, 1, sizeof(header), file) == sizeof(header) && fstat64(fileno(file), &info) == 0;
    fclose(file);
    if (!read || !S_ISREG(info.st_mode)) return;

    // Raw DV starts with the header and subcode DIF blocks of the first
    // sequence. The header's DSF bit distinguishes 525/60 and 625/50.
    bool pal = (header[3] & 0x80) != 0;
    if ((header[0] >> 5) != 0 || (header[1] >> 4) != 0 || header[2] != 0 ||
        (header[80] >> 5) != 1 || header[82] != 0 || pal != (movie->height == 576)) return;
    uint32_t frame_size = pal ? 144000 : 120000;
    if (info.st_size <= 0 || info.st_size % frame_size || info.st_size / frame_size > INT32_MAX) return;
    movie->dv_codec = pal ? dv_pal_codec : dv_ntsc_codec;
    movie->dv_frame_count = (int32_t)(info.st_size / frame_size);
    movie->dv_frame_bytes = frame_size;
    movie->dv_rate = pal ? 25 : 30000;
    movie->dv_period = pal ? 1 : 1001;
}

static MovieTrack *append_movie_track(qt_movie *movie, Fixed width, Fixed height, int16_t volume) {
    if (movie->last_track_id == INT32_MAX || movie->track_count >= SIZE_MAX / sizeof(*movie->tracks)) return NULL;
    MovieTrack *track = calloc(1, sizeof(*track));
    if (!track) return NULL;
    MovieTrack **tracks = realloc(movie->tracks, (movie->track_count + 1) * sizeof(*tracks));
    if (!tracks) {
        free(track);
        return NULL;
    }
    *track = (MovieTrack){
        .magic = QT_TRACK_MAGIC, .movie = movie, .id = ++movie->last_track_id,
        .width = width, .height = height, .volume = volume, .enabled = true,
    };
    tracks[movie->track_count++] = track;
    movie->tracks = tracks;
    return track;
}

static void free_movie_track(MovieTrack *track) {
    free(track->listeners.items);
    free(track->media_path);
    if (track->user_data) qt_DisposeUserData(track->user_data);
    track->magic = 0;
    free(track);
}

// A decoder supplies the imported streams. A movie can also have empty
// tracks created by the editor, which still have IDs and track metadata.
static OSErr copy_movie_tracks(const qt_movie *source, qt_movie *decoder) {
    size_t imported = 0;
    for (size_t index = 0; index < source->track_count; index++) {
        const MovieTrack *track = source->tracks[index];
        if (!track->imported) continue;
        if (imported == decoder->track_count || decoder->tracks[imported]->type != track->type) return invalidMovie;
        imported++;
    }
    if (imported != decoder->track_count) return invalidMovie;

    MovieTrack **tracks = calloc(source->track_count, sizeof(*tracks));
    if (!tracks) return memFullErr;
    for (size_t index = 0; index < source->track_count; index++) {
        const MovieTrack *original = source->tracks[index];
        MovieTrack *track = malloc(sizeof(*track));
        if (track) {
            *track = *original;
            track->movie = decoder;
            track->listeners = (PropertyListeners){0};
            track->media_path = original->media_path ? strdup(original->media_path) : NULL;
            track->user_data = NULL;
            if ((original->media_path && !track->media_path) ||
                copy_user_data(original->user_data, &track->user_data) != noErr) {
                free_movie_track(track);
                track = NULL;
            }
        }
        if (!track) {
            for (size_t copied = 0; copied < index; copied++) free_movie_track(tracks[copied]);
            free(tracks);
            return memFullErr;
        }
        tracks[index] = track;
    }

    for (size_t index = 0; index < decoder->track_count; index++) free_movie_track(decoder->tracks[index]);
    free(decoder->tracks);
    decoder->tracks = tracks;
    decoder->track_count = source->track_count;
    decoder->last_track_id = source->last_track_id;
    return noErr;
}

static bool load_movie_tracks(qt_movie *movie) {
    int counts[3] = {0};
    gst.object_get(movie->pipeline, "n-video", &counts[0], "n-audio", &counts[1], "n-text", &counts[2], NULL);
    static const OSType types[] = {video_media, audio_media, text_media};
    for (size_t kind = 0; kind < sizeof(types) / sizeof(types[0]); kind++) {
        Fixed width = kind == 0 ? (Fixed)(movie->width <= INT16_MAX ? movie->width : INT16_MAX) * 65536 : 0;
        Fixed height = kind == 0 ? (Fixed)(movie->height <= INT16_MAX ? movie->height : INT16_MAX) * 65536 : 0;
        for (int index = 0; index < counts[kind]; index++) {
            MovieTrack *track = append_movie_track(movie, width, height, kind == 1 ? 256 : 0);
            if (!track) return false;
            track->type = types[kind];
            track->scale = movie->scale;
            track->imported = true;
        }
    }
    return true;
}

static OSErr open_movie(qt_movie **out, const char *path, bool active) {
    qt_movie *movie = create_movie(active);
    if (!movie) return memFullErr;
    movie->path = strdup(path);
    if (!movie->path) {
        free(movie);
        return memFullErr;
    }
    if (read_empty_movie(path, &movie->scale)) {
        TRACE("opened empty movie %s", path);
    } else if (!movie_open(movie)) {
        free(movie->path);
        free(movie);
        return invalidMovie;
    }
    if (movie->pipeline) {
        if (!load_movie_tracks(movie)) {
            qt_DisposeMovie(movie);
            return memFullErr;
        }
        load_dv_layout(movie);
    }
    *out = movie;
    return noErr;
}

OSErr qt_NewMovieFromFile(qt_movie **out, int16_t reference, int16_t *resourceID, unsigned char *name, int16_t flags,
                          Boolean *changed) QT_SYMBOL(NewMovieFromFile);
OSErr qt_NewMovieFromFile(qt_movie **out, int16_t reference, int16_t *resourceID, unsigned char *name, int16_t flags,
                          Boolean *changed) {
    (void)resourceID; (void)flags;
    if (!out) return paramErr;
    *out = NULL;
    if (name) name[0] = 0;
    if (changed) *changed = 0;
    if (reference <= 0 || reference >= MAX_MOVIE_FILES || !movie_files[reference]) return -51;
    return open_movie(out, movie_files[reference], true);
}

OSErr qt_NewMovieFromDataRef(qt_movie **out, int16_t flags, int16_t *resourceID, const void *data, OSType type)
    QT_SYMBOL(NewMovieFromDataRef);
OSErr qt_NewMovieFromDataRef(qt_movie **out, int16_t flags, int16_t *resourceID, const void *data, OSType type) {
    if (!out) return paramErr;
    *out = NULL;
    if (resourceID) *resourceID = 0;
    if (type == 0x636f636f) return open_movie_data(out, data, (flags & 1) != 0);  // 'coco'
    if (type != ALIAS_DATA_REF) return cantFindHandler;
    char path[PATH_MAX];
    if (!path_from_alias(data, path)) return couldNotResolveDataRef;
    return open_movie(out, path, (flags & 1) != 0);  // newMovieActive
}

typedef struct {
    uint32_t magic;
    char *path;
    bool writable;
} MovieStorage;

#define QT_STORAGE_MAGIC 0x4d535447u   // 'MSTG'

static MovieStorage *new_movie_storage(const char *path, bool writable) {
    MovieStorage *storage = calloc(1, sizeof(*storage));
    if (!storage) return NULL;
    storage->path = strdup(path);
    if (!storage->path) {
        free(storage);
        return NULL;
    }
    storage->magic = QT_STORAGE_MAGIC;
    storage->writable = writable;
    return storage;
}

OSErr qt_CloseMovieStorage(MovieStorage *storage) QT_SYMBOL(CloseMovieStorage);
OSErr qt_CloseMovieStorage(MovieStorage *storage) {
    if (!storage || storage->magic != QT_STORAGE_MAGIC) return paramErr;
    storage->magic = 0;
    free(storage->path);
    free(storage);
    return noErr;
}

static OSErr write_empty_movie(const char *path, int32_t scale, mode_t mode) {
    char temporary[PATH_MAX];
    if (snprintf(temporary, sizeof(temporary), "%s.XXXXXX", path) >= (int)sizeof(temporary)) return paramErr;
    int fd = mkstemp(temporary);
    if (fd < 0) return -36;  // ioErr
    uint8_t data[empty_movie_size];
    empty_movie_header(data, scale);
    bool written = fchmod(fd, mode & 0777) == 0 && write(fd, data, sizeof(data)) == sizeof(data);
    bool closed = close(fd) == 0;
    if (written && closed && rename(temporary, path) == 0) return noErr;
    unlink(temporary);
    return -36;
}

OSErr qt_CreateMovieStorage(const void *data, OSType type, OSType creator, int16_t script, uint32_t flags,
                             MovieStorage **out_storage, qt_movie **out_movie) QT_SYMBOL(CreateMovieStorage);
OSErr qt_CreateMovieStorage(const void *data, OSType type, OSType creator, int16_t script, uint32_t flags,
                             MovieStorage **out_storage, qt_movie **out_movie) {
    enum { delete_file = 1u << 31, skip_movie = 1u << 30, skip_open = 1u << 29 };
    if (out_storage) *out_storage = NULL;
    if (out_movie) *out_movie = NULL;
    if ((!out_storage && !(flags & skip_open)) || (!out_movie && !(flags & skip_movie))) return paramErr;
    if (type != ALIAS_DATA_REF) return cantFindHandler;
    char path[PATH_MAX];
    if (!path_from_alias(data, path)) return couldNotResolveDataRef;
    struct stat info;
    if (stat(path, &info) != 0 || !S_ISREG(info.st_mode)) return fnfErr;
    // The client can reserve the destination with a one-byte placeholder.
    // A movie that already contains data requires explicit replacement.
    if (!(flags & delete_file) && info.st_size > 1) return -48;  // dupFNErr
    MovieStorage *storage = flags & skip_open ? NULL : new_movie_storage(path, true);
    qt_movie *movie = flags & skip_movie ? NULL : create_movie(true);
    if (movie) movie->path = strdup(path);
    OSErr status = noErr;
    if ((!(flags & skip_open) && !storage) || (!(flags & skip_movie) && (!movie || !movie->path))) {
        status = memFullErr;
    } else {
        status = write_empty_movie(path, TIME_SCALE, info.st_mode);
    }
    if (status != noErr) {
        if (storage) qt_CloseMovieStorage(storage);
        if (movie) free(movie->path);
        free(movie);
        return status;
    }
    if (out_storage) *out_storage = storage;
    if (out_movie) *out_movie = movie;
    return noErr;
}

OSErr qt_OpenMovieStorage(const void *data, OSType type, uint32_t flags, MovieStorage **out)
    QT_SYMBOL(OpenMovieStorage);
OSErr qt_OpenMovieStorage(const void *data, OSType type, uint32_t flags, MovieStorage **out) {
    if (!out) return paramErr;
    *out = NULL;
    if (type != ALIAS_DATA_REF) return cantFindHandler;
    char path[PATH_MAX];
    if (!path_from_alias(data, path)) return couldNotResolveDataRef;
    bool writable = (flags & 8) != 0;  // kDataHCanWrite
    if (access(path, R_OK | (writable ? W_OK : 0)) != 0) return errno == ENOENT ? fnfErr : -54;  // permErr
    *out = new_movie_storage(path, writable);
    return *out ? noErr : memFullErr;
}

OSErr qt_NewMovieFromStorageOffset(qt_movie **out, MovieStorage *storage, const int64_t *offset,
                                     int16_t flags, Boolean *changed) QT_SYMBOL(NewMovieFromStorageOffset);
OSErr qt_NewMovieFromStorageOffset(qt_movie **out, MovieStorage *storage, const int64_t *offset,
                                     int16_t flags, Boolean *changed) {
    if (!out) return paramErr;
    *out = NULL;
    if (changed) *changed = 0;
    if (!storage || storage->magic != QT_STORAGE_MAGIC) return paramErr;
    int64_t position = 0;
    if (offset) memcpy(&position, offset, sizeof(position));
    if (position) return unimpErr;
    return open_movie(out, storage->path, (flags & 1) != 0);
}

#pragma pack(push, 2)
typedef struct {
    OSType property_class, property;
    uint32_t size;
    void *value;
    OSStatus status;
} MovieProperty;

typedef struct {
    OSType type;
    void *reference;
} MovieDataReference;
#pragma pack(pop)

enum {
    data_location = 0x646c6f63,       // 'dloc'
    movie_locator = 0x726c6f63,       // 'rloc'
    movie_instantiation = 0x6d696e73, // 'mins'
    movie_properties = 0x6d707270,    // 'mprp'
    network_properties = 0x6e657477,  // 'netw'
};

static OSStatus open_movie_property(const MovieProperty *location, int16_t flags, int64_t offset, qt_movie **out) {
    switch (location->property) {
        case 0x71746468: {  // 'qtdh'
            if (location->size != sizeof(MovieStorage *)) return paramErr;
            MovieStorage *storage;
            memcpy(&storage, location->value, sizeof(storage));
            return qt_NewMovieFromStorageOffset(out, storage, &offset, flags, NULL);
        }
        case 0x64726566: {  // 'dref'
            if (location->size != sizeof(MovieDataReference) || offset) return paramErr;
            MovieDataReference reference;
            memcpy(&reference, location->value, sizeof(reference));
            return qt_NewMovieFromDataRef(out, flags, NULL, reference.reference, reference.type);
        }
        case 0x63667572:    // 'cfur'
        case 0x63666e70:    // 'cfnp'
        case 0x63667070: {  // 'cfpp'
            if (location->size != sizeof(void *) || offset) return paramErr;
            void *object, *reference;
            OSType type;
            memcpy(&object, location->value, sizeof(object));
            OSErr status = location->property == 0x63667572
                ? qt_QTNewDataReferenceFromCFURL(object, 0, &reference, &type)
                : qt_QTNewDataReferenceFromFullPathCFString(object, 0, 0, &reference, &type);
            if (status != noErr) return status;
            status = qt_NewMovieFromDataRef(out, flags, NULL, reference, type);
            void (*dispose_handle)(void *) = carbon("_DisposeHandle");
            if (dispose_handle) dispose_handle(reference);
            return status;
        }
        default:
            return cantFindHandler;
    }
}

OSStatus qt_NewMovieFromProperties(uint32_t input_count, MovieProperty *input, uint32_t result_count,
                                    MovieProperty *results, qt_movie **out) QT_SYMBOL(NewMovieFromProperties);
OSStatus qt_NewMovieFromProperties(uint32_t input_count, MovieProperty *input, uint32_t result_count,
                                    MovieProperty *results, qt_movie **out) {
    if (!out || (input_count && !input) || (result_count && !results)) return paramErr;
    *out = NULL;
    MovieProperty *location = NULL;
    int16_t flags = 0;
    int64_t offset = 0;
    for (uint32_t index = 0; index < input_count; index++) {
        MovieProperty *item = &input[index];
        item->status = unimpErr;
        if (item->property_class == data_location) location = item;
        if (!item->value || !item->size) {
            item->status = paramErr;
            continue;
        }
        if (item->property_class == movie_locator && item->property == 0x666f6666 &&
                   item->size == sizeof(offset)) {                  // 'foff'
            memcpy(&offset, item->value, sizeof(offset));
            item->status = noErr;
        } else if (item->property_class == movie_properties && item->property == 0x61637476 &&
                   item->size == sizeof(Boolean)) {                 // 'actv'
            flags = *(Boolean *)item->value ? 1 : 0;
            item->status = noErr;
        } else if (item->property_class == movie_instantiation && item->size == sizeof(Boolean)) {
            // Local movie opens do not use interactive alias resolution or background import.
            item->status = noErr;
        }
    }
    OSStatus status;
    if (location) {
        status = location->value && location->size ? open_movie_property(location, flags, offset, out) : paramErr;
        location->status = status;
    } else {
        *out = qt_NewMovie(flags);
        status = *out ? noErr : memFullErr;
    }
    for (uint32_t index = 0; index < result_count; index++) {
        MovieProperty *item = &results[index];
        item->status = unimpErr;
        if (!item->value) continue;
        if ((item->property_class == network_properties && item->property == 0x6e746467 && item->size == 4) ||
            (item->property_class == movie_locator && item->property == 0x72657a69 && item->size == 2)) {
            // Local data-fork movies have no network diagnostics or resource ID.
            memset(item->value, 0, item->size);
            item->status = noErr;
        }
    }
    return status;
}

static bool copy_dv_frames(const char *source, FILE *output, int64_t offset, int64_t length) {
    FILE *input = fopen64(source, "rb");
    if (!input) return false;
    bool copied = fseeko64(input, offset, SEEK_SET) == 0;
    uint8_t buffer[64 * 1024];
    while (copied && length > 0) {
        size_t bytes = length > (int64_t)sizeof(buffer) ? sizeof(buffer) : (size_t)length;
        copied = fread(buffer, 1, bytes, input) == bytes && fwrite(buffer, 1, bytes, output) == bytes;
        length -= bytes;
    }
    fclose(input);
    return copied;
}

static bool mux_dv_movie(const char *input, const char *output, bool audio) {
    // DV audio buffers follow the video frame clock. Give the MOV muxer
    // PCM timestamps based on the sample count, using the demuxer's format.
    const char *description = audio
        ? "filesrc name=input ! dvdemux name=dv dv.video ! queue ! mux.video_0 "
          "dv.audio ! queue ! rawaudioparse use-sink-caps=true ! mux.audio_0 "
          "qtmux name=mux ! filesink name=output"
        : "filesrc name=input ! dvdemux name=dv dv.video ! queue ! qtmux ! filesink name=output";
    void *error = NULL;
    void *pipeline = gst.parse_launch(description, &error);
    void *source = pipeline ? gst.bin_get_by_name(pipeline, "input") : NULL;
    void *sink = pipeline ? gst.bin_get_by_name(pipeline, "output") : NULL;
    bool finished = false;
    if (!error && source && sink) {
        gst.object_set(source, "location", input, NULL);
        gst.object_set(sink, "location", output, NULL);
        void *bus = gst.get_bus(pipeline);
        if (bus && gst.set_state(pipeline, GST_STATE_PLAYING)) {
            void *message = gst.bus_timed_pop_filtered(bus, 60000000000ull, GST_MESSAGE_EOS | GST_MESSAGE_ERROR);
            if (message) {
                finished = !gst.message_has_name(message, "GstMessageError");
                gst.mini_object_unref(message);
            }
        }
        if (bus) gst.object_unref(bus);
    }
    if (error) gst.error_free(error);
    if (source) gst.object_unref(source);
    if (sink) gst.object_unref(sink);
    if (pipeline) {
        gst.set_state(pipeline, GST_STATE_NULL);
        gst.object_unref(pipeline);
    }
    return finished;
}

static OSErr write_dv_movie(const qt_movie *movie, const char *path, mode_t mode) {
    if (!movie->dv_frame_bytes || movie->scale <= 0) return unimpErr;
    double tolerance = 1e9 / movie->scale;
    if (fabs((double)movie->media_length - movie->duration) > tolerance) return unimpErr;
    bool video = false, audio = false;
    for (size_t index = 0; index < movie->track_count; index++) {
        const MovieTrack *track = movie->tracks[index];
        if (!track->enabled || !track->imported) continue;
        if (track->offset) return unimpErr;
        if (track->type == video_media && !video) video = true;
        else if (track->type == audio_media && !audio) audio = true;
        else return unimpErr;
    }
    if (!video) return unimpErr;

    // A DV excerpt can be copied without decoding when its ends land on
    // frame boundaries. Permit the rounding of the movie's time scale.
    double period = 1e9 * movie->dv_period / movie->dv_rate;
    int64_t start = llround(movie->media_start / period);
    int64_t end = llround((movie->media_start + movie->media_length) / period);
    if (start < 0 || start >= end || end > movie->dv_frame_count ||
        fabs(movie->media_start - start * period) > tolerance ||
        fabs(movie->media_start + movie->media_length - end * period) > tolerance) return unimpErr;

    char temporary[PATH_MAX], excerpt[PATH_MAX] = "";
    if (snprintf(temporary, sizeof(temporary), "%s.XXXXXX", path) >= (int)sizeof(temporary)) return paramErr;
    int fd = mkstemp(temporary);
    if (fd < 0) return -36;  // ioErr
    bool written = fchmod(fd, mode & 0777) == 0;
    if (close(fd) != 0) written = false;
    const char *source = movie->content_path ? movie->content_path : movie->path;
    if (written && (start || end != movie->dv_frame_count)) {
        if (snprintf(excerpt, sizeof(excerpt), "%s.dv.XXXXXX", path) >= (int)sizeof(excerpt)) {
            written = false;
        } else {
            int clip = mkstemp(excerpt);
            if (clip >= 0) {
                FILE *file = fdopen(clip, "wb");
                written = file && copy_dv_frames(source, file, start * movie->dv_frame_bytes,
                                                  (end - start) * movie->dv_frame_bytes);
                if (file) {
                    if (fclose(file) != 0) written = false;
                } else {
                    close(clip);
                }
                source = excerpt;
            } else {
                written = false;
            }
        }
    }
    written = written && mux_dv_movie(source, temporary, audio);
    if (source == excerpt) unlink(excerpt);
    if (written && rename(temporary, path) == 0) return noErr;
    unlink(temporary);
    return -36;
}

OSErr qt_UpdateMovieInStorage(qt_movie *movie, MovieStorage *storage) QT_SYMBOL(UpdateMovieInStorage);
OSErr qt_UpdateMovieInStorage(qt_movie *movie, MovieStorage *storage) {
    if (!(movie = movie_from(movie)) || !storage || storage->magic != QT_STORAGE_MAGIC) return paramErr;
    if (!storage->writable) return -54;  // permErr
    TRACE("updating movie storage %s with %zu tracks", storage->path, movie->track_count);
    struct stat info;
    if (stat(storage->path, &info) != 0 || !S_ISREG(info.st_mode)) return fnfErr;
    if (movie->pipeline || movie->duration) return write_dv_movie(movie, storage->path, info.st_mode);
    return write_empty_movie(storage->path, movie->scale, info.st_mode);
}

OSErr qt_AddMovieToStorage(qt_movie *movie, MovieStorage *storage) QT_SYMBOL(AddMovieToStorage);
OSErr qt_AddMovieToStorage(qt_movie *movie, MovieStorage *storage) {
    return qt_UpdateMovieInStorage(movie, storage);
}

static OSErr copy_reference(void **reference) {
    OSErr (*copy)(void **) = lookup_symbol ? lookup_symbol(CORE_SERVICES, "_HandToHand") : NULL;
    return copy ? copy(reference) : unimpErr;
}

// The movie owns a copy independent of the caller's relocatable handle.
OSErr qt_SetMovieDefaultDataRef(qt_movie *movie, void *data, OSType type) QT_SYMBOL(SetMovieDefaultDataRef);
OSErr qt_SetMovieDefaultDataRef(qt_movie *movie, void *data, OSType type) {
    if (!(movie = movie_from(movie))) return invalidMovie;
    if (data) {
        OSErr status = copy_reference(&data);
        if (status) return status;
    }
    if (movie->default_reference) {
        void (*dispose)(void *) = lookup_symbol(CORE_SERVICES, "_DisposeHandle");
        if (dispose) dispose(movie->default_reference);
    }
    movie->default_reference = data;
    movie->default_reference_type = type;
    return noErr;
}

OSErr qt_GetMovieDefaultDataRef(qt_movie *movie, void **data, OSType *type) QT_SYMBOL(GetMovieDefaultDataRef);
OSErr qt_GetMovieDefaultDataRef(qt_movie *movie, void **data, OSType *type) {
    if (!data || !type) return paramErr;
    *data = NULL;
    *type = 0;
    if (!(movie = movie_from(movie))) return invalidMovie;
    if (movie->default_reference) {
        void *reference = movie->default_reference;
        OSErr status = copy_reference(&reference);
        if (status) return status;
        *data = reference;
        *type = movie->default_reference_type;
        return noErr;
    }
    const char *path = movie->path ? movie->path : movie->content_path;
    if (!path) return couldNotResolveDataRef;
    OSStatus (*make_ref)(const char *, void *, uint8_t *) = carbon("_FSPathMakeRef");
    uint8_t ref[80];
    if (!make_ref || make_ref(path, ref, NULL) != noErr) return couldNotResolveDataRef;
    return qt_QTNewDataReferenceFromFSRef(ref, 0, data, type);
}

OSStatus qt_SetMovieVisualContext(qt_movie *movie, void *object) QT_SYMBOL(SetMovieVisualContext);

void qt_DisposeMovie(qt_movie *movie) QT_SYMBOL(DisposeMovie);
void qt_DisposeMovie(qt_movie *movie) {
    if (!(movie = movie_from(movie))) return;
    set_movie_playing(movie, false);
    qt_SetMovieVisualContext(movie, NULL);
    for (qt_movie_controller *controller = movie->controllers; controller; controller = controller->next) {
        controller->movie = NULL;
    }
    if (movie->frame) gst.mini_object_unref(movie->frame);
    if (movie->sink) gst.object_unref(movie->sink);
    if (movie->pipeline) {
        gst.set_state(movie->pipeline, GST_STATE_NULL);
        gst.object_unref(movie->pipeline);
    }
    qt_SetMovieDefaultDataRef(movie, NULL, 0);
    free(movie->path);
    free(movie->content_path);
    free(movie->listeners.items);
    if (movie->user_data) qt_DisposeUserData(movie->user_data);
    for (size_t index = 0; index < movie->track_count; index++) free_movie_track(movie->tracks[index]);
    free(movie->tracks);
    movie->magic = 0;
    free(movie);
}

static void movie_changed(qt_movie *movie) {
    movie->changed = true;
    if (!++movie->change_seed) movie->change_seed = 1;
}

void qt_ClearMovieChanged(qt_movie *movie) QT_SYMBOL(ClearMovieChanged);
void qt_ClearMovieChanged(qt_movie *movie) {
    if ((movie = movie_from(movie))) movie->changed = false;
}

Boolean qt_HasMovieChanged(qt_movie *movie) QT_SYMBOL(HasMovieChanged);
Boolean qt_HasMovieChanged(qt_movie *movie) {
    return (movie = movie_from(movie)) && movie->changed;
}

OSErr qt_QTGetMoviePrivateInfo(OSType key, qt_movie *movie, void *out) QT_SYMBOL(QTGetMoviePrivateInfo);
OSErr qt_QTGetMoviePrivateInfo(OSType key, qt_movie *movie, void *out) {
    if (!(movie = movie_from(movie)) || !out) return paramErr;
    if (key != 0x73656564) return unimpErr;  // 'seed'
    memcpy(out, &movie->change_seed, sizeof(movie->change_seed));
    return noErr;
}

void qt_SetMovieLanguage(qt_movie *movie, int16_t language) QT_SYMBOL(SetMovieLanguage);
void qt_SetMovieLanguage(qt_movie *movie, int16_t language) {
    if ((movie = movie_from(movie))) movie->language = language;
}

Boolean qt_EqualMatrix(const MatrixRecord *a, const MatrixRecord *b) QT_SYMBOL(EqualMatrix);
Boolean qt_EqualMatrix(const MatrixRecord *a, const MatrixRecord *b) {
    return a && b && memcmp(a, b, sizeof(*a)) == 0;
}

void qt_GetMovieMatrix(qt_movie *movie, MatrixRecord *matrix) QT_SYMBOL(GetMovieMatrix);
void qt_GetMovieMatrix(qt_movie *movie, MatrixRecord *matrix) {
    if (matrix && (movie = movie_from(movie))) *matrix = movie->matrix;
}

void qt_SetMovieMatrix(qt_movie *movie, const MatrixRecord *matrix) QT_SYMBOL(SetMovieMatrix);
void qt_SetMovieMatrix(qt_movie *movie, const MatrixRecord *matrix) {
    if (!(movie = movie_from(movie)) || !matrix || qt_EqualMatrix(&movie->matrix, matrix)) return;
    movie->matrix = *matrix;
    movie->fresh = movie->frame != NULL;
    // QTKit also sets the display matrix when the window is resized.
    // Advancing the edit seed here would report each resize as a new edit.
    movie->changed = true;
}

void qt_GetMovieBox(qt_movie *movie, Rect *box) QT_SYMBOL(GetMovieBox);
void qt_GetMovieBox(qt_movie *movie, Rect *box) {
    if (box) *box = (movie = movie_from(movie)) ? movie->box : (Rect){0, 0, 0, 0};
}

void qt_GetMovieNaturalBoundsRect(qt_movie *movie, Rect *bounds) QT_SYMBOL(GetMovieNaturalBoundsRect);
void qt_GetMovieNaturalBoundsRect(qt_movie *movie, Rect *bounds) {
    if (!bounds) return;
    *bounds = (Rect){0};
    if (!(movie = movie_from(movie))) return;
    for (size_t index = 0; index < movie->track_count; index++) {
        const MovieTrack *track = movie->tracks[index];
        int16_t width = (int16_t)(track->width / 65536);
        int16_t height = (int16_t)(track->height / 65536);
        if (width > bounds->right) bounds->right = width;
        if (height > bounds->bottom) bounds->bottom = height;
    }
}

void qt_SetMovieBox(qt_movie *movie, const Rect *box) QT_SYMBOL(SetMovieBox);
void qt_SetMovieBox(qt_movie *movie, const Rect *box) {
    if ((movie = movie_from(movie)) && box && memcmp(&movie->box, box, sizeof(*box)) != 0) {
        movie->box = *box;
        notify_movie_property(movie, visual_properties, movie_bounds);
    }
}

void qt_SetMovieGWorld(qt_movie *movie, void *port, void *device) QT_SYMBOL(SetMovieGWorld);
void qt_SetMovieGWorld(qt_movie *movie, void *port, void *device) {
    if (!(movie = movie_from(movie))) return;
    if (!port) {
        void (*get_gworld)(void **, void **) = (void (*)(void **, void **))carbon("_GetGWorld");
        if (get_gworld) get_gworld(&port, &device);
    }
    movie->port = port;
    movie->device = device;
}

void qt_GetMovieGWorld(qt_movie *movie, void **port, void **device) QT_SYMBOL(GetMovieGWorld);
void qt_GetMovieGWorld(qt_movie *movie, void **port, void **device) {
    movie = movie_from(movie);
    if (port) *port = movie ? movie->port : NULL;
    if (device) *device = movie ? movie->device : NULL;
}

// A visual context owns a reference to the latest decoded sample. The movie
// can publish on its task thread while QTKit copies frames on a display thread.
typedef void (*VisualContextCallback)(void *, const void *, void *);

typedef struct {
    uintptr_t cf_header[2];
    void *attributes;
    void *sample;
    int width, height;
    bool pending;
    VisualContextCallback callback;
    void *callback_data;
} VisualContext;

static pthread_mutex_t visual_context_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_once_t visual_context_once = PTHREAD_ONCE_INIT;
static uintptr_t visual_context_type;

static void finalize_visual_context(void *object) {
    VisualContext *context = object;
    if (context->sample) gst.mini_object_unref(context->sample);
    release_cf(context->attributes);
}

static void register_visual_context(void) {
    // The CFRuntimeClass prefix and finalize slot used by CoreFoundation.
    static const struct {
        intptr_t version;
        const char *name;
        void *initialize, *copy;
        void (*finalize)(void *);
        void *unused[7];
    } runtime_class = { .name = "QTVisualContext", .finalize = finalize_visual_context };
    uintptr_t (*register_class)(const void *) = foundation("__CFRuntimeRegisterClass");
    if (register_class) visual_context_type = register_class(&runtime_class);
}

static VisualContext *visual_context_from(void *object) {
    if (!object || !visual_context_type) return NULL;
    uintptr_t (*get_type)(const void *) = foundation("_CFGetTypeID");
    return get_type && get_type(object) == visual_context_type ? object : NULL;
}

static void notify_visual_context(VisualContext *context, const void *timestamp) {
    pthread_mutex_lock(&visual_context_lock);
    VisualContextCallback callback = context->callback;
    void *data = context->callback_data;
    pthread_mutex_unlock(&visual_context_lock);
    if (callback) callback(context, timestamp, data);
}

// Called with visual_context_lock held.
static void publish_visual_frame(VisualContext *context, qt_movie *movie) {
    void *previous = context->sample;
    context->sample = movie && movie->frame ? gst.mini_object_ref(movie->frame) : NULL;
    context->width = movie ? movie->width : 0;
    context->height = movie ? movie->height : 0;
    context->pending = context->sample != NULL;
    if (previous) gst.mini_object_unref(previous);
}

OSStatus qt_GetMovieVisualContext(qt_movie *movie, void **context) QT_SYMBOL(GetMovieVisualContext);
OSStatus qt_GetMovieVisualContext(qt_movie *movie, void **context) {
    if (!context) return paramErr;
    movie = movie_from(movie);
    pthread_mutex_lock(&visual_context_lock);
    *context = movie ? movie->visual_context : NULL;
    pthread_mutex_unlock(&visual_context_lock);
    return movie ? noErr : invalidMovie;
}

OSStatus qt_SetMovieVisualContext(qt_movie *movie, void *object) {
    if (!(movie = movie_from(movie))) return invalidMovie;
    VisualContext *context = visual_context_from(object);
    if (object && !context) return paramErr;
    pthread_mutex_lock(&visual_context_lock);
    VisualContext *previous = movie->visual_context;
    if (previous != context) {
        movie->visual_context = retain_cf(context);
        if (previous) publish_visual_frame(previous, NULL);
        if (context) publish_visual_frame(context, movie);
    }
    pthread_mutex_unlock(&visual_context_lock);
    if (previous != context) release_cf(previous);
    return noErr;
}

OSStatus qt_QTOpenGLTextureContextCreate(void *allocator, void *gl_context, void *pixel_format,
                                          const void *attributes, void **context)
    QT_SYMBOL(QTOpenGLTextureContextCreate);
OSStatus qt_QTOpenGLTextureContextCreate(void *allocator, void *gl_context, void *pixel_format,
                                          const void *attributes, void **context) {
    (void)allocator; (void)attributes;
    if (!context || !gl_context || !pixel_format) return paramErr;
    *context = NULL;
    return unimpErr;
}

OSStatus qt_QTPixelBufferContextCreate(void *allocator, const void *attributes, void **result)
    QT_SYMBOL(QTPixelBufferContextCreate);
OSStatus qt_QTPixelBufferContextCreate(void *allocator, const void *attributes, void **result) {
    if (!result) return paramErr;
    *result = NULL;
    pthread_once(&visual_context_once, register_visual_context);
    void *(*create_instance)(void *, uintptr_t, intptr_t, const char *) = foundation("__CFRuntimeCreateInstance");
    if (!visual_context_type || !create_instance) return unimpErr;
    VisualContext *context = create_instance(allocator, visual_context_type,
                                             sizeof(*context) - sizeof(context->cf_header), NULL);
    if (!context) return memFullErr;
    void *(*copy_dictionary)(void *, intptr_t, const void *) = foundation("_CFDictionaryCreateMutableCopy");
    void *(*create_dictionary)(void *, intptr_t, const void *, const void *) =
        foundation("_CFDictionaryCreateMutable");
    if (attributes && copy_dictionary) {
        context->attributes = copy_dictionary(allocator, 0, attributes);
    } else if (create_dictionary) {
        context->attributes = create_dictionary(allocator, 0, foundation("_kCFTypeDictionaryKeyCallBacks"),
                                                foundation("_kCFTypeDictionaryValueCallBacks"));
    }
    if (!context->attributes) {
        release_cf(context);
        return memFullErr;
    }
    *result = context;
    TRACE("created pixel buffer visual context %p", (void *)context);
    return noErr;
}

OSStatus qt_QTVisualContextGetAttribute(void *object, const void *key, void **value)
    QT_SYMBOL(QTVisualContextGetAttribute);
OSStatus qt_QTVisualContextGetAttribute(void *object, const void *key, void **value) {
    if (!value) return paramErr;
    *value = NULL;
    VisualContext *context = visual_context_from(object);
    if (!context || !key) return paramErr;
    const void *(*get_value)(void *, const void *) = foundation("_CFDictionaryGetValue");
    if (!get_value) return unimpErr;
    pthread_mutex_lock(&visual_context_lock);
    *value = retain_cf((void *)get_value(context->attributes, key));
    pthread_mutex_unlock(&visual_context_lock);
    return *value ? noErr : propertyNotSupported;
}

OSStatus qt_QTVisualContextSetAttribute(void *object, const void *key, const void *value)
    QT_SYMBOL(QTVisualContextSetAttribute);
OSStatus qt_QTVisualContextSetAttribute(void *object, const void *key, const void *value) {
    VisualContext *context = visual_context_from(object);
    if (!context || !key) return paramErr;
    void (*set_value)(void *, const void *, const void *) = foundation("_CFDictionarySetValue");
    void (*remove_value)(void *, const void *) = foundation("_CFDictionaryRemoveValue");
    if (!set_value || !remove_value) return unimpErr;
    pthread_mutex_lock(&visual_context_lock);
    if (value) set_value(context->attributes, key, value);
    else remove_value(context->attributes, key);
    pthread_mutex_unlock(&visual_context_lock);
    return noErr;
}

void *qt_QTVisualContextRetain(void *context) QT_SYMBOL(QTVisualContextRetain);
void *qt_QTVisualContextRetain(void *context) { return retain_cf(context); }

void qt_QTVisualContextRelease(void *context) QT_SYMBOL(QTVisualContextRelease);
void qt_QTVisualContextRelease(void *context) { release_cf(context); }

OSStatus qt_QTVisualContextSetImageAvailableCallback(void *object, VisualContextCallback callback, void *data)
    QT_SYMBOL(QTVisualContextSetImageAvailableCallback);
OSStatus qt_QTVisualContextSetImageAvailableCallback(void *object, VisualContextCallback callback, void *data) {
    VisualContext *context = visual_context_from(object);
    if (!context) return paramErr;
    pthread_mutex_lock(&visual_context_lock);
    context->callback = callback;
    context->callback_data = data;
    pthread_mutex_unlock(&visual_context_lock);
    return noErr;
}

void qt_QTVisualContextNewImageAvailable(void *object, const void *timestamp)
    QT_SYMBOL(QTVisualContextNewImageAvailable);
void qt_QTVisualContextNewImageAvailable(void *object, const void *timestamp) {
    VisualContext *context = visual_context_from(object);
    if (context) notify_visual_context(context, timestamp);
}

Boolean qt_QTVisualContextIsNewImageAvailable(void *object, const void *timestamp)
    QT_SYMBOL(QTVisualContextIsNewImageAvailable);
Boolean qt_QTVisualContextIsNewImageAvailable(void *object, const void *timestamp) {
    (void)timestamp;
    VisualContext *context = visual_context_from(object);
    if (!context) return false;
    pthread_mutex_lock(&visual_context_lock);
    bool pending = context->pending;
    pthread_mutex_unlock(&visual_context_lock);
    return pending;
}

static void free_pixel_bytes(void *data, const void *bytes) { free(data); (void)bytes; }

OSStatus qt_QTVisualContextCopyImageForTime(void *object, void *allocator, const void *timestamp, void **image)
    QT_SYMBOL(QTVisualContextCopyImageForTime);
OSStatus qt_QTVisualContextCopyImageForTime(void *object, void *allocator, const void *timestamp, void **image) {
    (void)timestamp;
    if (!image) return paramErr;
    *image = NULL;
    VisualContext *context = visual_context_from(object);
    if (!context || !lookup_symbol) return paramErr;
    typedef void (*ReleaseBytes)(void *, const void *);
    OSStatus (*create_buffer)(void *, size_t, size_t, OSType, void *, size_t, ReleaseBytes, void *,
                              const void *, void **) = lookup_symbol(CORE_VIDEO, "_CVPixelBufferCreateWithBytes");
    if (!create_buffer) return unimpErr;
    pthread_mutex_lock(&visual_context_lock);
    void *sample = context->sample ? gst.mini_object_ref(context->sample) : NULL;
    int width = context->width, height = context->height;
    pthread_mutex_unlock(&visual_context_lock);
    if (!sample) return invalidMovie;
    size_t stride = (size_t)width * 4;
    void *buffer = gst.sample_get_buffer(sample);
    GstMapInfo map;
    OSStatus status = invalidMovie;
    if (width > 0 && (size_t)width <= SIZE_MAX / 4 && height > 0 && buffer &&
        gst.buffer_map(buffer, &map, GST_MAP_READ)) {
        if ((size_t)height <= map.size / stride) {
            size_t size = stride * (size_t)height;
            uint8_t *bytes = malloc(size);
            status = memFullErr;
            if (bytes) {
                // BGRA matches the compositor's native CPU bitmap format.
                for (size_t i = 0; i < size; i += 4) {
                    bytes[i] = map.data[i + 3];
                    bytes[i + 1] = map.data[i + 2];
                    bytes[i + 2] = map.data[i + 1];
                    bytes[i + 3] = 0xff;
                }
                status = create_buffer(allocator, width, height, 0x42475241, bytes, stride,
                                       free_pixel_bytes, bytes, NULL, image);  // 'BGRA'
                if (status != noErr) free(bytes);
            }
        }
        gst.buffer_unmap(buffer, &map);
    }
    if (status == noErr) {
        pthread_mutex_lock(&visual_context_lock);
        if (context->sample == sample) context->pending = false;
        pthread_mutex_unlock(&visual_context_lock);
    }
    gst.mini_object_unref(sample);
    return status;
}

void qt_QTVisualContextTask(void *context) QT_SYMBOL(QTVisualContextTask);
void qt_QTVisualContextTask(void *context) {
    // MoviesTask publishes frames, and each published sample replaces the last.
    (void)context;
}

OSStatus qt_QTGetComponentProperty(void *component, OSType property_class, OSType property,
                                    uint32_t capacity, void *value, uint32_t *actual_size)
    QT_SYMBOL(QTGetComponentProperty);
OSStatus qt_QTGetComponentProperty(void *component, OSType property_class, OSType property,
                                    uint32_t capacity, void *value, uint32_t *actual_size) {
    if (actual_size) *actual_size = 0;
    if (!component || !capacity || !value) return paramErr;
    TRACE("unsupported component property %08x/%08x", property_class, property);
    return propertyNotSupported;
}

OSStatus qt_QTGetMovieProperty(qt_movie *movie, OSType property_class, OSType property, uint32_t capacity,
                                void *value, uint32_t *actual_size) QT_SYMBOL(QTGetMovieProperty);
OSStatus qt_QTGetMovieProperty(qt_movie *movie, OSType property_class, OSType property, uint32_t capacity,
                                void *value, uint32_t *actual_size) {
    if (actual_size) *actual_size = 0;
    if (!(movie = movie_from(movie))) return invalidMovie;
    if (property_class == network_properties && property == 0x6e746467) {  // 'ntdg'
        // All movie sources supported by this provider are local.
        OSStatus diagnostic = noErr;
        if (!value || capacity < sizeof(diagnostic)) return paramErr;
        memcpy(value, &diagnostic, sizeof(diagnostic));
        if (actual_size) *actual_size = sizeof(diagnostic);
        return noErr;
    }
    TRACE("unsupported movie property %08x/%08x", property_class, property);
    return unimpErr;
}

// QTKit uses object tokens for transport commands and reads the rate back
// after sending a command. The Movie owns its token.
void qt_StartMovie(qt_movie *movie) QT_SYMBOL(StartMovie);
void qt_StopMovie(qt_movie *movie) QT_SYMBOL(StopMovie);
void qt_GoToBeginningOfMovie(qt_movie *movie) QT_SYMBOL(GoToBeginningOfMovie);
void qt_SetMovieVolume(qt_movie *movie, int16_t volume) QT_SYMBOL(SetMovieVolume);

void qt_ConvertTimeScale(TimeRecord *record, int32_t scale) QT_SYMBOL(ConvertTimeScale);
void qt_SetMovieTimeValue(qt_movie *movie, TimeValue value) QT_SYMBOL(SetMovieTimeValue);
TimeValue qt_GetMovieDuration(qt_movie *movie) QT_SYMBOL(GetMovieDuration);
TimeValue qt_GetMovieTime(qt_movie *movie, TimeRecord *record) QT_SYMBOL(GetMovieTime);

void qt_MoviesTask(qt_movie *movie, long milliseconds) QT_SYMBOL(MoviesTask);

static qt_movie *movie_from_token(uintptr_t token) {
    return token == UINTPTR_MAX ? NULL : movie_from((void *)token);
}

OSStatus qt_QTGetMovieObjectToken(void **token, qt_movie *movie) QT_SYMBOL(QTGetMovieObjectToken);
OSStatus qt_QTGetMovieObjectToken(void **token, qt_movie *movie) {
    if (!token) return paramErr;
    *token = movie_from(movie);
    return *token ? noErr : paramErr;
}

OSStatus qt_QTSendToObject(uintptr_t object, void *allocator, const void *message_class, OSType message,
                           uintptr_t argument, uintptr_t flags, uintptr_t reserved1, uintptr_t reserved2)
    QT_SYMBOL(QTSendToObject);
OSStatus qt_QTSendToObject(uintptr_t object, void *allocator, const void *message_class, OSType message,
                           uintptr_t argument, uintptr_t flags, uintptr_t reserved1, uintptr_t reserved2) {
    qt_movie *movie = movie_from_token(object);
    if (!movie) return paramErr;
    if (message != 0x636d6420) return unimpErr;  // 'cmd '
    switch (argument) {
        case 0x69646c65: qt_MoviesTask(movie, 0); break;         // 'idle'
        case 0x706c6179: qt_StartMovie(movie); break;             // 'play'
        case 0x73746f70: qt_StopMovie(movie); break;              // 'stop'
        case 0x72776e64: qt_GoToBeginningOfMovie(movie); break;    // 'rwnd'
        default: return unimpErr;
    }
    return noErr;
}

enum {
    time_properties = 0x74696d65,    // 'time'
    movie_time = 0x74696d65,         // 'time'
    movie_scale = 0x7473636c,        // 'tscl'
    has_duration = 0x6475723f,       // 'dur?'
    movie_active = 0x61637476,       // 'actv'
    load_state = 0x6c6f6164,         // 'load'
    long_property = 0x6c6f6e67,      // 'long'
    bool_property = 0x626f6f6c,      // 'bool'
    movie_duration = 0x64757261,     // 'dura'
    time_record = 0x74726364,        // 'trcd'
    normal_properties = 0x6e726d6c,  // 'nrml'
    area_properties = 0x61726561,    // 'area'
    single_property = 0x73696e67,    // 'sing'
    rect_property = 0x71647274,      // 'qdrt'
    byte_property = 0x75696e38,      // 'uin8'
    movie_rate = 0x72617465,         // 'rate'
    audio_gain = 0x6761696e,         // 'gain'
    display_rect = 0x64726374,       // 'drct'
    has_sound = 0x736e643f,          // 'snd?'
};

OSStatus qt_QTGetObjectProperty(uintptr_t token, OSType property_class, OSType property, OSType type,
                                void *value, uint32_t capacity, uint32_t *size,
                                const void *parameters, uint32_t flags) QT_SYMBOL(QTGetObjectProperty);
OSStatus qt_QTGetObjectProperty(uintptr_t token, OSType property_class, OSType property, OSType type,
                                void *value, uint32_t capacity, uint32_t *size,
                                const void *parameters, uint32_t flags) {
    if (size) *size = 0;
    qt_movie *movie = movie_from_token(token);
    if (!movie || !value) return paramErr;
    if (property_class == normal_properties && type == bool_property &&
        (property == has_duration || property == movie_active)) {
        if (capacity < sizeof(Boolean)) return paramErr;
        *(Boolean *)value = property == has_duration ? movie->duration > 0 : movie->active;
        if (size) *size = sizeof(Boolean);
        return noErr;
    }
    if (type == long_property) {
        if (capacity < sizeof(int32_t)) return paramErr;
        int32_t result;
        if (property_class == time_properties && property == movie_scale) result = movie->scale;
        else if (property_class == normal_properties && property == load_state) {
            // Local files are fully available once the decoder has prerolled.
            result = movie->pipeline ? 100000 : 0;
        } else return unimpErr;
        memcpy(value, &result, sizeof(result));
        if (size) *size = sizeof(result);
        return noErr;
    }
    if (property_class == time_properties && type == time_record) {
        if (capacity < sizeof(TimeRecord)) return paramErr;
        TimeRecord record;
        if (property == movie_time) qt_GetMovieTime(movie, &record);
        else if (property == movie_duration) record = (TimeRecord){qt_GetMovieDuration(movie), movie->scale, NULL};
        else return unimpErr;
        memcpy(value, &record, sizeof(record));
        if (size) *size = sizeof(record);
        return noErr;
    }
    if (property_class == area_properties && property == display_rect && type == rect_property) {
        if (capacity < sizeof(Rect)) return paramErr;
        Rect bounds;
        qt_GetMovieNaturalBoundsRect(movie, &bounds);
        memcpy(value, &bounds, sizeof(bounds));
        if (size) *size = sizeof(bounds);
        return noErr;
    }
    if (property_class == normal_properties && property == has_sound && type == byte_property) {
        if (!capacity) return paramErr;
        Boolean has_audio = false;
        for (size_t index = 0; index < movie->track_count; index++) {
            const MovieTrack *track = movie->tracks[index];
            if (track->type == audio_media && track->imported && track->enabled) {
                has_audio = true;
                break;
            }
        }
        memcpy(value, &has_audio, sizeof(has_audio));
        if (size) *size = sizeof(has_audio);
        return noErr;
    }
    if (type != single_property) return unimpErr;
    if (capacity < sizeof(float)) return paramErr;
    float result;
    if (property_class == normal_properties && property == movie_rate) {
        result = movie->playing ? 1.0f : 0.0f;
    } else if (property_class == audio_properties && property == audio_gain) {
        result = movie->volume;
    } else {
        return unimpErr;
    }
    memcpy(value, &result, sizeof(result));
    if (size) *size = sizeof(result);
    return noErr;
}

OSStatus qt_QTSetObjectProperty(uintptr_t token, OSType property_class, OSType property, OSType type,
                                const void *value, uint32_t size, uint32_t value_flags,
                                const void *parameters, uint32_t flags) QT_SYMBOL(QTSetObjectProperty);
OSStatus qt_QTSetObjectProperty(uintptr_t token, OSType property_class, OSType property, OSType type,
                                const void *value, uint32_t size, uint32_t value_flags,
                                const void *parameters, uint32_t flags) {
    qt_movie *movie = movie_from_token(token);
    if (!movie || !value) return paramErr;
    if (property_class == normal_properties && property == movie_active && type == bool_property) {
        if (size != sizeof(Boolean)) return paramErr;
        movie->active = *(const Boolean *)value;
        return noErr;
    }
    if (property_class == time_properties && property == movie_time && type == time_record) {
        if (size != sizeof(TimeRecord)) return paramErr;
        TimeRecord record;
        memcpy(&record, value, sizeof(record));
        if (record.scale <= 0) return paramErr;
        qt_ConvertTimeScale(&record, movie->scale);
        if (record.value < INT32_MIN || record.value > INT32_MAX) return paramErr;
        qt_SetMovieTimeValue(movie, (TimeValue)record.value);
        return noErr;
    }
    if (size != sizeof(float)) return paramErr;
    if (type != single_property) return unimpErr;
    float requested;
    memcpy(&requested, value, sizeof(requested));
    if (!isfinite(requested)) return paramErr;
    if (property_class == normal_properties && property == movie_rate) {
        if (requested == 0.0f) qt_StopMovie(movie);
        else if (requested == 1.0f) qt_StartMovie(movie);
        else return unimpErr;
    } else if (property_class == audio_properties && property == audio_gain) {
        float bounded = fminf(fmaxf(requested, 0.0f), INT16_MAX / 256.0f);
        qt_SetMovieVolume(movie, (int16_t)lroundf(bounded * 256.0f));
    } else {
        return unimpErr;
    }
    return noErr;
}

OSStatus qt_QTGetObjectChild(uintptr_t *child, uintptr_t token, OSType kind, const void *attributes,
                             OSType selector, uintptr_t index) QT_SYMBOL(QTGetObjectChild);
OSStatus qt_QTGetObjectChild(uintptr_t *child, uintptr_t token, OSType kind, const void *attributes,
                             OSType selector, uintptr_t index) {
    if (!child) return paramErr;
    *child = UINTPTR_MAX;  // Invalid QuickTime object token.
    return !token || token == UINTPTR_MAX ? paramErr : unimpErr;
}

OSStatus qt_QTGetObjectChildCount(uint32_t *count, uintptr_t token, OSType kind, const void *attributes)
    QT_SYMBOL(QTGetObjectChildCount);
OSStatus qt_QTGetObjectChildCount(uint32_t *count, uintptr_t token, OSType kind, const void *attributes) {
    if (!count) return paramErr;
    *count = 0;
    return !token || token == UINTPTR_MAX ? paramErr : unimpErr;
}

void qt_SetMovieActive(qt_movie *movie, Boolean active) QT_SYMBOL(SetMovieActive);
void qt_SetMovieActive(qt_movie *movie, Boolean active) { if ((movie = movie_from(movie))) movie->active = active; }

void qt_SetMovieActiveSegment(qt_movie *movie, TimeValue start, TimeValue duration) QT_SYMBOL(SetMovieActiveSegment);
void qt_SetMovieActiveSegment(qt_movie *movie, TimeValue start, TimeValue duration) { (void)movie; (void)start; (void)duration; }

void qt_SetMoviePlayHints(qt_movie *movie, uint32_t flags, uint32_t mask) QT_SYMBOL(SetMoviePlayHints);
void qt_SetMoviePlayHints(qt_movie *movie, uint32_t flags, uint32_t mask) { (void)movie; (void)flags; (void)mask; }

static void apply_movie_volume(qt_movie *movie) {
    if (!movie->pipeline) return;
    int playing = -1;
    gst.object_get(movie->pipeline, "current-audio", &playing, NULL);
    double gain = movie->volume;
    for (size_t index = 0; index < movie->track_count; index++) {
        const MovieTrack *track = movie->tracks[index];
        if (!track->imported || track->type != audio_media) continue;
        if (playing-- == 0) {
            gain *= track->enabled && track->volume > 0 ? track->volume / 256.0 : 0;
            break;
        }
    }
    gst.object_set(movie->pipeline, "volume", gain, NULL);
}

/// 0x100 is full volume; a negative one is muted.
void qt_SetMovieVolume(qt_movie *movie, int16_t volume) QT_SYMBOL(SetMovieVolume);
void qt_SetMovieVolume(qt_movie *movie, int16_t volume) {
    if (!(movie = movie_from(movie))) return;
    float normalized = volume <= 0 ? 0 : volume / 256.0f;
    if (movie->volume == normalized) return;
    movie->volume = normalized;
    apply_movie_volume(movie);
    notify_movie_property(movie, audio_properties, audio_volume);
}

int16_t qt_GetMovieVolume(qt_movie *movie) QT_SYMBOL(GetMovieVolume);
int16_t qt_GetMovieVolume(qt_movie *movie) { return (movie = movie_from(movie)) ? (int16_t)(movie->volume * 256) : 0; }

OSErr qt_PrerollMovie(qt_movie *movie, TimeValue time, int32_t rate) QT_SYMBOL(PrerollMovie);
OSErr qt_PrerollMovie(qt_movie *movie, TimeValue time, int32_t rate) {
    (void)time; (void)rate;
    return movie_from(movie) ? noErr : invalidMovie;
}

void qt_StartMovie(qt_movie *movie) QT_SYMBOL(StartMovie);
void qt_StartMovie(qt_movie *movie) {
    if (!(movie = movie_from(movie)) || !movie->pipeline) return;
    movie->done = false;
    gst.set_state(movie->pipeline, GST_STATE_PLAYING);
    if (!movie->playing) {
        set_movie_playing(movie, true);
        did_movie_action(movie, 8, (void *)(uintptr_t)0x10000);
    }
}

void qt_StopMovie(qt_movie *movie) QT_SYMBOL(StopMovie);
void qt_StopMovie(qt_movie *movie) {
    if (!(movie = movie_from(movie)) || !movie->pipeline) return;
    gst.set_state(movie->pipeline, GST_STATE_PAUSED);
    if (movie->playing) {
        set_movie_playing(movie, false);
        did_movie_action(movie, 8, NULL);
    }
}

static int64_t movie_media_time(const qt_movie *movie, int64_t time) {
    if (!movie->duration || movie->media_length == movie->duration) return movie->media_start + time;
    return movie->media_start + (int64_t)llround((double)time / movie->duration * movie->media_length);
}

static bool seek_movie(qt_movie *movie, int64_t time) {
    int flags = GST_SEEK_FLAG_FLUSH | GST_SEEK_FLAG_ACCURATE;
    int64_t position = movie_media_time(movie, time);
    if (movie->media_length == movie->duration && movie->media_start + movie->media_length == movie->media_duration) {
        return gst.seek_simple(movie->pipeline, GST_FORMAT_TIME, flags, position);
    }
    double rate = (double)movie->media_length / movie->duration;
    int64_t end = movie->media_start + movie->media_length;
    return gst.seek(movie->pipeline, rate, GST_FORMAT_TIME, flags, GST_SEEK_TYPE_SET, position,
                    GST_SEEK_TYPE_SET, end);
}

static void seek_to(qt_movie *movie, int64_t nanoseconds) {
    if (!movie->pipeline) return;
    if (nanoseconds < 0) nanoseconds = 0;
    if (nanoseconds > movie->duration) nanoseconds = movie->duration;
    if (!seek_movie(movie, nanoseconds)) return;
    movie->done = false;
    if (!movie->playing && movie->sink && nanoseconds < movie->duration) {
        void *sample = gst.try_pull_preroll(movie->sink, 500000000ull);
        if (sample) {
            if (movie->frame) gst.mini_object_unref(movie->frame);
            movie->frame = sample;
            movie->fresh = true;
        }
    }
    TimeRecord target = {(int64_t)llround((double)nanoseconds * movie->scale / 1e9), movie->scale, movie};
    did_movie_action(movie, 12, &target);
}

void qt_GoToBeginningOfMovie(qt_movie *movie) QT_SYMBOL(GoToBeginningOfMovie);
void qt_GoToBeginningOfMovie(qt_movie *movie) { if ((movie = movie_from(movie))) seek_to(movie, 0); }

void qt_GoToEndOfMovie(qt_movie *movie) QT_SYMBOL(GoToEndOfMovie);
void qt_GoToEndOfMovie(qt_movie *movie) {
    if (!(movie = movie_from(movie))) return;
    seek_to(movie, movie->duration);
    movie->done = true;
}

static TimeValue time_ticks(int64_t nanoseconds, int32_t scale) {
    double ticks = (double)nanoseconds * scale / 1e9;
    return ticks >= INT32_MAX ? INT32_MAX : (TimeValue)ticks;
}

// An independent edit of one source. Reopening the decoder gives the
// destination its own clock and sample queue even after the source closes.
OSErr qt_InsertMovieSegment(qt_movie *source, qt_movie *destination, TimeValue start,
                           TimeValue duration, TimeValue at) QT_SYMBOL(InsertMovieSegment);
OSErr qt_InsertMovieSegment(qt_movie *source, qt_movie *destination, TimeValue start,
                           TimeValue duration, TimeValue at) {
    source = movie_from(source);
    destination = movie_from(destination);
    if (!source || !destination || start < 0 || duration < 0 || at < 0) return paramErr;
    TimeValue total = time_ticks(source->duration, source->scale);
    if (start > total || duration > total - start) return paramErr;
    if (duration == 0) return noErr;
    if (at != 0 || destination->pipeline || destination->track_count) return unimpErr;
    const char *path = source->content_path ? source->content_path : source->path;
    if (!path || !source->pipeline) return invalidMovie;
    qt_movie *decoder = NULL;
    OSErr status = open_movie(&decoder, path, false);
    if (status != noErr) return status;
    status = decoder->pipeline ? copy_movie_tracks(source, decoder) : invalidMovie;
    if (status != noErr) {
        qt_DisposeMovie(decoder);
        return status;
    }
    int64_t offset = (int64_t)start * 1000000000 / source->scale;
    int64_t length = (int64_t)duration * 1000000000 / source->scale;
    // Preserve the decoder's exact endpoint when the caller uses the
    // source's tick-rounded end, especially for 30000/1001 DV.
    if (start + duration == total) length = source->duration - offset;
    decoder->media_start = movie_media_time(source, offset);
    decoder->media_length = movie_media_time(source, offset + length) - decoder->media_start;
    decoder->duration = length;
    if (decoder->media_start || decoder->media_length != decoder->media_duration) seek_to(decoder, 0);

    destination->content_path = decoder->path;
    destination->pipeline = decoder->pipeline;
    destination->sink = decoder->sink;
    destination->frame = decoder->frame;
    destination->width = decoder->width;
    destination->height = decoder->height;
    destination->box = source->box;
    destination->duration = decoder->duration;
    destination->media_start = decoder->media_start;
    destination->media_length = decoder->media_length;
    destination->media_duration = decoder->media_duration;
    destination->tracks = decoder->tracks;
    destination->track_count = decoder->track_count;
    destination->last_track_id = decoder->last_track_id;
    destination->dv_codec = decoder->dv_codec;
    destination->dv_frame_count = decoder->dv_frame_count;
    destination->dv_frame_bytes = decoder->dv_frame_bytes;
    destination->dv_rate = decoder->dv_rate;
    destination->dv_period = decoder->dv_period;
    destination->done = false;
    destination->fresh = decoder->fresh;
    for (size_t index = 0; index < destination->track_count; index++) {
        destination->tracks[index]->movie = destination;
    }
    free(decoder);
    apply_movie_volume(destination);
    TRACE("inserted movie segment: %s, %.3f to %.3f s", path, destination->media_start / 1e9,
          (destination->media_start + destination->media_length) / 1e9);
    movie_changed(destination);
    notify_movie_property(destination, visual_properties, movie_bounds);
    return noErr;
}

OSErr qt_ScaleMovieSegment(qt_movie *movie, TimeValue start, TimeValue duration,
                            TimeValue new_duration) QT_SYMBOL(ScaleMovieSegment);
OSErr qt_ScaleMovieSegment(qt_movie *movie, TimeValue start, TimeValue duration, TimeValue new_duration) {
    if (!(movie = movie_from(movie)) || start < 0 || duration < 0 || new_duration < 0) return paramErr;
    TimeValue total = time_ticks(movie->duration, movie->scale);
    if (start > total || duration > total - start) return paramErr;
    if (new_duration == duration) return noErr;
    if (!movie->pipeline || start != 0 || duration != total || new_duration == 0) return unimpErr;

    int64_t previous = movie->duration;
    movie->duration = ((int64_t)new_duration * 1000000000 + movie->scale - 1) / movie->scale;
    if (!seek_movie(movie, 0)) {
        movie->duration = previous;
        return invalidMovie;
    }
    movie->done = false;
    movie->fresh = false;
    if (!movie->playing && movie->sink) {
        void *sample = gst.try_pull_preroll(movie->sink, 500000000ull);
        if (sample) {
            if (movie->frame) gst.mini_object_unref(movie->frame);
            movie->frame = sample;
            movie->fresh = true;
        }
    }
    movie_changed(movie);
    return noErr;
}

long qt_GetMovieTrackCount(qt_movie *movie) QT_SYMBOL(GetMovieTrackCount);
long qt_GetMovieTrackCount(qt_movie *movie) {
    return (movie = movie_from(movie)) ? (long)movie->track_count : 0;
}

MovieTrack *qt_GetMovieIndTrack(qt_movie *movie, long index) QT_SYMBOL(GetMovieIndTrack);
MovieTrack *qt_GetMovieIndTrack(qt_movie *movie, long index) {
    if (!(movie = movie_from(movie)) || index < 1 || (size_t)index > movie->track_count) return NULL;
    return movie->tracks[index - 1];
}

MovieTrack *qt_GetMovieIndTrackType(qt_movie *movie, long index, OSType type, uint32_t flags)
    QT_SYMBOL(GetMovieIndTrackType);
MovieTrack *qt_GetMovieIndTrackType(qt_movie *movie, long index, OSType type, uint32_t flags) {
    if (!(movie = movie_from(movie)) || index < 1) return NULL;
    if (flags & 2) {  // movieTrackCharacteristic
        switch (type) {
            case 0x65796573: type = video_media; break;  // 'eyes'
            case 0x65617273: type = audio_media; break;  // 'ears'
            default: return NULL;
        }
    } else if (!(flags & 1)) {  // movieTrackMediaType
        return NULL;
    }
    for (size_t entry = 0; entry < movie->track_count; entry++) {
        MovieTrack *track = movie->tracks[entry];
        if ((flags & 4) && !track->enabled) continue;  // movieTrackEnabledOnly
        if (track->type == type && --index == 0) return track;
    }
    return NULL;
}

static MovieTrack *track_from(MovieTrack *track) {
    return track && track->magic == QT_TRACK_MAGIC ? track : NULL;
}

MovieTrack *qt_NewMovieTrack(qt_movie *movie, Fixed width, Fixed height, int16_t volume) QT_SYMBOL(NewMovieTrack);
MovieTrack *qt_NewMovieTrack(qt_movie *movie, Fixed width, Fixed height, int16_t volume) {
    if (!(movie = movie_from(movie)) || width < 0 || height < 0) {
        set_movie_error(paramErr);
        return NULL;
    }
    MovieTrack *track = append_movie_track(movie, width, height, volume);
    set_movie_error(track ? noErr : memFullErr);
    return track;
}

OSErr qt_QTAddTrackPropertyListener(MovieTrack *track, OSType property_class, OSType property,
                                     PropertyListener callback, void *context) QT_SYMBOL(QTAddTrackPropertyListener);
OSErr qt_QTAddTrackPropertyListener(MovieTrack *track, OSType property_class, OSType property,
                                     PropertyListener callback, void *context) {
    if (!(track = track_from(track)) || !callback) return paramErr;
    if (property_class != audio_properties || property != audio_volume) return unimpErr;
    return add_property_listener(&track->listeners, property_class, property, callback, context);
}

OSErr qt_QTRemoveTrackPropertyListener(MovieTrack *track, OSType property_class, OSType property,
                                        PropertyListener callback, void *context) QT_SYMBOL(QTRemoveTrackPropertyListener);
OSErr qt_QTRemoveTrackPropertyListener(MovieTrack *track, OSType property_class, OSType property,
                                        PropertyListener callback, void *context) {
    if (!(track = track_from(track)) || !callback) return paramErr;
    if (property_class != audio_properties || property != audio_volume) return unimpErr;
    return remove_property_listener(&track->listeners, property_class, property, callback, context);
}

// The decoder exposes legacy user data but no writable metadata repository.
OSErr qt_QTCopyMovieMetaData(qt_movie *movie, void **out) QT_SYMBOL(QTCopyMovieMetaData);
OSErr qt_QTCopyMovieMetaData(qt_movie *movie, void **out) {
    if (!out) return paramErr;
    *out = NULL;
    return movie_from(movie) ? unimpErr : invalidMovie;
}

OSErr qt_QTCopyTrackMetaData(MovieTrack *track, void **out) QT_SYMBOL(QTCopyTrackMetaData);
OSErr qt_QTCopyTrackMetaData(MovieTrack *track, void **out) {
    if (!out) return paramErr;
    *out = NULL;
    return track_from(track) ? unimpErr : paramErr;
}

void qt_DisposeMovieTrack(MovieTrack *track) QT_SYMBOL(DisposeMovieTrack);
void qt_DisposeMovieTrack(MovieTrack *track) {
    if (!(track = track_from(track))) return;
    qt_movie *movie = track->movie;
    for (size_t index = 0; index < movie->track_count; index++) {
        if (movie->tracks[index] != track) continue;
        --movie->track_count;
        memmove(&movie->tracks[index], &movie->tracks[index + 1],
                (movie->track_count - index) * sizeof(*movie->tracks));
        free_movie_track(track);
        return;
    }
}

MovieTrack *qt_GetMovieTrack(qt_movie *movie, int32_t id) QT_SYMBOL(GetMovieTrack);
MovieTrack *qt_GetMovieTrack(qt_movie *movie, int32_t id) {
    if (!(movie = movie_from(movie))) return NULL;
    for (size_t index = 0; index < movie->track_count; index++) {
        MovieTrack *track = movie->tracks[index];
        if (track->id == id) return track;
    }
    return NULL;
}

MovieTrack *qt_NewTrackMedia(MovieTrack *track, OSType type, int32_t scale, const void *reference,
                             OSType reference_type) QT_SYMBOL(NewTrackMedia);
MovieTrack *qt_NewTrackMedia(MovieTrack *track, OSType type, int32_t scale, const void *reference,
                             OSType reference_type) {
    if (!(track = track_from(track)) || track->type || !type || scale <= 0) {
        set_movie_error(paramErr);
        return NULL;
    }
    if (reference) {
        char path[PATH_MAX];
        if (reference_type != ALIAS_DATA_REF || !path_from_alias(reference, path)) {
            set_movie_error(couldNotResolveDataRef);
            return NULL;
        }
        track->media_path = strdup(path);
        if (!track->media_path) {
            set_movie_error(memFullErr);
            return NULL;
        }
    }
    track->type = type;
    track->scale = scale;
    set_movie_error(noErr);
    return track;
}

int16_t qt_GetTrackVolume(MovieTrack *track) QT_SYMBOL(GetTrackVolume);
int16_t qt_GetTrackVolume(MovieTrack *track) { return (track = track_from(track)) ? track->volume : 0; }

void qt_SetTrackVolume(MovieTrack *track, int16_t volume) QT_SYMBOL(SetTrackVolume);
void qt_SetTrackVolume(MovieTrack *track, int16_t volume) {
    if (!(track = track_from(track))) return;
    if (track->volume == volume) return;
    track->volume = volume;
    if (track->type == audio_media) apply_movie_volume(track->movie);
    notify_property(track, &track->listeners, audio_properties, audio_volume);
}

MovieTrack *qt_GetTrackMedia(MovieTrack *track) QT_SYMBOL(GetTrackMedia);
MovieTrack *qt_GetTrackMedia(MovieTrack *track) {
    return (track = track_from(track)) && track->type ? track : NULL;
}

int32_t qt_GetTrackID(MovieTrack *track) QT_SYMBOL(GetTrackID);
int32_t qt_GetTrackID(MovieTrack *track) { return (track = track_from(track)) ? track->id : 0; }

qt_movie *qt_GetTrackMovie(MovieTrack *track) QT_SYMBOL(GetTrackMovie);
qt_movie *qt_GetTrackMovie(MovieTrack *track) { return (track = track_from(track)) ? track->movie : NULL; }

TimeValue qt_GetTrackDuration(MovieTrack *track) QT_SYMBOL(GetTrackDuration);
TimeValue qt_GetTrackDuration(MovieTrack *track) {
    return (track = track_from(track)) && track->imported ? time_ticks(track->movie->duration, track->movie->scale) : 0;
}

TimeValue qt_GetTrackOffset(MovieTrack *track) QT_SYMBOL(GetTrackOffset);
TimeValue qt_GetTrackOffset(MovieTrack *track) {
    return (track = track_from(track)) ? time_ticks(track->offset, track->movie->scale) : 0;
}

void qt_SetTrackOffset(MovieTrack *track, TimeValue offset) QT_SYMBOL(SetTrackOffset);
void qt_SetTrackOffset(MovieTrack *track, TimeValue offset) {
    if (!(track = track_from(track)) || offset < 0) {
        set_movie_error(paramErr);
        return;
    }
    track->offset = ((int64_t)offset * 1000000000 + track->movie->scale - 1) / track->movie->scale;
    set_movie_error(noErr);
}

void qt_SetTrackLoadSettings(MovieTrack *track, TimeValue time, TimeValue duration, long flags, long hints)
    QT_SYMBOL(SetTrackLoadSettings);
void qt_SetTrackLoadSettings(MovieTrack *track, TimeValue time, TimeValue duration, long flags, long hints) {
    if (!(track = track_from(track))) return;
    track->preload_time = time;
    track->preload_duration = duration;
    track->preload_flags = flags;
    track->default_hints = hints;
}

void qt_GetTrackLoadSettings(MovieTrack *track, TimeValue *time, TimeValue *duration, long *flags, long *hints)
    QT_SYMBOL(GetTrackLoadSettings);
void qt_GetTrackLoadSettings(MovieTrack *track, TimeValue *time, TimeValue *duration, long *flags, long *hints) {
    track = track_from(track);
    if (time) *time = track ? track->preload_time : 0;
    if (duration) *duration = track ? track->preload_duration : 0;
    if (flags) *flags = track ? track->preload_flags : 0;
    if (hints) *hints = track ? track->default_hints : 0;
}

void qt_GetTrackDimensions(MovieTrack *track, Fixed *width, Fixed *height) QT_SYMBOL(GetTrackDimensions);
void qt_GetTrackDimensions(MovieTrack *track, Fixed *width, Fixed *height) {
    track = track_from(track);
    if (width) *width = track ? track->width : 0;
    if (height) *height = track ? track->height : 0;
}

void qt_SetTrackDimensions(MovieTrack *track, Fixed width, Fixed height) QT_SYMBOL(SetTrackDimensions);
void qt_SetTrackDimensions(MovieTrack *track, Fixed width, Fixed height) {
    if (!(track = track_from(track)) || width < 0 || height < 0) {
        set_movie_error(paramErr);
        return;
    }
    bool changed = track->width != width || track->height != height;
    track->width = width;
    track->height = height;
    if (changed) notify_movie_property(track->movie, visual_properties, movie_bounds);
    set_movie_error(noErr);
}

int32_t qt_GetMediaTimeScale(MovieTrack *media) QT_SYMBOL(GetMediaTimeScale);
int32_t qt_GetMediaTimeScale(MovieTrack *media) { return (media = track_from(media)) ? media->scale : 0; }

void qt_SetMediaTimeScale(MovieTrack *media, int32_t scale) QT_SYMBOL(SetMediaTimeScale);
void qt_SetMediaTimeScale(MovieTrack *media, int32_t scale) {
    if (!(media = track_from(media)) || scale <= 0) {
        set_movie_error(paramErr);
        return;
    }
    media->scale = scale;
    set_movie_error(noErr);
}

TimeValue qt_GetMediaDuration(MovieTrack *media) QT_SYMBOL(GetMediaDuration);
TimeValue qt_GetMediaDuration(MovieTrack *media) {
    return (media = track_from(media)) && media->imported ? time_ticks(media->movie->media_duration, media->scale) : 0;
}

MovieTrack *qt_GetMediaHandler(MovieTrack *media) QT_SYMBOL(GetMediaHandler);
MovieTrack *qt_GetMediaHandler(MovieTrack *media) {
    return track_from(media);
}

void qt_GetMediaHandlerDescription(MovieTrack *media, OSType *type, unsigned char *name, OSType *manufacturer)
    QT_SYMBOL(GetMediaHandlerDescription);
void qt_GetMediaHandlerDescription(MovieTrack *media, OSType *type, unsigned char *name, OSType *manufacturer) {
    media = track_from(media);
    if (type) *type = media ? media->type : 0;
    if (manufacturer) *manufacturer = 0;
    if (name) {
        const char *label = !media ? "" : media->type == video_media ? "Video" :
            media->type == audio_media ? "Sound" : "Text";
        size_t length = strlen(label);
        name[0] = (unsigned char)length;
        memcpy(name + 1, label, length);
    }
}

static bool resize_handle(void **handle, size_t length);

static qt_movie *dv_video_media(MovieTrack *media) {
    media = track_from(media);
    return media && media->type == video_media && media->movie->dv_frame_count ? media->movie : NULL;
}

static ImageDescription dv_sample_description(OSType codec, int width, int height, int32_t size) {
    return (ImageDescription){
        .size = sizeof(ImageDescription), .codec = codec, .dataRefIndex = 1,
        .width = width, .height = height, .hRes = 72 << 16, .vRes = 72 << 16,
        .dataSize = size, .frameCount = 1, .name = {2, 'D', 'V'}, .depth = 24, .clutID = -1,
    };
}

long qt_GetMediaSampleDescriptionCount(MovieTrack *media) QT_SYMBOL(GetMediaSampleDescriptionCount);
long qt_GetMediaSampleDescriptionCount(MovieTrack *media) {
    set_movie_error(track_from(media) ? noErr : paramErr);
    return dv_video_media(media) ? 1 : 0;
}

void qt_GetMediaSampleDescription(MovieTrack *media, long index, ImageDescription **description)
    QT_SYMBOL(GetMediaSampleDescription);
void qt_GetMediaSampleDescription(MovieTrack *media, long index, ImageDescription **description) {
    qt_movie *movie = dv_video_media(media);
    if (!movie || index != 1 || !description) {
        set_movie_error(paramErr);
        return;
    }
    if (!resize_handle((void **)description, sizeof(ImageDescription))) {
        set_movie_error(memFullErr);
        return;
    }
    **description = dv_sample_description(movie->dv_codec, movie->width, movie->height, (int32_t)movie->dv_frame_bytes);
    set_movie_error(noErr);
}

long qt_GetMediaSampleCount(MovieTrack *media) QT_SYMBOL(GetMediaSampleCount);
long qt_GetMediaSampleCount(MovieTrack *media) {
    qt_movie *movie = dv_video_media(media);
    set_movie_error(movie ? noErr : unimpErr);
    return movie ? movie->dv_frame_count : 0;
}

OSErr qt_GetMediaSample(MovieTrack *media, void **data, long capacity, long *size,
                        TimeValue time, TimeValue *sample_time, TimeValue *duration,
                        ImageDescription **description, long *description_index,
                        long max_samples, long *samples, int16_t *sample_flags) QT_SYMBOL(GetMediaSample);
OSErr qt_GetMediaSample(MovieTrack *media, void **data, long capacity, long *size,
                        TimeValue time, TimeValue *sample_time, TimeValue *duration,
                        ImageDescription **description, long *description_index,
                        long max_samples, long *samples, int16_t *sample_flags) {
    if (size) *size = 0;
    if (samples) *samples = 0;
    qt_movie *movie = dv_video_media(media);
    if (!movie) return unimpErr;
    if (!data || time < 0 || max_samples < 0 || capacity < 0) return paramErr;
    uint32_t length = movie->dv_frame_bytes;
    if (capacity && (uint64_t)capacity < length) return -2027;  // maxSizeToGrowTooSmall
    int64_t ticks_per_frame = (int64_t)media->scale * movie->dv_period;
    int64_t frame = (((int64_t)time + 1) * movie->dv_rate - 1) / ticks_per_frame;
    if (frame >= movie->dv_frame_count) return -2015;  // invalidTime
    if (description) {
        qt_GetMediaSampleDescription(media, 1, description);
        if (movie_error != noErr) return movie_error;
    }
    if (handle_size(data) < (long)length && !resize_handle(data, length)) return memFullErr;
    const char *path = movie->content_path ? movie->content_path : movie->path;
    FILE *file = path ? fopen64(path, "rb") : NULL;
    if (!file) return fnfErr;
    bool read = fseeko64(file, frame * length, SEEK_SET) == 0 && fread(*data, 1, length, file) == length;
    fclose(file);
    if (!read) return -36;  // ioErr
    int64_t start = frame * ticks_per_frame / movie->dv_rate;
    int64_t end = (frame + 1) * ticks_per_frame / movie->dv_rate;
    if (sample_time) *sample_time = (TimeValue)start;
    if (duration) *duration = (TimeValue)(end - start);
    if (description_index) *description_index = 1;
    if (samples) *samples = 1;
    if (sample_flags) *sample_flags = 0;
    if (size) *size = length;
    set_movie_error(noErr);
    return noErr;
}

void qt_SetMovieSelection(qt_movie *movie, TimeValue start, TimeValue duration) QT_SYMBOL(SetMovieSelection);
void qt_SetMovieSelection(qt_movie *movie, TimeValue start, TimeValue duration) {
    if (!(movie = movie_from(movie))) return;
    TimeValue end = time_ticks(movie->duration, movie->scale);
    movie->selection_start = start < 0 ? 0 : start > end ? end : start;
    TimeValue remaining = end - movie->selection_start;
    movie->selection_duration = duration < 0 ? 0 : duration > remaining ? remaining : duration;
}

void qt_GetMovieSelection(qt_movie *movie, TimeValue *start, TimeValue *duration) QT_SYMBOL(GetMovieSelection);
void qt_GetMovieSelection(qt_movie *movie, TimeValue *start, TimeValue *duration) {
    movie = movie_from(movie);
    if (start) *start = movie ? movie->selection_start : 0;
    if (duration) *duration = movie ? movie->selection_duration : 0;
}

TimeValue qt_GetMovieDuration(qt_movie *movie) {
    return (movie = movie_from(movie)) ? time_ticks(movie->duration, movie->scale) : 0;
}

TimeValue qt_GetMoviePosterTime(qt_movie *movie) QT_SYMBOL(GetMoviePosterTime);
TimeValue qt_GetMoviePosterTime(qt_movie *movie) {
    return (movie = movie_from(movie)) ? movie->poster_time : 0;
}

void qt_SetMoviePosterTime(qt_movie *movie, TimeValue time) QT_SYMBOL(SetMoviePosterTime);
void qt_SetMoviePosterTime(qt_movie *movie, TimeValue time) {
    if ((movie = movie_from(movie))) movie->poster_time = time;
}

TimeValue qt_GetMovieTimeScale(qt_movie *movie) QT_SYMBOL(GetMovieTimeScale);
TimeValue qt_GetMovieTimeScale(qt_movie *movie) { return (movie = movie_from(movie)) ? movie->scale : TIME_SCALE; }

void qt_SetMovieTimeScale(qt_movie *movie, int32_t scale) QT_SYMBOL(SetMovieTimeScale);
void qt_SetMovieTimeScale(qt_movie *movie, int32_t scale) {
    movie = movie_from(movie);
    if (!movie || scale <= 0) {
        set_movie_error(paramErr);
        return;
    }
    // The media clock stays in nanoseconds when the movie's public units change.
    movie->poster_time = (TimeValue)((int64_t)movie->poster_time * scale / movie->scale);
    int64_t start = (int64_t)movie->selection_start * scale / movie->scale;
    int64_t duration = (int64_t)movie->selection_duration * scale / movie->scale;
    movie->selection_start = start >= INT32_MAX ? INT32_MAX : (TimeValue)start;
    movie->selection_duration = duration >= INT32_MAX - movie->selection_start
        ? INT32_MAX - movie->selection_start : (TimeValue)duration;
    movie->scale = scale;
    set_movie_error(noErr);
}

TimeValue qt_GetMovieTime(qt_movie *movie, TimeRecord *record) {
    int64_t position = 0;
    if ((movie = movie_from(movie)) && movie->pipeline &&
        gst.query_position(movie->pipeline, GST_FORMAT_TIME, &position)) {
        position -= movie->media_start;
        if (position < 0) position = 0;
        if (position >= movie->media_length) position = movie->duration;
        else if (movie->media_length != movie->duration) {
            position = (int64_t)llround((double)position / movie->media_length * movie->duration);
        }
    }
    if (movie && movie->done) position = movie->duration;
    int32_t scale = movie ? movie->scale : TIME_SCALE;
    TimeValue value = time_ticks(position, scale);
    if (record) {
        // A CompTimeValue (wide) is its low word, then its high, on Intel.
        record->value = value;
        record->scale = scale;
        record->base = movie;
    }
    return value;
}

void qt_ConvertTimeScale(TimeRecord *record, int32_t scale) {
    if (!record || record->scale <= 0 || scale <= 0 || record->scale == scale) return;
    int64_t quotient = record->value / record->scale;
    int64_t remainder = (record->value % record->scale) * scale;
    int64_t fraction = remainder / record->scale;
    // QuickTime rounds away from zero when increasing precision.
    if (scale > record->scale && remainder % record->scale) fraction += remainder < 0 ? -1 : 1;
    int64_t value;
    if (__builtin_mul_overflow(quotient, scale, &value) || __builtin_add_overflow(value, fraction, &value)) {
        value = record->value < 0 ? INT64_MIN : INT64_MAX;
    }
    // A negative time smaller than one tick remains negative.
    record->value = value == 0 && record->value < 0 ? -1 : value;
    record->scale = scale;
}

void qt_SetMovieTimeValue(qt_movie *movie, TimeValue value) {
    if ((movie = movie_from(movie))) seek_to(movie, (int64_t)value * 1000000000 / movie->scale);
}

typedef struct {
    uint32_t magic;
    double clock_anchor, time_anchor;
    int32_t rate;
} qt_time_base;

#define QT_TIME_BASE_MAGIC 0x54494d45u  // 'TIME'
#define FIXED_ONE 65536.0

static double monotonic_seconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec + now.tv_nsec / 1e9;
}

static qt_time_base *standalone_time_base(void *pointer) {
    qt_time_base *base = pointer;
    return base && base->magic == QT_TIME_BASE_MAGIC ? base : NULL;
}

static double time_base_seconds(const qt_time_base *base, double now) {
    return base->time_anchor + (now - base->clock_anchor) * base->rate / FIXED_ONE;
}

void *qt_NewTimeBase(void) QT_SYMBOL(NewTimeBase);
void *qt_NewTimeBase(void) {
    qt_time_base *base = calloc(1, sizeof(*base));
    if (base) {
        base->magic = QT_TIME_BASE_MAGIC;
        base->clock_anchor = monotonic_seconds();
    }
    return base;
}

void qt_DisposeTimeBase(void *pointer) QT_SYMBOL(DisposeTimeBase);
void qt_DisposeTimeBase(void *pointer) {
    free(standalone_time_base(pointer));
}

void qt_SetTimeBaseMasterClock(void *pointer, void *clock, const TimeRecord *zero) QT_SYMBOL(SetTimeBaseMasterClock);
void qt_SetTimeBaseMasterClock(void *pointer, void *clock, const TimeRecord *zero) {
    qt_time_base *base = standalone_time_base(pointer);
    if (!base || clock) return;
    double now = monotonic_seconds();
    base->time_anchor = time_base_seconds(base, now);
    base->clock_anchor = now;
    if (zero && zero->scale > 0 && !zero->base) {
        base->clock_anchor = (double)zero->value / zero->scale;
        base->time_anchor = 0;
    }
}

void qt_SetTimeBaseRate(void *pointer, int32_t rate) QT_SYMBOL(SetTimeBaseRate);
void qt_SetTimeBaseRate(void *pointer, int32_t rate) {
    qt_time_base *base = standalone_time_base(pointer);
    if (!base) return;
    double now = monotonic_seconds();
    base->time_anchor = time_base_seconds(base, now);
    base->clock_anchor = now;
    base->rate = rate;
}

int32_t qt_GetTimeBaseRate(void *pointer) QT_SYMBOL(GetTimeBaseRate);
int32_t qt_GetTimeBaseRate(void *pointer) {
    qt_time_base *base = standalone_time_base(pointer);
    if (base) return base->rate;
    qt_movie *movie = movie_from(pointer);
    return movie && movie->playing ? (int32_t)FIXED_ONE : 0;
}

TimeValue qt_GetTimeBaseTime(void *pointer, int32_t scale, TimeRecord *record) QT_SYMBOL(GetTimeBaseTime);
TimeValue qt_GetTimeBaseTime(void *pointer, int32_t scale, TimeRecord *record) {
    if (scale <= 0) scale = TIME_SCALE;
    TimeRecord time = {0, scale, pointer};
    qt_time_base *base = standalone_time_base(pointer);
    if (base) {
        double ticks = time_base_seconds(base, monotonic_seconds()) * scale;
        time.value = ticks >= (double)INT64_MAX ? INT64_MAX :
                     ticks <= (double)INT64_MIN ? INT64_MIN : (int64_t)ticks;
    } else {
        qt_GetMovieTime(pointer, &time);
        qt_ConvertTimeScale(&time, scale);
    }
    if (record) *record = time;
    if (time.value > INT32_MAX) return INT32_MAX;
    if (time.value < INT32_MIN) return INT32_MIN;
    return (TimeValue)time.value;
}

/// A movie's time base is the movie; its flags say whether it loops.
void *qt_GetMovieTimeBase(qt_movie *movie) QT_SYMBOL(GetMovieTimeBase);
void *qt_GetMovieTimeBase(qt_movie *movie) { return movie_from(movie); }

uint32_t qt_GetTimeBaseFlags(qt_movie *base) QT_SYMBOL(GetTimeBaseFlags);
uint32_t qt_GetTimeBaseFlags(qt_movie *base) { return (base = movie_from(base)) && base->looping ? 1 : 0; }   // loopTimeBase

void qt_SetTimeBaseFlags(qt_movie *base, uint32_t flags) QT_SYMBOL(SetTimeBaseFlags);
void qt_SetTimeBaseFlags(qt_movie *base, uint32_t flags) { if ((base = movie_from(base))) base->looping = flags & 1; }

static void pict_short(uint8_t **out, uint16_t value) {
    uint16_t encoded = htons(value);
    memcpy(*out, &encoded, sizeof(encoded));
    *out += sizeof(encoded);
}

static void pict_long(uint8_t **out, uint32_t value) {
    movie_word(*out, value);
    *out += sizeof(value);
}

static void pict_rect(uint8_t **out, uint16_t width, uint16_t height) {
    pict_short(out, 0);
    pict_short(out, 0);
    pict_short(out, height);
    pict_short(out, width);
}

// A version 2 picture containing one DirectBitsRect with component rows.
static void **poster_picture(void *sample, int width, int height) {
    if (!sample || width <= 0 || width > 4095 || height <= 0 || height > INT16_MAX) return NULL;
    size_t stride = (size_t)width * 4, length = stride * height;
    void **(*new_handle)(long) = carbon("_NewHandle");
    if (!new_handle) return NULL;
    void *buffer = gst.sample_get_buffer(sample);
    GstMapInfo map;
    if (!buffer || !gst.buffer_map(buffer, &map, GST_MAP_READ)) return NULL;
    // Picture header, DirectBitsRect header and the end opcode.
    const size_t header_size = 40 + 2 + 50 + 8 + 8 + 2;
    size_t packed_length = 3 * ((size_t)width + ((size_t)width + 127) / 128);
    size_t row_length = stride < 8 ? stride : packed_length + (stride > 250 ? 2 : 1);
    size_t body = row_length * height;
    size_t total = header_size + body + (body & 1) + 2;
    void **picture = map.size >= length ? new_handle((long)total) : NULL;
    if (picture && *picture) {
        uint8_t *out = *picture;
        pict_short(&out, total <= UINT16_MAX ? (uint16_t)total : 0);
        pict_rect(&out, width, height);
        pict_short(&out, 0x0011);
        pict_short(&out, 0x02ff);
        pict_short(&out, 0x0c00);
        pict_short(&out, 0xfffe);
        pict_short(&out, 0);
        pict_long(&out, 72 << 16);
        pict_long(&out, 72 << 16);
        pict_rect(&out, width, height);
        pict_long(&out, 0);

        pict_short(&out, 0x009a);                 // DirectBitsRect
        pict_long(&out, 0x000000ff);             // baseAddr placeholder
        pict_short(&out, 0x8000 | (uint16_t)stride);
        pict_rect(&out, width, height);
        pict_short(&out, 0);                     // pmVersion
        pict_short(&out, 4);                     // PackBits by component
        pict_long(&out, 0);                      // packSize
        pict_long(&out, 72 << 16);
        pict_long(&out, 72 << 16);
        pict_short(&out, 16);                    // RGBDirect
        pict_short(&out, 32);                    // pixelSize
        pict_short(&out, 3);                     // cmpCount
        pict_short(&out, 8);                     // cmpSize
        pict_long(&out, 0);                      // planeBytes
        pict_long(&out, 0);                      // pmTable
        pict_long(&out, 0);                      // pmReserved
        pict_rect(&out, width, height);           // source
        pict_rect(&out, width, height);           // destination
        pict_short(&out, 0);                     // srcCopy
        for (int row = 0; row < height; row++) {
            const uint8_t *pixels = map.data + row * stride;
            if (stride < 8) {
                *out++ = 255;
                memcpy(out, pixels + 1, stride - 1);
                out += stride - 1;
                continue;
            }
            if (stride > 250) pict_short(&out, (uint16_t)packed_length);
            else *out++ = (uint8_t)packed_length;
            // Literal packets preserve all three components exactly.
            for (size_t component = 1; component <= 3; component++) {
                for (int column = 0; column < width;) {
                    int count = width - column < 128 ? width - column : 128;
                    *out++ = (uint8_t)(count - 1);
                    for (int index = 0; index < count; index++, column++) *out++ = pixels[4 * column + component];
                }
            }
        }
        if (body & 1) *out++ = 0;
        pict_short(&out, 0x00ff);
    }
    gst.buffer_unmap(buffer, &map);
    return picture;
}

void **qt_GetMoviePict(qt_movie *movie, TimeValue time) QT_SYMBOL(GetMoviePict);
void **qt_GetMoviePict(qt_movie *movie, TimeValue time) {
    if (!(movie = movie_from(movie)) || !movie->pipeline || time < 0) {
        set_movie_error(paramErr);
        return NULL;
    }
    // Seek a separate decoder so poster extraction preserves the movie's
    // playback position, pending sample and notifications.
    qt_movie *snapshot = NULL;
    const char *path = movie->content_path ? movie->content_path : movie->path;
    OSErr status = open_movie(&snapshot, path, false);
    if (status != noErr) {
        set_movie_error(status);
        return NULL;
    }
    void **picture = NULL;
    if (snapshot->sink) {
        int64_t position = movie_media_time(movie, (int64_t)time * 1000000000 / movie->scale);
        if (position == 0) {
            picture = poster_picture(snapshot->frame, snapshot->width, snapshot->height);
        } else {
            if (position < snapshot->duration && gst.seek_simple(snapshot->pipeline, GST_FORMAT_TIME,
                                                                  GST_SEEK_FLAG_FLUSH | GST_SEEK_FLAG_ACCURATE, position)) {
                void *sample = gst.try_pull_preroll(snapshot->sink, 2000000000ull);
                picture = poster_picture(sample, snapshot->width, snapshot->height);
                if (sample) gst.mini_object_unref(sample);
            }
        }
    }
    qt_DisposeMovie(snapshot);
    set_movie_error(picture ? noErr : invalidMovie);
    return picture;
}

void **qt_GetMoviePosterPict(qt_movie *movie) QT_SYMBOL(GetMoviePosterPict);
void **qt_GetMoviePosterPict(qt_movie *movie) {
    return qt_GetMoviePict(movie, qt_GetMoviePosterTime(movie));
}

/// Draws the latest frame into the movie's GWorld at its box.
static void draw(qt_movie *movie) {
    if (!movie->frame || !movie->port) return;
    void *(*get_pixmap)(void *) = (void *(*)(void *))carbon("_GetGWorldPixMap");
    PixMap **handle = get_pixmap ? get_pixmap(movie->port) : NULL;
    if (!handle || !*handle || !(*handle)->baseAddr) return;
    PixMap *pixmap = *handle;
    void *buffer = gst.sample_get_buffer(movie->frame);
    GstMapInfo map;
    if (!buffer || !gst.buffer_map(buffer, &map, GST_MAP_READ)) return;
    int width = movie->width, height = movie->height;
    long stride = width * 4;
    long rowBytes = pixmap->rowBytes & 0x3fff;
    Rect box = movie->box;
    int boxWidth = box.right - box.left, boxHeight = box.bottom - box.top;
    for (int y = box.top; boxWidth > 0 && boxHeight > 0 && y < box.bottom; y++) {
        if (y < pixmap->bounds.top || y >= pixmap->bounds.bottom) continue;
        int sy = (y - box.top) * height / boxHeight;
        const uint8_t *row = map.data + sy * stride;
        uint8_t *out = (uint8_t *)pixmap->baseAddr + (long)(y - pixmap->bounds.top) * rowBytes;
        for (int x = box.left; x < box.right; x++) {
            if (x < pixmap->bounds.left || x >= pixmap->bounds.right) continue;
            const uint8_t *pixel = row + ((x - box.left) * width / boxWidth) * 4;
            int column = x - pixmap->bounds.left;
            if (pixmap->pixelSize == 16) {
                uint16_t value = (uint16_t)((pixel[1] >> 3) << 10 | (pixel[2] >> 3) << 5 | pixel[3] >> 3);
                out[column * 2] = (uint8_t)(value >> 8);
                out[column * 2 + 1] = (uint8_t)value;
            } else {
                out[column * 4] = 0xff;
                out[column * 4 + 1] = pixel[1];
                out[column * 4 + 2] = pixel[2];
                out[column * 4 + 3] = pixel[3];
            }
        }
    }
    gst.buffer_unmap(buffer, &map);
    void *(*get_window)(void *) = (void *(*)(void *))carbon("_GetWindowFromPort");
    void (*flush)(void *, void *) = (void (*)(void *, void *))carbon("_QDFlushPortBuffer");
    if (flush && get_window && get_window(movie->port)) flush(movie->port, NULL);
}

/// Plays the movie on: its next frame drawn, its end noticed (and looped).
void qt_MoviesTask(qt_movie *movie, long milliseconds) {
    (void)milliseconds;
    if (!(movie = movie_from(movie)) || !movie->pipeline) return;
    if (movie->playing && movie->sink) {
        void *sample = gst.try_pull_sample(movie->sink, 0);
        if (sample) {
            if (movie->frame) gst.mini_object_unref(movie->frame);
            movie->frame = sample;
            movie->fresh = true;
        }
    }
    VisualContext *context = NULL;
    // QTKit can consume pixel buffers without activating a QuickDraw port.
    if (movie->fresh) {
        pthread_mutex_lock(&visual_context_lock);
        context = retain_cf(movie->visual_context);
        if (context) publish_visual_frame(context, movie);
        pthread_mutex_unlock(&visual_context_lock);
        if (context || movie->active) movie->fresh = false;
        if (!context && movie->active) draw(movie);
    }
    void *bus = gst.get_bus(movie->pipeline);
    void *message = bus ? gst.bus_pop_filtered(bus, GST_MESSAGE_EOS | GST_MESSAGE_ERROR) : NULL;
    if (bus) gst.object_unref(bus);
    int64_t position = 0;
    bool ended_edit = movie->playing && movie->media_start + movie->media_length < movie->media_duration &&
                      gst.query_position(movie->pipeline, GST_FORMAT_TIME, &position) &&
                      position >= movie->media_start + movie->media_length;
    if (message || ended_edit) {
        if (message) gst.mini_object_unref(message);
        if (movie->looping) seek_to(movie, 0);
        else {
            gst.set_state(movie->pipeline, GST_STATE_PAUSED);
            movie->done = true;
            if (movie->playing) {
                set_movie_playing(movie, false);
                did_movie_action(movie, 8, NULL);
            }
        }
    }
    if (context) {
        notify_visual_context(context, NULL);
        release_cf(context);
    }
}

Boolean qt_IsMovieDone(qt_movie *movie) QT_SYMBOL(IsMovieDone);
Boolean qt_IsMovieDone(qt_movie *movie) {
    if (!(movie = movie_from(movie))) return 1;
    if (!movie->pipeline) return 1;
    return movie->done;
}

void qt_UpdateMovie(qt_movie *movie) QT_SYMBOL(UpdateMovie);
void qt_UpdateMovie(qt_movie *movie) { if ((movie = movie_from(movie))) movie->fresh = movie->frame != NULL; }

// MARK: - Movie controllers driven by the client's own interface

qt_movie_controller *qt_NewMovieController(qt_movie *movie, const Rect *bounds, int32_t flags)
    QT_SYMBOL(NewMovieController);
qt_movie_controller *qt_NewMovieController(qt_movie *movie, const Rect *bounds, int32_t flags) {
    if (!(movie = movie_from(movie))) {
        set_movie_error(invalidMovie);
        return NULL;
    }
    if (!(flags & 8)) {   // mcNotVisible
        set_movie_error(unimpErr);
        return NULL;
    }
    qt_movie_controller *controller = calloc(1, sizeof(*controller));
    if (!controller) {
        set_movie_error(memFullErr);
        return NULL;
    }
    controller->magic = QT_CONTROLLER_MAGIC;
    controller->movie = movie;
    controller->bounds = bounds ? *bounds : movie->box;
    controller->next = movie->controllers;
    movie->controllers = controller;
    set_movie_error(noErr);
    return controller;
}

void qt_DisposeMovieController(qt_movie_controller *controller) QT_SYMBOL(DisposeMovieController);
void qt_DisposeMovieController(qt_movie_controller *controller) {
    if (!controller || controller->magic != QT_CONTROLLER_MAGIC) return;
    if (controller->movie) {
        qt_movie_controller **entry = &controller->movie->controllers;
        while (*entry && *entry != controller) entry = &(*entry)->next;
        if (*entry) *entry = controller->next;
    }
    free(controller->filters);
    controller->magic = 0;
    if (!controller->pending_callbacks) free(controller);
}

OSStatus qt_MCMovieChanged(qt_movie_controller *controller, qt_movie *movie) QT_SYMBOL(MCMovieChanged);
OSStatus qt_MCMovieChanged(qt_movie_controller *controller, qt_movie *movie) {
    if (!controller || controller->magic != QT_CONTROLLER_MAGIC) return paramErr;
    if (!(movie = movie_from(movie)) || movie != controller->movie) return invalidMovie;
    qt_UpdateMovie(movie);
    return noErr;
}

OSStatus qt_MCGetControllerBoundsRect(qt_movie_controller *controller, Rect *bounds) QT_SYMBOL(MCGetControllerBoundsRect);
OSStatus qt_MCGetControllerBoundsRect(qt_movie_controller *controller, Rect *bounds) {
    if (!controller || controller->magic != QT_CONTROLLER_MAGIC || !bounds) return paramErr;
    *bounds = controller->bounds;
    return noErr;
}

OSStatus qt_MCSetControllerBoundsRect(qt_movie_controller *controller, const Rect *bounds) QT_SYMBOL(MCSetControllerBoundsRect);
OSStatus qt_MCSetControllerBoundsRect(qt_movie_controller *controller, const Rect *bounds) {
    if (!controller || controller->magic != QT_CONTROLLER_MAGIC || !bounds) return paramErr;
    controller->bounds = *bounds;
    return noErr;
}

OSStatus qt_MCSetViewTranslationCallback(qt_movie_controller *controller, const void *callback, void *context)
    QT_SYMBOL(MCSetViewTranslationCallback);
OSStatus qt_MCSetViewTranslationCallback(qt_movie_controller *controller, const void *callback, void *context) {
    (void)context;
    if (!controller || controller->magic != QT_CONTROLLER_MAGIC) return paramErr;
    // Hidden controllers leave hit testing and coordinate conversion to the client.
    return callback ? unimpErr : noErr;
}

OSStatus qt_MCSetClip(qt_movie_controller *controller, const void *clip, const void *movie_clip) QT_SYMBOL(MCSetClip);
OSStatus qt_MCSetClip(qt_movie_controller *controller, const void *clip, const void *movie_clip) {
    if (!controller || controller->magic != QT_CONTROLLER_MAGIC) return paramErr;
    // The default leaves clipping to the drawing port.
    return clip || movie_clip ? unimpErr : noErr;
}

OSStatus qt_MCDoAction(qt_movie_controller *controller, int16_t action, void *parameter) QT_SYMBOL(MCDoAction);
OSStatus qt_MCDoAction(qt_movie_controller *controller, int16_t action, void *parameter) {
    if (!controller || controller->magic != QT_CONTROLLER_MAGIC) return paramErr;
    qt_movie *movie = controller->movie;
    if (!movie) return invalidMovie;
    switch (action) {
        case 95:  // mcActionAddActionFilter
        case 96: { // mcActionRemoveActionFilter
            if (!parameter) return paramErr;
            ActionFilter filter;
            memcpy(&filter, parameter, sizeof(filter));
            if (filter.version || !filter.callback) return paramErr;
            if (action == 95) {
                ActionFilter *filters = realloc(controller->filters, (controller->filter_count + 1) * sizeof(filter));
                if (!filters) return memFullErr;
                controller->filters = filters;
                filters[controller->filter_count++] = filter;
                return noErr;
            }
            for (size_t i = 0; i < controller->filter_count; i++) {
                ActionFilter *entry = &controller->filters[i];
                if (entry->callback != filter.callback || entry->context != filter.context ||
                    entry->flags != filter.flags) continue;
                controller->filter_count--;
                memmove(entry, entry + 1, (controller->filter_count - i) * sizeof(filter));
                return noErr;
            }
            return paramErr;
        }
        case 1:   // mcActionIdle
            qt_MoviesTask(movie, 0);
            return noErr;
        case 8: { // mcActionPlay
            int32_t rate = (int32_t)(intptr_t)parameter;
            if (rate == 0) qt_StopMovie(movie);
            else if (rate == (int32_t)FIXED_ONE) qt_StartMovie(movie);
            else return unimpErr;
            return noErr;
        }
        case 12: { // mcActionGoToTime
            if (!parameter) return paramErr;
            TimeRecord time;
            memcpy(&time, parameter, sizeof(time));
            if (time.scale <= 0) return paramErr;
            qt_ConvertTimeScale(&time, movie->scale);
            if (time.value >= INT32_MIN && time.value <= INT32_MAX) {
                qt_SetMovieTimeValue(movie, (TimeValue)time.value);
                return noErr;
            }
            return paramErr;
        }
        case 14: // mcActionSetVolume
            qt_SetMovieVolume(movie, (int16_t)(intptr_t)parameter);
            return noErr;
        case 15: // mcActionGetVolume
            if (!parameter) return paramErr;
            *(int16_t *)parameter = qt_GetMovieVolume(movie);
            return noErr;
        case 21: // mcActionSetLooping
            movie->looping = parameter != NULL;
            return noErr;
        case 22: // mcActionGetLooping
            if (!parameter) return paramErr;
            *(Boolean *)parameter = movie->looping;
            return noErr;
        default:
            return unimpErr;
    }
}

OSStatus qt_MCIdle(qt_movie_controller *controller) QT_SYMBOL(MCIdle);
OSStatus qt_MCIdle(qt_movie_controller *controller) {
    return qt_MCDoAction(controller, 1, NULL);
}

// MARK: - Graphics importers

#define CORE_GRAPHICS "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics"

typedef struct {
    uint32_t type, subtype, manufacturer, flags, flags_mask;
} ComponentDescription;

enum {
    graphics_importer = 0x67726970, graphics_exporter = 0x67726578,
    jpeg_codec = 0x4a504547, png_codec = 0x504e4766, gif_codec = 0x47494666,
    invalid_component = -3000,
};

static const struct {
    ComponentDescription component;
    const char *image_type;
} image_components[] = {
    {{ .type = graphics_importer, .subtype = jpeg_codec }, "public.jpeg"},
    {{ .type = graphics_importer, .subtype = png_codec }, "public.png"},
    {{ .type = graphics_importer, .subtype = gif_codec }, "com.compuserve.gif"},
    {{ .type = graphics_exporter, .subtype = jpeg_codec }, "public.jpeg"},
};

enum { handle_data_ref = 0x686e646c, file_type_extension = 0x66747970 };
static const ComponentDescription handle_data_handler = { .type = 0x6468616e, .subtype = handle_data_ref };

typedef struct {
    const uint8_t *const *handle;
    OSType file_type;
} HandleDataReference;

typedef struct GraphicsInstance {
    const ComponentDescription *component;
    HandleDataReference reference;
    uint16_t orientation;
    void *import_exif;
    uint8_t *export_exif;
    size_t export_exif_length;
    bool exif_enabled;
    char *output_path;
    void **output_handle;
    double quality;
    void *image;
    void *port;
    Rect destination;
    MatrixRecord matrix;
    bool has_destination, has_matrix;
    struct GraphicsInstance *next;
} GraphicsInstance;

static pthread_mutex_t graphics_instances_lock = PTHREAD_MUTEX_INITIALIZER;
static GraphicsInstance *graphics_instances;

static void *graphics(const char *name) { return lookup_symbol ? lookup_symbol(CORE_GRAPHICS, name) : NULL; }

static void release_image(void *image) {
    void (*release)(void *) = (void (*)(void *))graphics("_CGImageRelease");
    if (image && release) release(image);
}

static bool registered_graphics_component(const void *component) {
    for (size_t i = 0; i < sizeof image_components / sizeof image_components[0]; i++) {
        if (component == &image_components[i].component) return true;
    }
    return false;
}

__attribute__((visibility("default")))
void *perry_quicktime_find_graphics_component(const void *previous, const ComponentDescription *query) {
    if (!query || query->manufacturer || (query->flags & query->flags_mask)) return NULL;
    bool after_previous = !previous;
    for (size_t i = 0; i < sizeof image_components / sizeof image_components[0]; i++) {
        const ComponentDescription *candidate = &image_components[i].component;
        if (after_previous && candidate->type == query->type &&
            (!query->subtype || candidate->subtype == query->subtype)) return (void *)candidate;
        if (candidate == previous) after_previous = true;
    }
    return NULL;
}

__attribute__((visibility("default")))
int32_t perry_quicktime_open_graphics_component(const void *component, void **instance) {
    if (!registered_graphics_component(component) && component != &handle_data_handler) return invalid_component;
    if (!instance) return paramErr;
    *instance = NULL;
    GraphicsInstance *importer = calloc(1, sizeof(*importer));
    if (!importer) return memFullErr;
    pthread_mutex_lock(&graphics_instances_lock);
    importer->component = component;
    importer->quality = 0.8;
    importer->next = graphics_instances;
    graphics_instances = importer;
    pthread_mutex_unlock(&graphics_instances_lock);
    *instance = importer;
    return noErr;
}

__attribute__((visibility("default")))
void *perry_quicktime_graphics_component(const void *instance) {
    if (registered_graphics_component(instance)) return (void *)instance;
    const ComponentDescription *component = NULL;
    pthread_mutex_lock(&graphics_instances_lock);
    for (GraphicsInstance *item = graphics_instances; item; item = item->next) {
        if (item == instance) {
            component = item->component;
            break;
        }
    }
    pthread_mutex_unlock(&graphics_instances_lock);
    return (void *)component;
}

__attribute__((visibility("default")))
int32_t perry_quicktime_close_graphics_component(const void *instance) {
    pthread_mutex_lock(&graphics_instances_lock);
    GraphicsInstance **link = &graphics_instances;
    while (*link && *link != instance) link = &(*link)->next;
    GraphicsInstance *importer = *link;
    if (importer) *link = importer->next;
    pthread_mutex_unlock(&graphics_instances_lock);
    if (!importer) return invalid_component;
    release_image(importer->image);
    release_cf(importer->import_exif);
    free(importer->export_exif);
    free(importer->output_path);
    free(importer);
    return noErr;
}

static long handle_size(const void *handle) {
    long (*size)(const void *) = lookup_symbol ?
        (long (*)(const void *))lookup_symbol(CORE_SERVICES, "_GetHandleSize") : NULL;
    return handle && size ? size(handle) : 0;
}

// MARK: - QuickTime atom containers

// An atom is an offset into a relocatable Handle. The root follows the
// container prefix. Atom header words and the child count are big-endian.
typedef uint8_t **AtomContainer;
enum { atom_root = 12, atom_header = 20 };

static int child_count(const uint8_t *atom) { return atom[14] * 256 + atom[15]; }

static uint8_t *atom_at(AtomContainer container, long offset) {
    long size = handle_size(container);
    if (!offset) offset = atom_root;
    if (!container || !*container || offset < atom_root || offset > size - atom_header) return NULL;
    uint8_t *atom = *container + offset;
    uint32_t length = read_movie_word(atom);
    return length >= atom_header && length <= size - offset ? atom : NULL;
}

OSErr qt_QTNewAtomContainer(AtomContainer *out) QT_SYMBOL(QTNewAtomContainer);
OSErr qt_QTNewAtomContainer(AtomContainer *out) {
    if (!out) return paramErr;
    AtomContainer (*allocate)(long) = lookup_symbol(CORE_SERVICES, "_NewHandleClear");
    if (!allocate) return unimpErr;
    *out = allocate(atom_root + atom_header);
    if (!*out) return memFullErr;
    uint8_t *root = **out + atom_root;
    movie_word(root, atom_header);
    memcpy(root + 4, "sean", 4);
    movie_word(root + 8, 1);
    return noErr;
}

OSErr qt_QTDisposeAtomContainer(AtomContainer container) QT_SYMBOL(QTDisposeAtomContainer);
OSErr qt_QTDisposeAtomContainer(AtomContainer container) {
    void (*dispose)(void *) = lookup_symbol(CORE_SERVICES, "_DisposeHandle");
    if (!dispose || !container) return paramErr;
    dispose(container);
    return noErr;
}

// Return the child matching a one-based index or ID. With neither
// specified, walk all children to count those of the requested type.
static long atom_child(AtomContainer container, long parent, OSType type, long id, int index, int *matches, long *foundID) {
    *matches = 0;
    uint8_t *atom = atom_at(container, parent);
    if (!atom) return 0;
    uint32_t size = read_movie_word(atom), offset = atom_header;
    for (int n = 0; n < child_count(atom); n++) {
        if (size - offset < atom_header) return 0;
        uint8_t *child = atom + offset;
        uint32_t length = read_movie_word(child);
        if (length < atom_header || length > size - offset) return 0;
        if (read_movie_word(child + 4) == type) {
            ++*matches;
            uint32_t identifier = read_movie_word(child + 8);
            if ((id && identifier == (uint32_t)id) || *matches == index) {
                if (foundID) *foundID = identifier;
                return child - *container;
            }
        }
        offset += length;
    }
    return 0;
}

int16_t qt_QTCountChildrenOfType(AtomContainer, long, OSType) QT_SYMBOL(QTCountChildrenOfType);
int16_t qt_QTCountChildrenOfType(AtomContainer container, long parent, OSType type) {
    int count;
    atom_child(container, parent, type, 0, 0, &count, NULL);
    return count;
}

long qt_QTFindChildByID(AtomContainer, long, OSType, long, int16_t *) QT_SYMBOL(QTFindChildByID);
long qt_QTFindChildByID(AtomContainer container, long parent, OSType type, long id, int16_t *index) {
    int count;
    long offset = atom_child(container, parent, type, id, 0, &count, NULL);
    if (index) *index = offset ? count : 0;
    return offset;
}

long qt_QTFindChildByIndex(AtomContainer, long, OSType, int16_t, long *) QT_SYMBOL(QTFindChildByIndex);
long qt_QTFindChildByIndex(AtomContainer container, long parent, OSType type, int16_t index, long *id) {
    int count;
    return atom_child(container, parent, type, 0, index, &count, id);
}

OSErr qt_QTInsertChild(AtomContainer, long, OSType, long, int16_t, long, const void *, long *) QT_SYMBOL(QTInsertChild);
OSErr qt_QTInsertChild(AtomContainer container, long parent, OSType type, long id, int16_t index,
                       long size, const void *data, long *out) {
    if (out) *out = 0;
    uint8_t *atom = atom_at(container, parent);
    if (!atom || size < 0 || (size && !data) || index < 0) return paramErr;
    long total = handle_size(container);
    if (total > INT32_MAX - atom_header || size > INT32_MAX - atom_header - total) return memFullErr;
    int children = child_count(atom);
    if (children == UINT16_MAX || (!children && read_movie_word(atom) != atom_header)) return paramErr;
    if (!parent) parent = atom_root;
    long offset = parent + read_movie_word(atom);
    if (index) {
        int matches;
        long found = atom_child(container, parent, type, 0, index, &matches, NULL);
        if (found) offset = found;
        else if (index != matches + 1) return paramErr;
    }
    if (id && qt_QTFindChildByID(container, parent, type, id, NULL)) return paramErr;
    if (!id) {
        id = 1;
        while (qt_QTFindChildByID(container, parent, type, id, NULL)) ++id;
    }
    void (*resize)(void *, long) = lookup_symbol(CORE_SERVICES, "_SetHandleSize");
    if (!resize) return unimpErr;
    long extra = atom_header + size;
    uint8_t *copy = calloc(1, total + extra);
    if (!copy) return memFullErr;
    memcpy(copy, *container, offset);
    memcpy(copy + offset + extra, *container + offset, total - offset);
    // Only the ancestors of the insertion grow.
    long at = atom_root;
    while (at <= parent) {
        uint8_t *ancestor = atom_at(container, at);
        if (!ancestor) { free(copy); return paramErr; }
        long length = read_movie_word(ancestor);
        if (at + length > parent) {
            movie_word(copy + at, length + extra);
            if (at == parent) break;
            if (!child_count(ancestor)) { free(copy); return paramErr; }
            at += atom_header;
        } else at += length;
    }
    if (at != parent) { free(copy); return paramErr; }
    copy[parent + 14] = (children + 1) >> 8;
    copy[parent + 15] = children + 1;
    movie_word(copy + offset, extra);
    movie_word(copy + offset + 4, type);
    movie_word(copy + offset + 8, id);
    if (size) memcpy(copy + offset + atom_header, data, size);
    resize(container, total + extra);
    if (handle_size(container) != total + extra) { free(copy); return memFullErr; }
    memcpy(*container, copy, total + extra);
    free(copy);
    if (out) *out = offset;
    return noErr;
}

OSErr qt_QTGetAtomDataPtr(AtomContainer, long, long *, void **) QT_SYMBOL(QTGetAtomDataPtr);
OSErr qt_QTGetAtomDataPtr(AtomContainer container, long offset, long *size, void **data) {
    uint8_t *atom = atom_at(container, offset);
    if (!atom || child_count(atom) || !data) return paramErr;
    if (size) *size = read_movie_word(atom) - atom_header;
    *data = atom + atom_header;
    return noErr;
}

OSErr qt_QTCopyAtomDataToPtr(AtomContainer, long, Boolean, long, void *, long *) QT_SYMBOL(QTCopyAtomDataToPtr);
OSErr qt_QTCopyAtomDataToPtr(AtomContainer container, long offset, Boolean allowSmaller, long size, void *data, long *actual) {
    long length;
    void *source;
    OSErr error = qt_QTGetAtomDataPtr(container, offset, &length, &source);
    if (error) return error;
    if (actual) *actual = length;
    if (length > size || (!allowSmaller && length != size) || (!data && length)) return paramErr;
    if (length) memcpy(data, source, length);
    return noErr;
}

static int32_t set_import_image(GraphicsInstance *importer, void *image) {
    if (!image) return noCodecErr;
    release_image(importer->image);
    importer->image = image;
    return noErr;
}

static uint16_t source_orientation(void *source) {
    void *(*properties)(void *, size_t, void *) =
        (void *(*)(void *, size_t, void *))graphics("_CGImageSourceCopyPropertiesAtIndex");
    void *(*string)(void *, const char *, uint32_t) =
        (void *(*)(void *, const char *, uint32_t))foundation("_CFStringCreateWithCString");
    const void *(*get_value)(const void *, const void *) =
        (const void *(*)(const void *, const void *))foundation("_CFDictionaryGetValue");
    bool (*get_number)(const void *, long, void *) =
        (bool (*)(const void *, long, void *))foundation("_CFNumberGetValue");
    void (*release)(void *) = (void (*)(void *))foundation("_CFRelease");
    if (!properties || !string || !get_value || !get_number || !release) return 0;

    void *values = properties(source, 0, NULL);
    void *key = values ? string(NULL, "Orientation", 0x08000100) : NULL;
    const void *number = key ? get_value(values, key) : NULL;
    int32_t orientation = 0;
    if (number && !get_number(number, 3, &orientation)) orientation = 0; // kCFNumberSInt32Type
    if (key) release(key);
    if (values) release(values);
    return orientation >= 1 && orientation <= 8 ? (uint16_t)orientation : 0;
}

/// A caller can name an importer first or let the source select it.
static int32_t import_provider(void *provider, GraphicsInstance *importer, void **instance) {
    void *(*create_source)(void *, void *) = (void *(*)(void *, void *))graphics("_CGImageSourceCreateWithDataProvider");
    void *(*create_image)(void *, size_t, void *) = (void *(*)(void *, size_t, void *))graphics("_CGImageSourceCreateImageAtIndex");
    void *(*get_type)(void *) = (void *(*)(void *))graphics("_CGImageSourceGetType");
    bool (*copy_type)(void *, char *, size_t, uint32_t) =
        (bool (*)(void *, char *, size_t, uint32_t))foundation("_CFStringGetCString");
    void (*release)(void *) = (void (*)(void *))graphics("_CGDataProviderRelease");
    void (*cf_release)(void *) = (void (*)(void *))foundation("_CFRelease");
    if (!provider || !release) return noCodecErr;
    void *source = create_source && create_image && get_type && copy_type && cf_release ? create_source(provider, NULL) : NULL;
    release(provider);
    if (!source) return noCodecErr;

    const ComponentDescription *component = NULL;
    char image_type[64];
    void *type = get_type(source);
    if (type && copy_type(type, image_type, sizeof image_type, 0x08000100)) {
        for (size_t i = 0; i < sizeof image_components / sizeof image_components[0]; i++) {
            if (image_components[i].component.type == graphics_importer &&
                strcmp(image_components[i].image_type, image_type) == 0) {
                component = &image_components[i].component;
                break;
            }
        }
    }
    void *image = component && (!importer || importer->component == component) ? create_image(source, 0, NULL) : NULL;
    if (!image) {
        cf_release(source);
        return component ? noCodecErr : cantFindHandler;
    }
    if (!importer) {
        int32_t result = perry_quicktime_open_graphics_component(component, instance);
        if (result != noErr) {
            release_image(image);
            cf_release(source);
            return result;
        }
        importer = *instance;
    }
    void *(*copy_exif)(void *) = (void *(*)(void *))graphics("_PerryCGImageSourceCopyJPEGExif");
    release_cf(importer->import_exif);
    importer->import_exif = copy_exif ? copy_exif(source) : NULL;
    importer->orientation = source_orientation(source);
    cf_release(source);
    return set_import_image(importer, image);
}

static int32_t import_file_at_path(const char *path, GraphicsInstance *importer, void **instance) {
    void *(*provider)(const char *) = (void *(*)(const char *))graphics("_CGDataProviderCreateWithFilename");
    void *data = provider ? provider(path) : NULL;
    return data ? import_provider(data, importer, instance) : fnfErr;
}

OSStatus qt_GraphicsImportSetDataFile(GraphicsInstance *importer, const FSSpec *spec) QT_SYMBOL(GraphicsImportSetDataFile);
OSStatus qt_GraphicsImportSetDataFile(GraphicsInstance *importer, const FSSpec *spec) {
    if (!importer || !spec) return paramErr;
    char path[PATH_MAX];
    if (!path_from_file_spec(spec, path)) return fnfErr;
    return import_file_at_path(path, importer, NULL);
}

static int32_t import_alias(const void *alias, void **instance) {
    char path[PATH_MAX];
    if (!path_from_alias(alias, path)) return fnfErr;
    return import_file_at_path(path, NULL, instance);
}

OSErr qt_GetGraphicsImporterForFile(const FSSpec *spec, void **instance) QT_SYMBOL(GetGraphicsImporterForFile);
OSErr qt_GetGraphicsImporterForFile(const FSSpec *spec, void **instance) {
    if (!instance) return paramErr;
    *instance = NULL;
    char path[PATH_MAX];
    if (!path_from_file_spec(spec, path)) return fnfErr;
    return (OSErr)import_file_at_path(path, NULL, instance);
}

static int32_t import_handle(const uint8_t *const *handle, GraphicsInstance *importer, void **instance) {
    long length = handle_size(handle);
    if (length <= 0 || !*handle) return cantFindHandler;
    typedef void *(*Provider)(void *, const void *, size_t, void (*)(void *, const void *, size_t));
    Provider provider = (Provider)graphics("_CGDataProviderCreateWithData");
    return import_provider(provider ? provider(NULL, *handle, (size_t)length, NULL) : NULL, importer, instance);
}

OSStatus qt_GraphicsImportSetDataHandle(GraphicsInstance *importer, const uint8_t *const *handle) QT_SYMBOL(GraphicsImportSetDataHandle);
OSStatus qt_GraphicsImportSetDataHandle(GraphicsInstance *importer, const uint8_t *const *handle) {
    if (!importer || !handle) return paramErr;
    return import_handle(handle, importer, NULL);
}

// A Handle data reference owns the reference record, not the image bytes
// named by it. The caller may dispose of the outer handle after opening it.
OSErr qt_OpenADataHandler(const void *const *data, OSType type, const void *anchor, OSType anchor_type,
                         void *time_base, long flags, void **handler) QT_SYMBOL(OpenADataHandler);
OSErr qt_OpenADataHandler(const void *const *data, OSType type, const void *anchor, OSType anchor_type,
                         void *time_base, long flags, void **handler) {
    (void)anchor; (void)anchor_type; (void)time_base; (void)flags;
    if (!handler) return paramErr;
    *handler = NULL;
    if (type != handle_data_ref) return cantFindHandler;
    long length = handle_size(data);
    if (length < (long)sizeof(void *) || !*data) return paramErr;
    int32_t result = perry_quicktime_open_graphics_component(&handle_data_handler, handler);
    if (result != noErr) return (OSErr)result;
    GraphicsInstance *instance = *handler;
    size_t length_to_copy = length >= (long)sizeof(instance->reference) ? sizeof(instance->reference) : sizeof(void *);
    memcpy(&instance->reference, *data, length_to_copy);
    return noErr;
}

OSStatus qt_DataHSetDataRefExtension(GraphicsInstance *handler, const void *const *extension, OSType type)
    QT_SYMBOL(DataHSetDataRefExtension);
OSStatus qt_DataHSetDataRefExtension(GraphicsInstance *handler, const void *const *extension, OSType type) {
    if (!handler || handler->component != &handle_data_handler) return paramErr;
    if (type != file_type_extension) return unimpErr;
    if (handle_size(extension) != sizeof(OSType) || !*extension) return paramErr;
    memcpy(&handler->reference.file_type, *extension, sizeof(OSType));
    return noErr;
}

OSStatus qt_DataHGetDataRef(GraphicsInstance *handler, void ***result) QT_SYMBOL(DataHGetDataRef);
OSStatus qt_DataHGetDataRef(GraphicsInstance *handler, void ***result) {
    if (!result) return paramErr;
    *result = NULL;
    if (!handler || handler->component != &handle_data_handler) return paramErr;
    void **(*make_handle)(size_t) = lookup_symbol ?
        (void **(*)(size_t))lookup_symbol(CORE_SERVICES, "_NewHandle") : NULL;
    void **handle = make_handle ? make_handle(sizeof(handler->reference)) : NULL;
    if (!handle) return memFullErr;
    memcpy(*handle, &handler->reference, sizeof(handler->reference));
    *result = handle;
    return noErr;
}

OSErr qt_GetGraphicsImporterForDataRef(const void *const *data, OSType type, void **instance)
    QT_SYMBOL(GetGraphicsImporterForDataRef);
OSErr qt_GetGraphicsImporterForDataRef(const void *const *data, OSType type, void **instance) {
    if (!instance) return paramErr;
    *instance = NULL;
    if (!data || !*data) return cantFindHandler;
    if (type == ALIAS_DATA_REF) return (OSErr)import_alias(data, instance);
    if (type != handle_data_ref || handle_size(data) < (long)sizeof(void *)) return cantFindHandler;
    const uint8_t *const *handle;
    memcpy(&handle, *data, sizeof handle);
    return (OSErr)import_handle(handle, NULL, instance);
}

OSErr qt_CanQuickTimeOpenDataRef(const void *const *data, OSType type, Boolean *can_import_image,
                                 Boolean *can_open_movie, Boolean *prefer_image, uint32_t flags)
    QT_SYMBOL(CanQuickTimeOpenDataRef);
OSErr qt_CanQuickTimeOpenDataRef(const void *const *data, OSType type, Boolean *can_import_image,
                                 Boolean *can_open_movie, Boolean *prefer_image, uint32_t flags) {
    (void)flags;
    if (can_import_image) *can_import_image = 0;
    if (can_open_movie) *can_open_movie = 0;
    if (prefer_image) *prefer_image = 0;
    if (!data || !*data) return paramErr;
    bool image_supported = false, movie_supported = false;
    if (can_import_image || prefer_image) {
        void *importer = NULL;
        image_supported = qt_GetGraphicsImporterForDataRef(data, type, &importer) == noErr;
        if (importer) perry_quicktime_close_graphics_component(importer);
    }
    if (can_open_movie || prefer_image) {
        qt_movie *movie = NULL;
        OSErr status = qt_NewMovieFromDataRef(&movie, 0, NULL, data, type);
        if (status == memFullErr) return status;
        movie_supported = status == noErr;
        if (movie) qt_DisposeMovie(movie);
    }
    if (can_import_image) *can_import_image = image_supported;
    if (can_open_movie) *can_open_movie = movie_supported;
    if (prefer_image) *prefer_image = image_supported && !movie_supported;
    return noErr;
}

OSStatus qt_GraphicsImportGetNaturalBounds(GraphicsInstance *importer, Rect *bounds) QT_SYMBOL(GraphicsImportGetNaturalBounds);
OSStatus qt_GraphicsImportGetNaturalBounds(GraphicsInstance *importer, Rect *bounds) {
    if (!importer || !importer->image || !bounds) return paramErr;
    size_t (*width)(void *) = (size_t (*)(void *))graphics("_CGImageGetWidth");
    size_t (*height)(void *) = (size_t (*)(void *))graphics("_CGImageGetHeight");
    if (!width || !height) return noCodecErr;
    size_t w = width(importer->image), h = height(importer->image);
    if (!w || !h || w > INT16_MAX || h > INT16_MAX) return paramErr;
    *bounds = (Rect){ .bottom = (int16_t)h, .right = (int16_t)w };
    return noErr;
}

OSStatus qt_GraphicsImportSetBoundsRect(GraphicsInstance *importer, const Rect *bounds) QT_SYMBOL(GraphicsImportSetBoundsRect);
OSStatus qt_GraphicsImportSetBoundsRect(GraphicsInstance *importer, const Rect *bounds) {
    if (!importer) return paramErr;
    importer->has_matrix = false;
    importer->has_destination = bounds != NULL;
    if (bounds) importer->destination = *bounds;
    return noErr;
}

OSStatus qt_GraphicsImportSetMatrix(GraphicsInstance *importer, const MatrixRecord *matrix)
    QT_SYMBOL(GraphicsImportSetMatrix);
OSStatus qt_GraphicsImportSetMatrix(GraphicsInstance *importer, const MatrixRecord *matrix) {
    if (!importer || !matrix) return paramErr;
    if (matrix->m[0][2] || matrix->m[1][2] || matrix->m[2][2] != (1 << 30)) return unimpErr;
    importer->matrix = *matrix;
    importer->has_matrix = true;
    importer->has_destination = false;
    return noErr;
}

typedef struct { double left, top, right, bottom; } ImageExtent;

static OSStatus graphics_import_extent(GraphicsInstance *importer, ImageExtent *extent) {
    if (importer->has_destination) {
        Rect destination = importer->destination;
        *extent = (ImageExtent){destination.left, destination.top, destination.right, destination.bottom};
        return noErr;
    }
    Rect natural;
    OSStatus result = qt_GraphicsImportGetNaturalBounds(importer, &natural);
    if (result != noErr) return result;
    if (!importer->has_matrix) {
        *extent = (ImageExtent){natural.left, natural.top, natural.right, natural.bottom};
        return noErr;
    }

    const int32_t (*m)[3] = importer->matrix.m;
    double tx = m[2][0] / 65536.0, ty = m[2][1] / 65536.0;
    double ax = m[0][0] / 65536.0 * natural.right, bx = m[1][0] / 65536.0 * natural.bottom;
    double ay = m[0][1] / 65536.0 * natural.right, by = m[1][1] / 65536.0 * natural.bottom;
    *extent = (ImageExtent){tx + fmin(0, ax) + fmin(0, bx), ty + fmin(0, ay) + fmin(0, by),
                            tx + fmax(0, ax) + fmax(0, bx), ty + fmax(0, ay) + fmax(0, by)};
    return noErr;
}

OSStatus qt_GraphicsImportGetBoundsRect(GraphicsInstance *importer, Rect *bounds)
    QT_SYMBOL(GraphicsImportGetBoundsRect);
OSStatus qt_GraphicsImportGetBoundsRect(GraphicsInstance *importer, Rect *bounds) {
    if (!importer || !bounds) return paramErr;
    ImageExtent extent;
    OSStatus result = graphics_import_extent(importer, &extent);
    if (result != noErr) return result;
    double left = floor(extent.left), top = floor(extent.top);
    double right = ceil(extent.right), bottom = ceil(extent.bottom);
    if (left < INT16_MIN || top < INT16_MIN || right > INT16_MAX || bottom > INT16_MAX) return paramErr;
    *bounds = (Rect){top, left, bottom, right};
    return noErr;
}

OSStatus qt_GraphicsImportSetGWorld(GraphicsInstance *importer, void *port, void *device) QT_SYMBOL(GraphicsImportSetGWorld);
OSStatus qt_GraphicsImportSetGWorld(GraphicsInstance *importer, void *port, void *device) {
    (void)device;
    if (!importer) return paramErr;
    importer->port = port;
    return noErr;
}

OSStatus qt_GraphicsImportSetFlags(GraphicsInstance *importer, long flags) QT_SYMBOL(GraphicsImportSetFlags);
OSStatus qt_GraphicsImportSetFlags(GraphicsInstance *importer, long flags) {
    (void)flags;
    return importer ? noErr : paramErr;
}

OSStatus qt_GraphicsImportSetQuality(GraphicsInstance *importer, uint32_t quality) QT_SYMBOL(GraphicsImportSetQuality);
OSStatus qt_GraphicsImportSetQuality(GraphicsInstance *importer, uint32_t quality) {
    (void)quality;
    return importer ? noErr : paramErr;
}

OSStatus qt_GraphicsImportGetColorSyncProfile(GraphicsInstance *importer, void **profile) QT_SYMBOL(GraphicsImportGetColorSyncProfile);
OSStatus qt_GraphicsImportGetColorSyncProfile(GraphicsInstance *importer, void **profile) {
    if (!importer || !profile) return paramErr;
    *profile = NULL;
    return unimpErr; // Embedded profiles are not exposed by this importer.
}

// QuickTime callers allocate this destination before asking an importer to
// append metadata. JPEG pixels can be decoded even when no metadata is available.
typedef struct MovieUserDataItem {
    struct MovieUserDataItem *next;
    OSType type;
    size_t length;
    uint8_t bytes[];
} MovieUserDataItem;

struct MovieUserData { MovieUserDataItem *first; };

static bool resize_handle(void **handle, size_t length) {
    void (*resize)(void *, size_t) = lookup_symbol ?
        (void (*)(void *, size_t))lookup_symbol(CORE_SERVICES, "_SetHandleSize") : NULL;
    if (!resize || !handle || length > LONG_MAX) return false;
    resize(handle, length);
    return handle_size(handle) == (long)length;
}

OSErr qt_NewUserData(MovieUserData **result) QT_SYMBOL(NewUserData);
OSErr qt_NewUserData(MovieUserData **result) {
    if (!result) return paramErr;
    *result = calloc(1, sizeof(**result));
    return *result ? noErr : memFullErr;
}

OSErr qt_DisposeUserData(MovieUserData *data) QT_SYMBOL(DisposeUserData);
OSErr qt_DisposeUserData(MovieUserData *data) {
    if (!data) return paramErr;
    while (data->first) {
        MovieUserDataItem *item = data->first;
        data->first = item->next;
        free(item);
    }
    free(data);
    return noErr;
}

// These lists are owned by the movie or track that supplies them.
MovieUserData *qt_GetMovieUserData(qt_movie *movie) QT_SYMBOL(GetMovieUserData);
MovieUserData *qt_GetMovieUserData(qt_movie *movie) {
    if (!(movie = movie_from(movie))) return NULL;
    if (!movie->user_data) qt_NewUserData(&movie->user_data);
    return movie->user_data;
}

MovieUserData *qt_GetTrackUserData(MovieTrack *track) QT_SYMBOL(GetTrackUserData);
MovieUserData *qt_GetTrackUserData(MovieTrack *track) {
    if (!(track = track_from(track))) return NULL;
    if (!track->user_data) qt_NewUserData(&track->user_data);
    return track->user_data;
}

static OSErr write_user_data(MovieUserDataItem **link, OSType type, const void *bytes, size_t length) {
    if (!type || (length && !bytes)) return paramErr;
    if (length > SIZE_MAX - sizeof(MovieUserDataItem)) return memFullErr;
    MovieUserDataItem *previous = *link;
    MovieUserDataItem *item = malloc(sizeof(*item) + length);
    if (!item) return memFullErr;
    *item = (MovieUserDataItem){ .next = previous ? previous->next : NULL, .type = type, .length = length };
    if (length) memcpy(item->bytes, bytes, length);
    *link = item;
    free(previous);
    return noErr;
}

static OSErr append_user_data(MovieUserData *data, OSType type, const void *bytes, size_t length) {
    if (!data) return paramErr;
    MovieUserDataItem **link = &data->first;
    while (*link) link = &(*link)->next;
    return write_user_data(link, type, bytes, length);
}

static OSErr copy_user_data(const MovieUserData *source, MovieUserData **result) {
    *result = NULL;
    if (!source) return noErr;
    OSErr status = qt_NewUserData(result);
    if (status != noErr) return status;
    MovieUserDataItem **tail = &(*result)->first;
    for (const MovieUserDataItem *item = source->first; item; item = item->next) {
        status = write_user_data(tail, item->type, item->bytes, item->length);
        if (status != noErr) {
            qt_DisposeUserData(*result);
            *result = NULL;
            return status;
        }
        tail = &(*tail)->next;
    }
    return noErr;
}

OSErr qt_AddUserData(MovieUserData *data, const void *const *handle, OSType type) QT_SYMBOL(AddUserData);
OSErr qt_AddUserData(MovieUserData *data, const void *const *handle, OSType type) {
    long length = handle_size(handle);
    if (!handle || length < 0) return paramErr;
    return append_user_data(data, type, *handle, (size_t)length);
}

long qt_GetNextUserDataType(const MovieUserData *data, OSType previous) QT_SYMBOL(GetNextUserDataType);
long qt_GetNextUserDataType(const MovieUserData *data, OSType previous) {
    OSType next = 0;
    for (const MovieUserDataItem *item = data ? data->first : NULL; item; item = item->next) {
        if (item->type > previous && (!next || item->type < next)) next = item->type;
    }
    return (long)next;
}

int16_t qt_CountUserDataType(const MovieUserData *data, OSType type) QT_SYMBOL(CountUserDataType);
int16_t qt_CountUserDataType(const MovieUserData *data, OSType type) {
    int16_t count = 0;
    for (const MovieUserDataItem *item = data ? data->first : NULL; item && count < INT16_MAX; item = item->next) {
        if (item->type == type) count++;
    }
    return count;
}

static MovieUserDataItem **user_data_item(MovieUserData *data, OSType type, long index) {
    if (!data || index <= 0) return NULL;
    for (MovieUserDataItem **link = &data->first; *link; link = &(*link)->next) {
        if ((*link)->type == type && --index == 0) return link;
    }
    return NULL;
}

OSErr qt_SetUserDataItem(MovieUserData *data, const void *bytes, long size, OSType type, long index)
    QT_SYMBOL(SetUserDataItem);
OSErr qt_SetUserDataItem(MovieUserData *data, const void *bytes, long size, OSType type, long index) {
    if (!data || size < 0 || !type || index < 0) return paramErr;
    if (index == 0) index = 1;
    MovieUserDataItem **link = &data->first;
    while (*link) {
        if ((*link)->type == type && --index == 0) break;
        link = &(*link)->next;
    }
    if (!*link && index != 1) return -2026;
    return write_user_data(link, type, bytes, (size_t)size);
}

OSErr qt_GetUserDataItem(MovieUserData *data, void *bytes, long size, OSType type, long index) QT_SYMBOL(GetUserDataItem);
OSErr qt_GetUserDataItem(MovieUserData *data, void *bytes, long size, OSType type, long index) {
    if (size < 0 || (size && !bytes) || index < 0) return paramErr;
    MovieUserDataItem **item = user_data_item(data, type, index == 0 ? 1 : index);
    if (!item) return -2026;  // userDataItemNotFound
    if ((size_t)size > (*item)->length) return paramErr;
    if (size) memcpy(bytes, (*item)->bytes, (size_t)size);
    return noErr;
}

OSErr qt_GetUserData(MovieUserData *data, void **handle, OSType type, long index) QT_SYMBOL(GetUserData);
OSErr qt_GetUserData(MovieUserData *data, void **handle, OSType type, long index) {
    if (!handle) return paramErr;
    MovieUserDataItem **link = user_data_item(data, type, index);
    if (!link) return -2026; // userDataItemNotFound
    const MovieUserDataItem *item = *link;
    if (!resize_handle(handle, item->length)) return memFullErr;
    if (item->length) memcpy(*handle, item->bytes, item->length);
    return noErr;
}

OSErr qt_RemoveUserData(MovieUserData *data, OSType type, long index) QT_SYMBOL(RemoveUserData);
OSErr qt_RemoveUserData(MovieUserData *data, OSType type, long index) {
    MovieUserDataItem **link = user_data_item(data, type, index);
    if (!link) return -2026;
    MovieUserDataItem *item = *link;
    *link = item->next;
    free(item);
    return noErr;
}

// UserData handles contain a sequence of big-endian QuickTime atoms.
OSErr qt_PutUserDataIntoHandle(const MovieUserData *data, void **handle) QT_SYMBOL(PutUserDataIntoHandle);
OSErr qt_PutUserDataIntoHandle(const MovieUserData *data, void **handle) {
    if (!data || !handle) return paramErr;
    size_t length = 0;
    for (const MovieUserDataItem *item = data->first; item; item = item->next) {
        if (item->length > UINT32_MAX - 8 || item->length + 8 > SIZE_MAX - length) return memFullErr;
        length += item->length + 8;
    }
    if (!resize_handle(handle, length)) return memFullErr;
    uint8_t *out = *handle;
    for (const MovieUserDataItem *item = data->first; item; item = item->next) {
        uint32_t header[] = {htonl((uint32_t)item->length + 8), htonl(item->type)};
        memcpy(out, header, sizeof header);
        memcpy(out + sizeof header, item->bytes, item->length);
        out += sizeof header + item->length;
    }
    return noErr;
}

OSErr qt_NewUserDataFromHandle(const void *const *handle, MovieUserData **result) QT_SYMBOL(NewUserDataFromHandle);
OSErr qt_NewUserDataFromHandle(const void *const *handle, MovieUserData **result) {
    if (!result) return paramErr;
    *result = NULL;
    long length = handle_size(handle);
    if (!handle || length < 0 || (length && !*handle)) return paramErr;
    OSErr status = qt_NewUserData(result);
    if (status != noErr) return status;
    const uint8_t *bytes = *handle;
    size_t remaining = (size_t)length;
    while (remaining) {
        uint32_t header[2];
        if (remaining == 4 && !memcmp(bytes, "\0\0\0\0", 4)) break;
        if (remaining < sizeof header) { status = paramErr; break; }
        memcpy(header, bytes, sizeof header);
        uint32_t size = ntohl(header[0]);
        if (size < sizeof header || size > remaining) { status = paramErr; break; }
        status = append_user_data(*result, ntohl(header[1]), bytes + sizeof header, size - sizeof header);
        if (status != noErr) break;
        bytes += size;
        remaining -= size;
    }
    if (status != noErr) {
        qt_DisposeUserData(*result);
        *result = NULL;
    }
    return status;
}

#include "exif.h"

OSStatus qt_GraphicsImportGetMetaData(GraphicsInstance *importer, MovieUserData *data) QT_SYMBOL(GraphicsImportGetMetaData);
OSStatus qt_GraphicsImportGetMetaData(GraphicsInstance *importer, MovieUserData *data) {
    if (!importer || !data || !importer->image) return paramErr;
    if (importer->import_exif) {
        size_t (*length)(void *) = (size_t (*)(void *))foundation("_CFDataGetLength");
        const uint8_t *(*bytes)(void *) = (const uint8_t *(*)(void *))foundation("_CFDataGetBytePtr");
        if (length && bytes) {
            OSStatus result = exif_status(read_exif(data, add_exif_user_data, bytes(importer->import_exif), length(importer->import_exif)));
            if (result != noErr) return result;
        }
    }
    if (!importer->orientation || user_data_item(data, orientation_user_data, 1)) return noErr;
    uint16_t orientation = htons(importer->orientation);
    return append_user_data(data, orientation_user_data, &orientation, sizeof orientation);
}

#if __SIZEOF_POINTER__ == 8
typedef double QtCGFloat;
#else
typedef float QtCGFloat;
#endif
typedef struct { QtCGFloat x, y, width, height; } QtCGRect;
typedef struct { QtCGFloat a, b, c, d, tx, ty; } QtCGAffineTransform;

static PixMap *world_pixels(void *port) {
    PixMap **(*pixels)(void *) = (PixMap **(*)(void *))carbon("_GetGWorldPixMap");
    PixMap **handle = port && pixels ? pixels(port) : NULL;
    return handle ? *handle : NULL;
}

// QuickDraw's 32-bit layout is xRGB, with rows from the top.
static void *rgb_bitmap(void *data, size_t width, size_t height, size_t stride) {
    void *(*color_space)(void) = (void *(*)(void))graphics("_CGColorSpaceCreateDeviceRGB");
    void *(*context)(void *, size_t, size_t, size_t, size_t, void *, uint32_t) =
        (void *(*)(void *, size_t, size_t, size_t, size_t, void *, uint32_t))graphics("_CGBitmapContextCreate");
    void (*release_space)(void *) = (void (*)(void *))graphics("_CGColorSpaceRelease");
    if (!color_space || !context || !release_space) return NULL;
    void *space = color_space();
    if (!space) return NULL;
    void *bitmap = context(data, width, height, 8, stride, space, 6 | 0x4000);
    release_space(space);
    return bitmap;
}

static void *world_bitmap(PixMap *map) {
    if (!map || !map->baseAddr || map->pixelSize != 32) return NULL;
    int width = map->bounds.right - map->bounds.left, height = map->bounds.bottom - map->bounds.top;
    if (width <= 0 || height <= 0) return NULL;
    return rgb_bitmap(map->baseAddr, (size_t)width, (size_t)height, (uint16_t)map->rowBytes & 0x3fff);
}

static OSStatus draw_import_image(GraphicsInstance *importer, void *bitmap, double left, double bottom) {
    void (*draw)(void *, QtCGRect, void *) = (void (*)(void *, QtCGRect, void *))graphics("_CGContextDrawImage");
    if (!draw) return noCodecErr;
    Rect target;
    if (importer->has_destination) target = importer->destination;
    else if (qt_GraphicsImportGetNaturalBounds(importer, &target) != noErr) return paramErr;
    if (target.right <= target.left || target.bottom <= target.top) return paramErr;
    QtCGRect rect = {target.left - left, bottom - target.bottom,
                     target.right - target.left, target.bottom - target.top};
    if (importer->has_matrix) {
        void (*concat)(void *, QtCGAffineTransform) =
            (void (*)(void *, QtCGAffineTransform))graphics("_CGContextConcatCTM");
        if (!concat) return unimpErr;
        const int32_t (*m)[3] = importer->matrix.m;
        double a = m[0][0] / 65536.0, b = m[0][1] / 65536.0;
        double c = m[1][0] / 65536.0, d = m[1][1] / 65536.0;
        double tx = m[2][0] / 65536.0, ty = m[2][1] / 65536.0;
        // QuickDraw coordinates increase downward, in both the source and destination.
        concat(bitmap, (QtCGAffineTransform){a, -b, -c, d,
                    tx + c * rect.height - left, bottom - ty - d * rect.height});
        rect.x = rect.y = 0;
    }
    draw(bitmap, rect, importer->image);
    return noErr;
}

OSStatus qt_GraphicsImportDraw(GraphicsInstance *importer) QT_SYMBOL(GraphicsImportDraw);
OSStatus qt_GraphicsImportDraw(GraphicsInstance *importer) {
    if (!importer || !importer->image) return paramErr;
    void *port = importer->port;
    if (!port) {
        void (*get_port)(void **, void **) = (void (*)(void **, void **))carbon("_GetGWorld");
        if (get_port) get_port(&port, NULL);
    }
    PixMap *map = world_pixels(port);
    if (!map) return paramErr;
    void (*release_context)(void *) = (void (*)(void *))graphics("_CGContextRelease");
    if (!release_context) return noCodecErr;
    void *bitmap = world_bitmap(map);
    if (!bitmap) return paramErr;
    OSStatus result = draw_import_image(importer, bitmap, map->bounds.left, map->bounds.bottom);
    release_context(bitmap);
    return result;
}

// MARK: - Single-frame DV compression

static size_t dv_frame_size(OSType codec, const Rect *bounds) {
    if (!bounds || bounds->right - bounds->left != 720) return 0;
    int height = bounds->bottom - bounds->top;
    if (codec == dv_ntsc_codec && height == 480) return 120000;
    if (codec == dv_pal_codec && height == 576) return 144000;
    return 0;
}

OSErr qt_GetMaxCompressionSize(PixMap **pixels, const Rect *bounds, int16_t depth, uint32_t quality,
                                OSType codec, void *compressor, long *size) QT_SYMBOL(GetMaxCompressionSize);
OSErr qt_GetMaxCompressionSize(PixMap **pixels, const Rect *bounds, int16_t depth, uint32_t quality,
                                OSType codec, void *compressor, long *size) {
    (void)quality; (void)compressor;
    if (!size) return paramErr;
    *size = 0;
    if (!pixels || !*pixels || !bounds) return paramErr;
    size_t length = dv_frame_size(codec, bounds);
    if (!length || (depth && depth != 32)) return noCodecErr;
    *size = (long)length;
    return noErr;
}

// The public libdv.so.4 encoder struct starts with the PAL format flag.
typedef struct { int is_pal; } DvEncoder;

static struct {
    DvEncoder *(*encoder_new)(int, int, int);
    void (*encoder_free)(DvEncoder *);
    int (*encode_frame)(DvEncoder *, uint8_t **, int, uint8_t *);
} dv;

static pthread_once_t dv_once = PTHREAD_ONCE_INIT;

static void load_dv(void) {
    void *library = dlopen("libdv.so.4", RTLD_NOW | RTLD_LOCAL);
    if (!library) return;
    dv.encoder_new = dlsym(library, "dv_encoder_new");
    dv.encoder_free = dlsym(library, "dv_encoder_free");
    dv.encode_frame = dlsym(library, "dv_encode_full_frame");
}

static bool encode_dv_frame(const PixMap *pixels, const Rect *bounds, void *output) {
    if (!pixels->baseAddr || pixels->pixelSize != 32 || (pixels->pixelFormat && pixels->pixelFormat != 32) ||
        bounds->left < pixels->bounds.left || bounds->top < pixels->bounds.top ||
        bounds->right > pixels->bounds.right || bounds->bottom > pixels->bounds.bottom) return false;
    size_t row_bytes = (uint16_t)pixels->rowBytes & 0x3fff;
    size_t left = (bounds->left - pixels->bounds.left) * 4u;
    size_t width = bounds->right - bounds->left, height = bounds->bottom - bounds->top;
    if (left + width * 4 > row_bytes) return false;

    pthread_once(&dv_once, load_dv);
    if (!dv.encoder_new || !dv.encoder_free || !dv.encode_frame) return false;
    uint8_t *rgb = malloc(width * height * 3);
    if (!rgb) return false;
    const uint8_t *source = (const uint8_t *)pixels->baseAddr +
        (size_t)(bounds->top - pixels->bounds.top) * row_bytes + left;
    for (size_t y = 0; y < height; y++) {
        const uint8_t *row = source + y * row_bytes;
        uint8_t *target = rgb + y * width * 3;
        for (size_t x = 0; x < width; x++) memcpy(target + x * 3, row + x * 4 + 1, 3);
    }
    DvEncoder *encoder = dv.encoder_new(0, 1, 1);
    bool encoded = false;
    if (encoder) {
        encoder->is_pal = height == 576;
        encoded = dv.encode_frame(encoder, &rgb, 1, output) == 0;  // e_dv_color_rgb
        dv.encoder_free(encoder);
    }
    free(rgb);
    return encoded;
}

OSErr qt_FCompressImage(PixMap **pixels, const Rect *bounds, int16_t depth, uint32_t quality, OSType codec,
                         void *compressor, void *table, uint16_t flags, long capacity, const void *flush,
                         const void *progress, ImageDescription **description, void *output) QT_SYMBOL(FCompressImage);
OSErr qt_FCompressImage(PixMap **pixels, const Rect *bounds, int16_t depth, uint32_t quality, OSType codec,
                         void *compressor, void *table, uint16_t flags, long capacity, const void *flush,
                         const void *progress, ImageDescription **description, void *output) {
    (void)flags;
    if (table || flush || progress) return unimpErr;
    if (!description || !output || capacity < 0) return paramErr;
    long length;
    OSErr status = qt_GetMaxCompressionSize(pixels, bounds, depth, quality, codec, compressor, &length);
    if (status != noErr) return status;
    if (capacity && capacity < length) return paramErr;
    if (!resize_handle((void **)description, sizeof(ImageDescription))) return memFullErr;
    if (!encode_dv_frame(*pixels, bounds, output)) return noCodecErr;
    **description = dv_sample_description(codec, bounds->right - bounds->left,
                                         bounds->bottom - bounds->top, (int32_t)length);
    return noErr;
}

OSErr qt_CompressImage(PixMap **pixels, const Rect *bounds, uint32_t quality, OSType codec,
                        ImageDescription **description, void *output) QT_SYMBOL(CompressImage);
OSErr qt_CompressImage(PixMap **pixels, const Rect *bounds, uint32_t quality, OSType codec,
                        ImageDescription **description, void *output) {
    return qt_FCompressImage(pixels, bounds, 0, quality, codec, NULL, NULL, 0, 0, NULL, NULL, description, output);
}

// MARK: - Uncompressed image sequences

enum { raw_codec = 0x72617720, invalid_sequence = -8998 };

void qt_SetIdentityMatrix(MatrixRecord *matrix) QT_SYMBOL(SetIdentityMatrix);
void qt_SetIdentityMatrix(MatrixRecord *matrix) {
    if (matrix) *matrix = identity_matrix;
}

static int32_t matrix_fixed(double value) {
    return (int32_t)fmax(INT32_MIN, fmin(INT32_MAX, round(value)));
}

/// The matrix that scales and moves one rectangle onto another.
void qt_RectMatrix(MatrixRecord *matrix, const Rect *source, const Rect *destination) QT_SYMBOL(RectMatrix);
void qt_RectMatrix(MatrixRecord *matrix, const Rect *source, const Rect *destination) {
    if (!matrix) return;
    *matrix = identity_matrix;
    if (!source || !destination) return;
    int width = source->right - source->left, height = source->bottom - source->top;
    double x = width ? (double)(destination->right - destination->left) / width : 1;
    double y = height ? (double)(destination->bottom - destination->top) / height : 1;
    matrix->m[0][0] = matrix_fixed(x * 65536);
    matrix->m[1][1] = matrix_fixed(y * 65536);
    matrix->m[2][0] = matrix_fixed((destination->left - source->left * x) * 65536);
    matrix->m[2][1] = matrix_fixed((destination->top - source->top * y) * 65536);
}

/// Apply an affine operation in the destination coordinate space.
static void transform_matrix(MatrixRecord *matrix, double a, double b, double c, double d,
                             double tx, double ty) {
    if (!matrix) return;
    for (int row = 0; row < 3; row++) {
        double x = matrix->m[row][0], y = matrix->m[row][1];
        double w = matrix->m[row][2] / 16384.0; // 2.30 to 16.16
        matrix->m[row][0] = matrix_fixed(x * a + y * c + w * tx);
        matrix->m[row][1] = matrix_fixed(x * b + y * d + w * ty);
    }
}

void qt_TranslateMatrix(MatrixRecord *matrix, int32_t x, int32_t y) QT_SYMBOL(TranslateMatrix);
void qt_TranslateMatrix(MatrixRecord *matrix, int32_t x, int32_t y) {
    transform_matrix(matrix, 1, 0, 0, 1, x / 65536.0, y / 65536.0);
}

void qt_ScaleMatrix(MatrixRecord *matrix, int32_t x, int32_t y, int32_t center_x, int32_t center_y)
    QT_SYMBOL(ScaleMatrix);
void qt_ScaleMatrix(MatrixRecord *matrix, int32_t x, int32_t y, int32_t center_x, int32_t center_y) {
    double sx = x / 65536.0, sy = y / 65536.0;
    transform_matrix(matrix, sx, 0, 0, sy, (1 - sx) * center_x / 65536.0, (1 - sy) * center_y / 65536.0);
}

void qt_RotateMatrix(MatrixRecord *matrix, int32_t angle, int32_t center_x, int32_t center_y)
    QT_SYMBOL(RotateMatrix);
void qt_RotateMatrix(MatrixRecord *matrix, int32_t angle, int32_t center_x, int32_t center_y) {
    double radians = angle / 65536.0 * (3.14159265358979323846 / 180);
    double sin_angle = sin(radians), cos_angle = cos(radians);
    double x = center_x / 65536.0, y = center_y / 65536.0;
    transform_matrix(matrix, cos_angle, sin_angle, -sin_angle, cos_angle,
                     x * (1 - cos_angle) + y * sin_angle, y * (1 - cos_angle) - x * sin_angle);
}

/// The matrix from the square of side 1 to four corners in order around a
/// figure; false if three of them are in a line.
static bool square_to_quad(const int32_t *corners, double m[3][3]) {
    double x[4], y[4];
    for (int i = 0; i < 4; i++) {
        x[i] = corners[i * 2] / 65536.0;
        y[i] = corners[i * 2 + 1] / 65536.0;
    }
    double dx1 = x[1] - x[2], dx2 = x[3] - x[2], sx = x[0] - x[1] + x[2] - x[3];
    double dy1 = y[1] - y[2], dy2 = y[3] - y[2], sy = y[0] - y[1] + y[2] - y[3];
    double area = dx1 * dy2 - dx2 * dy1;
    if (area == 0) return false;
    double g = (sx * dy2 - dx2 * sy) / area, h = (dx1 * sy - sx * dy1) / area;
    double made[3][3] = {{x[1] - x[0] + g * x[1], y[1] - y[0] + g * y[1], g},
                         {x[3] - x[0] + h * x[3], y[3] - y[0] + h * y[3], h},
                         {x[0], y[0], 1}};
    memcpy(m, made, sizeof made);
    return true;
}

/// The matrix that takes four points, as pairs of Fixed, to four others.
OSErr qt_QuadToQuadMatrix(const int32_t *source, const int32_t *destination, MatrixRecord *matrix) QT_SYMBOL(QuadToQuadMatrix);
OSErr qt_QuadToQuadMatrix(const int32_t *source, const int32_t *destination, MatrixRecord *matrix) {
    double from[3][3], to[3][3], made[3][3];
    if (!source || !destination || !matrix || !square_to_quad(source, from) || !square_to_quad(destination, to)) return paramErr;
    for (int row = 0; row < 3; row++)
        for (int column = 0; column < 3; column++) {
            made[row][column] = 0;
            // By the inverse of the first, but for its scale.
            for (int i = 0; i < 3; i++) {
                int r1 = (i + 1) % 3, r2 = (i + 2) % 3, c1 = (row + 1) % 3, c2 = (row + 2) % 3;
                made[row][column] += (from[r1][c1] * from[r2][c2] - from[r1][c2] * from[r2][c1]) * to[i][column];
            }
        }
    double scale = made[2][2];
    if (scale == 0) return paramErr;
    for (int row = 0; row < 3; row++)
        for (int column = 0; column < 3; column++)
            matrix->m[row][column] = matrix_fixed(made[row][column] / scale * (column == 2 ? 1073741824.0 : 65536.0));
    return noErr;
}

OSErr qt_MakeImageDescriptionForPixMap(PixMap **pixels, ImageDescription ***result)
    QT_SYMBOL(MakeImageDescriptionForPixMap);
OSErr qt_MakeImageDescriptionForPixMap(PixMap **pixels, ImageDescription ***result) {
    if (!result) return paramErr;
    *result = NULL;
    PixMap *map = pixels ? *pixels : NULL;
    if (!map) return paramErr;
    int width = map->bounds.right - map->bounds.left, height = map->bounds.bottom - map->bounds.top;
    if (width <= 0 || height <= 0 || width > INT16_MAX || height > INT16_MAX) return paramErr;
    if (map->pixelSize != 32 || (map->pixelFormat && map->pixelFormat != 32)) return noCodecErr;
    ImageDescription **(*new_handle)(size_t) = lookup_symbol ?
        (ImageDescription **(*)(size_t))lookup_symbol(CORE_SERVICES, "_NewHandle") : NULL;
    ImageDescription **handle = new_handle ? new_handle(sizeof(ImageDescription)) : NULL;
    if (!handle) return memFullErr;
    **handle = (ImageDescription){
        .size = sizeof(ImageDescription), .codec = raw_codec,
        .width = width, .height = height, .hRes = map->hRes, .vRes = map->vRes,
        .dataSize = (map->rowBytes & 0x3fff) * height, .frameCount = 1,
        .name = {3, 'R', 'a', 'w'}, .depth = 32, .clutID = -1,
    };
    *result = handle;
    return noErr;
}

typedef struct { uint16_t red, green, blue; } QtRGBColor;

typedef struct ImageSequence {
    struct ImageSequence *next;
    uint32_t id;
    void *port;
    Rect source;
    int source_width, source_height;
    // Inverse affine transform, from destination to source pixel coordinates.
    double a, b, c, d, tx, ty;
    // With a matrix that only scales and moves, QuickDraw draws the frames.
    bool copies;
    Rect destination;
    long size;
    int16_t mode;
    void *mask;
    QtRGBColor op_color;
} ImageSequence;

static ImageSequence *sequences;
static uint32_t next_sequence;
static pthread_mutex_t sequences_lock = PTHREAD_MUTEX_INITIALIZER;

static OSErr raw_sequence(ImageSequence *sequence, ImageDescription **description, void *port,
                          const Rect *source, const MatrixRecord *matrix, int16_t mode, void *mask) {
    const ImageDescription *desc = description ? *description : NULL;
    if (!desc || desc->size < sizeof(*desc) || desc->width <= 0 || desc->height <= 0)
        return paramErr;
    if (desc->codec != raw_codec || desc->depth != 32 || mask || (mode != 0 && mode != 64)) return noCodecErr;
    matrix = matrix ? matrix : &identity_matrix;
    if (matrix->m[0][2] || matrix->m[1][2] || matrix->m[2][2] != (1 << 30)) return noCodecErr;
    double a = matrix->m[0][0] / 65536.0, b = matrix->m[0][1] / 65536.0;
    double c = matrix->m[1][0] / 65536.0, d = matrix->m[1][1] / 65536.0;
    double tx = matrix->m[2][0] / 65536.0, ty = matrix->m[2][1] / 65536.0;
    double determinant = a * d - b * c;
    if (!determinant) return paramErr;
    Rect rect = source ? *source : (Rect){.bottom = desc->height, .right = desc->width};
    if (rect.left < 0 || rect.top < 0 || rect.right > desc->width || rect.bottom > desc->height ||
        rect.left >= rect.right || rect.top >= rect.bottom)
        return paramErr;
    *sequence = (ImageSequence){
        .port = port, .source = rect, .source_width = desc->width, .source_height = desc->height,
        .a = d / determinant, .b = -b / determinant, .c = -c / determinant, .d = a / determinant,
        .tx = (c * ty - d * tx) / determinant, .ty = (b * tx - a * ty) / determinant,
    };
    return noErr;
}

static OSErr draw_raw_frame(ImageSequence state, const uint8_t *data, long size, PixMap *map) {
    size_t source_stride = (size_t)size / state.source_height;
    if (size % state.source_height || source_stride < (size_t)state.source_width * 4) return paramErr;
    if (!map || !map->baseAddr || map->pixelSize != 32 || (map->pixelFormat && map->pixelFormat != 32))
        return noCodecErr;
    Rect bounds = map->bounds;
    size_t stride = map->rowBytes & 0x3fff;
    if (bounds.right <= bounds.left || bounds.bottom <= bounds.top ||
        stride < (size_t)(bounds.right - bounds.left) * 4) return paramErr;
    uint8_t *base = map->baseAddr;
    if ((uintptr_t)base >= (uintptr_t)data && (uintptr_t)base - (uintptr_t)data < (size_t)size)
        return paramErr;
    Rect rect = state.source;
    for (int y = bounds.top; y < bounds.bottom; y++) {
        uint8_t *row = base + (y - bounds.top) * stride;
        for (int x = bounds.left; x < bounds.right; x++, row += 4) {
            double sx = (x + 0.5) * state.a + (y + 0.5) * state.c + state.tx;
            double sy = (x + 0.5) * state.b + (y + 0.5) * state.d + state.ty;
            if (sx >= rect.left && sy >= rect.top && sx < rect.right && sy < rect.bottom)
                memcpy(row, data + (int)sy * source_stride + (int)sx * 4, 4);
        }
    }
    return noErr;
}

OSErr qt_FDecompressImage(const uint8_t *, ImageDescription **, PixMap **, const Rect *, const MatrixRecord *,
                          int16_t, void *, PixMap **, const Rect *, uint32_t, void *, long, void *, void *) QT_SYMBOL(FDecompressImage);
OSErr qt_FDecompressImage(const uint8_t *data, ImageDescription **description, PixMap **destination,
                          const Rect *source, const MatrixRecord *matrix, int16_t mode, void *mask, PixMap **matte,
                          const Rect *matteRect, uint32_t accuracy, void *codec, long bufferSize, void *dataProc, void *progress) {
    (void)matteRect; (void)accuracy; (void)codec; (void)progress;
    if (!destination || !*destination || !data) return paramErr;
    if (matte || dataProc) return noCodecErr;
    ImageSequence state;
    OSErr error = raw_sequence(&state, description, NULL, source, matrix, mode, mask);
    if (error) return error;
    long size = (*description)->dataSize;
    if (!size) {
        int64_t packed = (int64_t)state.source_width * state.source_height * 4;
        if (packed > INT32_MAX) return paramErr;
        size = (long)packed;
    }
    if (size <= 0 || (bufferSize > 0 && size > bufferSize)) return paramErr;
    return draw_raw_frame(state, data, size, *destination);
}

OSErr qt_DecompressSequenceBeginS(uint32_t *id, ImageDescription **description, const void *data,
                                 long size, void *port, void *device, const Rect *source,
                                 const MatrixRecord *matrix, int16_t mode, void *mask, uint16_t flags,
                                 uint32_t accuracy, void *codec) QT_SYMBOL(DecompressSequenceBeginS);
OSErr qt_DecompressSequenceBeginS(uint32_t *id, ImageDescription **description, const void *data,
                                 long size, void *port, void *device, const Rect *source,
                                 const MatrixRecord *matrix, int16_t mode, void *mask, uint16_t flags,
                                 uint32_t accuracy, void *codec) {
    (void)data; (void)size; (void)device; (void)flags; (void)accuracy; (void)codec;
    if (!id) return paramErr;
    *id = 0;
    if (!port) return paramErr;
    ImageSequence *sequence = malloc(sizeof(*sequence));
    if (!sequence) return memFullErr;
    OSErr error = raw_sequence(sequence, description, port, source, matrix, mode, mask);
    if (error) {
        free(sequence);
        return error;
    }
    pthread_mutex_lock(&sequences_lock);
    if (++next_sequence == 0) ++next_sequence;
    sequence->id = *id = next_sequence;
    sequence->next = sequences;
    sequences = sequence;
    pthread_mutex_unlock(&sequences_lock);
    return noErr;
}

/// Where a matrix puts a rectangle, if it does nothing but scale and move it
/// without turning it over.
static bool scaled_rect(const MatrixRecord *matrix, Rect source, Rect *result) {
    if (matrix->m[0][1] || matrix->m[0][2] || matrix->m[1][0] || matrix->m[1][2] ||
        matrix->m[2][2] != (1 << 30) || matrix->m[0][0] <= 0 || matrix->m[1][1] <= 0)
        return false;
    double sides[4] = {
        (source.top * (double)matrix->m[1][1] + matrix->m[2][1]) / 65536,
        (source.left * (double)matrix->m[0][0] + matrix->m[2][0]) / 65536,
        (source.bottom * (double)matrix->m[1][1] + matrix->m[2][1]) / 65536,
        (source.right * (double)matrix->m[0][0] + matrix->m[2][0]) / 65536,
    };
    for (int i = 0; i < 4; i++) {
        sides[i] = round(sides[i]);
        if (sides[i] < INT16_MIN || sides[i] > INT16_MAX) return false;
    }
    *result = (Rect){.top = sides[0], .left = sides[1], .bottom = sides[2], .right = sides[3]};
    return true;
}

/// Draws a frame with CopyBits: into the port, through its clip region and the
/// sequence's mask, in the sequence's mode.
static OSErr copy_frame(const ImageSequence *state, const uint8_t *data) {
    void (*get_world)(void **, void **) = (void (*)(void **, void **))carbon("_GetGWorld");
    void (*set_world)(void *, void *) = (void (*)(void *, void *))carbon("_SetGWorld");
    void *(*port_bits)(void *) = (void *(*)(void *))carbon("_GetPortBitMapForCopyBits");
    void (*copy_bits)(const void *, const void *, const Rect *, const Rect *, int16_t, void *) =
        (void (*)(const void *, const void *, const Rect *, const Rect *, int16_t, void *))carbon("_CopyBits");
    QtRGBColor *(*get_op)(void *, QtRGBColor *) = (QtRGBColor *(*)(void *, QtRGBColor *))carbon("_GetPortOpColor");
    void (*set_op)(void *, const QtRGBColor *) = (void (*)(void *, const QtRGBColor *))carbon("_SetPortOpColor");
    void (*get_fore)(QtRGBColor *) = (void (*)(QtRGBColor *))carbon("_GetForeColor");
    void (*get_back)(QtRGBColor *) = (void (*)(QtRGBColor *))carbon("_GetBackColor");
    void (*set_fore)(const QtRGBColor *) = (void (*)(const QtRGBColor *))carbon("_RGBForeColor");
    void (*set_back)(const QtRGBColor *) = (void (*)(const QtRGBColor *))carbon("_RGBBackColor");
    if (!get_world || !set_world || !port_bits || !copy_bits || !get_op || !set_op ||
        !get_fore || !get_back || !set_fore || !set_back) return noCodecErr;
    long stride = state->size / state->source_height;
    if (state->size % state->source_height || stride < state->source_width * 4L || stride > 0x3fff) return paramErr;
    PixMap map = {
        .baseAddr = (void *)data, .rowBytes = (int16_t)(0x8000 | stride),
        .bounds = {.bottom = state->source_height, .right = state->source_width},
        .hRes = 72 << 16, .vRes = 72 << 16, .pixelType = 16, .pixelSize = 32, .cmpCount = 3, .cmpSize = 8,
        .pixelFormat = 32,
    };
    void *old_port = NULL, *old_device = NULL;
    get_world(&old_port, &old_device);
    set_world(state->port, NULL);
    const void *bits = port_bits(state->port);
    if (bits) {
        // QuickDraw would tint a picture with the port's colors.
        QtRGBColor op, fore, back, black = {0, 0, 0}, white = {0xffff, 0xffff, 0xffff};
        get_op(state->port, &op);
        get_fore(&fore);
        get_back(&back);
        set_op(state->port, &state->op_color);
        set_fore(&black);
        // The transparent mode (36) leaves out the background color.
        set_back((state->mode & ~64) == 36 ? &state->op_color : &white);
        copy_bits(&map, bits, &state->source, &state->destination, state->mode, state->mask);
        set_op(state->port, &op);
        set_fore(&fore);
        set_back(&back);
    }
    set_world(old_port, old_device);
    return bits ? noErr : paramErr;
}

static void free_sequence(ImageSequence *sequence) {
    void (*dispose)(void *) = (void (*)(void *))carbon("_DisposeRgn");
    if (sequence->mask && dispose) dispose(sequence->mask);
    free(sequence);
}

/// A sequence of uncompressed pictures. The port is the current one if nil.
OSErr qt_DecompressSequenceBegin(uint32_t *id, ImageDescription **description, void *port, void *device,
                                 const Rect *source, const MatrixRecord *matrix, int16_t mode, void *mask,
                                 uint16_t flags, uint32_t accuracy, void *codec) QT_SYMBOL(DecompressSequenceBegin);
OSErr qt_DecompressSequenceBegin(uint32_t *id, ImageDescription **description, void *port, void *device,
                                 const Rect *source, const MatrixRecord *matrix, int16_t mode, void *mask,
                                 uint16_t flags, uint32_t accuracy, void *codec) {
    (void)device; (void)flags; (void)accuracy; (void)codec;
    if (!id) return paramErr;
    *id = 0;
    void (*get_world)(void **, void **) = (void (*)(void **, void **))carbon("_GetGWorld");
    void *current = NULL, *current_device = NULL;
    if (!port && get_world) {
        get_world(&current, &current_device);
        port = current;
    }
    if (!port) return paramErr;
    matrix = matrix ? matrix : &identity_matrix;
    ImageSequence *sequence = malloc(sizeof(*sequence));
    if (!sequence) return memFullErr;
    OSErr error = raw_sequence(sequence, description, port, source, matrix, 0, NULL);
    if (!error && !scaled_rect(matrix, sequence->source, &sequence->destination)) error = noCodecErr;
    if (error) {
        free(sequence);
        return error;
    }
    const ImageDescription *desc = *description;
    sequence->copies = true;
    sequence->mode = mode;
    sequence->size = desc->dataSize ? desc->dataSize : desc->width * 4L * desc->height;
    sequence->op_color = (QtRGBColor){0x7fff, 0x7fff, 0x7fff};
    if (mask) {
        void *(*new_region)(void) = (void *(*)(void))carbon("_NewRgn");
        void (*copy_region)(void *, void *) = (void (*)(void *, void *))carbon("_CopyRgn");
        sequence->mask = new_region && copy_region ? new_region() : NULL;
        if (!sequence->mask) {
            free(sequence);
            return memFullErr;
        }
        copy_region(mask, sequence->mask);
    }
    pthread_mutex_lock(&sequences_lock);
    if (++next_sequence == 0) ++next_sequence;
    sequence->id = *id = next_sequence;
    sequence->next = sequences;
    sequences = sequence;
    pthread_mutex_unlock(&sequences_lock);
    return noErr;
}

/// The mode of the frames to come, and its color: the weights of the blend
/// mode, or what the transparent one leaves out.
OSErr qt_SetDSequenceTransferMode(uint32_t id, int16_t mode, const QtRGBColor *op_color) QT_SYMBOL(SetDSequenceTransferMode);
OSErr qt_SetDSequenceTransferMode(uint32_t id, int16_t mode, const QtRGBColor *op_color) {
    OSErr result = invalid_sequence;
    pthread_mutex_lock(&sequences_lock);
    for (ImageSequence *item = sequences; item; item = item->next) {
        if (item->id != id) continue;
        result = item->copies ? noErr : unimpErr;
        if (result) break;
        item->mode = mode;
        if (op_color) item->op_color = *op_color;
        break;
    }
    pthread_mutex_unlock(&sequences_lock);
    return result;
}

OSErr qt_DecompressSequenceFrameS(uint32_t id, const uint8_t *data, long size, uint16_t flags,
                                  uint16_t *out_flags, void *completion) QT_SYMBOL(DecompressSequenceFrameS);
OSErr qt_DecompressSequenceFrameS(uint32_t id, const uint8_t *data, long size, uint16_t flags,
                                  uint16_t *out_flags, void *completion) {
    (void)flags;
    if (out_flags) *out_flags = 0;
    if (!data || size <= 0) return paramErr;
    if (completion) return unimpErr;
    ImageSequence state;
    pthread_mutex_lock(&sequences_lock);
    const ImageSequence *item = sequences;
    while (item && item->id != id) item = item->next;
    if (!item) {
        pthread_mutex_unlock(&sequences_lock);
        return invalid_sequence;
    }
    state = *item;
    pthread_mutex_unlock(&sequences_lock);
    if (state.copies) return size < state.size ? paramErr : copy_frame(&state, data);
    return draw_raw_frame(state, data, size, world_pixels(state.port));
}

/// As DecompressSequenceFrameS, with the size the image description gave.
OSErr qt_DecompressSequenceFrame(uint32_t id, const uint8_t *data, uint16_t flags, uint16_t *out_flags,
                                 void *completion) QT_SYMBOL(DecompressSequenceFrame);
OSErr qt_DecompressSequenceFrame(uint32_t id, const uint8_t *data, uint16_t flags, uint16_t *out_flags,
                                 void *completion) {
    long size = 0;
    pthread_mutex_lock(&sequences_lock);
    for (const ImageSequence *item = sequences; item; item = item->next)
        if (item->id == id) size = item->copies ? item->size : item->source_width * 4L * item->source_height;
    pthread_mutex_unlock(&sequences_lock);
    return size ? qt_DecompressSequenceFrameS(id, data, size, flags, out_flags, completion) : invalid_sequence;
}

OSErr qt_CDSequenceEnd(uint32_t id) QT_SYMBOL(CDSequenceEnd);
OSErr qt_CDSequenceEnd(uint32_t id) {
    pthread_mutex_lock(&sequences_lock);
    ImageSequence **link = &sequences;
    while (*link && (*link)->id != id) link = &(*link)->next;
    ImageSequence *item = *link;
    if (item) *link = item->next;
    pthread_mutex_unlock(&sequences_lock);
    if (!item) return invalid_sequence;
    free_sequence(item);
    return noErr;
}

// MARK: - JPEG export

OSStatus qt_GraphicsExportSetInputGWorld(GraphicsInstance *exporter, void *port) QT_SYMBOL(GraphicsExportSetInputGWorld);
OSStatus qt_GraphicsExportSetInputGWorld(GraphicsInstance *exporter, void *port) {
    if (!exporter || !port) return paramErr;
    release_image(exporter->image);
    exporter->image = NULL;
    exporter->port = port;
    return noErr;
}

OSStatus qt_GraphicsExportSetInputGraphicsImporter(GraphicsInstance *exporter, GraphicsInstance *importer)
    QT_SYMBOL(GraphicsExportSetInputGraphicsImporter);
OSStatus qt_GraphicsExportSetInputGraphicsImporter(GraphicsInstance *exporter, GraphicsInstance *importer) {
    if (!exporter || !importer || !importer->image) return paramErr;
    if (!importer->has_matrix && !importer->has_destination) {
        void *(*retain)(void *) = (void *(*)(void *))graphics("_CGImageRetain");
        if (!retain) return unimpErr;
        return set_import_image(exporter, retain(importer->image));
    }

    // Use the transformed span so a translated pixel grid adds no border.
    ImageExtent extent;
    OSStatus result = graphics_import_extent(importer, &extent);
    if (result != noErr) return result;
    double width = ceil(extent.right - extent.left), height = ceil(extent.bottom - extent.top);
    if (width <= 0 || height <= 0 || width > UINT16_MAX || height > UINT16_MAX) return paramErr;
    void *(*snapshot)(void *) = (void *(*)(void *))graphics("_CGBitmapContextCreateImage");
    void (*release_context)(void *) = (void (*)(void *))graphics("_CGContextRelease");
    if (!snapshot || !release_context) return unimpErr;
    void *bitmap = rgb_bitmap(NULL, (size_t)width, (size_t)height, (size_t)width * 4);
    if (!bitmap) return memFullErr;
    result = draw_import_image(importer, bitmap, extent.left, extent.top + height);
    void *image = result == noErr ? snapshot(bitmap) : NULL;
    release_context(bitmap);
    if (result != noErr) return result;
    if (!image) return memFullErr;
    TRACE("JPEG export rasterized importer to %.0fx%.0f", width, height);
    return set_import_image(exporter, image);
}

OSStatus qt_GraphicsExportSetOutputFile(GraphicsInstance *exporter, const FSSpec *spec) QT_SYMBOL(GraphicsExportSetOutputFile);
OSStatus qt_GraphicsExportSetOutputFile(GraphicsInstance *exporter, const FSSpec *spec) {
    if (!exporter || !spec) return paramErr;
    char path[PATH_MAX];
    if (!path_from_file_spec(spec, path)) {
        if (tracing()) warn("could not resolve JPEG output file");
        return fnfErr;
    }
    if (tracing()) warn("JPEG output file %s", path);
    char *copy = strdup(path);
    if (!copy) return memFullErr;
    free(exporter->output_path);
    exporter->output_path = copy;
    exporter->output_handle = NULL;
    return noErr;
}

OSStatus qt_GraphicsExportSetOutputHandle(GraphicsInstance *exporter, void **handle) QT_SYMBOL(GraphicsExportSetOutputHandle);
OSStatus qt_GraphicsExportSetOutputHandle(GraphicsInstance *exporter, void **handle) {
    if (!exporter || !handle) return paramErr;
    free(exporter->output_path);
    exporter->output_path = NULL;
    exporter->output_handle = handle;
    return noErr;
}

OSStatus qt_GraphicsExportSetExifEnabled(GraphicsInstance *exporter, uint8_t enabled) QT_SYMBOL(GraphicsExportSetExifEnabled);
OSStatus qt_GraphicsExportSetExifEnabled(GraphicsInstance *exporter, uint8_t enabled) {
    if (!exporter) return paramErr;
    exporter->exif_enabled = enabled != 0;
    return noErr;
}

OSStatus qt_GraphicsExportSetMetaData(GraphicsInstance *exporter, const MovieUserData *data) QT_SYMBOL(GraphicsExportSetMetaData);
OSStatus qt_GraphicsExportSetMetaData(GraphicsInstance *exporter, const MovieUserData *data) {
    if (!exporter) return paramErr;
    uint8_t *bytes;
    size_t length;
    OSStatus result = encode_exif(data, &bytes, &length);
    if (result != noErr) return result;
    free(exporter->export_exif);
    exporter->export_exif = bytes;
    exporter->export_exif_length = length;
    return noErr;
}

OSStatus qt_GraphicsExportSetCompressionQuality(GraphicsInstance *exporter, uint32_t quality)
    QT_SYMBOL(GraphicsExportSetCompressionQuality);
OSStatus qt_GraphicsExportSetCompressionQuality(GraphicsInstance *exporter, uint32_t quality) {
    if (!exporter) return paramErr;
    exporter->quality = quality >= 1023 ? 1 : quality / 1023.0;
    return noErr;
}

OSStatus qt_GraphicsExportSetTargetDataSize(GraphicsInstance *exporter, unsigned long length)
    QT_SYMBOL(GraphicsExportSetTargetDataSize);
OSStatus qt_GraphicsExportSetTargetDataSize(GraphicsInstance *exporter, unsigned long length) {
    if (!exporter) return paramErr;
    // The caller can choose a compression quality and retry its export.
    return length ? (OSStatus)0x80008002u : noErr; // badComponentSelector
}

OSStatus qt_GraphicsExportSetThumbnailEnabled(GraphicsInstance *exporter, uint8_t enabled, long width, long height)
    QT_SYMBOL(GraphicsExportSetThumbnailEnabled);
OSStatus qt_GraphicsExportSetThumbnailEnabled(GraphicsInstance *exporter, uint8_t enabled, long width, long height) {
    (void)enabled; (void)width; (void)height;
    // The encoded JPEG is usable without an embedded thumbnail.
    return exporter ? noErr : paramErr;
}

static bool write_jpeg(void *image, const GraphicsInstance *exporter, unsigned long *written) {
    void *(*url)(void *, const char *, size_t, bool) =
        (void *(*)(void *, const char *, size_t, bool))foundation("_CFURLCreateFromFileSystemRepresentation");
    void *(*data_create)(void *, size_t) = (void *(*)(void *, size_t))foundation("_CFDataCreateMutable");
    void *(*string)(void *, const char *, uint32_t) =
        (void *(*)(void *, const char *, uint32_t))foundation("_CFStringCreateWithCString");
    void *(*number)(void *, long, const void *) = (void *(*)(void *, long, const void *))foundation("_CFNumberCreate");
    void *(*dictionary)(void *, const void **, const void **, long, const void *, const void *) =
        (void *(*)(void *, const void **, const void **, long, const void *, const void *))foundation("_CFDictionaryCreate");
    void (*release)(void *) = (void (*)(void *))foundation("_CFRelease");
    void *(*destination)(void *, void *, size_t, void *) = (void *(*)(void *, void *, size_t, void *))
        graphics(exporter->output_handle ? "_CGImageDestinationCreateWithData" : "_CGImageDestinationCreateWithURL");
    void (*add_image)(void *, void *, void *) = (void (*)(void *, void *, void *))graphics("_CGImageDestinationAddImage");
    bool (*finalize)(void *) = (bool (*)(void *))graphics("_CGImageDestinationFinalize");
    if (!url || !data_create || !string || !number || !dictionary || !release || !destination || !add_image || !finalize) return false;
    const char *path = exporter->output_path;
    void *storage = exporter->output_handle ? data_create(NULL, 0) : url(NULL, path, strlen(path), false);
    void *jpeg_type = string(NULL, "public.jpeg", 0x08000100);
    void *output = storage && jpeg_type ? destination(storage, jpeg_type, 1, NULL) : NULL;
    release(jpeg_type);
    if (!output) {
        release(storage);
        return false;
    }
    const void *keys[2] = {string(NULL, "kCGImageDestinationLossyCompressionQuality", 0x08000100), NULL};
    float quality = (float)exporter->quality;
    const void *values[2] = {number(NULL, 12, &quality), NULL}; // kCFNumberFloatType
    long count = 1;
    bool with_exif = exporter->exif_enabled && exporter->export_exif_length;
    if (with_exif) {
        void *(*create_exif)(void *, const uint8_t *, size_t) =
            (void *(*)(void *, const uint8_t *, size_t))foundation("_CFDataCreate");
        keys[1] = string(NULL, "PerryJPEGExif", 0x08000100);
        if (create_exif) values[1] = create_exif(NULL, exporter->export_exif, exporter->export_exif_length);
        if (keys[1] && values[1]) count = 2;
    }
    const void *key_callbacks = foundation("_kCFTypeDictionaryKeyCallBacks");
    const void *value_callbacks = foundation("_kCFTypeDictionaryValueCallBacks");
    void *options = keys[0] && values[0] && key_callbacks && value_callbacks ?
        dictionary(NULL, keys, values, count, key_callbacks, value_callbacks) : NULL;
    bool result = false;
    if (!with_exif || (count == 2 && options)) {
        add_image(output, image, options);
        result = finalize(output);
    }
    release(options);
    for (int i = 0; i < 2; ++i) {
        release((void *)values[i]);
        release((void *)keys[i]);
    }
    release(output);
    if (result && exporter->output_handle) {
        size_t (*length)(void *) = (size_t (*)(void *))foundation("_CFDataGetLength");
        const void *(*bytes)(void *) = (const void *(*)(void *))foundation("_CFDataGetBytePtr");
        size_t size = length ? length(storage) : 0;
        const void *encoded = bytes ? bytes(storage) : NULL;
        result = size && encoded && resize_handle(exporter->output_handle, size);
        if (result) {
            memcpy(*exporter->output_handle, encoded, size);
            if (written) *written = size;
        }
    } else if (result && written) {
        struct stat info;
        result = stat(path, &info) == 0;
        if (result) *written = (unsigned long)info.st_size;
    }
    release(storage);
    return result;
}

OSStatus qt_GraphicsExportDoExport(GraphicsInstance *exporter, unsigned long *written) QT_SYMBOL(GraphicsExportDoExport);
OSStatus qt_GraphicsExportDoExport(GraphicsInstance *exporter, unsigned long *written) {
    if (written) *written = 0;
    if (!exporter || (!exporter->output_path && !exporter->output_handle)) return paramErr;
    void *image = exporter->image;
    bool owns_image = image == NULL;
    if (owns_image) {
        void *(*snapshot)(void *) = (void *(*)(void *))graphics("_CGBitmapContextCreateImage");
        void (*release_context)(void *) = (void (*)(void *))graphics("_CGContextRelease");
        if (!snapshot || !release_context) return unimpErr;
        void *bitmap = world_bitmap(world_pixels(exporter->port));
        if (!bitmap) {
            if (tracing()) warn("JPEG export input has no 32-bit graphics world");
            return paramErr;
        }
        image = snapshot(bitmap);
        release_context(bitmap);
    }
    if (!image) return noCodecErr;
    bool success = write_jpeg(image, exporter, written);
    if (tracing()) warn("JPEG export %s: %s", exporter->output_path ? exporter->output_path : "handle",
                       success ? "complete" : "failed");
    if (owns_image) release_image(image);
    return success ? noErr : -36; // ioErr
}
