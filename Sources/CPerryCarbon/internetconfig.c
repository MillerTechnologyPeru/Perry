// Internet Config: the preferences and the table mapping file names and types
// to applications, from before Mac OS X. There are none here, so the table is
// empty and no preference is found. A program that reads the table walks it by
// the count it is given, as iTunes does while starting, so the count must be
// set to 0 and not left as it was.

#include "PerryCarbon.h"

enum { icPrefNotFoundErr = -666 };

static int instance;

OSStatus carbon_ICStart(void **inst, OSType signature) CARBON_SYMBOL(ICStart);
OSStatus carbon_ICStart(void **inst, OSType signature) {
    (void)signature;
    if (inst) *inst = &instance;
    return 0;
}

OSStatus carbon_ICStop(void *inst) CARBON_SYMBOL(ICStop);
OSStatus carbon_ICStop(void *inst) { (void)inst; return 0; }

OSStatus carbon_ICBegin(void *inst, uint8_t permission) CARBON_SYMBOL(ICBegin);
OSStatus carbon_ICBegin(void *inst, uint8_t permission) { (void)inst; (void)permission; return 0; }

OSStatus carbon_ICEnd(void *inst) CARBON_SYMBOL(ICEnd);
OSStatus carbon_ICEnd(void *inst) { (void)inst; return 0; }

OSStatus carbon_ICGetPref(void *inst, const uint8_t *key, uint32_t *attributes, void *buffer, long *size)
    CARBON_SYMBOL(ICGetPref);
OSStatus carbon_ICGetPref(void *inst, const uint8_t *key, uint32_t *attributes, void *buffer, long *size) {
    (void)inst; (void)key; (void)buffer;
    if (attributes) *attributes = 0;
    if (size) *size = 0;
    return icPrefNotFoundErr;
}

OSStatus carbon_ICFindPrefHandle(void *inst, const uint8_t *key, uint32_t *attributes, Handle preference)
    CARBON_SYMBOL(ICFindPrefHandle);
OSStatus carbon_ICFindPrefHandle(void *inst, const uint8_t *key, uint32_t *attributes, Handle preference) {
    (void)inst; (void)key; (void)preference;
    if (attributes) *attributes = 0;
    return icPrefNotFoundErr;
}

// What a program sets is taken and not kept.
OSStatus carbon_ICSetPref(void *inst, const uint8_t *key, uint32_t attributes, const void *buffer, long size)
    CARBON_SYMBOL(ICSetPref);
OSStatus carbon_ICSetPref(void *inst, const uint8_t *key, uint32_t attributes, const void *buffer, long size) {
    (void)inst; (void)key; (void)attributes; (void)buffer; (void)size;
    return 0;
}

OSStatus carbon_ICSetPrefHandle(void *inst, const uint8_t *key, uint32_t attributes, Handle preference)
    CARBON_SYMBOL(ICSetPrefHandle);
OSStatus carbon_ICSetPrefHandle(void *inst, const uint8_t *key, uint32_t attributes, Handle preference) {
    (void)inst; (void)key; (void)attributes; (void)preference;
    return 0;
}

OSStatus carbon_ICCountMapEntries(void *inst, Handle entries, long *count) CARBON_SYMBOL(ICCountMapEntries);
OSStatus carbon_ICCountMapEntries(void *inst, Handle entries, long *count) {
    (void)inst; (void)entries;
    if (count) *count = 0;
    return 0;
}

OSStatus carbon_ICGetMapEntry(void *inst, Handle entries, long position, void *entry) CARBON_SYMBOL(ICGetMapEntry);
OSStatus carbon_ICGetMapEntry(void *inst, Handle entries, long position, void *entry) {
    (void)inst; (void)entries; (void)position; (void)entry;
    return icPrefNotFoundErr;
}

OSStatus carbon_ICAddMapEntry(void *inst, Handle entries, const void *entry) CARBON_SYMBOL(ICAddMapEntry);
OSStatus carbon_ICAddMapEntry(void *inst, Handle entries, const void *entry) {
    (void)inst; (void)entries; (void)entry;
    return 0;
}

OSStatus carbon_ICDeleteMapEntry(void *inst, Handle entries, long position) CARBON_SYMBOL(ICDeleteMapEntry);
OSStatus carbon_ICDeleteMapEntry(void *inst, Handle entries, long position) {
    (void)inst; (void)entries; (void)position;
    return icPrefNotFoundErr;
}

OSStatus carbon_ICMapFilename(void *inst, const uint8_t *name, void *entry) CARBON_SYMBOL(ICMapFilename);
OSStatus carbon_ICMapFilename(void *inst, const uint8_t *name, void *entry) {
    (void)inst; (void)name; (void)entry;
    return icPrefNotFoundErr;
}

OSStatus carbon_ICMapTypeCreator(void *inst, OSType type, OSType creator, const uint8_t *name, void *entry)
    CARBON_SYMBOL(ICMapTypeCreator);
OSStatus carbon_ICMapTypeCreator(void *inst, OSType type, OSType creator, const uint8_t *name, void *entry) {
    (void)inst; (void)type; (void)creator; (void)name; (void)entry;
    return icPrefNotFoundErr;
}

// There is no application here to open a URL with.
OSStatus carbon_ICLaunchURL(void *inst, const uint8_t *hint, const void *data, long length, long *start, long *end)
    CARBON_SYMBOL(ICLaunchURL);
OSStatus carbon_ICLaunchURL(void *inst, const uint8_t *hint, const void *data, long length, long *start, long *end) {
    (void)inst; (void)hint; (void)data; (void)length; (void)start; (void)end;
    return icPrefNotFoundErr;
}
