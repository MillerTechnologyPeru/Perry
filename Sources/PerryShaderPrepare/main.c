// perry-shader-prepare: finds the Metal libraries an app ships and makes the
// pipelines of their compute kernels that can be made without the app, so
// that the app's own first launch finds them in metal2vulkan's cache. Run
// apart from the app: a translator crash costs the helper, not the app, and
// none of the app's code has run. See Documentation/Plans/metal-shader-precompile.md.
//
//   perry-shader-prepare [--check] [--force] [--launch [--headless]] <App.app>
//
// With --check it only says whether there is work (see the exit status).
// Otherwise it writes a stamp in the app's container when it finishes, and
// says what it did on stdout, a line at a time:
//
//   found <libraries> <functions>
//   prepared <done> <of> <kernel>
//   unsupported <library>: <function>: <why>
//   unreadable <library>: <why>
//   result libraries=… functions=… vertex=… fragment=… kernel=… other=…
//          prepared=… unsupported=… skipped=… unreadable=…
//
// Exit status: 0 done (or, with --check, nothing to do), 1 no Metal device,
// 2 a usage or bundle error, 3 with --check, work to do, 4 with --check or
// when run, the bundle has no Metal library, 5 skipped by the user or given
// up on (no stamp is written).
//
// --launch is how the loader runs it, before an app starts: quiet, with a
// window that says what is happening and lets the user skip it, and nothing
// at all when there is no display (--headless works without a window). It
// gives up on a kernel that takes more than two minutes.

#define _GNU_SOURCE
#include "bundle.h"
#include "log.h"
#include "perry_metal.h"
#include "window.h"

#include <dirent.h>
#include <pthread.h>
#include <time.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <unistd.h>

enum { exit_done = 0, exit_unavailable = 1, exit_usage = 2, exit_work = 3, exit_nothing = 4, exit_skipped = 5 };

// MTLFunctionType.
enum { function_vertex = 1, function_fragment = 2, function_kernel = 3 };

// MARK: Files

typedef struct library_file {
    char *path;        // from the bundle's root
    uint8_t *bytes;
    size_t length;
    uint64_t hash;
} library_file;

static void make_directories(const char *path) {
    char partial[PATH_MAX];
    snprintf(partial, sizeof(partial), "%s", path);
    for (char *slash = partial + 1; *slash; slash++) {
        if (*slash != '/')
            continue;
        *slash = 0;
        mkdir(partial, 0755);
        *slash = '/';
    }
    mkdir(partial, 0755);
}

/// FNV-1a: a change detector, not a signature.
static uint64_t fnv1a(const uint8_t *bytes, size_t length) {
    uint64_t hash = 0xcbf29ce484222325ull;
    for (size_t i = 0; i < length; i++)
        hash = (hash ^ bytes[i]) * 0x100000001b3ull;
    return hash;
}

static bool read_file(const char *path, uint8_t **bytes, size_t *length) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return false;
    struct stat status;
    if (fstat(fd, &status) != 0 || !S_ISREG(status.st_mode)) {
        close(fd);
        return false;
    }
    uint8_t *buffer = malloc((size_t)status.st_size + 1);
    size_t have = 0;
    while (buffer && have < (size_t)status.st_size) {
        ssize_t got = read(fd, buffer + have, (size_t)status.st_size - have);
        if (got <= 0)
            break;
        have += (size_t)got;
    }
    close(fd);
    if (!buffer || have != (size_t)status.st_size) {
        free(buffer);
        return false;
    }
    *bytes = buffer;
    *length = have;
    return true;
}

static int compare_files(const void *a, const void *b) {
    return strcmp(((const library_file *)a)->path, ((const library_file *)b)->path);
}

static library_file *files;
static size_t file_count, file_capacity;

static void add_file(const char *path) {
    if (file_count == file_capacity) {
        file_capacity = file_capacity ? file_capacity * 2 : 16;
        files = realloc(files, file_capacity * sizeof(library_file));
        if (!files)
            perry_fatal("out of memory");
    }
    memset(&files[file_count], 0, sizeof(library_file));
    files[file_count++].path = strdup(path);
}

/// Every .metallib under `directory`, which is `prefix` from the bundle's
/// root. A link to a directory is not followed.
static void find_libraries(const char *root, const char *prefix, int depth) {
    char directory[PATH_MAX];
    snprintf(directory, sizeof(directory), "%s%s%s", root, *prefix ? "/" : "", prefix);
    DIR *handle = opendir(directory);
    if (!handle)
        return;
    struct dirent *entry;
    while ((entry = readdir(handle))) {
        if (entry->d_name[0] == '.' && (!entry->d_name[1] || (entry->d_name[1] == '.' && !entry->d_name[2])))
            continue;
        char relative[PATH_MAX], full[PATH_MAX * 2];
        snprintf(relative, sizeof(relative), "%s%s%s", prefix, *prefix ? "/" : "", entry->d_name);
        snprintf(full, sizeof(full), "%s/%s", root, relative);
        struct stat status;
        if (lstat(full, &status) != 0)
            continue;
        if (S_ISDIR(status.st_mode) && depth < 16) {
            find_libraries(root, relative, depth + 1);
        } else if (S_ISREG(status.st_mode)) {
            size_t length = strlen(entry->d_name);
            if (length > 9 && strcmp(entry->d_name + length - 9, ".metallib") == 0)
                add_file(relative);
        }
    }
    closedir(handle);
}

// MARK: The stamp and the skip list

static char stamp_directory[PATH_MAX];

typedef struct buffer {
    char *text;
    size_t length, capacity;
} buffer;

static void append(buffer *out, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void append(buffer *out, const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    va_list again;
    va_copy(again, arguments);
    int needed = vsnprintf(NULL, 0, format, again);
    va_end(again);
    if (out->length + (size_t)needed + 1 > out->capacity) {
        out->capacity = (out->length + (size_t)needed + 1) * 2;
        out->text = realloc(out->text, out->capacity);
        if (!out->text)
            perry_fatal("out of memory");
    }
    vsnprintf(out->text + out->length, out->capacity - out->length, format, arguments);
    va_end(arguments);
    out->length += (size_t)needed;
}

/// What a stamp holds: what the prepared pipelines depend on. Perry's own
/// version is this program, and the translator's is its library and ABI.
static void describe(buffer *out, const perry_bundle *bundle, const perry_m2v *m2v, perry_m2v_handle device) {
    append(out, "perry-shader-stamp 1\n");
    const char *version = perry_plist_get_string(bundle->info, "CFBundleVersion");
    const char *short_version = perry_plist_get_string(bundle->info, "CFBundleShortVersionString");
    append(out, "app %s %s\n", version ? version : "-", short_version ? short_version : "-");
    Dl_info info;
    struct stat status;
    if (dladdr((void *)m2v->copy_all_devices, &info) && info.dli_fname && stat(info.dli_fname, &status) == 0)
        append(out, "metal2vulkan %lld %lld\n", (long long)status.st_size, (long long)status.st_mtime);
    char self[PATH_MAX];
    ssize_t length = readlink("/proc/self/exe", self, sizeof(self) - 1);
    if (length > 0) {
        self[length] = 0;
        if (stat(self, &status) == 0)
            append(out, "perry %lld %lld\n", (long long)status.st_size, (long long)status.st_mtime);
    }
    perry_m2v_device_properties properties;
    memset(&properties, 0, sizeof(properties));
    m2v->device_properties_get(device, &properties);
    append(out, "device %08x %08x ", properties.vendor_id, properties.device_id);
    for (int i = 0; i < 16; i++)
        append(out, "%02x", properties.device_uuid[i]);
    append(out, "\n");
    for (size_t i = 0; i < file_count; i++)
        append(out, "library %s %zu %016llx\n", files[i].path, files[i].length, (unsigned long long)files[i].hash);
    // The pipelines the app made, which are made again when they change.
    char manifest[PATH_MAX + 16];
    snprintf(manifest, sizeof(manifest), "%s/manifest", stamp_directory);
    uint8_t *bytes = NULL;
    size_t size = 0;
    if (read_file(manifest, &bytes, &size)) {
        append(out, "manifest %zu %016llx\n", size, (unsigned long long)fnv1a(bytes, size));
        free(bytes);
    } else {
        append(out, "manifest none\n");
    }
}

static void stamp_path(const char *name, char *path, size_t size) {
    snprintf(path, size, "%s/%s", stamp_directory, name);
}

static bool stamp_current(const buffer *wanted) {
    char path[PATH_MAX + 16];
    stamp_path("stamp", path, sizeof(path));
    uint8_t *bytes = NULL;
    size_t length = 0;
    if (!read_file(path, &bytes, &length))
        return false;
    bool same = length == wanted->length && memcmp(bytes, wanted->text, length) == 0;
    free(bytes);
    return same;
}

static void write_stamp(const buffer *stamp) {
    char path[PATH_MAX + 32], temporary[PATH_MAX + 48];
    stamp_path("stamp", path, sizeof(path));
    snprintf(temporary, sizeof(temporary), "%s.%d", path, (int)getpid());
    FILE *out = fopen(temporary, "w");
    if (!out) {
        perry_warn("cannot write %s: %s", temporary, strerror(errno));
        return;
    }
    fwrite(stamp->text, 1, stamp->length, out);
    if (fclose(out) != 0 || rename(temporary, path) != 0) {
        perry_warn("cannot write %s: %s", path, strerror(errno));
        unlink(temporary);
    }
}

// The kernel being made is written to `converting` before the work and
// removed after. A file left there is a crash: its kernel is added to `skip`
// and left out from then on.

static void note_crash(void) {
    char converting[PATH_MAX + 16], skip[PATH_MAX + 16];
    stamp_path("converting", converting, sizeof(converting));
    stamp_path("skip", skip, sizeof(skip));
    uint8_t *bytes = NULL;
    size_t length = 0;
    if (!read_file(converting, &bytes, &length))
        return;
    FILE *out = fopen(skip, "a");
    if (out) {
        fwrite(bytes, 1, length, out);
        fclose(out);
    }
    free(bytes);
    unlink(converting);
}

static char *skipped_text;

static void load_skips(void) {
    char skip[PATH_MAX + 16];
    stamp_path("skip", skip, sizeof(skip));
    size_t length = 0;
    uint8_t *bytes = NULL;
    if (read_file(skip, &bytes, &length)) {
        bytes[length] = 0;
        skipped_text = (char *)bytes;
    }
}

/// The skip list's line for a kernel or a pipeline: "<library hash> <label>\n".
static bool is_skipped(uint64_t hash, const char *label) {
    if (!skipped_text)
        return false;
    char line[1024];
    snprintf(line, sizeof(line), "%016llx %s\n", (unsigned long long)hash, label);
    return strstr(skipped_text, line) != NULL;
}

// MARK: Preparing

typedef struct kernel_entry {
    size_t file;
    char *name;
    perry_m2v_handle function;
} kernel_entry;

static char *take_error(const perry_m2v *m2v, char *message) {
    if (!message)
        return strdup("no reason given");
    char *copy = strdup(message);
    m2v->string_free(message);
    for (char *c = copy; *c; c++)
        if (*c == '\n')
            *c = ' ';
    return copy;
}

/// What the worker has done, which the main thread reads: for the window, and
/// to give up on a kernel that takes too long.
typedef struct progress {
    pthread_mutex_t lock;
    unsigned libraries, functions, kernels, prepared, unsupported, skipped, unreadable, vertex, fragment, other;
    unsigned replayed, replay_failed;  // pipelines from the manifest
    unsigned done;           // kernels and pipelines looked at
    bool discovered;         // libraries and functions are counted
    bool finished;
    double changed;          // when anything last changed, in seconds
    bool print;              // lines on stdout, as run by hand
} progress;

static progress state = { .lock = PTHREAD_MUTEX_INITIALIZER };

static const perry_m2v *m2v;
static perry_m2v_handle device;
static buffer stamp;

static double now(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (double)time.tv_sec + (double)time.tv_nsec / 1e9;
}

#define UPDATE(...)                                                                                  \
    do {                                                                                             \
        pthread_mutex_lock(&state.lock);                                                             \
        __VA_ARGS__;                                                                                 \
        state.changed = now();                                                                       \
        pthread_mutex_unlock(&state.lock);                                                           \
    } while (0)

#define SAY(...)                                                                                     \
    do {                                                                                             \
        if (state.print) {                                                                           \
            printf(__VA_ARGS__);                                                                     \
            fflush(stdout);                                                                          \
        }                                                                                            \
    } while (0)

// MARK: The manifest

static int hex_digit(char c) {
    if (c >= '0' && c <= '9')
        return c - '0';
    if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
    return -1;
}

static bool decode_hex(const char *text, size_t length, uint8_t *out) {
    if (length % 2)
        return false;
    for (size_t i = 0; i < length; i += 2) {
        int high = hex_digit(text[i]), low = hex_digit(text[i + 1]);
        if (high < 0 || low < 0)
            return false;
        out[i / 2] = (uint8_t)(high << 4 | low);
    }
    return true;
}

/// A function of the manifest: <library hash>/<name>[/<constant>,…]. The
/// library's index in `files`, or -1 when the bundle has no such library.
typedef struct function_spec {
    long library;
    uint64_t hash;
    char name[256];
    perry_m2v_function_constant_value constants[16];
    char constant_names[16][64];
    uint8_t constant_bytes[16][64];
    size_t constant_count;
} function_spec;

static bool parse_function(const char *text, size_t length, function_spec *spec, perry_m2v_handle *libraries) {
    memset(spec, 0, sizeof(*spec));
    if (length < 18 || text[16] != '/')
        return false;
    char hash[17];
    memcpy(hash, text, 16);
    hash[16] = 0;
    spec->hash = strtoull(hash, NULL, 16);
    spec->library = -1;
    for (size_t i = 0; i < file_count; i++)
        if (libraries[i] && files[i].hash == spec->hash)
            spec->library = (long)i;
    const char *name = text + 17, *end = text + length;
    const char *slash = memchr(name, '/', (size_t)(end - name));
    size_t name_length = (size_t)((slash ? slash : end) - name);
    if (name_length == 0 || name_length >= sizeof(spec->name))
        return false;
    memcpy(spec->name, name, name_length);
    if (!slash)
        return true;
    const char *cursor = slash + 1;
    while (cursor < end) {
        const char *comma = memchr(cursor, ',', (size_t)(end - cursor));
        const char *stop = comma ? comma : end;
        const char *at = memchr(cursor, '@', (size_t)(stop - cursor));
        const char *equals = at ? memchr(at, '=', (size_t)(stop - at)) : NULL;
        if (!at || !equals || spec->constant_count == 16)
            return false;
        perry_m2v_function_constant_value *constant = &spec->constants[spec->constant_count];
        size_t key_length = (size_t)(at - cursor);
        if (cursor[0] == '#') {
            constant->index = (uint32_t)strtoul(cursor + 1, NULL, 10);
        } else {
            if (key_length >= 64)
                return false;
            memcpy(spec->constant_names[spec->constant_count], cursor, key_length);
            constant->name = spec->constant_names[spec->constant_count];
        }
        constant->data_type = (uint32_t)strtoul(at + 1, NULL, 10);
        size_t digits = (size_t)(stop - equals - 1);
        if (digits / 2 > 64 || !decode_hex(equals + 1, digits, spec->constant_bytes[spec->constant_count]))
            return false;
        constant->bytes = spec->constant_bytes[spec->constant_count];
        constant->length = digits / 2;
        spec->constant_count++;
        cursor = stop + 1;
    }
    return true;
}

static perry_m2v_handle make_function(function_spec *spec, perry_m2v_handle *libraries, char **why) {
    // The constants point into the spec, which has moved since it was parsed.
    for (size_t i = 0; i < spec->constant_count; i++) {
        if (spec->constants[i].name)
            spec->constants[i].name = spec->constant_names[i];
        spec->constants[i].bytes = spec->constant_bytes[i];
    }
    char *error = NULL;
    perry_m2v_handle function = spec->constant_count
        ? m2v->library_new_function_with_constant_values(libraries[spec->library], spec->name, spec->constants,
                                                          spec->constant_count, &error)
        : m2v->library_new_function_with_name(libraries[spec->library], spec->name, &error);
    if (!function)
        *why = take_error(m2v, error);
    else if (error)
        m2v->string_free(error);
    return function;
}

typedef struct replay_entry {
    bool render, has_fragment;
    function_spec vertex, fragment;  // a kernel is `vertex`
    perry_m2v_render_pipeline_descriptor descriptor;
    char label[600];
} replay_entry;

/// The pipelines of the manifest whose libraries the bundle has.
static size_t parse_manifest(uint8_t *bytes, size_t length, perry_m2v_handle *libraries, replay_entry **entries) {
    char header[96];
    snprintf(header, sizeof(header), "perry-shader-manifest 1 %zu\n", sizeof(perry_m2v_render_pipeline_descriptor));
    size_t header_length = strlen(header);
    if (length < header_length || memcmp(bytes, header, header_length) != 0)
        return 0;
    size_t count = 0, capacity = 0;
    const char *cursor = (const char *)bytes + header_length, *end = (const char *)bytes + length;
    while (cursor < end) {
        const char *newline = memchr(cursor, '\n', (size_t)(end - cursor));
        const char *stop = newline ? newline : end;
        const char *line = cursor;
        cursor = newline ? newline + 1 : end;
        if (stop - line < 4 || line[1] != ' ' || (line[0] != 'R' && line[0] != 'K'))
            continue;
        if (count == capacity) {
            capacity = capacity ? capacity * 2 : 64;
            *entries = realloc(*entries, capacity * sizeof(replay_entry));
            if (!*entries)
                perry_fatal("out of memory");
        }
        replay_entry *entry = &(*entries)[count];
        memset(entry, 0, sizeof(*entry));
        if (line[0] == 'K') {
            if (!parse_function(line + 2, (size_t)(stop - line - 2), &entry->vertex, libraries) ||
                entry->vertex.library < 0)
                continue;
            snprintf(entry->label, sizeof(entry->label), "%s", entry->vertex.name);
        } else {
            entry->render = true;
            const char *descriptor_text = line + 2;
            const char *space = memchr(descriptor_text, ' ', (size_t)(stop - descriptor_text));
            if (!space || (size_t)(space - descriptor_text) != 2 * sizeof(entry->descriptor) ||
                !decode_hex(descriptor_text, 2 * sizeof(entry->descriptor), (uint8_t *)&entry->descriptor))
                continue;
            const char *vertex_text = space + 1;
            const char *space2 = memchr(vertex_text, ' ', (size_t)(stop - vertex_text));
            if (!space2 || !parse_function(vertex_text, (size_t)(space2 - vertex_text), &entry->vertex, libraries) ||
                entry->vertex.library < 0)
                continue;
            const char *fragment_text = space2 + 1;
            entry->has_fragment = !(stop - fragment_text == 1 && fragment_text[0] == '-');
            if (entry->has_fragment &&
                (!parse_function(fragment_text, (size_t)(stop - fragment_text), &entry->fragment, libraries) ||
                 entry->fragment.library < 0))
                continue;
            snprintf(entry->label, sizeof(entry->label), "%s/%s", entry->vertex.name,
                     entry->has_fragment ? entry->fragment.name : "-");
        }
        count++;
    }
    return count;
}

/// Makes the pipeline of one entry; false, with the reason in `why`, when it cannot be made.
static bool replay(replay_entry *entry, perry_m2v_handle *libraries, char **why) {
    perry_m2v_handle vertex = make_function(&entry->vertex, libraries, why);
    if (!entry->render) {
        if (!vertex)
            return false;
        perry_m2v_handle pipeline = m2v->device_new_compute_pipeline_state_with_function(device, vertex, why);
        m2v->function_release(vertex);
        if (!pipeline)
            return false;
        m2v->compute_pipeline_release(pipeline);
        return true;
    }
    perry_m2v_handle fragment = NULL;
    if (vertex && entry->has_fragment)
        fragment = make_function(&entry->fragment, libraries, why);
    perry_m2v_handle pipeline = NULL;
    if (vertex && (!entry->has_fragment || fragment)) {
        entry->descriptor.vertex_function = vertex;
        entry->descriptor.fragment_function = fragment;
        pipeline = m2v->device_new_render_pipeline_state(device, &entry->descriptor, why);
    }
    if (fragment)
        m2v->function_release(fragment);
    if (vertex)
        m2v->function_release(vertex);
    if (!pipeline)
        return false;
    m2v->render_pipeline_release(pipeline);
    return true;
}

/// Finds the functions of every library, and then makes the kernels' pipelines.
static void *work(void *unused) {
    (void)unused;
    note_crash();
    load_skips();

    // First every library and function, to know what there is.
    perry_m2v_handle *libraries = calloc(file_count, sizeof(perry_m2v_handle));
    kernel_entry *kernels = NULL;
    size_t kernel_count = 0, kernel_capacity = 0;
    for (size_t i = 0; i < file_count; i++) {
        if (!files[i].bytes) {
            SAY("unreadable %s: cannot read the file\n", files[i].path);
            UPDATE(state.unreadable++);
            continue;
        }
        char *library_error = NULL;
        libraries[i] = m2v->device_new_library_with_data(device, files[i].bytes, files[i].length, &library_error);
        if (!libraries[i]) {
            char *why = take_error(m2v, library_error);
            SAY("unreadable %s: %s\n", files[i].path, why);
            free(why);
            UPDATE(state.unreadable++);
            continue;
        }
        UPDATE(state.libraries++);
        char **names = NULL;
        size_t count = m2v->library_function_names(libraries[i], &names);
        for (size_t n = 0; n < count; n++) {
            char *function_error = NULL;
            perry_m2v_handle function = m2v->library_new_function_with_name(libraries[i], names[n], &function_error);
            uint32_t type = function ? m2v->function_type(function) : 0;
            if (function_error)
                m2v->string_free(function_error);
            if (type == function_kernel) {
                if (kernel_count == kernel_capacity) {
                    kernel_capacity = kernel_capacity ? kernel_capacity * 2 : 64;
                    kernels = realloc(kernels, kernel_capacity * sizeof(kernel_entry));
                    if (!kernels)
                        perry_fatal("out of memory");
                }
                kernels[kernel_count++] = (kernel_entry){ i, strdup(names[n]), function };
                UPDATE(state.functions++);
                continue;
            }
            UPDATE(state.functions++; if (type == function_vertex) state.vertex++;
                   else if (type == function_fragment) state.fragment++; else state.other++);
            if (function)
                m2v->function_release(function);
        }
        m2v->strings_free(names, count);
    }
    char manifest_path[PATH_MAX + 16];
    snprintf(manifest_path, sizeof(manifest_path), "%s/manifest", stamp_directory);
    uint8_t *manifest_bytes = NULL;
    size_t manifest_length = 0;
    replay_entry *replays = NULL;
    size_t replay_count = 0;
    if (read_file(manifest_path, &manifest_bytes, &manifest_length))
        replay_count = parse_manifest(manifest_bytes, manifest_length, libraries, &replays);
    UPDATE(state.kernels = (unsigned)(kernel_count + replay_count); state.discovered = true);
    SAY("found %u %u\n", state.libraries, state.functions);

    // Then the kernels, which need nothing from the app. One that takes
    // function constants is made when the app gives its values.
    char converting[PATH_MAX + 16];
    stamp_path("converting", converting, sizeof(converting));
    for (size_t k = 0; k < kernel_count; k++) {
        const library_file *file = &files[kernels[k].file];
        if (is_skipped(file->hash, kernels[k].name)) {
            SAY("skipped %s: %s: it stopped the helper before\n", file->path, kernels[k].name);
            UPDATE(state.skipped++; state.done++);
            continue;
        }
        FILE *marker = fopen(converting, "w");
        if (marker) {
            fprintf(marker, "%016llx %s\n", (unsigned long long)file->hash, kernels[k].name);
            fclose(marker);
        }
        UPDATE();
        const char *slow = getenv("PERRY_SHADER_PREPARE_SLOW");
        if (slow && atoi(slow) > 0)
            usleep((useconds_t)atoi(slow) * 1000);
        char *pipeline_error = NULL;
        perry_m2v_handle pipeline = m2v->device_new_compute_pipeline_state_with_function(device, kernels[k].function,
                                                                                         &pipeline_error);
        unlink(converting);
        if (pipeline) {
            m2v->compute_pipeline_release(pipeline);
            UPDATE(state.prepared++; state.done++);
        } else {
            char *why = take_error(m2v, pipeline_error);
            SAY("unsupported %s: %s: %s\n", file->path, kernels[k].name, why);
            free(why);
            UPDATE(state.unsupported++; state.done++);
        }
        SAY("prepared %u %zu %s\n", state.prepared, kernel_count, kernels[k].name);
    }

    // And the pipelines the app made, which need its descriptors and
    // function constants: from the manifest of an earlier launch.
    for (size_t r = 0; r < replay_count; r++) {
        replay_entry *entry = &replays[r];
        if (is_skipped(entry->vertex.hash, entry->label)) {
            SAY("skipped manifest: %s: it stopped the helper before\n", entry->label);
            UPDATE(state.skipped++; state.done++);
            continue;
        }
        FILE *marker = fopen(converting, "w");
        if (marker) {
            fprintf(marker, "%016llx %s\n", (unsigned long long)entry->vertex.hash, entry->label);
            fclose(marker);
        }
        UPDATE();
        const char *slow = getenv("PERRY_SHADER_PREPARE_SLOW");
        if (slow && atoi(slow) > 0)
            usleep((useconds_t)atoi(slow) * 1000);
        char *why = NULL;
        bool made = replay(entry, libraries, &why);
        unlink(converting);
        if (made) {
            UPDATE(state.replayed++; state.done++);
        } else {
            SAY("unsupported manifest: %s: %s\n", entry->label, why ? why : "cannot be made");
            UPDATE(state.replay_failed++; state.done++);
        }
        free(why);
        SAY("replayed %u %zu %s\n", state.replayed, replay_count, entry->label);
    }
    free(replays);
    free(manifest_bytes);

    for (size_t k = 0; k < kernel_count; k++) {
        m2v->function_release(kernels[k].function);
        free(kernels[k].name);
    }
    for (size_t i = 0; i < file_count; i++)
        if (libraries[i])
            m2v->library_release(libraries[i]);
    UPDATE(state.finished = true);
    return NULL;
}

/// The window's text, or the wait's: true when the work is done.
static bool poll_progress(void *context, char *status, size_t size, double *fraction) {
    (void)context;
    pthread_mutex_lock(&state.lock);
    if (!state.discovered) {
        snprintf(status, size, "Looking at %u libraries, %u functions", state.libraries, state.functions);
        *fraction = -1;
    } else {
        snprintf(status, size, "Found %u %s, %u functions - Converting %u of %u", state.libraries,
                 state.libraries == 1 ? "library" : "libraries", state.functions,
                 state.done < state.kernels ? state.done + 1 : state.kernels, state.kernels);
        *fraction = state.kernels ? (double)state.done / state.kernels : 1;
    }
    bool finished = state.finished;
    pthread_mutex_unlock(&state.lock);
    return finished;
}

/// How long one step may go without anything changing before it is given up on.
#define STALL_SECONDS 120

static int usage(void) {
    fprintf(stderr, "usage: perry-shader-prepare [--check] [--force] [--launch [--headless]] <App.app>\n");
    return exit_usage;
}

static void print_result(void) {
    printf("result libraries=%u functions=%u vertex=%u fragment=%u kernel=%u other=%u prepared=%u unsupported=%u "
           "skipped=%u unreadable=%u replayed=%u replay-failed=%u\n",
           state.libraries, state.functions, state.vertex, state.fragment, state.kernels, state.other,
           state.prepared, state.unsupported, state.skipped, state.unreadable, state.replayed, state.replay_failed);
}

int main(int argc, char **argv) {
    bool check = false, force = false, launch = false, headless = false;
    const char *target = NULL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--check") == 0)
            check = true;
        else if (strcmp(argv[i], "--force") == 0)
            force = true;
        else if (strcmp(argv[i], "--launch") == 0)
            launch = true;
        else if (strcmp(argv[i], "--headless") == 0)
            headless = true;
        else if (argv[i][0] == '-' || target)
            return usage();
        else
            target = argv[i];
    }
    if (!target || (headless && !launch))
        return usage();
    perry_bundle bundle;
    if (!perry_bundle_open(target, &bundle)) {
        fprintf(stderr, "perry-shader-prepare: %s is not an app bundle\n", target);
        return exit_usage;
    }
    if (!bundle.identifier) {
        if (!launch)
            printf("result libraries=0\n");
        return exit_nothing;
    }

    find_libraries(bundle.path, "", 0);
    qsort(files, file_count, sizeof(library_file), compare_files);
    if (file_count == 0) {
        if (!launch)
            printf("result libraries=0\n");
        return exit_nothing;
    }
    for (size_t i = 0; i < file_count; i++) {
        char full[PATH_MAX * 2];
        snprintf(full, sizeof(full), "%s/%s", bundle.path, files[i].path);
        if (read_file(full, &files[i].bytes, &files[i].length))
            files[i].hash = fnv1a(files[i].bytes, files[i].length);
    }

    // The container is the app's home, where metal2vulkan keeps its cache,
    // as it will when the app runs.
    char container[PATH_MAX];
    perry_bundle_container_path(&bundle, container, sizeof(container));
    make_directories(container);
    setenv("HOME", container, 1);
    snprintf(stamp_directory, sizeof(stamp_directory), "%s/Library/Caches/perry-shaders", container);
    make_directories(stamp_directory);

    // Launched with no display and no say in it, there is nobody to tell.
    if (launch && !headless && !getenv("WAYLAND_DISPLAY") && !getenv("DISPLAY"))
        return exit_done;

    m2v = perry_metal2vulkan();
    if (!m2v) {
        const char *why = perry_metal2vulkan_error();
        if (!launch)
            printf("unavailable %s\n", why ? why : "no metal2vulkan");
        return exit_unavailable;
    }
    perry_m2v_handle devices[8];
    char *message = NULL;
    int64_t device_count = m2v->copy_all_devices(devices, 8, &message);
    if (device_count <= 0) {
        char *why = take_error(m2v, message);
        if (!launch)
            printf("unavailable %s\n", device_count < 0 ? why : "no Metal device");
        return exit_unavailable;
    }
    device = devices[0];
    for (int64_t i = 1; i < device_count; i++)
        m2v->device_release(devices[i]);

    describe(&stamp, &bundle, m2v, device);
    if (!force && stamp_current(&stamp)) {
        if (check)
            printf("current\n");
        return exit_done;
    }
    if (check) {
        printf("stale\n");
        return exit_work;
    }

    state.print = !launch;
    state.changed = now();
    pthread_t worker;
    if (pthread_create(&worker, NULL, work, NULL) != 0) {
        perry_warn("cannot start a thread: %s", strerror(errno));
        return exit_unavailable;
    }

    bool skipped = false;
    if (launch && !headless) {
        const char *name = perry_plist_get_string(bundle.info, "CFBundleDisplayName");
        if (!name)
            name = perry_plist_get_string(bundle.info, "CFBundleName");
        window_result shown = window_run(name ? name : "This app", poll_progress, NULL);
        skipped = shown == window_skipped;
        if (shown == window_unavailable)
            headless = true;  // wait for it out of sight
    } else {
        headless = true;
    }
    // Without a window: wait, and give up on a step that stalls.
    for (;;) {
        char status[8];
        double fraction;
        if (skipped || poll_progress(NULL, status, sizeof(status), &fraction))
            break;
        pthread_mutex_lock(&state.lock);
        bool stalled = now() - state.changed > STALL_SECONDS;
        pthread_mutex_unlock(&state.lock);
        if (stalled) {
            perry_warn("shader preparation stopped answering; starting the app");
            _exit(exit_skipped);
        }
        usleep(50000);
    }
    if (skipped)
        _exit(exit_skipped);  // the worker's step cannot be taken back; no stamp

    pthread_join(worker, NULL);
    // The device goes before the process does, which writes the pipeline cache.
    m2v->device_release(device);
    write_stamp(&stamp);
    if (launch) {
        unsigned failed = state.unsupported + state.replay_failed;
        fprintf(stderr, "perry: prepared %u kernels and %u pipelines from %u libraries of %u functions%s\n",
                state.prepared, state.replayed, state.libraries, state.functions,
                failed ? " (some are not supported; parts of the app may not draw)" : "");
    } else {
        print_result();
    }
    return exit_done;
}
