// The Resource Manager: resource files read whole, their maps parsed, and
// resources given out as the Memory Manager's handles (CoreServices'). A
// file's resources are its resource fork's, which Linux keeps as an
// AppleDouble file beside it ("._name") when they were copied with the file;
// FSOpenResourceFile reads them from the data fork, as .rsrc files keep
// them. Files are searched from the current one back to the first opened,
// as the Resource Manager's chain goes.

#include "PerryCarbon.h"

#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef OSStatus (*EndianFlipper)(OSType, OSType, int16_t, void *, uint32_t, uint8_t, void *);

struct FlipperEntry {
    OSType domain;
    OSType type;
    EndianFlipper procedure;
    void *context;
    struct FlipperEntry *next;
};

static pthread_mutex_t flippers_lock = PTHREAD_MUTEX_INITIALIZER;
static struct FlipperEntry *flippers;
enum { handlerNotFoundErr = -1856 };

static struct FlipperEntry *find_flipper(OSType domain, OSType type) {
    for (struct FlipperEntry *entry = flippers; entry; entry = entry->next) {
        if (entry->domain == domain && entry->type == type) return entry;
    }
    return NULL;
}

OSStatus carbon_CoreEndianInstallFlipper(OSType domain, OSType type, EndianFlipper procedure, void *context)
    CARBON_SYMBOL(CoreEndianInstallFlipper);
OSStatus carbon_CoreEndianInstallFlipper(OSType domain, OSType type, EndianFlipper procedure, void *context) {
    if (!procedure) return paramErr;
    pthread_mutex_lock(&flippers_lock);
    struct FlipperEntry *entry = find_flipper(domain, type);
    if (!entry) {
        entry = malloc(sizeof *entry);
        if (!entry) {
            pthread_mutex_unlock(&flippers_lock);
            return memFullErr;
        }
        *entry = (struct FlipperEntry){ .domain = domain, .type = type, .next = flippers };
        flippers = entry;
    }
    entry->procedure = procedure;
    entry->context = context;
    pthread_mutex_unlock(&flippers_lock);
    return noErr;
}

OSStatus carbon_CoreEndianGetFlipper(OSType domain, OSType type, EndianFlipper *procedure, void **context)
    CARBON_SYMBOL(CoreEndianGetFlipper);
OSStatus carbon_CoreEndianGetFlipper(OSType domain, OSType type, EndianFlipper *procedure, void **context) {
    pthread_mutex_lock(&flippers_lock);
    const struct FlipperEntry *entry = find_flipper(domain, type);
    if (procedure) *procedure = entry ? entry->procedure : NULL;
    if (context) *context = entry ? entry->context : NULL;
    pthread_mutex_unlock(&flippers_lock);
    return entry ? noErr : handlerNotFoundErr;
}

OSStatus carbon_CoreEndianFlipData(OSType domain, OSType type, int16_t id, void *data, size_t length, uint8_t native)
    CARBON_SYMBOL(CoreEndianFlipData);
OSStatus carbon_CoreEndianFlipData(OSType domain, OSType type, int16_t id, void *data, size_t length, uint8_t native) {
    if (length > UINT32_MAX || (length && !data)) return paramErr;
    EndianFlipper procedure;
    void *context;
    OSStatus status = carbon_CoreEndianGetFlipper(domain, type, &procedure, &context);
    if (status != noErr) return status;
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
    return noErr;
#else
    // The callback may register another type, so call it outside the lock.
    return procedure(domain, type, id, data, (uint32_t)length, native, context);
#endif
}
