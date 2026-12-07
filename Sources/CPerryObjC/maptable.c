// libobjc's NXMapTable (<objc/maptable.h>), a hash table of pointers that
// code older than NSMapTable uses, Xcode's among it: open addressing with
// linear probing.

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define DARWIN_SYMBOL(name) __asm__(name) __attribute__((visibility("default"), used))

typedef struct map_table map_table;

typedef struct {
    unsigned (*hash)(map_table *table, const void *key);
    int (*is_equal)(map_table *table, const void *key, const void *other);
    void (*free)(map_table *table, void *key, void *value);
    int style;
} map_prototype;

typedef struct {
    const void *key;
    const void *value;
} map_pair;

struct map_table {
    const map_prototype *prototype;
    unsigned count;
    unsigned mask;
    map_pair *pairs;
    map_prototype copy;
};

// NX_MAPNOTAKEY: an empty bucket's key.
#define NOT_A_KEY ((const void *)(intptr_t)-1)

// NXMapState, a structure of one int, which i386, x86_64 and ARM return as
// the int itself; PowerPC returns it as a structure.
#if defined(__powerpc__)
typedef struct { int index; } map_state;
#define STATE_INDEX(state) ((state)->index)
#else
typedef int map_state;
#define STATE_INDEX(state) (*(state))
#endif

static unsigned pointer_hash(map_table *table, const void *key) {
    (void)table;
    uintptr_t bits = (uintptr_t)key;
    return (unsigned)((bits >> 4) ^ (bits >> 12));
}

static int pointer_is_equal(map_table *table, const void *key, const void *other) {
    (void)table;
    return key == other;
}

static unsigned string_hash(map_table *table, const void *key) {
    (void)table;
    unsigned hash = 0;
    for (const unsigned char *c = key; c && *c; c++) hash = hash * 31 + *c;
    return hash;
}

static int string_is_equal(map_table *table, const void *key, const void *other) {
    (void)table;
    if (key == other) return 1;
    return strcmp(key ? key : "", other ? other : "") == 0;
}

static void keep(map_table *table, void *key, void *value) { (void)table; (void)key; (void)value; }

const map_prototype perry_ptr_value_map_prototype DARWIN_SYMBOL("_NXPtrValueMapPrototype") = {
    pointer_hash, pointer_is_equal, keep, 0
};
const map_prototype perry_str_value_map_prototype DARWIN_SYMBOL("_NXStrValueMapPrototype") = {
    string_hash, string_is_equal, keep, 0
};

static map_pair *empty_pairs(unsigned size) {
    map_pair *pairs = malloc(size * sizeof *pairs);
    for (unsigned i = 0; pairs && i < size; i++) pairs[i] = (map_pair){NOT_A_KEY, NULL};
    return pairs;
}

// The bucket `key` is in, or the empty one it would go in.
static unsigned bucket_of(map_table *table, const void *key) {
    unsigned i = table->prototype->hash(table, key) & table->mask;
    while (table->pairs[i].key != NOT_A_KEY && !table->prototype->is_equal(table, table->pairs[i].key, key))
        i = (i + 1) & table->mask;
    return i;
}

map_table *perry_create_map_table_from_zone(map_prototype prototype, unsigned capacity, void *zone)
    DARWIN_SYMBOL("_NXCreateMapTableFromZone");
map_table *perry_create_map_table_from_zone(map_prototype prototype, unsigned capacity, void *zone) {
    (void)zone;
    unsigned size = 8;
    while (size < capacity && size < 1u << 30) size *= 2;
    map_table *table = malloc(sizeof *table);
    if (!table) return NULL;
    *table = (map_table){.count = 0, .mask = size - 1, .pairs = empty_pairs(size), .copy = prototype};
    table->prototype = &table->copy;
    if (!table->pairs) {
        free(table);
        return NULL;
    }
    return table;
}

map_table *perry_create_map_table(map_prototype prototype, unsigned capacity) DARWIN_SYMBOL("_NXCreateMapTable");
map_table *perry_create_map_table(map_prototype prototype, unsigned capacity) {
    return perry_create_map_table_from_zone(prototype, capacity, NULL);
}

void perry_reset_map_table(map_table *table) DARWIN_SYMBOL("_NXResetMapTable");
void perry_reset_map_table(map_table *table) {
    for (unsigned i = 0; i <= table->mask; i++) {
        map_pair pair = table->pairs[i];
        if (pair.key == NOT_A_KEY) continue;
        table->prototype->free(table, (void *)pair.key, (void *)pair.value);
        table->pairs[i] = (map_pair){NOT_A_KEY, NULL};
    }
    table->count = 0;
}

void perry_free_map_table(map_table *table) DARWIN_SYMBOL("_NXFreeMapTable");
void perry_free_map_table(map_table *table) {
    if (!table) return;
    perry_reset_map_table(table);
    free(table->pairs);
    free(table);
}

unsigned perry_count_map_table(map_table *table) DARWIN_SYMBOL("_NXCountMapTable");
unsigned perry_count_map_table(map_table *table) { return table->count; }

// NXMapMember: the key as stored, or NX_MAPNOTAKEY.
void *perry_map_member(map_table *table, const void *key, void **value) DARWIN_SYMBOL("_NXMapMember");
void *perry_map_member(map_table *table, const void *key, void **value) {
    map_pair pair = table->pairs[bucket_of(table, key)];
    if (pair.key != NOT_A_KEY && value) *value = (void *)pair.value;
    return (void *)pair.key;
}

void *perry_map_get(map_table *table, const void *key) DARWIN_SYMBOL("_NXMapGet");
void *perry_map_get(map_table *table, const void *key) {
    return (void *)table->pairs[bucket_of(table, key)].value;
}

// Returns the value the key had, if any.
void *perry_map_insert(map_table *table, const void *key, const void *value) DARWIN_SYMBOL("_NXMapInsert");
void *perry_map_insert(map_table *table, const void *key, const void *value) {
    if (key == NOT_A_KEY) return NULL;
    unsigned i = bucket_of(table, key);
    if (table->pairs[i].key != NOT_A_KEY) {
        const void *old = table->pairs[i].value;
        table->pairs[i].value = value;
        return (void *)old;
    }
    table->pairs[i] = (map_pair){key, value};
    // At most three quarters full, so probes end.
    if (++table->count * 4 > (table->mask + 1) * 3) {
        map_pair *old = table->pairs;
        unsigned size = table->mask + 1;
        map_pair *pairs = empty_pairs(size * 2);
        if (!pairs) abort();
        table->pairs = pairs;
        table->mask = size * 2 - 1;
        for (unsigned j = 0; j < size; j++)
            if (old[j].key != NOT_A_KEY) table->pairs[bucket_of(table, old[j].key)] = old[j];
        free(old);
    }
    return NULL;
}

// Returns the removed value, if any.
void *perry_map_remove(map_table *table, const void *key) DARWIN_SYMBOL("_NXMapRemove");
void *perry_map_remove(map_table *table, const void *key) {
    unsigned i = bucket_of(table, key);
    if (table->pairs[i].key == NOT_A_KEY) return NULL;
    const void *removed = table->pairs[i].value;
    table->pairs[i] = (map_pair){NOT_A_KEY, NULL};
    table->count--;
    // The pairs after it in the probe run go where a search finds them now.
    for (unsigned j = (i + 1) & table->mask; table->pairs[j].key != NOT_A_KEY; j = (j + 1) & table->mask) {
        map_pair pair = table->pairs[j];
        table->pairs[j] = (map_pair){NOT_A_KEY, NULL};
        table->pairs[bucket_of(table, pair.key)] = pair;
    }
    return (void *)removed;
}

map_state perry_init_map_state(map_table *table) DARWIN_SYMBOL("_NXInitMapState");
map_state perry_init_map_state(map_table *table) {
    map_state state;
    STATE_INDEX(&state) = (int)(table->mask + 1);
    return state;
}

int perry_next_map_state(map_table *table, map_state *state, const void **key, const void **value)
    DARWIN_SYMBOL("_NXNextMapState");
int perry_next_map_state(map_table *table, map_state *state, const void **key, const void **value) {
    while (STATE_INDEX(state) > 0) {
        map_pair pair = table->pairs[--STATE_INDEX(state)];
        if (pair.key == NOT_A_KEY) continue;
        *key = pair.key;
        *value = pair.value;
        return 1;
    }
    return 0;
}
