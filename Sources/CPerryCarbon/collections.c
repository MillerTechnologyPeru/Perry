// The Collection Manager: collections of items, each a tag, an ID, some
// attributes and bytes of any length. A collection keeps its items in the
// order of their tags and then their IDs, which is the order their indexes
// count in; there is one item for a tag and an ID. A locked item can't be
// replaced, though it can be removed. A collection can be flattened to a
// stream of bytes, and read back from one or from a 'cltn' resource.

#include "PerryCarbon.h"

#include <stdlib.h>
#include <string.h>

enum {
    collectionItemLockedErr = -5750,
    collectionItemNotFoundErr = -5751,
    collectionIndexRangeErr = -5752,
    collectionVersionErr = -5753,
};

enum {
    kCollectionLockMask = (int32_t)0x80000000,
    kCollectionPersistenceMask = 0x40000000,
    kCollectionDefaultAttributes = 0x40000000,
};

#define COLLECTION_MAGIC 0x636c746e   // 'cltn'

typedef struct {
    uint32_t tag;
    int32_t id, attributes, size;
    uint8_t *data;
} collection_item;

typedef struct carbon_collection {
    uint32_t magic;
    int32_t owners, defaults;
    void *exception;
    collection_item *items;
    int32_t count, capacity;
} *Collection;

typedef OSErr (*CollectionFlattenProc)(int32_t size, void *data, void *refCon);
typedef OSErr (*CollectionExceptionProc)(Collection collection, OSErr status);

static Collection collection_from(Collection collection) {
    return collection && collection->magic == COLLECTION_MAGIC ? collection : NULL;
}

/// An error a call ends with: the collection's exception procedure sees it
/// first, and says what the call answers.
static OSErr fail(Collection collection, OSErr status) {
    if (status != noErr && collection && collection->exception) return ((CollectionExceptionProc)collection->exception)(collection, status);
    return status;
}

static long handle_size(Handle handle) {
    long (*size)(Handle) = (long (*)(Handle))carbon_function(CORESERVICES, "_GetHandleSize");
    return handle && size ? size(handle) : 0;
}

static bool handle_resize(Handle handle, long bytes) {
    void (*resize)(Handle, long) = (void (*)(Handle, long))carbon_function(CORESERVICES, "_SetHandleSize");
    if (!handle || !resize) return false;
    resize(handle, bytes);
    return handle_size(handle) == bytes;
}

// MARK: - Items

/// Where an item of a tag and an ID is, or would go.
static int32_t place(Collection collection, uint32_t tag, int32_t id, bool *found) {
    int32_t low = 0, high = collection->count;
    while (low < high) {
        int32_t middle = low + (high - low) / 2;
        const collection_item *item = &collection->items[middle];
        if (item->tag < tag || (item->tag == tag && item->id < id)) low = middle + 1;
        else high = middle;
    }
    *found = low < collection->count && collection->items[low].tag == tag && collection->items[low].id == id;
    return low;
}

static collection_item *find(Collection collection, uint32_t tag, int32_t id, int32_t *index) {
    bool found = false;
    int32_t at = place(collection, tag, id, &found);
    if (index) *index = at;
    return found ? &collection->items[at] : NULL;
}

static OSErr set_data(collection_item *item, int32_t size, const void *data) {
    uint8_t *copy = size > 0 ? malloc((size_t)size) : NULL;
    if (size > 0 && !copy) return memFullErr;
    if (size > 0) {
        if (data) memcpy(copy, data, (size_t)size);
        else memset(copy, 0, (size_t)size);
    }
    free(item->data);
    item->data = copy;
    item->size = size > 0 ? size : 0;
    return noErr;
}

static OSErr add(Collection collection, uint32_t tag, int32_t id, int32_t size, const void *data, const int32_t *attributes) {
    if (size < 0) return paramErr;
    int32_t at = 0;
    collection_item *item = find(collection, tag, id, &at);
    if (item) {
        // Another of the tag and ID takes the place of the one there.
        if (item->attributes & kCollectionLockMask) return collectionItemLockedErr;
        OSErr status = set_data(item, size, data);
        if (status == noErr) item->attributes = attributes ? *attributes : collection->defaults;
        return status;
    }
    if (collection->count == collection->capacity) {
        int32_t capacity = collection->capacity ? collection->capacity * 2 : 8;
        collection_item *grown = realloc(collection->items, (size_t)capacity * sizeof *grown);
        if (!grown) return memFullErr;
        collection->items = grown;
        collection->capacity = capacity;
    }
    collection_item made = {tag, id, attributes ? *attributes : collection->defaults, 0, NULL};
    OSErr status = set_data(&made, size, data);
    if (status != noErr) return status;
    memmove(&collection->items[at + 1], &collection->items[at], (size_t)(collection->count - at) * sizeof made);
    collection->items[at] = made;
    collection->count++;
    return noErr;
}

static void remove_at(Collection collection, int32_t index) {
    free(collection->items[index].data);
    memmove(&collection->items[index], &collection->items[index + 1], (size_t)(collection->count - index - 1) * sizeof *collection->items);
    collection->count--;
}

/// The item an index (from 1) is of.
static collection_item *indexed(Collection collection, int32_t index) {
    return index >= 1 && index <= collection->count ? &collection->items[index - 1] : NULL;
}

/// The whichItem-th (from 1) item of a tag.
static collection_item *tagged(Collection collection, uint32_t tag, int32_t which, int32_t *index) {
    if (which < 1) return NULL;
    bool found = false;
    // The tag's items begin where the least ID of all would go.
    int32_t first = place(collection, tag, INT32_MIN, &found);
    int32_t at = first + which - 1;
    if (at >= collection->count || collection->items[at].tag != tag) return NULL;
    if (index) *index = at;
    return &collection->items[at];
}

/// Copies an item's bytes, as many as the size going in allows (all of
/// them for no size, or one of 0), and gives the size the item has.
static void give(const collection_item *item, int32_t *size, void *data) {
    int32_t room = size && *size > 0 ? *size : item->size;
    if (room > item->size) room = item->size;
    if (data && room > 0) memcpy(data, item->data, (size_t)room);
    if (size) *size = item->size;
}

static OSErr give_handle(const collection_item *item, Handle handle) {
    if (!handle) return paramErr;
    if (!handle_resize(handle, item->size)) return memFullErr;
    if (item->size && *handle) memcpy(*handle, item->data, (size_t)item->size);
    return noErr;
}

// MARK: - Collections

Collection carbon_NewCollection(void) CARBON_SYMBOL(NewCollection);
Collection carbon_NewCollection(void) {
    Collection collection = calloc(1, sizeof *collection);
    if (!collection) return NULL;
    collection->magic = COLLECTION_MAGIC;
    collection->owners = 1;
    collection->defaults = kCollectionDefaultAttributes;
    return collection;
}

void carbon_EmptyCollection(Collection collection) CARBON_SYMBOL(EmptyCollection);
void carbon_EmptyCollection(Collection collection) {
    if (!(collection = collection_from(collection))) return;
    for (int32_t index = 0; index < collection->count; index++) free(collection->items[index].data);
    collection->count = 0;
}

/// One owner fewer: the collection goes with its last.
void carbon_DisposeCollection(Collection collection) CARBON_SYMBOL(DisposeCollection);
void carbon_DisposeCollection(Collection collection) {
    if (!(collection = collection_from(collection)) || --collection->owners > 0) return;
    carbon_EmptyCollection(collection);
    free(collection->items);
    collection->magic = 0;
    free(collection);
}

/// Another owner of the same collection.
Collection carbon_CloneCollection(Collection collection) CARBON_SYMBOL(CloneCollection);
Collection carbon_CloneCollection(Collection collection) {
    if (!(collection = collection_from(collection))) return NULL;
    collection->owners++;
    return collection;
}

int32_t carbon_CountCollectionOwners(Collection collection) CARBON_SYMBOL(CountCollectionOwners);
int32_t carbon_CountCollectionOwners(Collection collection) { return (collection = collection_from(collection)) ? collection->owners : 0; }

OSStatus carbon_RetainCollection(Collection collection) CARBON_SYMBOL(RetainCollection);
OSStatus carbon_RetainCollection(Collection collection) { return carbon_CloneCollection(collection) ? noErr : paramErr; }

OSStatus carbon_ReleaseCollection(Collection collection) CARBON_SYMBOL(ReleaseCollection);
OSStatus carbon_ReleaseCollection(Collection collection) {
    if (!collection_from(collection)) return paramErr;
    carbon_DisposeCollection(collection);
    return noErr;
}

uint32_t carbon_GetCollectionRetainCount(Collection collection) CARBON_SYMBOL(GetCollectionRetainCount);
uint32_t carbon_GetCollectionRetainCount(Collection collection) { return (uint32_t)carbon_CountCollectionOwners(collection); }

/// The items of one collection, each with its attributes, in another that
/// is emptied first; in a new one for none. The collection they went into.
Collection carbon_CopyCollection(Collection source, Collection destination) CARBON_SYMBOL(CopyCollection);
Collection carbon_CopyCollection(Collection source, Collection destination) {
    if (!(source = collection_from(source))) return NULL;
    if (destination == source) return source;
    if (destination && !(destination = collection_from(destination))) return NULL;
    if (!destination && !(destination = carbon_NewCollection())) return NULL;
    else carbon_EmptyCollection(destination);
    destination->defaults = source->defaults;
    destination->exception = source->exception;
    for (int32_t index = 0; index < source->count; index++) {
        const collection_item *item = &source->items[index];
        if (add(destination, item->tag, item->id, item->size, item->data, &item->attributes) != noErr) break;
    }
    return destination;
}

int32_t carbon_GetCollectionDefaultAttributes(Collection collection) CARBON_SYMBOL(GetCollectionDefaultAttributes);
int32_t carbon_GetCollectionDefaultAttributes(Collection collection) { return (collection = collection_from(collection)) ? collection->defaults : 0; }

void carbon_SetCollectionDefaultAttributes(Collection collection, int32_t which, int32_t attributes) CARBON_SYMBOL(SetCollectionDefaultAttributes);
void carbon_SetCollectionDefaultAttributes(Collection collection, int32_t which, int32_t attributes) {
    if ((collection = collection_from(collection))) collection->defaults = (collection->defaults & ~which) | (attributes & which);
}

void *carbon_GetCollectionExceptionProc(Collection collection) CARBON_SYMBOL(GetCollectionExceptionProc);
void *carbon_GetCollectionExceptionProc(Collection collection) { return (collection = collection_from(collection)) ? collection->exception : NULL; }

void carbon_SetCollectionExceptionProc(Collection collection, void *procedure) CARBON_SYMBOL(SetCollectionExceptionProc);
void carbon_SetCollectionExceptionProc(Collection collection, void *procedure) {
    if ((collection = collection_from(collection))) collection->exception = procedure;
}

// MARK: - Counting

int32_t carbon_CountCollectionItems(Collection collection) CARBON_SYMBOL(CountCollectionItems);
int32_t carbon_CountCollectionItems(Collection collection) { return (collection = collection_from(collection)) ? collection->count : 0; }

int32_t carbon_CountTaggedCollectionItems(Collection collection, uint32_t tag) CARBON_SYMBOL(CountTaggedCollectionItems);
int32_t carbon_CountTaggedCollectionItems(Collection collection, uint32_t tag) {
    if (!(collection = collection_from(collection))) return 0;
    int32_t count = 0;
    for (int32_t index = 0; index < collection->count; index++) count += collection->items[index].tag == tag;
    return count;
}

int32_t carbon_CountCollectionTags(Collection collection) CARBON_SYMBOL(CountCollectionTags);
int32_t carbon_CountCollectionTags(Collection collection) {
    if (!(collection = collection_from(collection))) return 0;
    int32_t count = 0;
    for (int32_t index = 0; index < collection->count; index++)
        count += index == 0 || collection->items[index].tag != collection->items[index - 1].tag;
    return count;
}

Boolean carbon_CollectionTagExists(Collection collection, uint32_t tag) CARBON_SYMBOL(CollectionTagExists);
Boolean carbon_CollectionTagExists(Collection collection, uint32_t tag) { return carbon_CountTaggedCollectionItems(collection, tag) > 0; }

OSErr carbon_GetIndexedCollectionTag(Collection collection, int32_t tagIndex, uint32_t *tag) CARBON_SYMBOL(GetIndexedCollectionTag);
OSErr carbon_GetIndexedCollectionTag(Collection collection, int32_t tagIndex, uint32_t *tag) {
    if (!(collection = collection_from(collection))) return paramErr;
    int32_t count = 0;
    for (int32_t index = 0; index < collection->count; index++) {
        if (index && collection->items[index].tag == collection->items[index - 1].tag) continue;
        if (++count == tagIndex) {
            if (tag) *tag = collection->items[index].tag;
            return noErr;
        }
    }
    return fail(collection, collectionIndexRangeErr);
}

// MARK: - Adding, getting and removing

OSErr carbon_AddCollectionItem(Collection collection, uint32_t tag, int32_t id, int32_t size, const void *data) CARBON_SYMBOL(AddCollectionItem);
OSErr carbon_AddCollectionItem(Collection collection, uint32_t tag, int32_t id, int32_t size, const void *data) {
    if (!(collection = collection_from(collection))) return paramErr;
    return fail(collection, add(collection, tag, id, size, data, NULL));
}

int16_t carbon_collection_add(void *collection, uint32_t tag, int32_t id, int32_t size, const void *data) {
    return carbon_AddCollectionItem(collection, tag, id, size, data);
}

OSErr carbon_AddCollectionItemHdl(Collection collection, uint32_t tag, int32_t id, Handle data) CARBON_SYMBOL(AddCollectionItemHdl);
OSErr carbon_AddCollectionItemHdl(Collection collection, uint32_t tag, int32_t id, Handle data) {
    if (!(collection = collection_from(collection))) return paramErr;
    long size = handle_size(data);
    return fail(collection, add(collection, tag, id, (int32_t)size, data && size ? *data : NULL, NULL));
}

OSErr carbon_GetCollectionItem(Collection collection, uint32_t tag, int32_t id, int32_t *size, void *data) CARBON_SYMBOL(GetCollectionItem);
OSErr carbon_GetCollectionItem(Collection collection, uint32_t tag, int32_t id, int32_t *size, void *data) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = find(collection, tag, id, NULL);
    if (!item) return fail(collection, collectionItemNotFoundErr);
    give(item, size, data);
    return noErr;
}

OSErr carbon_GetCollectionItemHdl(Collection collection, uint32_t tag, int32_t id, Handle data) CARBON_SYMBOL(GetCollectionItemHdl);
OSErr carbon_GetCollectionItemHdl(Collection collection, uint32_t tag, int32_t id, Handle data) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = find(collection, tag, id, NULL);
    return fail(collection, item ? give_handle(item, data) : collectionItemNotFoundErr);
}

OSErr carbon_GetIndexedCollectionItem(Collection collection, int32_t index, int32_t *size, void *data) CARBON_SYMBOL(GetIndexedCollectionItem);
OSErr carbon_GetIndexedCollectionItem(Collection collection, int32_t index, int32_t *size, void *data) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = indexed(collection, index);
    if (!item) return fail(collection, collectionIndexRangeErr);
    give(item, size, data);
    return noErr;
}

OSErr carbon_GetIndexedCollectionItemHdl(Collection collection, int32_t index, Handle data) CARBON_SYMBOL(GetIndexedCollectionItemHdl);
OSErr carbon_GetIndexedCollectionItemHdl(Collection collection, int32_t index, Handle data) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = indexed(collection, index);
    return fail(collection, item ? give_handle(item, data) : collectionIndexRangeErr);
}

OSErr carbon_GetTaggedCollectionItem(Collection collection, uint32_t tag, int32_t which, int32_t *size, void *data) CARBON_SYMBOL(GetTaggedCollectionItem);
OSErr carbon_GetTaggedCollectionItem(Collection collection, uint32_t tag, int32_t which, int32_t *size, void *data) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = tagged(collection, tag, which, NULL);
    if (!item) return fail(collection, collectionItemNotFoundErr);
    give(item, size, data);
    return noErr;
}

OSErr carbon_RemoveCollectionItem(Collection collection, uint32_t tag, int32_t id) CARBON_SYMBOL(RemoveCollectionItem);
OSErr carbon_RemoveCollectionItem(Collection collection, uint32_t tag, int32_t id) {
    if (!(collection = collection_from(collection))) return paramErr;
    int32_t index = 0;
    collection_item *item = find(collection, tag, id, &index);
    if (!item) return fail(collection, collectionItemNotFoundErr);
    remove_at(collection, index);
    return noErr;
}

OSErr carbon_RemoveIndexedCollectionItem(Collection collection, int32_t index) CARBON_SYMBOL(RemoveIndexedCollectionItem);
OSErr carbon_RemoveIndexedCollectionItem(Collection collection, int32_t index) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = indexed(collection, index);
    if (!item) return fail(collection, collectionIndexRangeErr);
    remove_at(collection, index - 1);
    return noErr;
}

OSErr carbon_ReplaceIndexedCollectionItem(Collection collection, int32_t index, int32_t size, const void *data) CARBON_SYMBOL(ReplaceIndexedCollectionItem);
OSErr carbon_ReplaceIndexedCollectionItem(Collection collection, int32_t index, int32_t size, const void *data) {
    if (!(collection = collection_from(collection)) || size < 0) return paramErr;
    collection_item *item = indexed(collection, index);
    if (!item) return fail(collection, collectionIndexRangeErr);
    if (item->attributes & kCollectionLockMask) return fail(collection, collectionItemLockedErr);
    return fail(collection, set_data(item, size, data));
}

OSErr carbon_ReplaceIndexedCollectionItemHdl(Collection collection, int32_t index, Handle data) CARBON_SYMBOL(ReplaceIndexedCollectionItemHdl);
OSErr carbon_ReplaceIndexedCollectionItemHdl(Collection collection, int32_t index, Handle data) {
    long size = handle_size(data);
    return carbon_ReplaceIndexedCollectionItem(collection, index, (int32_t)size, data && size ? *data : NULL);
}

/// Removes the items whose attributes asked about are as given.
void carbon_PurgeCollection(Collection collection, int32_t which, int32_t matching) CARBON_SYMBOL(PurgeCollection);
void carbon_PurgeCollection(Collection collection, int32_t which, int32_t matching) {
    if (!(collection = collection_from(collection))) return;
    for (int32_t index = collection->count; index-- > 0;)
        if ((collection->items[index].attributes & which) == (matching & which)) remove_at(collection, index);
}

void carbon_PurgeCollectionTag(Collection collection, uint32_t tag) CARBON_SYMBOL(PurgeCollectionTag);
void carbon_PurgeCollectionTag(Collection collection, uint32_t tag) {
    if (!(collection = collection_from(collection))) return;
    for (int32_t index = collection->count; index-- > 0;)
        if (collection->items[index].tag == tag) remove_at(collection, index);
}

// MARK: - Items' information

OSErr carbon_GetCollectionItemInfo(Collection collection, uint32_t tag, int32_t id, int32_t *index, int32_t *size, int32_t *attributes)
    CARBON_SYMBOL(GetCollectionItemInfo);
OSErr carbon_GetCollectionItemInfo(Collection collection, uint32_t tag, int32_t id, int32_t *index, int32_t *size, int32_t *attributes) {
    if (!(collection = collection_from(collection))) return paramErr;
    int32_t at = 0;
    collection_item *item = find(collection, tag, id, &at);
    if (!item) return fail(collection, collectionItemNotFoundErr);
    if (index) *index = at + 1;
    if (size) *size = item->size;
    if (attributes) *attributes = item->attributes;
    return noErr;
}

OSErr carbon_GetIndexedCollectionItemInfo(Collection collection, int32_t index, uint32_t *tag, int32_t *id, int32_t *size, int32_t *attributes)
    CARBON_SYMBOL(GetIndexedCollectionItemInfo);
OSErr carbon_GetIndexedCollectionItemInfo(Collection collection, int32_t index, uint32_t *tag, int32_t *id, int32_t *size, int32_t *attributes) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = indexed(collection, index);
    if (!item) return fail(collection, collectionIndexRangeErr);
    if (tag) *tag = item->tag;
    if (id) *id = item->id;
    if (size) *size = item->size;
    if (attributes) *attributes = item->attributes;
    return noErr;
}

OSErr carbon_GetTaggedCollectionItemInfo(Collection collection, uint32_t tag, int32_t which, int32_t *id, int32_t *index, int32_t *size,
                                         int32_t *attributes) CARBON_SYMBOL(GetTaggedCollectionItemInfo);
OSErr carbon_GetTaggedCollectionItemInfo(Collection collection, uint32_t tag, int32_t which, int32_t *id, int32_t *index, int32_t *size,
                                         int32_t *attributes) {
    if (!(collection = collection_from(collection))) return paramErr;
    int32_t at = 0;
    collection_item *item = tagged(collection, tag, which, &at);
    if (!item) return fail(collection, collectionItemNotFoundErr);
    if (id) *id = item->id;
    if (index) *index = at + 1;
    if (size) *size = item->size;
    if (attributes) *attributes = item->attributes;
    return noErr;
}

OSErr carbon_SetCollectionItemInfo(Collection collection, uint32_t tag, int32_t id, int32_t which, int32_t attributes) CARBON_SYMBOL(SetCollectionItemInfo);
OSErr carbon_SetCollectionItemInfo(Collection collection, uint32_t tag, int32_t id, int32_t which, int32_t attributes) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = find(collection, tag, id, NULL);
    if (!item) return fail(collection, collectionItemNotFoundErr);
    item->attributes = (item->attributes & ~which) | (attributes & which);
    return noErr;
}

OSErr carbon_SetIndexedCollectionItemInfo(Collection collection, int32_t index, int32_t which, int32_t attributes) CARBON_SYMBOL(SetIndexedCollectionItemInfo);
OSErr carbon_SetIndexedCollectionItemInfo(Collection collection, int32_t index, int32_t which, int32_t attributes) {
    if (!(collection = collection_from(collection))) return paramErr;
    collection_item *item = indexed(collection, index);
    if (!item) return fail(collection, collectionIndexRangeErr);
    item->attributes = (item->attributes & ~which) | (attributes & which);
    return noErr;
}

// MARK: - Flattening

// A flattened collection, which a 'cltn' resource is too, every number
// big-endian: a version (0x00010000), the collection's default attributes
// and how many items; then for each item its tag, its ID, its attributes
// and where its bytes begin among the data, and after the last where the
// data ends; then the data, each item's size and its bytes, with a byte
// after an odd count of them.

#define FLATTENED_VERSION 0x00010000

static void put32(uint8_t *out, uint32_t value) {
    out[0] = (uint8_t)(value >> 24); out[1] = (uint8_t)(value >> 16); out[2] = (uint8_t)(value >> 8); out[3] = (uint8_t)value;
}

static uint32_t get32(const uint8_t *in) { return (uint32_t)in[0] << 24 | (uint32_t)in[1] << 16 | (uint32_t)in[2] << 8 | in[3]; }

static OSErr flatten(Collection collection, CollectionFlattenProc procedure, void *refCon, int32_t which, int32_t matching) {
    int32_t count = 0;
    for (int32_t index = 0; index < collection->count; index++)
        count += (collection->items[index].attributes & which) == (matching & which);
    uint8_t header[16];
    put32(header, FLATTENED_VERSION);
    put32(header + 4, (uint32_t)collection->defaults);
    put32(header + 8, (uint32_t)count);
    OSErr status = procedure(12, header, refCon);
    uint32_t offset = 0;
    for (int32_t index = 0; status == noErr && index < collection->count; index++) {
        const collection_item *item = &collection->items[index];
        if ((item->attributes & which) != (matching & which)) continue;
        put32(header, item->tag);
        put32(header + 4, (uint32_t)item->id);
        put32(header + 8, (uint32_t)item->attributes);
        put32(header + 12, offset + 4);
        status = procedure(16, header, refCon);
        offset += 4 + (uint32_t)item->size + ((uint32_t)item->size & 1);
    }
    if (status == noErr) {
        put32(header, offset);
        status = procedure(4, header, refCon);
    }
    for (int32_t index = 0; status == noErr && index < collection->count; index++) {
        const collection_item *item = &collection->items[index];
        if ((item->attributes & which) != (matching & which)) continue;
        put32(header, (uint32_t)item->size);
        status = procedure(4, header, refCon);
        if (status == noErr && item->size) status = procedure(item->size, item->data, refCon);
        if (status == noErr && (item->size & 1)) {
            uint8_t pad = 0;
            status = procedure(1, &pad, refCon);
        }
    }
    return status;
}

/// Flattens the items that are persistent: the procedure is given the
/// stream a piece at a time.
OSErr carbon_FlattenCollection(Collection collection, void *procedure, void *refCon) CARBON_SYMBOL(FlattenCollection);
OSErr carbon_FlattenCollection(Collection collection, void *procedure, void *refCon) {
    if (!(collection = collection_from(collection)) || !procedure) return paramErr;
    return fail(collection, flatten(collection, (CollectionFlattenProc)procedure, refCon, kCollectionPersistenceMask, kCollectionPersistenceMask));
}

OSErr carbon_FlattenPartialCollection(Collection collection, void *procedure, void *refCon, int32_t which, int32_t matching)
    CARBON_SYMBOL(FlattenPartialCollection);
OSErr carbon_FlattenPartialCollection(Collection collection, void *procedure, void *refCon, int32_t which, int32_t matching) {
    if (!(collection = collection_from(collection)) || !procedure) return paramErr;
    return fail(collection, flatten(collection, (CollectionFlattenProc)procedure, refCon, which, matching));
}

/// Reads a flattened collection's items into a collection, emptied first:
/// the procedure fills each piece of the stream asked for.
static OSErr unflatten(Collection collection, CollectionFlattenProc procedure, void *refCon) {
    uint8_t header[12];
    OSErr status = procedure(12, header, refCon);
    if (status != noErr) return status;
    if (get32(header) != FLATTENED_VERSION) return collectionVersionErr;
    int32_t count = (int32_t)get32(header + 8);
    if (count < 0 || count > 0x00FFFFFF) return collectionVersionErr;
    uint8_t *entries = malloc((size_t)count * 16 + 4);
    if (!entries) return memFullErr;
    status = procedure(count * 16 + 4, entries, refCon);
    uint32_t length = status == noErr ? get32(entries + (size_t)count * 16) : 0;
    uint8_t *data = status == noErr && length <= INT32_MAX ? malloc(length ? length : 1) : NULL;
    if (status == noErr && !data) status = length > INT32_MAX ? collectionVersionErr : memFullErr;
    if (status == noErr && length) status = procedure((int32_t)length, data, refCon);
    if (status == noErr) {
        carbon_EmptyCollection(collection);
        collection->defaults = (int32_t)get32(header + 4);
    }
    for (int32_t index = 0; status == noErr && index < count; index++) {
        const uint8_t *entry = entries + (size_t)index * 16;
        uint32_t offset = get32(entry + 12);
        if (offset < 4 || offset > length) { status = collectionVersionErr; break; }
        uint32_t size = get32(data + offset - 4);
        if (size > length - offset) { status = collectionVersionErr; break; }
        int32_t attributes = (int32_t)get32(entry + 8);
        status = add(collection, get32(entry), (int32_t)get32(entry + 4), (int32_t)size, data + offset, &attributes);
    }
    free(entries);
    free(data);
    return status;
}

OSErr carbon_UnflattenCollection(Collection collection, void *procedure, void *refCon) CARBON_SYMBOL(UnflattenCollection);
OSErr carbon_UnflattenCollection(Collection collection, void *procedure, void *refCon) {
    if (!(collection = collection_from(collection)) || !procedure) return paramErr;
    return fail(collection, unflatten(collection, (CollectionFlattenProc)procedure, refCon));
}

typedef struct {
    Handle handle;
    long at;
} handle_stream;

static OSErr write_handle(int32_t size, void *data, void *refCon) {
    handle_stream *stream = refCon;
    if (!handle_resize(stream->handle, stream->at + size)) return memFullErr;
    memcpy(*stream->handle + stream->at, data, (size_t)size);
    stream->at += size;
    return noErr;
}

static OSErr read_handle(int32_t size, void *data, void *refCon) {
    handle_stream *stream = refCon;
    if (stream->at + size > handle_size(stream->handle)) return collectionVersionErr;
    memcpy(data, *stream->handle + stream->at, (size_t)size);
    stream->at += size;
    return noErr;
}

OSErr carbon_FlattenCollectionToHdl(Collection collection, Handle flattened) CARBON_SYMBOL(FlattenCollectionToHdl);
OSErr carbon_FlattenCollectionToHdl(Collection collection, Handle flattened) {
    if (!flattened) return paramErr;
    handle_stream stream = {flattened, 0};
    if (!handle_resize(flattened, 0)) return memFullErr;
    return carbon_FlattenCollection(collection, (void *)write_handle, &stream);
}

OSErr carbon_UnflattenCollectionFromHdl(Collection collection, Handle flattened) CARBON_SYMBOL(UnflattenCollectionFromHdl);
OSErr carbon_UnflattenCollectionFromHdl(Collection collection, Handle flattened) {
    if (!flattened || !*flattened) return paramErr;
    handle_stream stream = {flattened, 0};
    return carbon_UnflattenCollection(collection, (void *)read_handle, &stream);
}

Handle carbon_GetResource(uint32_t type, int16_t id) CARBON_SYMBOL(GetResource);

/// A collection of a 'cltn' resource's items.
Collection carbon_GetNewCollection(int16_t id) CARBON_SYMBOL(GetNewCollection);
Collection carbon_GetNewCollection(int16_t id) {
    Handle resource = carbon_GetResource(0x636c746e, id);
    if (!resource || !*resource) return NULL;
    Collection collection = carbon_NewCollection();
    if (!collection) return NULL;
    handle_stream stream = {resource, 0};
    if (unflatten(collection, read_handle, &stream) != noErr) {
        carbon_DisposeCollection(collection);
        return NULL;
    }
    return collection;
}

// MARK: - Procedure pointers

void *carbon_NewCollectionFlattenUPP(void *procedure) CARBON_SYMBOL(NewCollectionFlattenUPP);
void *carbon_NewCollectionFlattenUPP(void *procedure) { return procedure; }
void carbon_DisposeCollectionFlattenUPP(void *upp) CARBON_SYMBOL(DisposeCollectionFlattenUPP);
void carbon_DisposeCollectionFlattenUPP(void *upp) { (void)upp; }
void *carbon_NewCollectionExceptionUPP(void *procedure) CARBON_SYMBOL(NewCollectionExceptionUPP);
void *carbon_NewCollectionExceptionUPP(void *procedure) { return procedure; }
void carbon_DisposeCollectionExceptionUPP(void *upp) CARBON_SYMBOL(DisposeCollectionExceptionUPP);
void carbon_DisposeCollectionExceptionUPP(void *upp) { (void)upp; }

OSErr carbon_InvokeCollectionFlattenUPP(int32_t size, void *data, void *refCon, void *upp) CARBON_SYMBOL(InvokeCollectionFlattenUPP);
OSErr carbon_InvokeCollectionFlattenUPP(int32_t size, void *data, void *refCon, void *upp) {
    return upp ? ((CollectionFlattenProc)upp)(size, data, refCon) : paramErr;
}

OSErr carbon_InvokeCollectionExceptionUPP(Collection collection, OSErr status, void *upp) CARBON_SYMBOL(InvokeCollectionExceptionUPP);
OSErr carbon_InvokeCollectionExceptionUPP(Collection collection, OSErr status, void *upp) {
    return upp ? ((CollectionExceptionProc)upp)(collection, status) : status;
}
