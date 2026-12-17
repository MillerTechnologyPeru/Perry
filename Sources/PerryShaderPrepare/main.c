// perry-shader-prepare: finds the Metal libraries an app ships and makes the
// pipelines of their compute kernels that can be made without the app, so
// that the app's own first launch finds them in metal2vulkan's cache. Run
// apart from the app: a translator crash costs the helper, not the app, and
// none of the app's code has run. See Documentation/Plans/metal-shader-precompile.md.
//
//   perry-shader-prepare [--check] [--force] <App.app>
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
// when run, the bundle has no Metal library.

#define _GNU_SOURCE
#include "bundle.h"
#include "log.h"
#include "perry_metal.h"

#include <dirent.h>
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

enum { exit_done = 0, exit_unavailable = 1, exit_usage = 2, exit_work = 3, exit_nothing = 4 };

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
}

static char stamp_directory[PATH_MAX];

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

/// The skip list's line for a kernel: "<library hash> <kernel>\n".
static bool is_skipped(const library_file *file, const char *kernel) {
    if (!skipped_text)
        return false;
    char line[1024];
    snprintf(line, sizeof(line), "%016llx %s\n", (unsigned long long)file->hash, kernel);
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

int main(int argc, char **argv) {
    bool check = false, force = false;
    const char *target = NULL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--check") == 0)
            check = true;
        else if (strcmp(argv[i], "--force") == 0)
            force = true;
        else if (argv[i][0] == '-' || target) {
            fprintf(stderr, "usage: perry-shader-prepare [--check] [--force] <App.app>\n");
            return exit_usage;
        } else
            target = argv[i];
    }
    if (!target) {
        fprintf(stderr, "usage: perry-shader-prepare [--check] [--force] <App.app>\n");
        return exit_usage;
    }
    perry_bundle bundle;
    if (!perry_bundle_open(target, &bundle)) {
        fprintf(stderr, "perry-shader-prepare: %s is not an app bundle\n", target);
        return exit_usage;
    }
    if (!bundle.identifier) {
        printf("result libraries=0\n");
        return exit_nothing;
    }

    find_libraries(bundle.path, "", 0);
    qsort(files, file_count, sizeof(library_file), compare_files);
    if (file_count == 0) {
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

    const perry_m2v *m2v = perry_metal2vulkan();
    if (!m2v) {
        const char *why = perry_metal2vulkan_error();
        printf("unavailable %s\n", why ? why : "no metal2vulkan");
        return exit_unavailable;
    }
    perry_m2v_handle devices[8];
    char *message = NULL;
    int64_t device_count = m2v->copy_all_devices(devices, 8, &message);
    if (device_count <= 0) {
        char *why = take_error(m2v, message);
        printf("unavailable %s\n", device_count < 0 ? why : "no Metal device");
        return exit_unavailable;
    }
    perry_m2v_handle device = devices[0];
    for (int64_t i = 1; i < device_count; i++)
        m2v->device_release(devices[i]);

    buffer stamp = { 0 };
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

    note_crash();
    load_skips();

    // First every library and function, to know what there is.
    perry_m2v_handle *libraries = calloc(file_count, sizeof(perry_m2v_handle));
    kernel_entry *kernels = NULL;
    size_t kernel_count = 0, kernel_capacity = 0;
    unsigned total_functions = 0, vertex = 0, fragment = 0, other = 0, unreadable = 0, found_libraries = 0;
    for (size_t i = 0; i < file_count; i++) {
        if (!files[i].bytes) {
            printf("unreadable %s: cannot read the file\n", files[i].path);
            unreadable++;
            continue;
        }
        char *library_error = NULL;
        libraries[i] = m2v->device_new_library_with_data(device, files[i].bytes, files[i].length, &library_error);
        if (!libraries[i]) {
            char *why = take_error(m2v, library_error);
            printf("unreadable %s: %s\n", files[i].path, why);
            free(why);
            unreadable++;
            continue;
        }
        found_libraries++;
        char **names = NULL;
        size_t count = m2v->library_function_names(libraries[i], &names);
        for (size_t n = 0; n < count; n++) {
            total_functions++;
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
                continue;
            }
            if (type == function_vertex)
                vertex++;
            else if (type == function_fragment)
                fragment++;
            else
                other++;
            if (function)
                m2v->function_release(function);
        }
        m2v->strings_free(names, count);
    }
    printf("found %u %u\n", found_libraries, total_functions);
    fflush(stdout);

    // Then the kernels, which need nothing from the app. One that takes
    // function constants is made when the app gives its values.
    unsigned prepared = 0, unsupported = 0, skipped = 0;
    char converting[PATH_MAX + 16];
    stamp_path("converting", converting, sizeof(converting));
    for (size_t k = 0; k < kernel_count; k++) {
        const library_file *file = &files[kernels[k].file];
        if (is_skipped(file, kernels[k].name)) {
            skipped++;
            printf("skipped %s: %s: it stopped the helper before\n", file->path, kernels[k].name);
            continue;
        }
        FILE *marker = fopen(converting, "w");
        if (marker) {
            fprintf(marker, "%016llx %s\n", (unsigned long long)file->hash, kernels[k].name);
            fclose(marker);
        }
        char *pipeline_error = NULL;
        perry_m2v_handle pipeline = m2v->device_new_compute_pipeline_state_with_function(device, kernels[k].function,
                                                                                         &pipeline_error);
        unlink(converting);
        if (pipeline) {
            m2v->compute_pipeline_release(pipeline);
            prepared++;
        } else {
            char *why = take_error(m2v, pipeline_error);
            printf("unsupported %s: %s: %s\n", file->path, kernels[k].name, why);
            free(why);
            unsupported++;
        }
        printf("prepared %u %zu %s\n", prepared, kernel_count, kernels[k].name);
        fflush(stdout);
    }

    for (size_t k = 0; k < kernel_count; k++) {
        m2v->function_release(kernels[k].function);
        free(kernels[k].name);
    }
    for (size_t i = 0; i < file_count; i++)
        if (libraries[i])
            m2v->library_release(libraries[i]);
    // The device goes before the process does, which writes the pipeline cache.
    m2v->device_release(device);

    write_stamp(&stamp);
    printf("result libraries=%u functions=%u vertex=%u fragment=%u kernel=%zu other=%u prepared=%u unsupported=%u "
           "skipped=%u unreadable=%u\n",
           found_libraries, total_functions, vertex, fragment, kernel_count, other, prepared, unsupported, skipped,
           unreadable);
    return exit_done;
}
