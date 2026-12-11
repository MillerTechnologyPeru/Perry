// The Scrap Manager: scraps of flavors, each a type with flags and bytes.
// The clipboard's scrap is the general pasteboard's: text put in it goes
// to the pasteboard, and text another program put on the pasteboard is
// found in it as 'TEXT' and 'utxt'. The other flavors are this program's
// own. A flavor may be promised, its bytes asked of the scrap's promise
// keeper when they are first wanted.

#include "PerryCarbon.h"

#include <stdlib.h>
#include <string.h>

enum {
    noScrapErr = -100,
    noTypeErr = -102,
    internalScrapErr = -4988,
    duplicateScrapFlavorErr = -4989,
    badScrapRefErr = -4990,
    scrapPromiseNotKeptErr = -4992,
    noScrapPromiseKeeperErr = -4993,
    nilScrapFlavorDataErr = -4994,
    scrapFlavorFlagsMismatchErr = -4995,
    scrapFlavorSizeMismatchErr = -4996,
    illegalScrapFlavorFlagsErr = -4997,
    illegalScrapFlavorTypeErr = -4998,
    illegalScrapFlavorSizeErr = -4999,
};

enum { kScrapFlavorSizeUnknown = -1, kScrapFlavorMaskSenderOnly = 1, kScrapFlavorMaskTranslated = 2, kScrapClearNamedScrap = 1 };

#define SCRAP_MAGIC 0x73637270   // 'scrp'
#define TEXT_FLAVOR 0x54455854   // 'TEXT'
#define UNICODE_FLAVOR 0x75747874   // 'utxt'

typedef struct {
    uint32_t type, flags;
    long size;        // kScrapFlavorSizeUnknown for a promise of no known size
    uint8_t *data;
    bool promised;    // its bytes not yet given
} scrap_flavor;

typedef struct carbon_scrap {
    uint32_t magic;
    char *name;
    bool clipboard;
    scrap_flavor *flavors;
    uint32_t count;
    void *keeper, *keeperData;
    long changeCount;   // the pasteboard's when the scrap and it last agreed
    struct carbon_scrap *next;
} *ScrapRef;

typedef struct { uint32_t flavorType, flavorFlags; } ScrapFlavorInfo;
typedef OSStatus (*ScrapPromiseKeeperProc)(ScrapRef scrap, uint32_t type, void *userData);

static ScrapRef scraps;

static ScrapRef scrap_from(ScrapRef scrap) { return scrap && scrap->magic == SCRAP_MAGIC ? scrap : NULL; }

static ScrapRef named(const char *name) {
    for (ScrapRef scrap = scraps; scrap; scrap = scrap->next)
        if (!strcmp(scrap->name, name)) return scrap;
    ScrapRef scrap = calloc(1, sizeof *scrap);
    if (!scrap) return NULL;
    scrap->magic = SCRAP_MAGIC;
    scrap->name = strdup(name);
    scrap->clipboard = !strcmp(name, "com.apple.scrap.clipboard");
    scrap->changeCount = -1;
    scrap->next = scraps;
    scraps = scrap;
    return scrap;
}

static void clear(ScrapRef scrap) {
    for (uint32_t index = 0; index < scrap->count; index++) free(scrap->flavors[index].data);
    free(scrap->flavors);
    scrap->flavors = NULL;
    scrap->count = 0;
    scrap->keeper = scrap->keeperData = NULL;
}

static scrap_flavor *flavor_of(ScrapRef scrap, uint32_t type) {
    for (uint32_t index = 0; index < scrap->count; index++)
        if (scrap->flavors[index].type == type) return &scrap->flavors[index];
    return NULL;
}

static scrap_flavor *add_flavor(ScrapRef scrap, uint32_t type, uint32_t flags, long size, const void *data) {
    scrap_flavor *grown = realloc(scrap->flavors, (scrap->count + 1) * sizeof *grown);
    if (!grown) return NULL;
    scrap->flavors = grown;
    scrap_flavor *flavor = &grown[scrap->count];
    *flavor = (scrap_flavor){type, flags, size, NULL, data == NULL};
    if (data) {
        flavor->data = malloc(size > 0 ? (size_t)size : 1);
        if (!flavor->data) return NULL;
        memcpy(flavor->data, data, (size_t)size);
    }
    scrap->count++;
    return flavor;
}

// MARK: - The pasteboard

// Mac OS Roman's upper half, as Unicode.
static const uint16_t roman[128] = {
    0x00C4, 0x00C5, 0x00C7, 0x00C9, 0x00D1, 0x00D6, 0x00DC, 0x00E1, 0x00E0, 0x00E2, 0x00E4, 0x00E3, 0x00E5, 0x00E7, 0x00E9, 0x00E8,
    0x00EA, 0x00EB, 0x00ED, 0x00EC, 0x00EE, 0x00EF, 0x00F1, 0x00F3, 0x00F2, 0x00F4, 0x00F6, 0x00F5, 0x00FA, 0x00F9, 0x00FB, 0x00FC,
    0x2020, 0x00B0, 0x00A2, 0x00A3, 0x00A7, 0x2022, 0x00B6, 0x00DF, 0x00AE, 0x00A9, 0x2122, 0x00B4, 0x00A8, 0x2260, 0x00C6, 0x00D8,
    0x221E, 0x00B1, 0x2264, 0x2265, 0x00A5, 0x00B5, 0x2202, 0x2211, 0x220F, 0x03C0, 0x222B, 0x00AA, 0x00BA, 0x03A9, 0x00E6, 0x00F8,
    0x00BF, 0x00A1, 0x00AC, 0x221A, 0x0192, 0x2248, 0x2206, 0x00AB, 0x00BB, 0x2026, 0x00A0, 0x00C0, 0x00C3, 0x00D5, 0x0152, 0x0153,
    0x2013, 0x2014, 0x201C, 0x201D, 0x2018, 0x2019, 0x00F7, 0x25CA, 0x00FF, 0x0178, 0x2044, 0x20AC, 0x2039, 0x203A, 0xFB01, 0xFB02,
    0x2021, 0x00B7, 0x201A, 0x201E, 0x2030, 0x00C2, 0x00CA, 0x00C1, 0x00CB, 0x00C8, 0x00CD, 0x00CE, 0x00CF, 0x00CC, 0x00D3, 0x00D4,
    0xF8FF, 0x00D2, 0x00DA, 0x00DB, 0x00D9, 0x0131, 0x02C6, 0x02DC, 0x00AF, 0x02D8, 0x02D9, 0x02DA, 0x00B8, 0x02DD, 0x02DB, 0x02C7,
};

static id pasteboard(void) {
    carbon_application();
    return SEND(CLASS("NSPasteboard"), "generalPasteboard");
}

static long pasteboard_count(id board) { return board ? ((long (*)(id, SEL))objc_send)(board, SELECTOR("changeCount")) : 0; }

/// Gives the pasteboard a string of UTF-16 units, a Mac's line ends made
/// the pasteboard's.
static void publish(ScrapRef scrap, const uint16_t *units, long count) {
    id board = pasteboard();
    if (!board) return;
    uint16_t *copy = malloc((size_t)(count > 0 ? count : 1) * sizeof *copy);
    if (!copy) return;
    for (long index = 0; index < count; index++) copy[index] = units[index] == '\r' ? '\n' : units[index];
    id string = ((id (*)(id, SEL, const uint16_t *, unsigned long))objc_send)(CLASS("NSString"), SELECTOR("stringWithCharacters:length:"), copy,
                                                                               (unsigned long)count);
    free(copy);
    if (!string) return;
    id type = carbon_string("NSStringPboardType");
    ((long (*)(id, SEL, id, id))objc_send)(board, SELECTOR("declareTypes:owner:"), SEND1(CLASS("NSArray"), "arrayWithObject:", type), NULL);
    ((signed char (*)(id, SEL, id, id))objc_send)(board, SELECTOR("setString:forType:"), string, type);
    scrap->changeCount = pasteboard_count(board);
}

/// Text put in the clipboard's scrap goes to the pasteboard: Unicode text
/// as it is, the Mac's own if there is no other.
static void publish_text(ScrapRef scrap) {
    if (!scrap->clipboard) return;
    scrap_flavor *unicode = flavor_of(scrap, UNICODE_FLAVOR), *text = flavor_of(scrap, TEXT_FLAVOR);
    if (unicode && unicode->data) publish(scrap, (const uint16_t *)unicode->data, unicode->size / 2);
    else if (text && text->data) {
        uint16_t *units = malloc((size_t)(text->size > 0 ? text->size : 1) * sizeof *units);
        if (!units) return;
        for (long index = 0; index < text->size; index++) units[index] = text->data[index] < 0x80 ? text->data[index] : roman[text->data[index] - 0x80];
        publish(scrap, units, text->size);
        free(units);
    }
}

/// What another program put on the pasteboard since the scrap last agreed
/// with it takes the place of the scrap's flavors.
static void refresh(ScrapRef scrap) {
    if (!scrap->clipboard) return;
    id board = pasteboard();
    long count = pasteboard_count(board);
    if (!board || count == scrap->changeCount) return;
    scrap->changeCount = count;
    clear(scrap);
    id string = SEND1(board, "stringForType:", carbon_string("NSStringPboardType"));
    if (!string) return;
    unsigned long length = ((unsigned long (*)(id, SEL))objc_send)(string, SELECTOR("length"));
    uint16_t *units = malloc((length ? length : 1) * sizeof *units);
    uint8_t *text = malloc(length ? length : 1);
    if (units && text) {
        for (unsigned long index = 0; index < length; index++) {
            uint16_t unit = ((uint16_t (*)(id, SEL, unsigned long))objc_send)(string, SELECTOR("characterAtIndex:"), index);
            if (unit == '\n') unit = '\r';
            units[index] = unit;
            text[index] = unit < 0x80 ? (uint8_t)unit : '?';
            for (int high = 0; unit >= 0x80 && high < 128; high++)
                if (roman[high] == unit) text[index] = (uint8_t)(0x80 + high);
        }
        add_flavor(scrap, UNICODE_FLAVOR, 0, (long)(length * 2), units);
        add_flavor(scrap, TEXT_FLAVOR, 0, (long)length, text);
    }
    free(units);
    free(text);
}

// MARK: - Scraps

OSStatus carbon_GetCurrentScrap(ScrapRef *scrap) CARBON_SYMBOL(GetCurrentScrap);
OSStatus carbon_GetCurrentScrap(ScrapRef *scrap) {
    if (!scrap) return paramErr;
    *scrap = named("com.apple.scrap.clipboard");
    return *scrap ? noErr : memFullErr;
}

/// The scrap of a name, the clipboard's and the find scrap among them,
/// emptied first if that is asked.
OSStatus carbon_GetScrapByName(id name, uint32_t options, ScrapRef *scrap) CARBON_SYMBOL(GetScrapByName);
OSStatus carbon_GetScrapByName(id name, uint32_t options, ScrapRef *scrap) {
    if (!name || !scrap) return paramErr;
    const char *utf8 = ((const char *(*)(id, SEL))objc_send)(name, SELECTOR("UTF8String"));
    if (!utf8) return paramErr;
    *scrap = named(utf8);
    if (!*scrap) return memFullErr;
    if (options & kScrapClearNamedScrap) {
        clear(*scrap);
        if ((*scrap)->clipboard) publish(*scrap, NULL, 0);
    }
    return noErr;
}

OSStatus carbon_ClearScrap(ScrapRef *scrap) CARBON_SYMBOL(ClearScrap);
OSStatus carbon_ClearScrap(ScrapRef *scrap) {
    ScrapRef found = scrap ? scrap_from(*scrap) : NULL;
    if (!found) return badScrapRefErr;
    clear(found);
    // The pasteboard is this program's from now, with nothing on it.
    if (found->clipboard) publish(found, NULL, 0);
    return noErr;
}

OSStatus carbon_ClearCurrentScrap(void) CARBON_SYMBOL(ClearCurrentScrap);
OSStatus carbon_ClearCurrentScrap(void) {
    ScrapRef scrap = NULL;
    OSStatus status = carbon_GetCurrentScrap(&scrap);
    return status == noErr ? carbon_ClearScrap(&scrap) : status;
}

OSStatus carbon_LoadScrap(void) CARBON_SYMBOL(LoadScrap);
OSStatus carbon_LoadScrap(void) { return noErr; }

OSStatus carbon_UnloadScrap(void) CARBON_SYMBOL(UnloadScrap);
OSStatus carbon_UnloadScrap(void) { return noErr; }

// MARK: - Flavors

/// Puts a flavor's bytes in a scrap, or with no bytes promises them. A
/// flavor promised before is given its bytes; another of a type the scrap
/// has is refused.
OSStatus carbon_PutScrapFlavor(ScrapRef scrap, uint32_t type, uint32_t flags, long size, const void *data) CARBON_SYMBOL(PutScrapFlavor);
OSStatus carbon_PutScrapFlavor(ScrapRef scrap, uint32_t type, uint32_t flags, long size, const void *data) {
    if (!(scrap = scrap_from(scrap))) return badScrapRefErr;
    if (type == 0) return illegalScrapFlavorTypeErr;
    if (flags & ~(uint32_t)(kScrapFlavorMaskSenderOnly | kScrapFlavorMaskTranslated)) return illegalScrapFlavorFlagsErr;
    if (size < kScrapFlavorSizeUnknown || (data && size < 0)) return illegalScrapFlavorSizeErr;
    // What is on the pasteboard is in the scrap before more is put in.
    refresh(scrap);
    scrap_flavor *flavor = flavor_of(scrap, type);
    if (flavor) {
        if (!flavor->promised) return duplicateScrapFlavorErr;
        if (flavor->flags != flags) return scrapFlavorFlagsMismatchErr;
        if (flavor->size != kScrapFlavorSizeUnknown && flavor->size != size) return scrapFlavorSizeMismatchErr;
        if (!data) return nilScrapFlavorDataErr;
        flavor->data = malloc(size > 0 ? (size_t)size : 1);
        if (!flavor->data) return memFullErr;
        memcpy(flavor->data, data, (size_t)size);
        flavor->size = size;
        flavor->promised = false;
    } else if (!add_flavor(scrap, type, flags, size, data)) return memFullErr;
    if (data && (type == TEXT_FLAVOR || type == UNICODE_FLAVOR)) publish_text(scrap);
    return noErr;
}

/// A promised flavor's bytes, asked of the scrap's promise keeper.
static OSStatus keep(ScrapRef scrap, scrap_flavor *flavor) {
    if (!flavor->promised) return noErr;
    if (!scrap->keeper) return noScrapPromiseKeeperErr;
    uint32_t type = flavor->type;
    OSStatus status = ((ScrapPromiseKeeperProc)scrap->keeper)(scrap, type, scrap->keeperData);
    if (status != noErr) return status;
    // The keeper's PutScrapFlavor may have moved the flavors.
    flavor = flavor_of(scrap, type);
    return flavor && !flavor->promised ? noErr : scrapPromiseNotKeptErr;
}

OSStatus carbon_GetScrapFlavorFlags(ScrapRef scrap, uint32_t type, uint32_t *flags) CARBON_SYMBOL(GetScrapFlavorFlags);
OSStatus carbon_GetScrapFlavorFlags(ScrapRef scrap, uint32_t type, uint32_t *flags) {
    if (!(scrap = scrap_from(scrap))) return badScrapRefErr;
    refresh(scrap);
    scrap_flavor *flavor = flavor_of(scrap, type);
    if (!flavor) return noTypeErr;
    if (flags) *flags = flavor->flags;
    return noErr;
}

OSStatus carbon_GetScrapFlavorSize(ScrapRef scrap, uint32_t type, long *size) CARBON_SYMBOL(GetScrapFlavorSize);
OSStatus carbon_GetScrapFlavorSize(ScrapRef scrap, uint32_t type, long *size) {
    if (!(scrap = scrap_from(scrap))) return badScrapRefErr;
    refresh(scrap);
    scrap_flavor *flavor = flavor_of(scrap, type);
    if (!flavor) return noTypeErr;
    if (flavor->promised && flavor->size == kScrapFlavorSizeUnknown) {
        OSStatus status = keep(scrap, flavor);
        if (status != noErr) return status;
        flavor = flavor_of(scrap, type);
    }
    if (size) *size = flavor->size;
    return noErr;
}

/// Copies a flavor's bytes, as many as there is room for: the count is the
/// room going in, and how many bytes the flavor has coming out.
OSStatus carbon_GetScrapFlavorData(ScrapRef scrap, uint32_t type, long *count, void *destination) CARBON_SYMBOL(GetScrapFlavorData);
OSStatus carbon_GetScrapFlavorData(ScrapRef scrap, uint32_t type, long *count, void *destination) {
    if (!(scrap = scrap_from(scrap))) return badScrapRefErr;
    if (!count) return paramErr;
    refresh(scrap);
    scrap_flavor *flavor = flavor_of(scrap, type);
    if (!flavor) return noTypeErr;
    OSStatus status = keep(scrap, flavor);
    if (status != noErr) return status;
    flavor = flavor_of(scrap, type);
    long copied = *count < flavor->size ? *count : flavor->size;
    if (destination && copied > 0) memcpy(destination, flavor->data, (size_t)copied);
    *count = flavor->size;
    return noErr;
}

OSStatus carbon_GetScrapFlavorCount(ScrapRef scrap, uint32_t *count) CARBON_SYMBOL(GetScrapFlavorCount);
OSStatus carbon_GetScrapFlavorCount(ScrapRef scrap, uint32_t *count) {
    if (!(scrap = scrap_from(scrap))) return badScrapRefErr;
    if (!count) return paramErr;
    refresh(scrap);
    *count = scrap->count;
    return noErr;
}

/// The flavors' types and flags: as many as there is room for, which is
/// the count going in, and how many were given coming out.
OSStatus carbon_GetScrapFlavorInfoList(ScrapRef scrap, uint32_t *count, ScrapFlavorInfo *info) CARBON_SYMBOL(GetScrapFlavorInfoList);
OSStatus carbon_GetScrapFlavorInfoList(ScrapRef scrap, uint32_t *count, ScrapFlavorInfo *info) {
    if (!(scrap = scrap_from(scrap))) return badScrapRefErr;
    if (!count || !info) return paramErr;
    refresh(scrap);
    if (*count > scrap->count) *count = scrap->count;
    for (uint32_t index = 0; index < *count; index++) info[index] = (ScrapFlavorInfo){scrap->flavors[index].type, scrap->flavors[index].flags};
    return noErr;
}

// MARK: - Promises

OSStatus carbon_SetScrapPromiseKeeper(ScrapRef scrap, void *keeper, const void *userData) CARBON_SYMBOL(SetScrapPromiseKeeper);
OSStatus carbon_SetScrapPromiseKeeper(ScrapRef scrap, void *keeper, const void *userData) {
    if (!(scrap = scrap_from(scrap))) return badScrapRefErr;
    scrap->keeper = keeper;
    scrap->keeperData = (void *)userData;
    return noErr;
}

/// Has every promise on the clipboard kept, as a program does before it quits.
OSStatus carbon_CallInScrapPromises(void) CARBON_SYMBOL(CallInScrapPromises);
OSStatus carbon_CallInScrapPromises(void) {
    ScrapRef scrap = NULL;
    OSStatus status = carbon_GetCurrentScrap(&scrap);
    for (uint32_t index = 0; status == noErr && index < scrap->count; index++)
        if (scrap->flavors[index].promised) status = keep(scrap, &scrap->flavors[index]);
    return status;
}

void *carbon_NewScrapPromiseKeeperUPP(void *procedure) CARBON_SYMBOL(NewScrapPromiseKeeperUPP);
void *carbon_NewScrapPromiseKeeperUPP(void *procedure) { return procedure; }
void carbon_DisposeScrapPromiseKeeperUPP(void *upp) CARBON_SYMBOL(DisposeScrapPromiseKeeperUPP);
void carbon_DisposeScrapPromiseKeeperUPP(void *upp) { (void)upp; }

OSStatus carbon_InvokeScrapPromiseKeeperUPP(ScrapRef scrap, uint32_t type, void *userData, void *upp) CARBON_SYMBOL(InvokeScrapPromiseKeeperUPP);
OSStatus carbon_InvokeScrapPromiseKeeperUPP(ScrapRef scrap, uint32_t type, void *userData, void *upp) {
    return upp ? ((ScrapPromiseKeeperProc)upp)(scrap, type, userData) : paramErr;
}
