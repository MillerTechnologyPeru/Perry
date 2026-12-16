// The DNS Service Discovery functions exported by Darwin's libSystem.
// A host without a DNS-SD library can still construct TXT records.
#include "PerrySystem.h"
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

static void *dnssd;
static pthread_once_t load_once = PTHREAD_ONCE_INIT;
static void load_dnssd(void) {
    dnssd = dlopen("libdns_sd.so.1", RTLD_LAZY | RTLD_LOCAL);
}

static void *service_symbol(const char *name) {
    pthread_once(&load_once, load_dnssd);
    return dnssd ? dlsym(dnssd, name) : NULL;
}

enum { no_memory = -65539, bad_parameter = -65540, unsupported = -65544 };
typedef struct {
    uint8_t *bytes;
    uint16_t length, capacity;
    uint8_t owned;
} TXTRecord;
_Static_assert(sizeof(TXTRecord) <= 16, "TXTRecordRef is 16 bytes");

void darwin_TXTRecordCreate(TXTRecord *, uint16_t, void *) DARWIN_SYMBOL(TXTRecordCreate);
void darwin_TXTRecordCreate(TXTRecord *record, uint16_t length, void *buffer) {
    if (record) *record = (TXTRecord){.bytes = buffer, .capacity = buffer ? length : 0};
}

void darwin_TXTRecordDeallocate(TXTRecord *) DARWIN_SYMBOL(TXTRecordDeallocate);
void darwin_TXTRecordDeallocate(TXTRecord *record) {
    if (!record) return;
    if (record->owned) free(record->bytes);
    *record = (TXTRecord){0};
}

uint16_t darwin_TXTRecordGetLength(const TXTRecord *) DARWIN_SYMBOL(TXTRecordGetLength);
uint16_t darwin_TXTRecordGetLength(const TXTRecord *record) { return record ? record->length : 0; }

const void *darwin_TXTRecordGetBytesPtr(const TXTRecord *) DARWIN_SYMBOL(TXTRecordGetBytesPtr);
const void *darwin_TXTRecordGetBytesPtr(const TXTRecord *record) { return record ? record->bytes : NULL; }

int32_t darwin_TXTRecordSetValue(TXTRecord *, const char *, uint8_t, const void *) DARWIN_SYMBOL(TXTRecordSetValue);
int32_t darwin_TXTRecordSetValue(TXTRecord *record, const char *key, uint8_t length, const void *value) {
    if (!record || !key || !*key) return bad_parameter;
    size_t key_size = strlen(key);
    size_t size = key_size + (value ? 1 + length : 0);
    if (size > 255) return bad_parameter;
    for (size_t i = 0; i < key_size; i++)
        if (key[i] < 32 || key[i] > 126 || key[i] == '=') return bad_parameter;
    uint8_t entry[256];
    entry[0] = size;
    memcpy(entry + 1, key, key_size);
    if (value) {
        entry[1 + key_size] = '=';
        memcpy(entry + 2 + key_size, value, length);
    }
    size_t at = 0, old = 0;
    while (at < record->length) {
        uint8_t *item = record->bytes + at;
        if (at + 1 + *item > record->length) return bad_parameter;
        if (*item >= key_size && (*item == key_size || item[1 + key_size] == '=') &&
            !strncasecmp((const char *)item + 1, key, key_size)) {
            old = 1 + *item;
            break;
        }
        at += 1 + *item;
    }
    size_t needed = record->length - old + 1 + size;
    if (needed > UINT16_MAX) return no_memory;
    if (needed > record->capacity) {
        uint8_t *bytes = malloc(needed);
        if (!bytes) return no_memory;
        if (record->length) memcpy(bytes, record->bytes, record->length);
        if (record->owned) free(record->bytes);
        record->bytes = bytes;
        record->capacity = needed;
        record->owned = 1;
    }
    memmove(record->bytes + at + size + 1, record->bytes + at + old, record->length - at - old);
    memcpy(record->bytes + at, entry, size + 1);
    record->length = needed;
    return 0;
}

int32_t darwin_DNSServiceCreateConnection(void **) DARWIN_SYMBOL(DNSServiceCreateConnection);
int32_t darwin_DNSServiceCreateConnection(void **ref) {
    if (!ref) return bad_parameter;
    *ref = NULL;
    __typeof__(&darwin_DNSServiceCreateConnection) create = service_symbol("DNSServiceCreateConnection");
    return create ? create(ref) : unsupported;
}

int32_t darwin_DNSServiceBrowse(void **, uint32_t, uint32_t, const char *, const char *, void *, void *) DARWIN_SYMBOL(DNSServiceBrowse);
int32_t darwin_DNSServiceBrowse(void **ref, uint32_t flags, uint32_t index, const char *type, const char *domain, void *reply, void *context) {
    __typeof__(&darwin_DNSServiceBrowse) browse = service_symbol("DNSServiceBrowse");
    if (!ref) return bad_parameter;
    if (browse) return browse(ref, flags, index, type, domain, reply, context);
    *ref = NULL;
    return unsupported;
}

int32_t darwin_DNSServiceRegister(void **, uint32_t, uint32_t, const char *, const char *, const char *, const char *,
                                  uint16_t, uint16_t, const void *, void *, void *) DARWIN_SYMBOL(DNSServiceRegister);
int32_t darwin_DNSServiceRegister(void **ref, uint32_t flags, uint32_t index, const char *name, const char *type,
                                  const char *domain, const char *host, uint16_t port, uint16_t size, const void *txt,
                                  void *reply, void *context) {
    __typeof__(&darwin_DNSServiceRegister) publish = service_symbol("DNSServiceRegister");
    if (!ref) return bad_parameter;
    if (publish) return publish(ref, flags, index, name, type, domain, host, port, size, txt, reply, context);
    *ref = NULL;
    return unsupported;
}

void darwin_DNSServiceRefDeallocate(void *) DARWIN_SYMBOL(DNSServiceRefDeallocate);
void darwin_DNSServiceRefDeallocate(void *ref) {
    void (*dispose)(void *) = service_symbol("DNSServiceRefDeallocate");
    if (dispose && ref) dispose(ref);
}

int darwin_DNSServiceRefSockFD(void *) DARWIN_SYMBOL(DNSServiceRefSockFD);
int darwin_DNSServiceRefSockFD(void *ref) {
    int (*descriptor)(void *) = service_symbol("DNSServiceRefSockFD");
    return descriptor && ref ? descriptor(ref) : -1;
}

int32_t darwin_DNSServiceProcessResult(void *) DARWIN_SYMBOL(DNSServiceProcessResult);
int32_t darwin_DNSServiceProcessResult(void *ref) {
    int32_t (*process)(void *) = service_symbol("DNSServiceProcessResult");
    return process && ref ? process(ref) : unsupported;
}
