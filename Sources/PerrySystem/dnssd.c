// Darwin's DNS Service Discovery API over Avahi. The native Avahi client
// supports shared connections and record browsers that its libdns_sd shim
// does not implement. TXT records can be constructed without either library.
#include "PerrySystem.h"
#include "dnssd_avahi.h"
#include <dlfcn.h>
#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/eventfd.h>
#include <unistd.h>

static void *dnssd;
static pthread_once_t load_once = PTHREAD_ONCE_INIT;
static void load_dnssd(void) {
    dnssd = dlopen("libdns_sd.so.1", RTLD_LAZY | RTLD_LOCAL);
}

static void *service_symbol(const char *name) {
    pthread_once(&load_once, load_dnssd);
    return dnssd ? dlsym(dnssd, name) : NULL;
}

enum { no_memory = -65539, bad_parameter = -65540, unsupported = -65544, invalid = -65549 };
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

static const uint8_t *next_txt_item(const uint8_t **cursor, const uint8_t *end, uint8_t *length) {
    if (*cursor == end || *(*cursor) >= end - *cursor) return NULL;
    const uint8_t *item = *cursor + 1;
    *length = **cursor;
    *cursor = item + *length;
    return item;
}

uint16_t darwin_TXTRecordGetCount(uint16_t, const void *) DARWIN_SYMBOL(TXTRecordGetCount);
uint16_t darwin_TXTRecordGetCount(uint16_t size, const void *data) {
    if (!data) return 0;
    const uint8_t *cursor = data, *end = cursor + size;
    uint16_t count = 0;
    uint8_t length;
    while (next_txt_item(&cursor, end, &length)) count++;
    return count;
}

int32_t darwin_TXTRecordGetItemAtIndex(uint16_t, const void *, uint16_t, uint16_t, char *, uint8_t *, const void **)
    DARWIN_SYMBOL(TXTRecordGetItemAtIndex);
int32_t darwin_TXTRecordGetItemAtIndex(uint16_t size, const void *data, uint16_t index,
                                    uint16_t capacity, char *key, uint8_t *value_size, const void **value) {
    if (!data || !key || !value_size || !value) return bad_parameter;
    const uint8_t *cursor = data, *end = cursor + size;
    uint8_t length;
    const uint8_t *item;
    while ((item = next_txt_item(&cursor, end, &length))) {
        if (index-- != 0) continue;
        const uint8_t *separator = memchr(item, '=', length);
        size_t key_size = separator ? (size_t)(separator - item) : length;
        if (key_size >= capacity) return no_memory;
        memcpy(key, item, key_size);
        key[key_size] = '\0';
        *value = separator ? separator + 1 : NULL;
        *value_size = separator ? (uint8_t)(length - key_size - 1) : 0;
        return 0;
    }
    return invalid;
}

const void *darwin_TXTRecordGetValuePtr(uint16_t, const void *, const char *, uint8_t *) DARWIN_SYMBOL(TXTRecordGetValuePtr);
const void *darwin_TXTRecordGetValuePtr(uint16_t size, const void *data, const char *key, uint8_t *value_size) {
    if (!data || !key || !*key || !value_size) return NULL;
    const uint8_t *cursor = data, *end = cursor + size;
    size_t key_size = strlen(key);
    uint8_t length;
    const uint8_t *item;
    while ((item = next_txt_item(&cursor, end, &length))) {
        if (key_size >= length || item[key_size] != '=' || strncasecmp((const char *)item, key, key_size)) continue;
        *value_size = (uint8_t)(length - key_size - 1);
        return item + key_size + 1;
    }
    return NULL;
}

static struct {
    AvahiThreadedPoll *(*poll_new)(void);
    void (*poll_free)(AvahiThreadedPoll *);
    const AvahiPoll *(*poll_get)(AvahiThreadedPoll *);
    int (*poll_start)(AvahiThreadedPoll *);
    int (*poll_stop)(AvahiThreadedPoll *);
    void (*poll_lock)(AvahiThreadedPoll *);
    void (*poll_unlock)(AvahiThreadedPoll *);
    AvahiClient *(*client_new)(const AvahiPoll *, int, AvahiClientCallback, void *, int *);
    void (*client_free)(AvahiClient *);
    AvahiServiceBrowser *(*browse)(AvahiClient *, int, int, const char *, const char *,
                                  int, AvahiServiceBrowserCallback, void *);
    int (*browse_free)(AvahiServiceBrowser *);
    AvahiRecordBrowser *(*query)(AvahiClient *, int, int, const char *, uint16_t, uint16_t,
                                 int, AvahiRecordBrowserCallback, void *);
    int (*query_free)(AvahiRecordBrowser *);
} avahi;

static pthread_once_t avahi_once = PTHREAD_ONCE_INIT;
static bool avahi_available;

static void load_avahi(void) {
    void *client = dlopen("libavahi-client.so.3", RTLD_LAZY | RTLD_LOCAL);
    if (!client) return;
#define BIND(member, name) if (!(avahi.member = dlsym(client, "avahi_" #name))) return
    BIND(poll_new, threaded_poll_new);
    BIND(poll_free, threaded_poll_free);
    BIND(poll_get, threaded_poll_get);
    BIND(poll_start, threaded_poll_start);
    BIND(poll_stop, threaded_poll_stop);
    BIND(poll_lock, threaded_poll_lock);
    BIND(poll_unlock, threaded_poll_unlock);
    BIND(client_new, client_new);
    BIND(client_free, client_free);
    BIND(browse, service_browser_new);
    BIND(browse_free, service_browser_free);
    BIND(query, record_browser_new);
    BIND(query_free, record_browser_free);
#undef BIND
    avahi_available = true;
}

enum {
    dns_unknown = -65537,
    dns_bad_reference = -65541,
    dns_bad_state = -65542,
    dns_service_down = -65563,
    dns_share_connection = 0x4000,
    dns_force_multicast = 0x400,
    dns_add = 2,
    dns_more_coming = 1,
    dns_ipv4 = 1,
    dns_ipv6 = 2,
    dns_a = 1,
    dns_aaaa = 28,
    dns_in = 1,
};

typedef struct DNSConnection DNSConnection;
typedef struct DNSOperation DNSOperation;
typedef struct DNSEvent DNSEvent;
typedef struct _DNSServiceRef_t *DNSServiceRef;
struct sockaddr;
enum DNSOperationKind { dns_connection, dns_browse, dns_query, dns_address };

typedef void (*BrowseReply)(DNSServiceRef, uint32_t, uint32_t, int32_t, const char *, const char *, const char *, void *);
typedef void (*QueryReply)(DNSServiceRef, uint32_t, uint32_t, int32_t, const char *, uint16_t, uint16_t,
                           uint16_t, const void *, uint32_t, void *);
typedef void (*AddressReply)(DNSServiceRef, uint32_t, uint32_t, int32_t, const char *, const struct sockaddr *, uint32_t, void *);

struct DNSOperation {
    uint64_t marker;
    DNSConnection *connection;
    DNSOperation *next;
    enum DNSOperationKind kind;
    atomic_uint references;
    atomic_bool canceled;
    bool standalone;
    union { BrowseReply browse; QueryReply query; AddressReply address; } reply;
    void *context;
    AvahiServiceBrowser *browser;
    AvahiRecordBrowser *records[2];
};

struct DNSEvent {
    DNSEvent *next;
    DNSOperation *operation;
    int index;
    int32_t error;
    uint32_t flags;
    uint16_t type, class_code, size;
    char *name, *regtype, *domain;
    unsigned char data[];
};

struct DNSConnection {
    DNSOperation reference;
    AvahiThreadedPoll *poll;
    AvahiClient *client;
    int readiness;
    pthread_mutex_t lock;
    DNSOperation *operations;
    DNSEvent *head, *tail;
    void *source;
};

static const uint64_t avahi_ref_marker = UINT64_C(0x7065727279646e73);

static DNSOperation *avahi_ref(void *ref) {
    uint64_t marker;
    if (!ref) return NULL;
    memcpy(&marker, ref, sizeof(marker));
    return marker == avahi_ref_marker ? ref : NULL;
}

static void drop_operation(DNSOperation *operation) {
    if (atomic_fetch_sub(&operation->references, 1) == 1) free(operation);
}

static void drop_event(DNSEvent *event) {
    drop_operation(event->operation);
    free(event->name);
    free(event->regtype);
    free(event->domain);
    free(event);
}

static char *absolute_name(const char *name) {
    if (!name) return NULL;
    size_t length = strlen(name);
    if (!length || name[length - 1] == '.') return strdup(name);
    char *absolute = malloc(length + 2);
    if (absolute) {
        memcpy(absolute, name, length);
        memcpy(absolute + length, ".", 2);
    }
    return absolute;
}

// Every reply is copied before leaving the Avahi thread. Calling an app back
// while the Avahi poll lock is held would deadlock when it starts a new query.
static void enqueue_reply(DNSOperation *operation, int index, int event,
                          const char *name, const char *regtype, const char *domain,
                          uint16_t type, uint16_t class_code, size_t size, const void *data) {
    if (event != AVAHI_BROWSER_NEW && event != AVAHI_BROWSER_REMOVE && event != AVAHI_BROWSER_FAILURE) return;
    if (size > UINT16_MAX) return;
    DNSEvent *reply = calloc(1, sizeof(*reply) + size);
    if (!reply) return;
    atomic_fetch_add(&operation->references, 1);
    reply->operation = operation;
    reply->index = index;
    reply->error = event == AVAHI_BROWSER_FAILURE ? dns_unknown : 0;
    reply->flags = event == AVAHI_BROWSER_NEW ? dns_add : 0;
    reply->type = type;
    reply->class_code = class_code;
    reply->size = (uint16_t)size;
    reply->name = name ? (operation->kind == dns_browse ? strdup(name) : absolute_name(name)) : NULL;
    reply->regtype = regtype ? absolute_name(regtype) : NULL;
    reply->domain = domain ? absolute_name(domain) : NULL;
    if ((name && !reply->name) || (regtype && !reply->regtype) || (domain && !reply->domain)) {
        drop_event(reply);
        return;
    }
    if (size) memcpy(reply->data, data, size);
    DNSConnection *connection = operation->connection;
    pthread_mutex_lock(&connection->lock);
    if (connection->tail) connection->tail->next = reply;
    else connection->head = reply;
    connection->tail = reply;
    uint64_t pending = 1;
    ssize_t written;
    do { written = write(connection->readiness, &pending, sizeof(pending)); } while (written < 0 && errno == EINTR);
    pthread_mutex_unlock(&connection->lock);
}

static void browse_reply(AvahiServiceBrowser *browser, int index, int protocol, int event,
                         const char *name, const char *type, const char *domain, int flags, void *context) {
    enqueue_reply(context, index, event, name, type, domain, 0, 0, 0, NULL);
}

static void query_reply(AvahiRecordBrowser *browser, int index, int protocol, int event,
                        const char *name, uint16_t class_code, uint16_t type, const void *data,
                        size_t size, int flags, void *context) {
    enqueue_reply(context, index, event, name, NULL, NULL, type, class_code, size, data);
}

static void drop_connection(void *context) {
    DNSConnection *connection = context;
    if (atomic_fetch_sub(&connection->reference.references, 1) != 1) return;
    if (connection->readiness >= 0) close(connection->readiness);
    pthread_mutex_destroy(&connection->lock);
    free(connection);
}

static int32_t new_connection(DNSConnection **result) {
    *result = NULL;
    pthread_once(&avahi_once, load_avahi);
    if (!avahi_available) return unsupported;
    DNSConnection *connection = calloc(1, sizeof(*connection));
    if (!connection) return no_memory;
    connection->reference = (DNSOperation){.marker = avahi_ref_marker, .connection = connection, .references = 1};
    pthread_mutex_init(&connection->lock, NULL);
    connection->readiness = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (connection->readiness >= 0) connection->poll = avahi.poll_new();
    if (connection->poll) connection->client = avahi.client_new(avahi.poll_get(connection->poll), 0, NULL, NULL, NULL);
    if (connection->client && avahi.poll_start(connection->poll) == 0) {
        *result = connection;
        return 0;
    }
    if (connection->client) avahi.client_free(connection->client);
    if (connection->poll) avahi.poll_free(connection->poll);
    drop_connection(connection);
    return dns_service_down;
}

static void close_operation(DNSOperation *operation) {
    atomic_store(&operation->canceled, true);
    if (operation->browser) avahi.browse_free(operation->browser);
    for (size_t i = 0; i < 2; i++)
        if (operation->records[i]) avahi.query_free(operation->records[i]);
    drop_operation(operation);
}

static void *dispatch_symbol(const char *name) {
    return perry_system_lookup ? perry_system_lookup("/usr/lib/system/libdispatch.dylib", name) : NULL;
}

static void close_connection(DNSConnection *connection) {
    avahi.poll_stop(connection->poll);
    for (DNSOperation *operation = connection->operations; operation;) {
        DNSOperation *next = operation->next;
        close_operation(operation);
        operation = next;
    }
    avahi.client_free(connection->client);
    avahi.poll_free(connection->poll);
    pthread_mutex_lock(&connection->lock);
    DNSEvent *event = connection->head;
    connection->head = connection->tail = NULL;
    void *source = connection->source;
    pthread_mutex_unlock(&connection->lock);
    while (event) {
        DNSEvent *next = event->next;
        drop_event(event);
        event = next;
    }
    if (source) {
        void (*cancel)(void *) = dispatch_symbol("_dispatch_source_cancel");
        void (*release)(void *) = dispatch_symbol("_dispatch_release");
        cancel(source);
        release(source);
    }
    drop_connection(connection);
}

static int32_t new_operation(void **ref, uint32_t flags, enum DNSOperationKind kind, DNSOperation **result) {
    DNSConnection *connection;
    bool share = flags & dns_share_connection;
    if (share) {
        DNSOperation *parent = avahi_ref(*ref);
        if (!parent || parent->kind != dns_connection) return dns_bad_reference;
        connection = parent->connection;
    } else {
        *ref = NULL;
        int32_t error = new_connection(&connection);
        if (error) return error;
    }
    DNSOperation *operation = calloc(1, sizeof(*operation));
    if (!operation) {
        if (!share) close_connection(connection);
        return no_memory;
    }
    *operation = (DNSOperation){.marker = avahi_ref_marker, .connection = connection, .kind = kind,
                                .references = 1, .standalone = !share};
    *result = operation;
    return 0;
}

// Called while the Avahi poll is locked. A failed operation does not replace
// the input reference to a shared connection.
static int32_t finish_operation(void **ref, DNSOperation *operation, bool started) {
    DNSConnection *connection = operation->connection;
    if (started) {
        operation->next = connection->operations;
        connection->operations = operation;
        *ref = operation;
    }
    avahi.poll_unlock(connection->poll);
    if (started) return 0;
    bool standalone = operation->standalone;
    drop_operation(operation);
    if (standalone) close_connection(connection);
    return dns_unknown;
}

static AvahiRecordBrowser *record_browser(DNSOperation *operation, uint32_t flags, uint32_t index,
                                          const char *name, uint16_t type, uint16_t class_code) {
    return avahi.query(operation->connection->client, index ? (int)index : AVAHI_UNSPEC, AVAHI_UNSPEC,
                       name, class_code, type, flags & dns_force_multicast ? AVAHI_LOOKUP_USE_MULTICAST : 0,
                       query_reply, operation);
}

static void deliver_event(DNSEvent *event) {
    DNSOperation *operation = event->operation;
    if (atomic_load(&operation->canceled)) return;
    DNSServiceRef reference = (DNSServiceRef)operation;
    uint32_t index = event->index > 0 ? (uint32_t)event->index : 0;
    uint32_t flags = event->flags;
    switch (operation->kind) {
    case dns_browse:
        PERRY_DARWIN_FUNCTION(operation->reply.browse)(reference, flags, index, event->error,
                                                       event->name, event->regtype, event->domain, operation->context);
        break;
    case dns_query:
        PERRY_DARWIN_FUNCTION(operation->reply.query)(reference, flags, index, event->error,
                                                       event->name, event->type, event->class_code, event->size,
                                                       event->data, 0, operation->context);
        break;
    case dns_address: {
        // A Darwin sockaddr begins with its length and an 8-bit family.
        union {
            struct { uint8_t length, family; uint16_t port; uint8_t address[4], reserved[8]; } v4;
            struct { uint8_t length, family; uint16_t port; uint32_t flow; uint8_t address[16]; uint32_t scope; } v6;
        } address = {0};
        if (event->type == dns_a && event->size == sizeof(address.v4.address)) {
            address.v4.length = sizeof(address.v4);
            address.v4.family = 2;
            memcpy(address.v4.address, event->data, event->size);
        } else if (event->type == dns_aaaa && event->size == sizeof(address.v6.address)) {
            address.v6.length = sizeof(address.v6);
            address.v6.family = 30;
            memcpy(address.v6.address, event->data, event->size);
            if (address.v6.address[0] == 0xfe && (address.v6.address[1] & 0xc0) == 0x80) address.v6.scope = index;
        } else if (!event->error) {
            break;
        }
        const struct sockaddr *result = event->error ? NULL : (const struct sockaddr *)&address;
        PERRY_DARWIN_FUNCTION(operation->reply.address)(reference, flags, index, event->error,
                                                         event->name, result, 0, operation->context);
        break;
    }
    case dns_connection: break;
    }
}

static void process_events(void *context) {
    DNSConnection *connection = context;
    uint64_t pending;
    pthread_mutex_lock(&connection->lock);
    ssize_t count;
    do { count = read(connection->readiness, &pending, sizeof(pending)); } while (count < 0 && errno == EINTR);
    DNSEvent *event = connection->head;
    connection->head = connection->tail = NULL;
    pthread_mutex_unlock(&connection->lock);
    while (event) {
        DNSEvent *next = event->next;
        if (next) event->flags |= dns_more_coming;
        deliver_event(event);
        drop_event(event);
        event = next;
    }
}

int32_t darwin_DNSServiceCreateConnection(void **) DARWIN_SYMBOL(DNSServiceCreateConnection);
int32_t darwin_DNSServiceCreateConnection(void **ref) {
    if (!ref) return bad_parameter;
    DNSConnection *connection;
    int32_t error = new_connection(&connection);
    *ref = connection;
    return error;
}

int32_t darwin_DNSServiceBrowse(void **, uint32_t, uint32_t, const char *, const char *, BrowseReply, void *)
    DARWIN_SYMBOL(DNSServiceBrowse);
int32_t darwin_DNSServiceBrowse(void **ref, uint32_t flags, uint32_t index, const char *type,
                              const char *domain, BrowseReply reply, void *context) {
    if (!ref || !type || !reply) return bad_parameter;
    DNSOperation *operation;
    int32_t error = new_operation(ref, flags, dns_browse, &operation);
    if (error && !(flags & dns_share_connection)) {
        __typeof__(&darwin_DNSServiceBrowse) browse = service_symbol("DNSServiceBrowse");
        return browse ? browse(ref, flags, index, type, domain, PERRY_DARWIN_FUNCTION(reply), context) : error;
    }
    if (error) return error;
    operation->reply.browse = reply;
    operation->context = context;
    DNSConnection *connection = operation->connection;
    avahi.poll_lock(connection->poll);
    operation->browser = avahi.browse(connection->client, index ? (int)index : AVAHI_UNSPEC,
                                      AVAHI_UNSPEC, type, domain, 0, browse_reply, operation);
    return finish_operation(ref, operation, operation->browser != NULL);
}

int32_t darwin_DNSServiceQueryRecord(void **, uint32_t, uint32_t, const char *, uint16_t, uint16_t, QueryReply, void *)
    DARWIN_SYMBOL(DNSServiceQueryRecord);
int32_t darwin_DNSServiceQueryRecord(void **ref, uint32_t flags, uint32_t index, const char *name,
                                    uint16_t type, uint16_t class_code, QueryReply reply, void *context) {
    if (!ref || !name || !reply) return bad_parameter;
    DNSOperation *operation;
    int32_t error = new_operation(ref, flags, dns_query, &operation);
    if (error) return error;
    operation->reply.query = reply;
    operation->context = context;
    avahi.poll_lock(operation->connection->poll);
    operation->records[0] = record_browser(operation, flags, index, name, type, class_code);
    return finish_operation(ref, operation, operation->records[0] != NULL);
}

int32_t darwin_DNSServiceGetAddrInfo(void **, uint32_t, uint32_t, uint32_t, const char *, AddressReply, void *)
    DARWIN_SYMBOL(DNSServiceGetAddrInfo);
int32_t darwin_DNSServiceGetAddrInfo(void **ref, uint32_t flags, uint32_t index, uint32_t protocols,
                                    const char *host, AddressReply reply, void *context) {
    if (!ref || !host || !reply || protocols & ~(dns_ipv4 | dns_ipv6)) return bad_parameter;
    DNSOperation *operation;
    int32_t error = new_operation(ref, flags, dns_address, &operation);
    if (error) return error;
    operation->reply.address = reply;
    operation->context = context;
    avahi.poll_lock(operation->connection->poll);
    if (!protocols || protocols & dns_ipv4) operation->records[0] = record_browser(operation, flags, index, host, dns_a, dns_in);
    if (!protocols || protocols & dns_ipv6) operation->records[1] = record_browser(operation, flags, index, host, dns_aaaa, dns_in);
    return finish_operation(ref, operation, operation->records[0] || operation->records[1]);
}

int32_t darwin_DNSServiceSetDispatchQueue(void *, void *) DARWIN_SYMBOL(DNSServiceSetDispatchQueue);
int32_t darwin_DNSServiceSetDispatchQueue(void *ref, void *queue) {
    DNSOperation *operation = avahi_ref(ref);
    if (!operation || (!operation->standalone && operation->kind != dns_connection)) return dns_bad_reference;
    if (!queue) return bad_parameter;
    DNSConnection *connection = operation->connection;
    const void *read_type = dispatch_symbol("__dispatch_source_type_read");
    void *(*create)(const void *, uintptr_t, uintptr_t, void *) = dispatch_symbol("_dispatch_source_create");
    void (*set_context)(void *, void *) = dispatch_symbol("_dispatch_set_context");
    void (*set_event)(void *, void (*)(void *)) = dispatch_symbol("_dispatch_source_set_event_handler_f");
    void (*set_cancel)(void *, void (*)(void *)) = dispatch_symbol("_dispatch_source_set_cancel_handler_f");
    void (*resume)(void *) = dispatch_symbol("_dispatch_resume");
    if (!read_type || !create || !set_context || !set_event || !set_cancel || !resume ||
        !dispatch_symbol("_dispatch_source_cancel") || !dispatch_symbol("_dispatch_release")) return unsupported;
    pthread_mutex_lock(&connection->lock);
    int32_t error = dns_bad_reference;
    if (!connection->source) {
        void *source = create(read_type, (uintptr_t)connection->readiness, 0, queue);
        error = no_memory;
        if (source) {
            atomic_fetch_add(&connection->reference.references, 1);
            connection->source = source;
            set_context(source, connection);
            set_event(source, process_events);
            set_cancel(source, drop_connection);
            resume(source);
            error = 0;
        }
    }
    pthread_mutex_unlock(&connection->lock);
    return error;
}

int32_t darwin_DNSServiceConstructFullName(char *, const char *, const char *, const char *)
    DARWIN_SYMBOL(DNSServiceConstructFullName);
int32_t darwin_DNSServiceConstructFullName(char *output, const char *service, const char *type, const char *domain) {
    __typeof__(&darwin_DNSServiceConstructFullName) construct = service_symbol("DNSServiceConstructFullName");
    if (!construct || !output || !type || !domain || construct(output, service, type, domain) != 0) return -1;
    size_t size = strlen(output);
    if (!size || size > 1004) return -1;
    if (output[size - 1] != '.') {
        if (size == 1004) return -1;
        memcpy(output + size, ".", 2);
    }
    return 0;
}

int32_t darwin_DNSServiceReconfirmRecord(uint32_t, uint32_t, const char *, uint16_t, uint16_t, uint16_t, const void *)
    DARWIN_SYMBOL(DNSServiceReconfirmRecord);
int32_t darwin_DNSServiceReconfirmRecord(uint32_t flags, uint32_t index, const char *name,
                                        uint16_t type, uint16_t class_code, uint16_t size, const void *data) {
    __typeof__(&darwin_DNSServiceReconfirmRecord) reconfirm = service_symbol("DNSServiceReconfirmRecord");
    return reconfirm ? reconfirm(flags, index, name, type, class_code, size, data) : unsupported;
}

int32_t darwin_DNSServiceRegister(void **, uint32_t, uint32_t, const char *, const char *, const char *, const char *,
                                  uint16_t, uint16_t, const void *, void *, void *) DARWIN_SYMBOL(DNSServiceRegister);
int32_t darwin_DNSServiceRegister(void **ref, uint32_t flags, uint32_t index, const char *name, const char *type,
                                  const char *domain, const char *host, uint16_t port, uint16_t size, const void *txt,
                                  void *reply, void *context) {
    __typeof__(&darwin_DNSServiceRegister) publish = service_symbol("DNSServiceRegister");
    if (!ref) return bad_parameter;
    if (flags & dns_share_connection) return unsupported;
    if (publish) return publish(ref, flags, index, name, type, domain, host, port, size, txt, reply, context);
    *ref = NULL;
    return unsupported;
}

void darwin_DNSServiceRefDeallocate(void *) DARWIN_SYMBOL(DNSServiceRefDeallocate);
void darwin_DNSServiceRefDeallocate(void *ref) {
    DNSOperation *operation = avahi_ref(ref);
    if (operation) {
        DNSConnection *connection = operation->connection;
        if (operation->kind == dns_connection || operation->standalone) {
            close_connection(connection);
        } else {
            avahi.poll_lock(connection->poll);
            DNSOperation **next = &connection->operations;
            while (*next && *next != operation) next = &(*next)->next;
            if (*next) {
                *next = operation->next;
                close_operation(operation);
            }
            avahi.poll_unlock(connection->poll);
        }
        return;
    }
    void (*dispose)(void *) = service_symbol("DNSServiceRefDeallocate");
    if (dispose && ref) dispose(ref);
}

int darwin_DNSServiceRefSockFD(void *) DARWIN_SYMBOL(DNSServiceRefSockFD);
int darwin_DNSServiceRefSockFD(void *ref) {
    DNSOperation *operation = avahi_ref(ref);
    if (operation) return operation->connection->readiness;
    int (*descriptor)(void *) = service_symbol("DNSServiceRefSockFD");
    return descriptor && ref ? descriptor(ref) : -1;
}

int32_t darwin_DNSServiceProcessResult(void *) DARWIN_SYMBOL(DNSServiceProcessResult);
int32_t darwin_DNSServiceProcessResult(void *ref) {
    DNSOperation *operation = avahi_ref(ref);
    if (operation) {
        DNSConnection *connection = operation->connection;
        pthread_mutex_lock(&connection->lock);
        bool scheduled = connection->source != NULL;
        pthread_mutex_unlock(&connection->lock);
        if (scheduled) return dns_bad_state;
        atomic_fetch_add(&connection->reference.references, 1);
        struct pollfd fd = {.fd = connection->readiness, .events = POLLIN};
        int ready;
        do { ready = poll(&fd, 1, -1); } while (ready < 0 && errno == EINTR);
        if (ready > 0) process_events(connection);
        drop_connection(connection);
        return ready > 0 ? 0 : dns_unknown;
    }
    int32_t (*process)(void *) = service_symbol("DNSServiceProcessResult");
    return process && ref ? process(ref) : unsupported;
}
