// libPerryiPod: the provider for /System/Library/PrivateFrameworks/iPod.framework.
//
// Apple's framework asks a server of Mac OS X for the iPods that are plugged
// in, over Mach messages, which don't pass between processes here. This one
// reads them from the machine's USB volumes instead: an Apple drive that calls
// itself "iPod" and is mounted. iTunes registers for events and then asks for
// the iPods that are connected; no events are sent yet, so an iPod plugged in
// or unmounted later is not noticed.

#include "PerryiPod.h"

#include "CHardwareVolumes.h"
#include "perry_interface.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define IPOD_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

#define CORE_FOUNDATION "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"

enum { IPOD_PARAMETER_ERROR = -25171, IPOD_NOT_FOUND_ERROR = -25179 };
enum { UTF8 = 0x08000100, MAX_VOLUMES = 64 };

// An iPod reference is a CFData holding one of these, so that a program
// retains, releases and compares it as it does Apple's.
struct ipod {
    uint64_t identifier;
    char mount_point[HWVOL_PATH_SIZE];
    char revision[16];
};

static void *(*lookup)(const char *library, const char *name);

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
    (void)name;
    return NULL;
}

__attribute__((visibility("default")))
void perry_provider_startup(const perry_startup_info *info) {
    if (info->version >= 2) lookup = info->lookup_symbol;
}

static void *core_foundation(const char *name) {
    return lookup ? lookup(CORE_FOUNDATION, name) : NULL;
}

static const void *make_data(const void *bytes, long length) {
    const void *(*create)(const void *, const void *, long) =
        (const void *(*)(const void *, const void *, long))core_foundation("_CFDataCreate");
    return create ? create(NULL, bytes, length) : NULL;
}

static const void *data_bytes(const void *data) {
    const void *(*bytes)(const void *) = (const void *(*)(const void *))core_foundation("_CFDataGetBytePtr");
    return data && bytes ? bytes(data) : NULL;
}

static const void *make_string(const char *text) {
    const void *(*create)(const void *, const char *, uint32_t) =
        (const void *(*)(const void *, const char *, uint32_t))core_foundation("_CFStringCreateWithCString");
    return create ? create(NULL, text, UTF8) : NULL;
}

/// The unique ID Apple's framework gives is the iPod's FireWire GUID, which a
/// disk-mode iPod reports as its USB serial number.
static uint64_t identifier(const char *serial) {
    char *end = NULL;
    uint64_t value = strtoull(serial, &end, 16);
    if (end != serial && *end == 0 && value) return value;
    value = 14695981039346656037ULL;
    for (const char *c = serial; *c; c++) value = (value ^ (uint8_t)*c) * 1099511628211ULL;
    return value;
}

/// Fills `pods` with the iPods connected, at most `capacity`.
static size_t connected(struct ipod *pods, size_t capacity) {
    static const char apple[] = "iPod";
    struct hwvol_volume *volumes = calloc(MAX_VOLUMES, sizeof(*volumes));
    if (!volumes) return 0;
    size_t total = hwvol_list(NULL, volumes, MAX_VOLUMES), count = 0;
    for (size_t i = 0; i < total && i < MAX_VOLUMES && count < capacity; i++) {
        const struct hwvol_volume *volume = &volumes[i];
        if (volume->usb_vendor_id != 0x05ac || strcmp(volume->model, apple) != 0 || !volume->mount_point[0])
            continue;
        struct ipod *pod = &pods[count++];
        memset(pod, 0, sizeof(*pod));
        pod->identifier = identifier(volume->usb_serial);
        snprintf(pod->mount_point, sizeof(pod->mount_point), "%s", volume->mount_point);
        snprintf(pod->revision, sizeof(pod->revision), "%s", volume->revision);
    }
    free(volumes);
    if (getenv("PERRY_DISC_TRACE"))
        for (size_t i = 0; i < count; i++)
            fprintf(stderr, "perry: iPod: connected at %s\n", pods[i].mount_point);
    return count;
}

// MARK: - Registration

typedef void (*ipod_callback)(const void *pod, int event, const void *information, void *context);

int ipod_register(void *run_loop, const void *modes, ipod_callback callback, void *context)
    IPOD_SYMBOL(iPodRegisterWithServer);
int ipod_register(void *run_loop, const void *modes, ipod_callback callback, void *context) {
    (void)modes, (void)context;
    return run_loop && callback ? 0 : IPOD_PARAMETER_ERROR;
}

int ipod_unregister(void) IPOD_SYMBOL(iPodUnregisterFromServer);
int ipod_unregister(void) { return 0; }

// MARK: - Devices

int ipod_copy_connected(const void **pods) IPOD_SYMBOL(iPodCopyConnected);
int ipod_copy_connected(const void **pods) {
    if (!pods) return IPOD_PARAMETER_ERROR;
    void *(*create)(const void *, long, const void *) =
        (void *(*)(const void *, long, const void *))core_foundation("_CFArrayCreateMutable");
    void (*append)(void *, const void *) = (void (*)(void *, const void *))core_foundation("_CFArrayAppendValue");
    void (*release)(const void *) = (void (*)(const void *))core_foundation("_CFRelease");
    const void *callbacks = core_foundation("_kCFTypeArrayCallBacks");
    if (!create || !append || !release || !callbacks) return IPOD_NOT_FOUND_ERROR;
    struct ipod *found = calloc(MAX_VOLUMES, sizeof(*found));
    void *array = found ? create(NULL, 0, callbacks) : NULL;
    if (!array) {
        free(found);
        return IPOD_NOT_FOUND_ERROR;
    }
    size_t count = connected(found, MAX_VOLUMES);
    for (size_t i = 0; i < count; i++) {
        const void *pod = make_data(&found[i], sizeof(found[i]));
        if (!pod) continue;
        append(array, pod);
        release(pod);
    }
    free(found);
    *pods = array;
    return 0;
}

uint64_t ipod_unique_id(const void *pod) IPOD_SYMBOL(iPodGetUniqueID);
uint64_t ipod_unique_id(const void *pod) {
    const struct ipod *data = data_bytes(pod);
    return data ? data->identifier : 0;
}

int ipod_copy_mount_point(const void *pod, const void **url) IPOD_SYMBOL(iPodCopyMountpoint);
int ipod_copy_mount_point(const void *pod, const void **url) {
    const struct ipod *data = data_bytes(pod);
    if (!data || !url) return IPOD_PARAMETER_ERROR;
    const void *(*create)(const void *, const uint8_t *, long, uint8_t) =
        (const void *(*)(const void *, const uint8_t *, long, uint8_t))core_foundation(
            "_CFURLCreateFromFileSystemRepresentation");
    *url = create ? create(NULL, (const uint8_t *)data->mount_point, (long)strlen(data->mount_point), 1) : NULL;
    return *url ? 0 : IPOD_NOT_FOUND_ERROR;
}

/// The name is the volume's, as its directory has it.
int ipod_copy_name(const void *pod, const void **name) IPOD_SYMBOL(iPodCopyName);
int ipod_copy_name(const void *pod, const void **name) {
    const struct ipod *data = data_bytes(pod);
    if (!data || !name) return IPOD_PARAMETER_ERROR;
    const char *last = strrchr(data->mount_point, '/');
    *name = make_string(last && last[1] ? last + 1 : "iPod");
    return *name ? 0 : IPOD_NOT_FOUND_ERROR;
}

int ipod_copy_revision(const void *pod, const void **revision) IPOD_SYMBOL(iPodCopyRevision);
int ipod_copy_revision(const void *pod, const void **revision) {
    const struct ipod *data = data_bytes(pod);
    if (!data || !revision) return IPOD_PARAMETER_ERROR;
    *revision = make_string(data->revision);
    return *revision ? 0 : IPOD_NOT_FOUND_ERROR;
}

// Nothing else here reads the iPod, so there is no one to lock out.
int ipod_acquire_lock(const void *pod) IPOD_SYMBOL(iPodAquireLock);
int ipod_acquire_lock(const void *pod) { return pod ? 0 : IPOD_PARAMETER_ERROR; }

int ipod_release_lock(const void *pod) IPOD_SYMBOL(iPodReleaseLock);
int ipod_release_lock(const void *pod) { return pod ? 0 : IPOD_PARAMETER_ERROR; }

// MARK: - Preferences

// Three switches the server keeps for each iPod, numbered 1 to 3. They are
// kept for as long as the program runs.
struct preference {
    uint64_t identifier;
    uint8_t values[3];
};

static struct preference preferences[MAX_VOLUMES];
static size_t preference_count;

static struct preference *preference_for(uint64_t id) {
    for (size_t i = 0; i < preference_count; i++)
        if (preferences[i].identifier == id) return &preferences[i];
    if (preference_count == MAX_VOLUMES) return NULL;
    preferences[preference_count].identifier = id;
    return &preferences[preference_count++];
}

// A preference reference is a CFData of the three values, changed in place.
int ipod_copy_preferences(const void *pod, const void **reference) IPOD_SYMBOL(iPodCopyPreferences);
int ipod_copy_preferences(const void *pod, const void **reference) {
    const struct ipod *data = data_bytes(pod);
    if (!data || !reference) return IPOD_PARAMETER_ERROR;
    struct preference *kept = preference_for(data->identifier);
    *reference = kept ? make_data(kept->values, sizeof(kept->values)) : NULL;
    return *reference ? 0 : IPOD_NOT_FOUND_ERROR;
}

int ipod_set_preferences(const void *pod, const void *reference) IPOD_SYMBOL(iPodSetPreferences);
int ipod_set_preferences(const void *pod, const void *reference) {
    const struct ipod *data = data_bytes(pod);
    const uint8_t *values = data_bytes(reference);
    if (!data || !values) return IPOD_PARAMETER_ERROR;
    struct preference *kept = preference_for(data->identifier);
    if (!kept) return IPOD_NOT_FOUND_ERROR;
    memcpy(kept->values, values, sizeof(kept->values));
    return 0;
}

void ipod_preference_get(const void *reference, int key, uint8_t *value) IPOD_SYMBOL(iPodPreferenceGetValue);
void ipod_preference_get(const void *reference, int key, uint8_t *value) {
    const uint8_t *values = data_bytes(reference);
    if (values && value && key >= 1 && key <= 3) *value = values[key - 1];
}

void ipod_preference_set(const void *reference, int key, const uint8_t *value) IPOD_SYMBOL(iPodPreferenceSetValue);
void ipod_preference_set(const void *reference, int key, const uint8_t *value) {
    uint8_t *values = (uint8_t *)data_bytes(reference);
    if (values && value && key >= 1 && key <= 3) values[key - 1] = *value;
}
