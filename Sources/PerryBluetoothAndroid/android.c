// libPerryBluetoothAndroid: Perry's Bluetooth PAL (perry_bluetooth_pal.h) for Android, over android.bluetooth.
// The Java side is dev.perry.app.PerryBluetooth (Android/App/PerryBluetooth.java), in the app: it
// drives BluetoothLeScanner and BluetoothGatt, takes tab separated requests and queues what happens
// afterwards as events. This calls it through JNI (SDL's activity owns the VM: SDL_GetAndroidJNIEnv
// attaches the calling thread, and the activity's class loader finds the app's class), and a thread
// of its own takes the events: often while a scan or connection is going, else once in a while.
#define _GNU_SOURCE
#include "perry_bluetooth_pal.h"

#include <dlfcn.h>
#include <jni.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

typedef JNIEnv *(*get_env_function)(void);
typedef jobject (*get_activity_function)(void);

static pthread_mutex_t class_lock = PTHREAD_MUTEX_INITIALIZER;
static get_env_function get_env;
static get_activity_function get_activity;
static jclass bluetooth_class;
static jmethodID command_method;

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

// The app's class, through the activity's loader: a thread of the process's own has only the system's.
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

/// Runs a request in Java, giving its reply, to free(); NULL when Java cannot be reached.
static char *java(const char *request) {
    if (!load_sdl())
        return NULL;
    JNIEnv *env = get_env();
    if (!env)
        return NULL;
    pthread_mutex_lock(&class_lock);
    int ready = load_class(env);
    pthread_mutex_unlock(&class_lock);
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

/// Runs a request whose reply is "ok".
static bool java_ok(const char *request) {
    char *reply = java(request);
    bool ok = reply && strcmp(reply, "ok") == 0;
    free(reply);
    return ok;
}

// MARK: Instance

#define MAX_DEVICES 8

typedef struct {
    char address[24];
    perry_bt_attribute *attributes;
    char **uuids;
    size_t count, capacity;
} database;

typedef struct {
    perry_bt_host host;
    pthread_t thread;
    atomic_bool running;
    atomic_bool scanning;
    atomic_int links;
    atomic_long busy_until;
    int last_state;
    database databases[MAX_DEVICES];
} instance;

static long now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

static void busy(instance *i) { atomic_store(&i->busy_until, now_ms() + 3000); }

static perry_bt_bytes hex_bytes(const char *hex, uint8_t **storage) {
    size_t length = strlen(hex) / 2;
    uint8_t *bytes = malloc(length ? length : 1);
    for (size_t n = 0; n < length; n++) {
        unsigned value = 0;
        sscanf(hex + n * 2, "%2x", &value);
        bytes[n] = (uint8_t)value;
    }
    *storage = bytes;
    return (perry_bt_bytes){bytes, length};
}

static void bytes_hex(perry_bt_bytes value, char *out) {
    for (size_t n = 0; n < value.length; n++)
        sprintf(out + n * 2, "%02x", value.bytes[n]);
    out[value.length * 2] = 0;
}

static database *find_database(instance *i, const char *address, bool create) {
    database *free_slot = NULL;
    for (int n = 0; n < MAX_DEVICES; n++) {
        database *d = &i->databases[n];
        if (d->address[0] && strcmp(d->address, address) == 0)
            return d;
        if (!d->address[0] && !free_slot)
            free_slot = d;
    }
    if (create && free_slot) {
        snprintf(free_slot->address, sizeof(free_slot->address), "%s", address);
        return free_slot;
    }
    return NULL;
}

static void clear_database(database *d) {
    for (size_t n = 0; n < d->count; n++)
        free(d->uuids[n]);
    free(d->uuids);
    free(d->attributes);
    memset(d, 0, sizeof(*d));
}

static void add_attribute(database *d, perry_bt_attribute attribute, const char *uuid) {
    if (d->count == d->capacity) {
        d->capacity = d->capacity ? d->capacity * 2 : 32;
        d->attributes = realloc(d->attributes, d->capacity * sizeof(perry_bt_attribute));
        d->uuids = realloc(d->uuids, d->capacity * sizeof(char *));
    }
    attribute.uuid = d->uuids[d->count] = strdup(uuid);
    d->attributes[d->count++] = attribute;
}

// MARK: Events

/// Splits a line at tabs, in place; the number of fields.
static int split(char *line, char **fields, int capacity) {
    int count = 0;
    char *start = line;
    for (char *c = line;; c++) {
        if (*c == '\t' || *c == 0) {
            bool end = *c == 0;
            *c = 0;
            if (count < capacity)
                fields[count++] = start;
            start = c + 1;
            if (end)
                break;
        }
    }
    return count;
}

static void scanned(instance *i, char **f, int n) {
    if (n < 9 || !i->host.advertisement)
        return;
    perry_bt_advertisement ad;
    memset(&ad, 0, sizeof(ad));
    ad.address = f[1];
    ad.name = f[2][0] ? f[2] : NULL;
    ad.rssi = atoi(f[3]);
    ad.connectable = f[4][0] == '1';
    if (f[5][0]) {
        ad.has_tx_power = true;
        ad.tx_power = atoi(f[5]);
    }
    const char *uuids[32];
    char *uuid_text = f[6];
    while (*uuid_text && ad.service_uuid_count < 32) {
        uuids[ad.service_uuid_count++] = uuid_text;
        char *comma = strchr(uuid_text, ',');
        if (!comma)
            break;
        *comma = 0;
        uuid_text = comma + 1;
    }
    ad.service_uuids = uuids;
    uint8_t *manufacturer = NULL;
    char *colon = strchr(f[7], ':');
    if (colon) {
        *colon = 0;
        ad.has_manufacturer = true;
        ad.manufacturer_id = (uint16_t)atoi(f[7]);
        ad.manufacturer_data = hex_bytes(colon + 1, &manufacturer);
    }
    perry_bt_service_data service[8];
    uint8_t *storage[8];
    char *item = f[8];
    while (*item && ad.service_data_count < 8) {
        char *comma = strchr(item, ',');
        if (comma)
            *comma = 0;
        char *separator = strchr(item, ':');
        if (separator) {
            *separator = 0;
            size_t k = ad.service_data_count++;
            service[k].uuid = item;
            service[k].data = hex_bytes(separator + 1, &storage[k]);
        }
        if (!comma)
            break;
        item = comma + 1;
    }
    ad.service_data = service;
    i->host.advertisement(i->host.context, &ad);
    free(manufacturer);
    for (size_t k = 0; k < ad.service_data_count; k++)
        free(storage[k]);
}

static void handle(instance *i, char *line) {
    char *f[16];
    int n = split(line, f, 16);
    const perry_bt_host *host = &i->host;
    if (n == 0)
        return;
    if (strcmp(f[0], "scan") == 0) {
        scanned(i, f, n);
    } else if (strcmp(f[0], "connected") == 0 && n >= 2) {
        atomic_fetch_add(&i->links, 1);
        if (host->connected)
            host->connected(host->context, f[1]);
    } else if (strcmp(f[0], "disconnected") == 0 && n >= 4) {
        bool was = f[3][0] == '1';
        if (was)
            atomic_fetch_sub(&i->links, 1);
        database *d = find_database(i, f[1], false);
        if (d)
            clear_database(d);
        if (host->disconnected)
            host->disconnected(host->context, f[1], atoi(f[2]), was);
    } else if (strcmp(f[0], "mtu") == 0 && n >= 3) {
        if (host->mtu)
            host->mtu(host->context, f[1], atoi(f[2]));
    } else if (strcmp(f[0], "S") == 0 && n >= 5) {
        database *d = find_database(i, f[1], true);
        if (d)
            add_attribute(d, (perry_bt_attribute){PERRY_BT_SERVICE, atoi(f[2]), PERRY_BT_NONE, PERRY_BT_NONE, NULL, 0, f[4][0] == '1'}, f[3]);
    } else if (strcmp(f[0], "C") == 0 && n >= 6) {
        database *d = find_database(i, f[1], true);
        if (d)
            add_attribute(d, (perry_bt_attribute){PERRY_BT_CHARACTERISTIC, atoi(f[2]), atoi(f[3]), PERRY_BT_NONE, NULL, (unsigned)atoi(f[5]), false}, f[4]);
    } else if (strcmp(f[0], "D") == 0 && n >= 6) {
        database *d = find_database(i, f[1], true);
        if (d)
            add_attribute(d, (perry_bt_attribute){PERRY_BT_DESCRIPTOR, atoi(f[2]), atoi(f[3]), atoi(f[4]), NULL, 0, false}, f[5]);
    } else if (strcmp(f[0], "resolved") == 0 && n >= 2) {
        database *d = find_database(i, f[1], false);
        if (d && host->database)
            host->database(host->context, d->address, d->attributes, d->count);
        if (d)
            clear_database(d);
    } else if (strcmp(f[0], "changed") == 0 && n >= 5) {
        uint8_t *bytes;
        perry_bt_bytes value = hex_bytes(f[4], &bytes);
        if (host->notification)
            host->notification(host->context, f[1], atoi(f[2]), atoi(f[3]), value);
        free(bytes);
    } else if (strcmp(f[0], "done") == 0 && n >= 4) {
        uint8_t *bytes;
        perry_bt_bytes value = hex_bytes(f[3], &bytes);
        if (host->completed)
            host->completed(host->context, strtoull(f[1], NULL, 10), atoi(f[2]), value);
        free(bytes);
    }
}

/// The adapter, as Java says: "supported enabled authorized asked".
static void poll_state(instance *i, bool force) {
    char *reply = java("state");
    if (!reply)
        return;
    char *f[8];
    int n = split(reply, f, 8);
    if (n >= 3) {
        bool supported = f[0][0] == '1', enabled = f[1][0] == '1', authorized = f[2][0] == '1';
        int state = (supported ? 1 : 0) | (enabled ? 2 : 0) | (authorized ? 4 : 0);
        if (force || state != i->last_state) {
            i->last_state = state;
            if (i->host.adapter_changed)
                i->host.adapter_changed(i->host.context, supported, enabled && authorized, authorized);
        }
    }
    free(reply);
}

static void *run(void *argument) {
    instance *i = argument;
    poll_state(i, true);
    while (atomic_load(&i->running)) {
        bool quick = atomic_load(&i->scanning) || atomic_load(&i->links) > 0 || now_ms() < atomic_load(&i->busy_until);
        usleep(quick ? 40000 : 500000);
        if (!atomic_load(&i->running))
            break;
        poll_state(i, false);
        char *events = java("events");
        if (!events)
            continue;
        for (char *line = events; line && *line;) {
            char *end = strchr(line, '\n');
            if (end)
                *end = 0;
            handle(i, line);
            line = end ? end + 1 : NULL;
        }
        free(events);
    }
    return NULL;
}

// MARK: Operations

static void *pal_create(const perry_bt_host *host) {
    instance *i = calloc(1, sizeof(instance));
    if (!i)
        return NULL;
    i->host = *host;
    atomic_store(&i->running, true);
    i->last_state = -1;
    if (pthread_create(&i->thread, NULL, run, i) != 0) {
        free(i);
        return NULL;
    }
    return i;
}

static void pal_destroy(void *instance_pointer) {
    instance *i = instance_pointer;
    atomic_store(&i->running, false);
    pthread_join(i->thread, NULL);
    for (int n = 0; n < MAX_DEVICES; n++)
        clear_database(&i->databases[n]);
    free(i);
}

static void pal_authorize(void *instance_pointer) { java_ok("authorize"); }

static bool pal_scan_start(void *instance_pointer, const char *const *uuids, size_t count, bool duplicates) {
    instance *i = instance_pointer;
    char request[1024] = "scan\tstart\t";
    for (size_t n = 0; n < count && strlen(request) + 40 < sizeof(request); n++) {
        if (n)
            strcat(request, ",");
        strcat(request, uuids[n]);
    }
    strcat(request, duplicates ? "\t1" : "\t0");
    atomic_store(&i->scanning, true);
    busy(i);
    return java_ok(request);
}

static void pal_scan_stop(void *instance_pointer) {
    instance *i = instance_pointer;
    atomic_store(&i->scanning, false);
    java_ok("scan\tstop");
}

static bool pal_connect(void *instance_pointer, const char *address) {
    char request[128];
    snprintf(request, sizeof(request), "connect\t%s", address);
    busy(instance_pointer);
    return java_ok(request);
}

static bool pal_disconnect(void *instance_pointer, const char *address) {
    char request[128];
    snprintf(request, sizeof(request), "disconnect\t%s", address);
    busy(instance_pointer);
    return java_ok(request);
}

static bool pal_read(void *instance_pointer, const char *address, int service, int characteristic, int descriptor, uint64_t request_id) {
    char request[160];
    if (descriptor == PERRY_BT_NONE)
        snprintf(request, sizeof(request), "read\t%s\t%d\t%d\t%llu", address, service, characteristic, (unsigned long long)request_id);
    else
        snprintf(request, sizeof(request), "dread\t%s\t%d\t%d\t%d\t%llu", address, service, characteristic, descriptor, (unsigned long long)request_id);
    busy(instance_pointer);
    return java_ok(request);
}

static bool pal_write(void *instance_pointer, const char *address, int service, int characteristic, int descriptor, bool with_response,
                      perry_bt_bytes value, uint64_t request_id) {
    size_t size = 200 + value.length * 2;
    char *request = malloc(size), *hex = malloc(value.length * 2 + 1);
    bytes_hex(value, hex);
    if (descriptor == PERRY_BT_NONE)
        snprintf(request, size, "write\t%s\t%d\t%d\t%d\t%s\t%llu", address, service, characteristic, with_response ? 0 : 1, hex,
                 (unsigned long long)request_id);
    else
        snprintf(request, size, "dwrite\t%s\t%d\t%d\t%d\t%s\t%llu", address, service, characteristic, descriptor, hex,
                 (unsigned long long)request_id);
    busy(instance_pointer);
    bool ok = java_ok(request);
    free(request);
    free(hex);
    return ok;
}

static bool pal_set_notify(void *instance_pointer, const char *address, int service, int characteristic, bool enabled, uint64_t request_id) {
    char request[160];
    snprintf(request, sizeof(request), "notify\t%s\t%d\t%d\t%d\t%llu", address, service, characteristic, enabled ? 1 : 0, (unsigned long long)request_id);
    busy(instance_pointer);
    return java_ok(request);
}

static bool pal_read_rssi(void *instance_pointer, const char *address, uint64_t request_id) {
    char request[128];
    snprintf(request, sizeof(request), "rssi\t%s\t%llu", address, (unsigned long long)request_id);
    busy(instance_pointer);
    return java_ok(request);
}

static const perry_bt_pal_ops ops = {
    .abi = PERRY_BLUETOOTH_PAL_ABI,
    .create = pal_create,
    .destroy = pal_destroy,
    .authorize = pal_authorize,
    .scan_start = pal_scan_start,
    .scan_stop = pal_scan_stop,
    .connect = pal_connect,
    .disconnect = pal_disconnect,
    .read = pal_read,
    .write = pal_write,
    .set_notify = pal_set_notify,
    .read_rssi = pal_read_rssi,
};

__attribute__((visibility("default"))) const perry_bt_pal_ops *perry_bluetooth_pal(void) { return &ops; }
