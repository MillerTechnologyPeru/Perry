// libcache's key ownership and value borrows. A removed binding drops its
// key immediately, while any callers still using its value keep it alive.
#include "PerrySystem.h"

#include <errno.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

typedef void (*release_callback)(void *, void *);

struct cache_attributes {
    uint32_t version;
    uintptr_t (*hash)(void *, void *);
    bool (*equal)(void *, void *, void *);
    void (*retain_key)(void *, void **, void *);
    release_callback release_key;
    release_callback release_value;
    bool (*make_nonpurgeable)(void *, void *);
    void (*make_purgeable)(void *, void *);
    void *context;
    void (*retain_value)(void *, void *);
};

struct cache_value {
    struct cache_value *next;
    void *object;
    size_t keys, borrows;
};

struct cache_key {
    struct cache_key *next;
    uintptr_t hash;
    void *object;
    struct cache_value *value;
};

struct cache {
    pthread_mutex_t lock;
    struct cache_attributes attributes;
    struct cache_key *keys;
    struct cache_value *values;
};

static struct cache_key **find_key(struct cache *cache, void *key, uintptr_t hash) {
    struct cache_key **slot = &cache->keys;
    while (*slot) {
        struct cache_key *entry = *slot;
        if (entry->hash == hash && (entry->object == key ||
            (cache->attributes.equal && cache->attributes.equal(entry->object, key, cache->attributes.context))))
            break;
        slot = &entry->next;
    }
    return slot;
}

static struct cache_value **find_value(struct cache *cache, void *value) {
    struct cache_value **slot = &cache->values;
    while (*slot && (*slot)->object != value) slot = &(*slot)->next;
    return slot;
}

static uintptr_t key_hash(struct cache *cache, void *key) {
    return cache->attributes.hash ? cache->attributes.hash(key, cache->attributes.context) : 0;
}

static void release_object(release_callback callback, void *object, void *context) {
    if (!object) return;
    if (callback) callback(object, context);
    else free(object);
}

static void finish_value(struct cache *cache, struct cache_value *value) {
    if (value->keys || value->borrows) return;
    *find_value(cache, value->object) = value->next;
    release_object(cache->attributes.release_value, value->object, cache->attributes.context);
    free(value);
}

static void remove_key(struct cache *cache, struct cache_key **slot) {
    struct cache_key *key = *slot;
    *slot = key->next;
    --key->value->keys;
    release_object(cache->attributes.release_key, key->object, cache->attributes.context);
    finish_value(cache, key->value);
    free(key);
}

int darwin_cache_create(const char *name, const struct cache_attributes *attributes, struct cache **out)
    DARWIN_SYMBOL(cache_create);
int darwin_cache_create(const char *name, const struct cache_attributes *attributes, struct cache **out) {
    if (out) *out = NULL;
    if (!name || !attributes || !out || attributes->version < 1 || attributes->version > 2)
        return perry_darwin_errno_from_linux(EINVAL);
    struct cache *cache = calloc(1, sizeof *cache);
    if (!cache) return perry_darwin_errno_from_linux(ENOMEM);
    size_t size = attributes->version == 1 ? offsetof(struct cache_attributes, retain_value) : sizeof *attributes;
    memcpy(&cache->attributes, attributes, size);
    int error = pthread_mutex_init(&cache->lock, NULL);
    if (error) {
        free(cache);
        return perry_darwin_errno_from_linux(error);
    }
    *out = cache;
    return 0;
}

int darwin_cache_destroy(struct cache *cache) DARWIN_SYMBOL(cache_destroy);
int darwin_cache_destroy(struct cache *cache) {
    if (!cache) return perry_darwin_errno_from_linux(EINVAL);
    pthread_mutex_lock(&cache->lock);
    while (cache->keys) remove_key(cache, &cache->keys);
    bool borrowed = cache->values != NULL;
    pthread_mutex_unlock(&cache->lock);
    if (borrowed) return perry_darwin_errno_from_linux(EAGAIN);
    pthread_mutex_destroy(&cache->lock);
    free(cache);
    return 0;
}

int darwin_cache_set_and_retain(struct cache *cache, void *key, void *object, size_t cost)
    DARWIN_SYMBOL(cache_set_and_retain);
int darwin_cache_set_and_retain(struct cache *cache, void *key, void *object, size_t cost) {
    (void)cost;
    if (!cache || !key) return perry_darwin_errno_from_linux(EINVAL);
    struct cache_key *entry = malloc(sizeof *entry);
    if (!entry) return perry_darwin_errno_from_linux(ENOMEM);

    pthread_mutex_lock(&cache->lock);
    struct cache_attributes *attributes = &cache->attributes;
    uintptr_t hash = key_hash(cache, key);
    struct cache_key **key_slot = find_key(cache, key, hash);
    struct cache_value **value_slot = find_value(cache, object);
    struct cache_value *value = *value_slot;
    if (!value) value = calloc(1, sizeof *value);
    if (!value) goto allocation_failed;

    void *stored_key = key;
    if (attributes->retain_key) {
        stored_key = NULL;
        attributes->retain_key(key, &stored_key, attributes->context);
        if (!stored_key) {
            if (!*value_slot) free(value);
            goto allocation_failed;
        }
    }
    if (!*value_slot) {
        value->object = object;
        if (object && attributes->retain_value) attributes->retain_value(object, attributes->context);
        *value_slot = value;
    }
    ++value->keys;
    if (object) ++value->borrows;
    if (*key_slot) {
        // The default retain operation takes ownership of the original key.
        if (!attributes->retain_key && (*key_slot)->object == stored_key) (*key_slot)->object = NULL;
        remove_key(cache, key_slot);
    }
    *entry = (struct cache_key){ cache->keys, hash, stored_key, value };
    cache->keys = entry;
    pthread_mutex_unlock(&cache->lock);
    return 0;

allocation_failed:
    pthread_mutex_unlock(&cache->lock);
    free(entry);
    return perry_darwin_errno_from_linux(ENOMEM);
}

int darwin_cache_get_and_retain(struct cache *cache, void *key, void **out) DARWIN_SYMBOL(cache_get_and_retain);
int darwin_cache_get_and_retain(struct cache *cache, void *key, void **out) {
    if (!cache || !key || !out) return perry_darwin_errno_from_linux(EINVAL);
    pthread_mutex_lock(&cache->lock);
    struct cache_key **slot = find_key(cache, key, key_hash(cache, key));
    struct cache_value *value = *slot ? (*slot)->value : NULL;
    if (value && value->object && !value->borrows && cache->attributes.make_nonpurgeable &&
        !cache->attributes.make_nonpurgeable(value->object, cache->attributes.context)) {
        struct cache_key **entry = &cache->keys;
        size_t remaining = value->keys;
        while (remaining) {
            if ((*entry)->value == value) {
                --remaining;
                remove_key(cache, entry);
            } else {
                entry = &(*entry)->next;
            }
        }
        value = NULL;
    }
    if (value && value->object) ++value->borrows;
    *out = value ? value->object : NULL;
    pthread_mutex_unlock(&cache->lock);
    return value ? 0 : perry_darwin_errno_from_linux(ENOENT);
}

int darwin_cache_release_value(struct cache *cache, void *object) DARWIN_SYMBOL(cache_release_value);
int darwin_cache_release_value(struct cache *cache, void *object) {
    if (!cache || !object) return perry_darwin_errno_from_linux(EINVAL);
    pthread_mutex_lock(&cache->lock);
    struct cache_value *value = *find_value(cache, object);
    if (!value || !value->borrows) {
        pthread_mutex_unlock(&cache->lock);
        return perry_darwin_errno_from_linux(ENOENT);
    }
    --value->borrows;
    if (!value->borrows && value->keys && cache->attributes.make_purgeable)
        cache->attributes.make_purgeable(object, cache->attributes.context);
    finish_value(cache, value);
    pthread_mutex_unlock(&cache->lock);
    return 0;
}

int darwin_cache_remove(struct cache *cache, void *key) DARWIN_SYMBOL(cache_remove);
int darwin_cache_remove(struct cache *cache, void *key) {
    if (!cache || !key) return perry_darwin_errno_from_linux(EINVAL);
    pthread_mutex_lock(&cache->lock);
    struct cache_key **slot = find_key(cache, key, key_hash(cache, key));
    bool exists = *slot != NULL;
    if (exists) remove_key(cache, slot);
    pthread_mutex_unlock(&cache->lock);
    return exists ? 0 : perry_darwin_errno_from_linux(ENOENT);
}
