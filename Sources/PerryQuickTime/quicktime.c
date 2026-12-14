// QuickTime's Movie Toolbox, for programs that play movies into a graphics
// world: a movie is a GStreamer playbin (GStreamer loaded the first time a
// movie is opened), whose video comes out as xRGB frames that MoviesTask
// draws into the movie's GWorld at its box, scaled, and whose sound plays
// on its own. Times are in the movie's time scale, 600 to the second, as
// QuickTime's movies made by its exporters have.

#include "perry_interface.h"

#include <arpa/inet.h>
#include <dlfcn.h>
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

#define QT_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

typedef int16_t OSErr;
typedef int32_t OSStatus;
typedef unsigned char Boolean;
typedef uint32_t OSType;
typedef int32_t TimeValue;

enum {
    noErr = 0, unimpErr = -4, paramErr = -50, memFullErr = -108, fnfErr = -43, invalidMovie = -2010, couldNotResolveDataRef = -2000,
    noCodecErr = -8961, cantFindHandler = -2003,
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

static void *carbon(const char *name) { return lookup_symbol ? lookup_symbol(CARBON, name) : NULL; }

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

// MARK: - GStreamer

enum {
    GST_STATE_NULL = 1, GST_STATE_PAUSED = 3, GST_STATE_PLAYING = 4,
    GST_FORMAT_TIME = 3,
    GST_SEEK_FLAG_FLUSH = 1, GST_SEEK_FLAG_ACCURATE = 2,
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
    void (*object_unref)(void *);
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
    int (*query_position)(void *, int, int64_t *);
    int (*query_duration)(void *, int, int64_t *);
    int (*seek_simple)(void *, int, int, int64_t);
    char *(*filename_to_uri)(const char *, void **);
    void (*g_free)(void *);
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
    BIND(object_unref, core, "gst_object_unref");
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
    BIND(query_position, core, "gst_element_query_position");
    BIND(query_duration, core, "gst_element_query_duration");
    BIND(seek_simple, core, "gst_element_seek_simple");
    BIND(filename_to_uri, glib, "g_filename_to_uri");
    BIND(g_free, glib, "g_free");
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
OSErr qt_GetMoviesError(void) { return noErr; }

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

// MARK: - Movies

typedef struct qt_movie {
    uint32_t magic;
    char *path;
    void *pipeline, *sink;
    int width, height;
    Rect box;
    void *port;
    void *device;
    bool playing, done, active, looping;
    float volume;
    int64_t duration;      // nanoseconds
    TimeValue poster_time;
    void *frame;           // the last sample, drawn each task
    bool fresh;
} qt_movie;

#define QT_MOVIE_MAGIC 0x4d4f4f56u   // 'MOOV'

static qt_movie *movie_from(void *pointer) {
    qt_movie *movie = pointer;
    return movie && movie->magic == QT_MOVIE_MAGIC ? movie : NULL;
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
    gst.set_state(movie->pipeline, GST_STATE_PAUSED);
    int state = 0, pending = 0;
    gst.get_state(movie->pipeline, &state, &pending, 5000000000ull);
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
    if (gst.query_duration(movie->pipeline, GST_FORMAT_TIME, &duration)) movie->duration = duration;
    movie->box = (Rect){0, 0, (int16_t)movie->height, (int16_t)movie->width};
    TRACE("movie %s: %d×%d, %.2f s", movie->path, movie->width, movie->height, movie->duration / 1e9);
    return true;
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
    qt_movie *movie = calloc(1, sizeof *movie);
    if (!movie) return memFullErr;
    movie->magic = QT_MOVIE_MAGIC;
    movie->path = strdup(movie_files[reference]);
    movie->volume = 1;
    movie->active = true;
    if (!movie_open(movie)) {
        free(movie->path);
        free(movie);
        return invalidMovie;
    }
    *out = movie;
    return noErr;
}

void qt_DisposeMovie(qt_movie *movie) QT_SYMBOL(DisposeMovie);
void qt_DisposeMovie(qt_movie *movie) {
    if (!(movie = movie_from(movie))) return;
    if (movie->frame) gst.mini_object_unref(movie->frame);
    if (movie->sink) gst.object_unref(movie->sink);
    if (movie->pipeline) {
        gst.set_state(movie->pipeline, GST_STATE_NULL);
        gst.object_unref(movie->pipeline);
    }
    free(movie->path);
    movie->magic = 0;
    free(movie);
}

void qt_GetMovieBox(qt_movie *movie, Rect *box) QT_SYMBOL(GetMovieBox);
void qt_GetMovieBox(qt_movie *movie, Rect *box) {
    if (box) *box = (movie = movie_from(movie)) ? movie->box : (Rect){0, 0, 0, 0};
}

void qt_SetMovieBox(qt_movie *movie, const Rect *box) QT_SYMBOL(SetMovieBox);
void qt_SetMovieBox(qt_movie *movie, const Rect *box) {
    if ((movie = movie_from(movie)) && box) movie->box = *box;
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

void qt_SetMovieActive(qt_movie *movie, Boolean active) QT_SYMBOL(SetMovieActive);
void qt_SetMovieActive(qt_movie *movie, Boolean active) { if ((movie = movie_from(movie))) movie->active = active; }

void qt_SetMovieActiveSegment(qt_movie *movie, TimeValue start, TimeValue duration) QT_SYMBOL(SetMovieActiveSegment);
void qt_SetMovieActiveSegment(qt_movie *movie, TimeValue start, TimeValue duration) { (void)movie; (void)start; (void)duration; }

void qt_SetMoviePlayHints(qt_movie *movie, uint32_t flags, uint32_t mask) QT_SYMBOL(SetMoviePlayHints);
void qt_SetMoviePlayHints(qt_movie *movie, uint32_t flags, uint32_t mask) { (void)movie; (void)flags; (void)mask; }

/// 0x100 is full volume; a negative one is muted.
void qt_SetMovieVolume(qt_movie *movie, int16_t volume) QT_SYMBOL(SetMovieVolume);
void qt_SetMovieVolume(qt_movie *movie, int16_t volume) {
    if (!(movie = movie_from(movie))) return;
    movie->volume = volume <= 0 ? 0 : volume / 256.0f;
    if (movie->pipeline) gst.object_set(movie->pipeline, "volume", (double)movie->volume, NULL);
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
    movie->playing = true;
    movie->done = false;
    gst.set_state(movie->pipeline, GST_STATE_PLAYING);
}

void qt_StopMovie(qt_movie *movie) QT_SYMBOL(StopMovie);
void qt_StopMovie(qt_movie *movie) {
    if (!(movie = movie_from(movie)) || !movie->pipeline) return;
    movie->playing = false;
    gst.set_state(movie->pipeline, GST_STATE_PAUSED);
}

static void seek_to(qt_movie *movie, int64_t nanoseconds) {
    if (!movie->pipeline) return;
    gst.seek_simple(movie->pipeline, GST_FORMAT_TIME, GST_SEEK_FLAG_FLUSH | GST_SEEK_FLAG_ACCURATE, nanoseconds);
    movie->done = false;
}

void qt_GoToBeginningOfMovie(qt_movie *movie) QT_SYMBOL(GoToBeginningOfMovie);
void qt_GoToBeginningOfMovie(qt_movie *movie) { if ((movie = movie_from(movie))) seek_to(movie, 0); }

void qt_GoToEndOfMovie(qt_movie *movie) QT_SYMBOL(GoToEndOfMovie);
void qt_GoToEndOfMovie(qt_movie *movie) {
    if (!(movie = movie_from(movie))) return;
    seek_to(movie, movie->duration);
    movie->done = true;
}

TimeValue qt_GetMovieDuration(qt_movie *movie) QT_SYMBOL(GetMovieDuration);
TimeValue qt_GetMovieDuration(qt_movie *movie) {
    return (movie = movie_from(movie)) ? (TimeValue)(movie->duration * TIME_SCALE / 1000000000) : 0;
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
TimeValue qt_GetMovieTimeScale(qt_movie *movie) { (void)movie; return TIME_SCALE; }

TimeValue qt_GetMovieTime(qt_movie *movie, TimeRecord *record) QT_SYMBOL(GetMovieTime);
TimeValue qt_GetMovieTime(qt_movie *movie, TimeRecord *record) {
    int64_t position = 0;
    if ((movie = movie_from(movie)) && movie->pipeline) gst.query_position(movie->pipeline, GST_FORMAT_TIME, &position);
    if (movie && movie->done) position = movie->duration;
    TimeValue value = (TimeValue)(position * TIME_SCALE / 1000000000);
    if (record) {
        // A CompTimeValue (wide) is its low word, then its high, on Intel.
        record->value = value;
        record->scale = TIME_SCALE;
        record->base = movie;
    }
    return value;
}

void qt_ConvertTimeScale(TimeRecord *record, int32_t scale) QT_SYMBOL(ConvertTimeScale);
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

void qt_SetMovieTimeValue(qt_movie *movie, TimeValue value) QT_SYMBOL(SetMovieTimeValue);
void qt_SetMovieTimeValue(qt_movie *movie, TimeValue value) {
    if ((movie = movie_from(movie))) seek_to(movie, (int64_t)value * 1000000000 / TIME_SCALE);
}

/// A movie's time base is the movie; its flags say whether it loops.
void *qt_GetMovieTimeBase(qt_movie *movie) QT_SYMBOL(GetMovieTimeBase);
void *qt_GetMovieTimeBase(qt_movie *movie) { return movie_from(movie); }

uint32_t qt_GetTimeBaseFlags(qt_movie *base) QT_SYMBOL(GetTimeBaseFlags);
uint32_t qt_GetTimeBaseFlags(qt_movie *base) { return (base = movie_from(base)) && base->looping ? 1 : 0; }   // loopTimeBase

void qt_SetTimeBaseFlags(qt_movie *base, uint32_t flags) QT_SYMBOL(SetTimeBaseFlags);
void qt_SetTimeBaseFlags(qt_movie *base, uint32_t flags) { if ((base = movie_from(base))) base->looping = flags & 1; }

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
    // A window's port is shown.
    void *(*window_of)(void *) = (void *(*)(void *))carbon("_GetWindowFromPort");
    void (*flush)(void *, void *) = (void (*)(void *, void *))carbon("_QDFlushPortBuffer");
    if (window_of && flush && window_of(movie->port)) flush(movie->port, NULL);
}

/// Plays the movie on: its next frame drawn, its end noticed (and looped).
void qt_MoviesTask(qt_movie *movie, long milliseconds) QT_SYMBOL(MoviesTask);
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
    if (movie->fresh && movie->active) {
        draw(movie);
        movie->fresh = false;
    }
    void *bus = gst.get_bus(movie->pipeline);
    void *message = bus ? gst.bus_pop_filtered(bus, GST_MESSAGE_EOS | GST_MESSAGE_ERROR) : NULL;
    if (bus) gst.object_unref(bus);
    if (message) {
        gst.mini_object_unref(message);
        if (movie->looping) seek_to(movie, 0);
        else {
            movie->done = true;
            movie->playing = false;
        }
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

// MARK: - Graphics importers

#define CORE_SERVICES "/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices"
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
static void *foundation(const char *name) {
    return lookup_symbol ? lookup_symbol("/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation", name) : NULL;
}

static void release_cf(void *object) {
    void (*release)(void *) = (void (*)(void *))foundation("_CFRelease");
    if (object && release) release(object);
}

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
    OSErr (*resolve)(const void *, const void *, void *, uint8_t *) =
        (OSErr (*)(const void *, const void *, void *, uint8_t *))carbon("_FSResolveAlias");
    OSStatus (*ref_path)(const void *, char *, uint32_t) =
        (OSStatus (*)(const void *, char *, uint32_t))carbon("_FSRefMakePath");
    uint8_t ref[80], changed;
    char path[PATH_MAX];
    if (!resolve || !ref_path || resolve(NULL, alias, ref, &changed) != noErr ||
        ref_path(ref, path, sizeof path) != noErr) return fnfErr;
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
    if (type == 0x616c6973) return (OSErr)import_alias(data, instance); // 'alis'
    if (type != handle_data_ref || handle_size(data) < (long)sizeof(void *)) return cantFindHandler;
    const uint8_t *const *handle;
    memcpy(&handle, *data, sizeof handle);
    return (OSErr)import_handle(handle, NULL, instance);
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

typedef struct { MovieUserDataItem *first; } MovieUserData;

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
    if (!data || size < 0 || !type || index <= 0) return paramErr;
    MovieUserDataItem **link = &data->first;
    while (*link) {
        if ((*link)->type == type && --index == 0) break;
        link = &(*link)->next;
    }
    if (!*link && index != 1) return -2026;
    return write_user_data(link, type, bytes, (size_t)size);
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

// MARK: - Uncompressed image sequences

enum { raw_codec = 0x72617720, invalid_sequence = -8998 };

static const MatrixRecord identity_matrix = {{
    {65536, 0, 0}, {0, 65536, 0}, {0, 0, 1 << 30},
}};

void qt_SetIdentityMatrix(MatrixRecord *matrix) QT_SYMBOL(SetIdentityMatrix);
void qt_SetIdentityMatrix(MatrixRecord *matrix) {
    if (matrix) *matrix = identity_matrix;
}

static int32_t matrix_fixed(double value) {
    return (int32_t)fmax(INT32_MIN, fmin(INT32_MAX, round(value)));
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

typedef struct ImageSequence {
    struct ImageSequence *next;
    uint32_t id;
    void *port;
    Rect source;
    int source_width, source_height;
    // Inverse affine transform, from destination to source pixel coordinates.
    double a, b, c, d, tx, ty;
} ImageSequence;

static ImageSequence *sequences;
static uint32_t next_sequence;
static pthread_mutex_t sequences_lock = PTHREAD_MUTEX_INITIALIZER;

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
    const ImageDescription *desc = description ? *description : NULL;
    if (!desc || desc->size < sizeof(*desc) || !port || desc->width <= 0 || desc->height <= 0)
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
    ImageSequence *sequence = malloc(sizeof(*sequence));
    if (!sequence) return memFullErr;
    *sequence = (ImageSequence){
        .port = port, .source = rect, .source_width = desc->width, .source_height = desc->height,
        .a = d / determinant, .b = -b / determinant, .c = -c / determinant, .d = a / determinant,
        .tx = (c * ty - d * tx) / determinant, .ty = (b * tx - a * ty) / determinant,
    };
    pthread_mutex_lock(&sequences_lock);
    if (++next_sequence == 0) ++next_sequence;
    sequence->id = *id = next_sequence;
    sequence->next = sequences;
    sequences = sequence;
    pthread_mutex_unlock(&sequences_lock);
    return noErr;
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
    size_t source_stride = (size_t)size / state.source_height;
    if (size % state.source_height || source_stride < (size_t)state.source_width * 4) return paramErr;
    PixMap *map = world_pixels(state.port);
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

OSErr qt_CDSequenceEnd(uint32_t id) QT_SYMBOL(CDSequenceEnd);
OSErr qt_CDSequenceEnd(uint32_t id) {
    pthread_mutex_lock(&sequences_lock);
    ImageSequence **link = &sequences;
    while (*link && (*link)->id != id) link = &(*link)->next;
    ImageSequence *item = *link;
    if (item) *link = item->next;
    pthread_mutex_unlock(&sequences_lock);
    if (!item) return invalid_sequence;
    free(item);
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
