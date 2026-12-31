// BSD sockets with Darwin's ABI over glibc's.
//
// Darwin's socket addresses start with a length byte and a one-byte family
// where Linux has a two-byte family; AF_INET6 is 30 rather than 10, and
// AF_UNIX paths are 104 bytes rather than 108. Socket options at
// SOL_SOCKET (0xffff on Darwin, 1 on Linux) have other numbers, as do some
// message flags, and struct addrinfo puts ai_canonname before ai_addr.
// Every address crossing the boundary is converted.

#define _GNU_SOURCE
#include "PerrySystem.h"

#include <arpa/inet.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include <errno.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/select.h>
#include <sys/sendfile.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <stdbool.h>
#ifdef __ANDROID__
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <unistd.h>
#endif
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

enum {
    DARWIN_AF_UNIX = 1,
    DARWIN_AF_INET = 2,
    DARWIN_AF_INET6 = 30,
    DARWIN_SOL_LOCAL = 0,
    DARWIN_LOCAL_PEERCRED = 1,
    DARWIN_LOCAL_PEERPID = 2,
    DARWIN_SOL_SOCKET = 0xffff,
    DARWIN_IPV6_V6ONLY = 27,
    DARWIN_IP_BOUND_IF = 25,
    DARWIN_IPV6_BOUND_IF = 125,
    DARWIN_TCP_NOPUSH = 4,
    DARWIN_TCP_KEEPALIVE = 0x10,
    DARWIN_TCP_KEEPINTVL = 0x101,
    DARWIN_TCP_KEEPCNT = 0x102,
    DARWIN_TCP_NOTSENT_LOWAT = 0x201,
};

// The Darwin layouts.
struct darwin_sockaddr {
    uint8_t sa_len;
    uint8_t sa_family;
    char sa_data[14];
};

struct darwin_sockaddr_un {
    uint8_t sun_len;
    uint8_t sun_family;
    char sun_path[104];
};

struct darwin_addrinfo {
    int ai_flags;
    int ai_family;
    int ai_socktype;
    int ai_protocol;
    uint32_t ai_addrlen;
    char *ai_canonname;
    struct darwin_sockaddr *ai_addr;
    struct darwin_addrinfo *ai_next;
};

// MARK: - Families and addresses

static int family_to_linux(int family) {
    switch (family) {
    case DARWIN_AF_INET6: return AF_INET6;
    default: return family;  // AF_UNSPEC, AF_UNIX and AF_INET agree
    }
}

static int family_to_darwin(int family) {
    switch (family) {
    case AF_INET6: return DARWIN_AF_INET6;
    default: return family;
    }
}

static int fail(int linux_errno) {
    errno = linux_errno;
    return -1;
}

// Converts a Darwin address into `out`; its Linux length, or 0 if invalid.
#ifdef __ANDROID__
// A socket's path is at most sizeof(sun_path) - 1 bytes, and an app's files are in a long one:
// /data/user/10/<package>/files/home/.perry/Containers/<id>/tmp/name. A long path's directory is
// opened once, and the name is reached through /proc/self/fd/<directory>/name, which is short.
static struct { char directory[PATH_MAX]; int descriptor; } directory_cache[16];
static int directory_cache_count;
static pthread_mutex_t directory_cache_lock = PTHREAD_MUTEX_INITIALIZER;

static int cached_directory(const char *directory) {
    pthread_mutex_lock(&directory_cache_lock);
    int found = -1;
    for (int index = 0; index < directory_cache_count; index++)
        if (strcmp(directory_cache[index].directory, directory) == 0) { found = directory_cache[index].descriptor; break; }
    if (found < 0 && directory_cache_count < 16) {
        int descriptor = open(directory, O_PATH | O_DIRECTORY | O_CLOEXEC);
        if (descriptor >= 0) {
            snprintf(directory_cache[directory_cache_count].directory, PATH_MAX, "%s", directory);
            directory_cache[directory_cache_count++].descriptor = descriptor;
            found = descriptor;
        }
    }
    pthread_mutex_unlock(&directory_cache_lock);
    return found;
}

// Sets the path of an address to full, or to a short path to the same file.
static void set_unix_path(struct sockaddr_un *address, const char *full) {
    if (strlen(full) < sizeof(address->sun_path)) {
        snprintf(address->sun_path, sizeof(address->sun_path), "%s", full);
        return;
    }
    const char *slash = strrchr(full, '/');
    if (slash && slash != full) {
        char directory[PATH_MAX];
        snprintf(directory, sizeof(directory), "%.*s", (int)(slash - full), full);
        int descriptor = cached_directory(directory);
        if (descriptor >= 0) {
            snprintf(address->sun_path, sizeof(address->sun_path), "/proc/self/fd/%d/%s", descriptor, slash + 1);
            return;
        }
    }
    snprintf(address->sun_path, sizeof(address->sun_path), "%s", full);
}
#endif

static socklen_t address_to_linux(const void *address, socklen_t length, struct sockaddr_storage *out) {
    if (!address || length < 2)
        return 0;
    const struct darwin_sockaddr *darwin = address;
    memset(out, 0, sizeof(*out));
    switch (darwin->sa_family) {
    case DARWIN_AF_INET: {
        if (length < sizeof(struct sockaddr_in))
            return 0;
        struct sockaddr_in *in = (struct sockaddr_in *)out;
        memcpy(in, address, sizeof(*in));
        in->sin_family = AF_INET;
        return sizeof(*in);
    }
    case DARWIN_AF_INET6: {
        if (length < sizeof(struct sockaddr_in6))
            return 0;
        struct sockaddr_in6 *in6 = (struct sockaddr_in6 *)out;
        memcpy(in6, address, sizeof(*in6));
        in6->sin6_family = AF_INET6;
        return sizeof(*in6);
    }
    case DARWIN_AF_UNIX: {
        const struct darwin_sockaddr_un *un = address;
        struct sockaddr_un *linux_un = (struct sockaddr_un *)out;
        linux_un->sun_family = AF_UNIX;
        size_t path = length > 2 ? length - 2 : 0;
        if (path > sizeof(un->sun_path))
            path = sizeof(un->sun_path);
        memcpy(linux_un->sun_path, un->sun_path, path);
#ifdef __ANDROID__
        // Android has no /tmp: a socket there is in the app's $TMPDIR.
        const char *temporary = getenv("TMPDIR");
        if (temporary && *temporary && path >= 5 && memcmp(un->sun_path, "/tmp/", 5) == 0) {
            char rest[sizeof(un->sun_path) + 1];
            snprintf(rest, sizeof rest, "%.*s", (int)(path - 5), un->sun_path + 5);
            char full[PATH_MAX];
            snprintf(full, sizeof full, "%s/%s", temporary, rest);
            set_unix_path(linux_un, full);
            return (socklen_t)(offsetof(struct sockaddr_un, sun_path) + strlen(linux_un->sun_path) + 1);
        }
#endif
        return (socklen_t)(offsetof(struct sockaddr_un, sun_path) + strnlen(linux_un->sun_path, path) + 1);
    }
    default:
        return 0;
    }
}

// Writes a Linux address to a Darwin buffer of *length bytes, truncating as
// the kernel does, and sets *length to the address's full Darwin length.
static void address_to_darwin(const struct sockaddr *linux_address, socklen_t linux_length, void *address,
                              socklen_t *length) {
    if (!address || !length)
        return;
    union {
        struct sockaddr_in in;
        struct sockaddr_in6 in6;
        struct darwin_sockaddr_un un;
        unsigned char bytes[128];
    } darwin;
    memset(&darwin, 0, sizeof(darwin));
    socklen_t size = 0;
    switch (linux_address->sa_family) {
    case AF_INET:
        memcpy(&darwin.in, linux_address, sizeof(darwin.in));
        size = sizeof(darwin.in);
        darwin.bytes[1] = DARWIN_AF_INET;
        break;
    case AF_INET6:
        memcpy(&darwin.in6, linux_address, sizeof(darwin.in6));
        size = sizeof(darwin.in6);
        darwin.bytes[1] = DARWIN_AF_INET6;
        break;
    case AF_UNIX: {
        const struct sockaddr_un *un = (const struct sockaddr_un *)linux_address;
        size_t path = linux_length > offsetof(struct sockaddr_un, sun_path)
            ? linux_length - offsetof(struct sockaddr_un, sun_path) : 0;
        if (path > sizeof(darwin.un.sun_path))
            path = sizeof(darwin.un.sun_path);
        memcpy(darwin.un.sun_path, un->sun_path, path);
        size = (socklen_t)(2 + path);
        darwin.un.sun_family = DARWIN_AF_UNIX;
        break;
    }
    default:
        size = 2;
        darwin.bytes[1] = (unsigned char)linux_address->sa_family;
        break;
    }
    darwin.bytes[0] = (unsigned char)size;
    memcpy(address, &darwin, *length < size ? *length : size);
    *length = size;
}

// MARK: - Interface addresses

// Darwin's struct ifaddrs: Linux's layout, with Darwin's sockaddrs.
// (glibc's <ifaddrs.h> makes ifa_dstaddr a macro, so the fields are named
// apart from it.)
struct darwin_ifaddrs {
    struct darwin_ifaddrs *next;
    char *name;
    unsigned int flags;
    void *address;
    void *netmask;
    void *destination;
    void *data;
};

enum { DARWIN_IFF_MULTICAST = 0x8000 };

// The interface flags Darwin shares with Linux, and multicast at Darwin's bit.
static unsigned int interface_flags_to_darwin(unsigned int flags) {
    unsigned int darwin = flags & (IFF_UP | IFF_BROADCAST | IFF_DEBUG | IFF_LOOPBACK | IFF_POINTOPOINT | IFF_NOTRAILERS |
                                   IFF_RUNNING | IFF_NOARP | IFF_PROMISC | IFF_ALLMULTI);
    if (flags & IFF_MULTICAST)
        darwin |= DARWIN_IFF_MULTICAST;
    return darwin;
}

// One Darwin entry and its strings and addresses, in one allocation that
// freeifaddrs frees. Darwin also lists each interface's AF_LINK address,
// which Linux's AF_PACKET entries don't map to: only IPv4 and IPv6 ones are.
static struct darwin_ifaddrs *interface_to_darwin(const struct ifaddrs *entry) {
    size_t name = strlen(entry->ifa_name) + 1;
    struct darwin_ifaddrs *darwin = calloc(1, sizeof(*darwin) + 3 * 128 + name);
    if (!darwin)
        return NULL;
    unsigned char *addresses = (unsigned char *)(darwin + 1);
    darwin->name = (char *)(addresses + 3 * 128);
    memcpy(darwin->name, entry->ifa_name, name);
    darwin->flags = interface_flags_to_darwin(entry->ifa_flags);
    const struct sockaddr *linux_addresses[3] = { entry->ifa_addr, entry->ifa_netmask, entry->ifa_broadaddr };
    void **outs[3] = { &darwin->address, &darwin->netmask, &darwin->destination };
    for (int i = 0; i < 3; i++) {
        const struct sockaddr *address = linux_addresses[i];
        if (!address || (address->sa_family != AF_INET && address->sa_family != AF_INET6))
            continue;
        socklen_t length = 128;
        address_to_darwin(address, address->sa_family == AF_INET ? sizeof(struct sockaddr_in) : sizeof(struct sockaddr_in6),
                          addresses + i * 128, &length);
        *outs[i] = addresses + i * 128;
    }
    return darwin;
}

int darwin_getifaddrs(struct darwin_ifaddrs **list) DARWIN_SYMBOL(getifaddrs);
int darwin_getifaddrs(struct darwin_ifaddrs **list) {
    if (!list)
        return fail(EINVAL);
    *list = NULL;
    struct ifaddrs *entries;
    if (getifaddrs(&entries) != 0)
        return -1;
    struct darwin_ifaddrs **next = list;
    for (struct ifaddrs *entry = entries; entry; entry = entry->ifa_next) {
        if (!entry->ifa_addr || (entry->ifa_addr->sa_family != AF_INET && entry->ifa_addr->sa_family != AF_INET6))
            continue;
        struct darwin_ifaddrs *darwin = interface_to_darwin(entry);
        if (!darwin)
            break;
        *next = darwin;
        next = &darwin->next;
    }
    freeifaddrs(entries);
    return 0;
}

void darwin_freeifaddrs(struct darwin_ifaddrs *list) DARWIN_SYMBOL(freeifaddrs);
void darwin_freeifaddrs(struct darwin_ifaddrs *list) {
    while (list) {
        struct darwin_ifaddrs *following = list->next;
        free(list);
        list = following;
    }
}

// MARK: - Options and flags

// A Darwin socket option as Linux's; false if Linux has no such option.
// *ignored is set for options Linux lacks that are safe to accept.
static int option_to_linux(int *level, int *name, int *ignored) {
    *ignored = 0;
    if (*level == DARWIN_SOL_SOCKET) {
        *level = SOL_SOCKET;
        switch (*name) {
        case 0x0001: *name = SO_DEBUG; return 1;
        case 0x0002: *name = SO_ACCEPTCONN; return 1;
        case 0x0004: *name = SO_REUSEADDR; return 1;
        case 0x0008: *name = SO_KEEPALIVE; return 1;
        case 0x0010: *name = SO_DONTROUTE; return 1;
        case 0x0020: *name = SO_BROADCAST; return 1;
        case 0x0080: *name = SO_LINGER; return 1;
        case 0x0100: *name = SO_OOBINLINE; return 1;
        case 0x0200: *name = SO_REUSEPORT; return 1;
        case 0x1001: *name = SO_SNDBUF; return 1;
        case 0x1002: *name = SO_RCVBUF; return 1;
        case 0x1003: *name = SO_SNDLOWAT; return 1;
        case 0x1004: *name = SO_RCVLOWAT; return 1;
        case 0x1005: *name = SO_SNDTIMEO; return 1;
        case 0x1006: *name = SO_RCVTIMEO; return 1;
        case 0x1007: *name = SO_ERROR; return 1;
        case 0x1008: *name = SO_TYPE; return 1;
        case 0x1022:    // SO_NOSIGPIPE: Perry's sends never raise SIGPIPE
            *ignored = 1;
            return 1;
        default: return 0;
        }
    }
    if (*level == IPPROTO_IPV6 && *name == DARWIN_IPV6_V6ONLY) {
        *name = IPV6_V6ONLY;
        return 1;
    }
    if (*level == IPPROTO_TCP) {
        // Only TCP_NODELAY and TCP_MAXSEG have the same numbers; Linux reads
        // Darwin's others as options of its own.
        switch (*name) {
        case TCP_NODELAY: return 1;
        case TCP_MAXSEG: return 1;
        case DARWIN_TCP_NOPUSH: *name = TCP_CORK; return 1;
        case DARWIN_TCP_KEEPALIVE: *name = TCP_KEEPIDLE; return 1;
        case DARWIN_TCP_KEEPINTVL: *name = TCP_KEEPINTVL; return 1;
        case DARWIN_TCP_KEEPCNT: *name = TCP_KEEPCNT; return 1;
        case DARWIN_TCP_NOTSENT_LOWAT: *name = TCP_NOTSENT_LOWAT; return 1;
        default: return 0;
        }
    }
    return 1;
}

// Darwin's message flags as Linux's. Sends never raise SIGPIPE, which
// Darwin programs avoid with SO_NOSIGPIPE.
static int flags_to_linux(int flags) {
    int out = flags & (MSG_OOB | MSG_PEEK | MSG_DONTROUTE);
    if (flags & 0x8) out |= MSG_EOR;
    if (flags & 0x10) out |= MSG_TRUNC;
    if (flags & 0x20) out |= MSG_CTRUNC;
    if (flags & 0x40) out |= MSG_WAITALL;
    if (flags & 0x80) out |= MSG_DONTWAIT;
    return out;
}

// MARK: - Sockets

// Stream sockets made here that no one has tried to connect. Linux's select
// and poll report such a socket as hung up, so ready, where Darwin's wait: an
// app that waits on one would spin. A refused connection leaves a socket that
// looks the same to Linux and is ready on Darwin, so the attempt is recorded.
#define TRACKED_SOCKETS 65536
static _Atomic bool never_connected[TRACKED_SOCKETS];

static void set_never_connected(int socket, bool value) {
    if (socket >= 0 && socket < TRACKED_SOCKETS)
        atomic_store_explicit(&never_connected[socket], value, memory_order_relaxed);
}

/// Whether Darwin's select and poll have nothing to report for `socket`: it
/// never tried to connect, and doesn't listen.
static bool waits_unconnected(int socket) {
    if (socket < 0 || socket >= TRACKED_SOCKETS || !atomic_load_explicit(&never_connected[socket], memory_order_relaxed))
        return false;
    struct pollfd state = { .fd = socket, .events = POLLIN };
    int saved = errno;
    bool idle = poll(&state, 1, 0) == 1 && state.revents == POLLHUP;
    int type = 0;
    socklen_t length = sizeof(type);
    // The number may be another file's by now, such as a pipe's.
    idle = idle && getsockopt(socket, SOL_SOCKET, SO_TYPE, &type, &length) == 0 && type == SOCK_STREAM;
    errno = saved;
    return idle;
}

int darwin_socket(int domain, int type, int protocol) DARWIN_SYMBOL(socket);
int darwin_socket(int domain, int type, int protocol) {
    int result = socket(family_to_linux(domain), type, protocol);
    set_never_connected(result, type == SOCK_STREAM);
    return result;
}

int darwin_socketpair(int domain, int type, int protocol, int sockets[2]) DARWIN_SYMBOL(socketpair);
int darwin_socketpair(int domain, int type, int protocol, int sockets[2]) {
    return socketpair(family_to_linux(domain), type, protocol, sockets);
}

#ifdef __ANDROID__
// A stream socket to try a stale socket file with.
static int socket_fd_probe(void) { return (int)syscall(SYS_socket, AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0); }
#endif

int darwin_bind(int socket, const void *address, socklen_t length) DARWIN_SYMBOL(bind);
int darwin_bind(int socket, const void *address, socklen_t length) {
    struct sockaddr_storage linux_address;
    socklen_t linux_length = address_to_linux(address, length, &linux_address);
    if (!linux_length)
        return fail(EINVAL);
    int result = bind(socket, (struct sockaddr *)&linux_address, linux_length);
#ifdef __ANDROID__
    // A program unlinks /tmp/x before binding it, which on Android is the app's $TMPDIR/x
    // and not reached: the file of a socket nothing listens on is stale, and goes.
    if (result != 0 && errno == EADDRINUSE && linux_address.ss_family == AF_UNIX && address &&
        memcmp(((const struct darwin_sockaddr_un *)address)->sun_path, "/tmp/", 5) == 0) {
        struct sockaddr_un *unix_address = (struct sockaddr_un *)&linux_address;
        int probe = socket_fd_probe();
        if (probe >= 0) {
            bool stale = connect(probe, (struct sockaddr *)unix_address, linux_length) != 0 && errno == ECONNREFUSED;
            close(probe);
            if (stale && unlink(unix_address->sun_path) == 0)
                result = bind(socket, (struct sockaddr *)&linux_address, linux_length);
        }
    }
#endif
    return result;
}

int darwin_connect(int socket, const void *address, socklen_t length) DARWIN_SYMBOL(connect);
int darwin_connect(int socket, const void *address, socklen_t length) {
    struct sockaddr_storage linux_address;
    socklen_t linux_length = address_to_linux(address, length, &linux_address);
    if (!linux_length)
        return fail(EINVAL);
    set_never_connected(socket, false);
    return connect(socket, (struct sockaddr *)&linux_address, linux_length);
}

// Darwin sa_endpoints_t. The .NET socket PAL uses a destination and
// optionally supplies initial data with CONNECT_DATA_IDEMPOTENT.
struct darwin_endpoints {
    unsigned interface_index;
    const void *source;
    socklen_t source_length;
    const void *destination;
    socklen_t destination_length;
};

int darwin_connectx(int, const struct darwin_endpoints *, unsigned, unsigned,
                    const struct iovec *, unsigned, size_t *, unsigned *) DARWIN_SYMBOL(connectx);
int darwin_connectx(int socket, const struct darwin_endpoints *endpoints, unsigned association,
                    unsigned flags, const struct iovec *data, unsigned count,
                    size_t *written, unsigned *connection) {
    const unsigned data_idempotent = 2;
    if (written)
        *written = 0;
    if (!endpoints || !endpoints->destination || (count && !data))
        return fail(EFAULT);
    if (association || connection || endpoints->interface_index || endpoints->source ||
        (flags & ~data_idempotent))
        return fail(EOPNOTSUPP);
    if (count > 1024)
        return fail(EINVAL);

    // Ordinary TCP fallback without Fast Open. In particular, EINPROGRESS
    // leaves all initial data with the caller for a later write.
    if (darwin_connect(socket, endpoints->destination, endpoints->destination_length) != 0)
        return -1;
    if (!count)
        return 0;
    struct msghdr message = { .msg_iov = (struct iovec *)data, .msg_iovlen = count };
    ssize_t sent = sendmsg(socket, &message, MSG_NOSIGNAL);
    if (sent < 0)
        return -1;
    if (written)
        *written = sent;
    return 0;
}

int darwin_disconnectx(int, unsigned, unsigned) DARWIN_SYMBOL(disconnectx);
int darwin_disconnectx(int socket, unsigned association, unsigned connection) {
    if (association || connection)
        return fail(EOPNOTSUPP);
    struct sockaddr address = { .sa_family = AF_UNSPEC };
    return connect(socket, &address, sizeof(address));
}

int darwin_accept(int socket, void *address, socklen_t *length) DARWIN_SYMBOL(accept);
int darwin_accept(int socket, void *address, socklen_t *length) {
    struct sockaddr_storage linux_address;
    socklen_t linux_length = sizeof(linux_address);
    int client = accept(socket, (struct sockaddr *)&linux_address, &linux_length);
    if (client >= 0)
        address_to_darwin((struct sockaddr *)&linux_address, linux_length, address, length);
    return client;
}

int darwin_getsockname(int socket, void *address, socklen_t *length) DARWIN_SYMBOL(getsockname);
int darwin_getsockname(int socket, void *address, socklen_t *length) {
    struct sockaddr_storage linux_address;
    socklen_t linux_length = sizeof(linux_address);
    int result = getsockname(socket, (struct sockaddr *)&linux_address, &linux_length);
    if (result == 0)
        address_to_darwin((struct sockaddr *)&linux_address, linux_length, address, length);
    return result;
}

int darwin_getpeername(int socket, void *address, socklen_t *length) DARWIN_SYMBOL(getpeername);
int darwin_getpeername(int socket, void *address, socklen_t *length) {
    struct sockaddr_storage linux_address;
    socklen_t linux_length = sizeof(linux_address);
    int result = getpeername(socket, (struct sockaddr *)&linux_address, &linux_length);
    if (result == 0)
        address_to_darwin((struct sockaddr *)&linux_address, linux_length, address, length);
    return result;
}

// Darwin's struct timeval: a long tv_sec and a 32-bit tv_usec (then padding
// on arm64).
struct darwin_timeval {
    long tv_sec;
    int32_t tv_usec;
};

// IP_BOUND_IF and IPV6_BOUND_IF keep a socket to the interface of an index,
// 0 for any. Linux has one option for both families, SO_BINDTOIFINDEX.
#ifndef SO_BINDTOIFINDEX
#define SO_BINDTOIFINDEX 62
#endif

static int is_bound_interface(int level, int name) {
    return (level == IPPROTO_IP && name == DARWIN_IP_BOUND_IF) || (level == IPPROTO_IPV6 && name == DARWIN_IPV6_BOUND_IF);
}

// Whether a socket is of the family the option's level is for.
static int is_of_level(int socket, int level) {
    int family = 0;
    socklen_t length = sizeof(family);
    return getsockopt(socket, SOL_SOCKET, SO_DOMAIN, &family, &length) == 0
        && family == (level == IPPROTO_IPV6 ? AF_INET6 : AF_INET);
}

static int set_bound_interface(int socket, int level, const void *value, socklen_t length) {
    int index, bound = 0;
    socklen_t size = sizeof(bound);
    if (getsockopt(socket, SOL_SOCKET, SO_BINDTOIFINDEX, &bound, &size) != 0)
        return -1;
    if (!is_of_level(socket, level) || !value || length < sizeof(index))
        return fail(EINVAL);
    memcpy(&index, value, sizeof(index));
    // Linux asks for a privilege to bind a bound socket, even to the same interface.
    if (index == bound)
        return 0;
    // Linux takes an index no interface has.
    char name[IF_NAMESIZE];
    if (index != 0 && !if_indextoname((unsigned)index, name))
        return fail(ENXIO);
    return setsockopt(socket, SOL_SOCKET, SO_BINDTOIFINDEX, &index, sizeof(index));
}

static int is_timeout(int level, int name) {
    return level == SOL_SOCKET && (name == SO_RCVTIMEO || name == SO_SNDTIMEO);
}

int darwin_setsockopt(int socket, int level, int name, const void *value, socklen_t length) DARWIN_SYMBOL(setsockopt);
int darwin_setsockopt(int socket, int level, int name, const void *value, socklen_t length) {
    if (is_bound_interface(level, name))
        return set_bound_interface(socket, level, value, length);
    int ignored;
    if (!option_to_linux(&level, &name, &ignored))
        return fail(ENOPROTOOPT);
    if (ignored)
        return 0;
    if (is_timeout(level, name) && value && length >= sizeof(struct darwin_timeval)) {
        const struct darwin_timeval *darwin = value;
        struct timeval timeout = { .tv_sec = darwin->tv_sec, .tv_usec = darwin->tv_usec };
        return setsockopt(socket, level, name, &timeout, sizeof(timeout));
    }
    return setsockopt(socket, level, name, value, length);
}

static int local_peer(int socket, struct ucred *peer) {
    socklen_t size = sizeof(*peer);
    if (getsockopt(socket, SOL_SOCKET, SO_PEERCRED, peer, &size) != 0)
        return -1;
    if (size != sizeof(*peer) || peer->pid <= 0)
        return fail(ENOTCONN);
    return 0;
}

int darwin_getpeereid(int socket, uid_t *uid, gid_t *gid) DARWIN_SYMBOL(getpeereid);
int darwin_getpeereid(int socket, uid_t *uid, gid_t *gid) {
    struct ucred peer;
    if (local_peer(socket, &peer) != 0)
        return -1;
    if (uid) *uid = peer.uid;
    if (gid) *gid = peer.gid;
    return 0;
}

// Darwin returns a version-zero xucred with the effective group first.
// Use the credentials recorded by the kernel when the peer connected.
static int local_peer_option(int socket, int name, void *value, socklen_t *length) {
    struct ucred peer;
    if (local_peer(socket, &peer) != 0)
        return -1;
    if (!value || !length)
        return fail(EFAULT);

    struct {
        uint32_t version, uid;
        int16_t ngroups;
        uint16_t padding;
        uint32_t groups[16];
    } cred = { .uid = peer.uid, .ngroups = 1, .groups = { peer.gid } };
    const void *result = &peer.pid;
    socklen_t size = sizeof(peer.pid);
    if (name == DARWIN_LOCAL_PEERCRED) {
#ifdef SO_PEERGROUPS
        gid_t groups[16];
        socklen_t bytes = sizeof(groups);
        if (getsockopt(socket, SOL_SOCKET, SO_PEERGROUPS, groups, &bytes) == 0) {
            for (unsigned i = 0; i < bytes / sizeof(gid_t) && cred.ngroups < 16; i++)
                if (groups[i] != peer.gid)
                    cred.groups[cred.ngroups++] = groups[i];
        }
#endif
        result = &cred;
        size = sizeof(cred);
    }
    if (*length > size)
        *length = size;
    memcpy(value, result, *length);
    return 0;
}

int darwin_getsockopt(int socket, int level, int name, void *value, socklen_t *length) DARWIN_SYMBOL(getsockopt);
int darwin_getsockopt(int socket, int level, int name, void *value, socklen_t *length) {
    // SOL_LOCAL shares its number with IPPROTO_IP.
    if (level == DARWIN_SOL_LOCAL && (name == DARWIN_LOCAL_PEERCRED || name == DARWIN_LOCAL_PEERPID)) {
        int family;
        socklen_t size = sizeof(family);
        if (getsockopt(socket, SOL_SOCKET, SO_DOMAIN, &family, &size) != 0)
            return -1;
        if (family == AF_UNIX)
            return local_peer_option(socket, name, value, length);
    }
    if (is_bound_interface(level, name)) {
        int bound = 0;
        socklen_t size = sizeof(bound);
        if (getsockopt(socket, SOL_SOCKET, SO_BINDTOIFINDEX, &bound, &size) != 0)
            return -1;
        if (!is_of_level(socket, level) || !value || !length)
            return fail(EINVAL);
        if (*length > size)
            *length = size;
        memcpy(value, &bound, *length);
        return 0;
    }
    int ignored;
    if (!option_to_linux(&level, &name, &ignored))
        return fail(ENOPROTOOPT);
    if (ignored) {
        if (value && length && *length >= sizeof(int))
            *(int *)value = 1;
        return 0;
    }
    if (is_timeout(level, name) && value && length && *length >= sizeof(struct darwin_timeval)) {
        struct timeval timeout = { 0, 0 };
        socklen_t size = sizeof(timeout);
        int result = getsockopt(socket, level, name, &timeout, &size);
        if (result == 0) {
            struct darwin_timeval darwin = { .tv_sec = timeout.tv_sec, .tv_usec = (int32_t)timeout.tv_usec };
            memset(value, 0, sizeof(struct darwin_timeval));
            memcpy(value, &darwin, sizeof(darwin));
            *length = sizeof(struct darwin_timeval);
        }
        return result;
    }
    int result = getsockopt(socket, level, name, value, length);
    // SO_ERROR reports an errno, in Darwin's numbering.
    if (result == 0 && level == SOL_SOCKET && name == SO_ERROR && value)
        *(int *)value = perry_darwin_errno_from_linux(*(int *)value);
    return result;
}

ssize_t darwin_send(int socket, const void *buffer, size_t length, int flags) DARWIN_SYMBOL(send);
ssize_t darwin_send(int socket, const void *buffer, size_t length, int flags) {
    return send(socket, buffer, length, flags_to_linux(flags) | MSG_NOSIGNAL);
}

ssize_t darwin_recv(int socket, void *buffer, size_t length, int flags) DARWIN_SYMBOL(recv);
ssize_t darwin_recv(int socket, void *buffer, size_t length, int flags) {
    return recv(socket, buffer, length, flags_to_linux(flags));
}

ssize_t darwin_sendto(int socket, const void *buffer, size_t length, int flags, const void *address,
                      socklen_t address_length) DARWIN_SYMBOL(sendto);
ssize_t darwin_sendto(int socket, const void *buffer, size_t length, int flags, const void *address,
                      socklen_t address_length) {
    if (!address)
        return sendto(socket, buffer, length, flags_to_linux(flags) | MSG_NOSIGNAL, NULL, 0);
    struct sockaddr_storage linux_address;
    socklen_t linux_length = address_to_linux(address, address_length, &linux_address);
    if (!linux_length)
        return fail(EINVAL);
    return sendto(socket, buffer, length, flags_to_linux(flags) | MSG_NOSIGNAL, (struct sockaddr *)&linux_address,
                  linux_length);
}

ssize_t darwin_recvfrom(int socket, void *buffer, size_t length, int flags, void *address,
                        socklen_t *address_length) DARWIN_SYMBOL(recvfrom);
ssize_t darwin_recvfrom(int socket, void *buffer, size_t length, int flags, void *address,
                        socklen_t *address_length) {
    struct sockaddr_storage linux_address;
    socklen_t linux_length = sizeof(linux_address);
    ssize_t received = recvfrom(socket, buffer, length, flags_to_linux(flags), (struct sockaddr *)&linux_address,
                                &linux_length);
    if (received >= 0 && address && linux_length > 0)
        address_to_darwin((struct sockaddr *)&linux_address, linux_length, address, address_length);
    return received;
}

// MARK: - Messages

// Darwin's struct msghdr: 32-bit lengths where Linux has size_t.
struct darwin_msghdr {
    void *msg_name;
    socklen_t msg_namelen;
    struct iovec *msg_iov;
    int msg_iovlen;
    void *msg_control;
    socklen_t msg_controllen;
    int msg_flags;
};

// Darwin's struct cmsghdr is 12 bytes, its data 4-byte aligned; Linux's is
// 16 bytes, 8-byte aligned.
struct darwin_cmsghdr {
    uint32_t cmsg_len;
    int cmsg_level;
    int cmsg_type;
};

#define DARWIN_CMSG_ALIGN(n) (((n) + 3u) & ~3u)
#define DARWIN_CMSG_HEADER DARWIN_CMSG_ALIGN(sizeof(struct darwin_cmsghdr))

static int received_flags_to_darwin(int flags) {
    int out = flags & (MSG_OOB | MSG_PEEK | MSG_DONTROUTE);
    if (flags & MSG_EOR) out |= 0x8;
    if (flags & MSG_TRUNC) out |= 0x10;
    if (flags & MSG_CTRUNC) out |= 0x20;
    return out;
}

// Converts Darwin control messages into `out`; the Linux length, or -1.
static ssize_t control_to_linux(const struct darwin_msghdr *message, char *out, size_t size) {
    size_t used = 0, offset = 0;
    const char *control = message->msg_control;
    while (control && offset + sizeof(struct darwin_cmsghdr) <= message->msg_controllen) {
        const struct darwin_cmsghdr *header = (const struct darwin_cmsghdr *)(control + offset);
        if (header->cmsg_len < DARWIN_CMSG_HEADER)
            break;
        size_t data = header->cmsg_len - DARWIN_CMSG_HEADER;
        if (used + CMSG_SPACE(data) > size)
            return -1;
        struct cmsghdr *linux_header = (struct cmsghdr *)(out + used);
        linux_header->cmsg_len = CMSG_LEN(data);
        linux_header->cmsg_level = header->cmsg_level == DARWIN_SOL_SOCKET ? SOL_SOCKET : header->cmsg_level;
        linux_header->cmsg_type = header->cmsg_type;   // SCM_RIGHTS agrees
        memcpy(CMSG_DATA(linux_header), (const char *)header + DARWIN_CMSG_HEADER, data);
        used += CMSG_SPACE(data);
        offset += DARWIN_CMSG_ALIGN(header->cmsg_len);
    }
    return (ssize_t)used;
}

// Converts Linux control messages back into the Darwin buffer; its length.
static socklen_t control_to_darwin(struct msghdr *linux_message, struct darwin_msghdr *message, int *truncated) {
    socklen_t used = 0;
    char *out = message->msg_control;
    for (struct cmsghdr *header = CMSG_FIRSTHDR(linux_message); header; header = CMSG_NXTHDR(linux_message, header)) {
        size_t data = header->cmsg_len - CMSG_LEN(0);
        size_t space = DARWIN_CMSG_HEADER + DARWIN_CMSG_ALIGN(data);
        if (!out || used + DARWIN_CMSG_HEADER + data > message->msg_controllen) {
            *truncated = 1;
            break;
        }
        struct darwin_cmsghdr *darwin = (struct darwin_cmsghdr *)(out + used);
        darwin->cmsg_len = (uint32_t)(DARWIN_CMSG_HEADER + data);
        darwin->cmsg_level = header->cmsg_level == SOL_SOCKET ? DARWIN_SOL_SOCKET : header->cmsg_level;
        darwin->cmsg_type = header->cmsg_type;
        memcpy((char *)darwin + DARWIN_CMSG_HEADER, CMSG_DATA(header), data);
        used += (socklen_t)(space <= message->msg_controllen - used ? space : message->msg_controllen - used);
    }
    return used;
}

ssize_t darwin_sendmsg(int socket, const struct darwin_msghdr *message, int flags) DARWIN_SYMBOL(sendmsg);
ssize_t darwin_sendmsg(int socket, const struct darwin_msghdr *message, int flags) {
    struct sockaddr_storage address;
    char control[1024];
    struct msghdr linux_message = {0};
    if (message->msg_name) {
        linux_message.msg_namelen = address_to_linux(message->msg_name, message->msg_namelen, &address);
        if (!linux_message.msg_namelen)
            return fail(EINVAL);
        linux_message.msg_name = &address;
    }
    linux_message.msg_iov = message->msg_iov;
    linux_message.msg_iovlen = (size_t)message->msg_iovlen;
    if (message->msg_control && message->msg_controllen) {
        ssize_t length = control_to_linux(message, control, sizeof(control));
        if (length < 0)
            return fail(ENOBUFS);
        linux_message.msg_control = control;
        linux_message.msg_controllen = (size_t)length;
    }
    return sendmsg(socket, &linux_message, flags_to_linux(flags) | MSG_NOSIGNAL);
}

ssize_t darwin_recvmsg(int socket, struct darwin_msghdr *message, int flags) DARWIN_SYMBOL(recvmsg);
ssize_t darwin_recvmsg(int socket, struct darwin_msghdr *message, int flags) {
    struct sockaddr_storage address;
    char control[1024];
    struct msghdr linux_message = {0};
    linux_message.msg_name = message->msg_name ? &address : NULL;
    linux_message.msg_namelen = message->msg_name ? sizeof(address) : 0;
    linux_message.msg_iov = message->msg_iov;
    linux_message.msg_iovlen = (size_t)message->msg_iovlen;
    if (message->msg_control && message->msg_controllen) {
        linux_message.msg_control = control;
        linux_message.msg_controllen = sizeof(control);
    }
    ssize_t received = recvmsg(socket, &linux_message, flags_to_linux(flags));
    if (received < 0)
        return received;
    if (message->msg_name && linux_message.msg_namelen)
        address_to_darwin((struct sockaddr *)&address, linux_message.msg_namelen, message->msg_name, &message->msg_namelen);
    int truncated = 0;
    message->msg_controllen = linux_message.msg_control ? control_to_darwin(&linux_message, message, &truncated) : 0;
    message->msg_flags = received_flags_to_darwin(linux_message.msg_flags) | (truncated ? 0x20 : 0);
    return received;
}

// recvmsg_x and sendmsg_x, Darwin's batched calls (Chromium's UDP sockets
// use them): msghdr_x is msghdr with the message's length after it. The
// first message waits as asked, the rest are only those already there.
#define DARWIN_MSG_DONTWAIT 0x80
struct darwin_msghdr_x {
    struct darwin_msghdr header;
    size_t datalen;
};

ssize_t darwin_recvmsg_x(int socket, struct darwin_msghdr_x *messages, unsigned count, int flags) DARWIN_SYMBOL(recvmsg_x);
ssize_t darwin_recvmsg_x(int socket, struct darwin_msghdr_x *messages, unsigned count, int flags) {
    unsigned received = 0;
    for (; received < count; received++) {
        ssize_t length = darwin_recvmsg(socket, &messages[received].header, received ? flags | DARWIN_MSG_DONTWAIT : flags);
        if (length < 0) {
            if (received && (errno == EAGAIN || errno == EWOULDBLOCK))
                break;
            return received ? (ssize_t)received : -1;
        }
        messages[received].datalen = (size_t)length;
    }
    return received;
}

ssize_t darwin_sendmsg_x(int socket, struct darwin_msghdr_x *messages, unsigned count, int flags) DARWIN_SYMBOL(sendmsg_x);
ssize_t darwin_sendmsg_x(int socket, struct darwin_msghdr_x *messages, unsigned count, int flags) {
    unsigned sent = 0;
    for (; sent < count; sent++) {
        ssize_t length = darwin_sendmsg(socket, &messages[sent].header, flags);
        if (length < 0)
            return sent ? (ssize_t)sent : -1;
        messages[sent].datalen = (size_t)length;
    }
    return sent;
}

// MARK: - Waiting

// How long a wait that leaves out an unconnected socket goes on before it
// looks again: another thread may have connected it.
#define UNCONNECTED_SLICE_US 10000

static int64_t monotonic_us(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (int64_t)now.tv_sec * 1000000 + now.tv_nsec / 1000;
}

/// Whether the sets have a socket Darwin wouldn't report; those are left out
/// of `reads` and `writes`, copies of the sets, when given.
static bool unconnected_in(int count, const fd_set *read, const fd_set *write, fd_set *reads, fd_set *writes) {
    bool found = false;
    for (int socket = 0; socket < count; socket++) {
        if (!((read && FD_ISSET(socket, read)) || (write && FD_ISSET(socket, write))) || !waits_unconnected(socket))
            continue;
        found = true;
        if (!reads)
            break;
        FD_CLR(socket, reads);
        FD_CLR(socket, writes);
    }
    return found;
}

static int select_unconnected(int count, fd_set *read, fd_set *write, fd_set *error, struct darwin_timeval *timeout) {
    if (timeout && (timeout->tv_sec < 0 || timeout->tv_usec < 0 || timeout->tv_usec >= 1000000))
        return fail(EINVAL);
    // A wait of over three years is one without an end, near enough.
    int64_t seconds = timeout ? (timeout->tv_sec < 100000000 ? timeout->tv_sec : 100000000) : 0;
    int64_t deadline = timeout ? monotonic_us() + seconds * 1000000 + timeout->tv_usec : 0;
    fd_set empty, reads, writes, errors;
    FD_ZERO(&empty);
    for (;;) {
        reads = read ? *read : empty;
        writes = write ? *write : empty;
        errors = error ? *error : empty;
        bool found = unconnected_in(count, read, write, &reads, &writes);
        int64_t left = timeout ? deadline - monotonic_us() : INT64_MAX;
        if (left < 0)
            left = 0;
        int64_t slice = found && left > UNCONNECTED_SLICE_US ? UNCONNECTED_SLICE_US : left;
        struct timeval wait = { .tv_sec = slice / 1000000, .tv_usec = slice % 1000000 };
        int result = select(count, &reads, &writes, &errors, slice == INT64_MAX ? NULL : &wait);
        if (result < 0)
            return result;
        if (result == 0 && slice < left)
            continue;
        if (read) *read = reads;
        if (write) *write = writes;
        if (error) *error = errors;
        if (timeout) {
            left = deadline - monotonic_us();
            if (left < 0)
                left = 0;
            timeout->tv_sec = left / 1000000;
            timeout->tv_usec = (int32_t)(left % 1000000);
        }
        return result;
    }
}

// fd_set's bits agree; struct timeval does not.
int darwin_select(int count, fd_set *read, fd_set *write, fd_set *error, struct darwin_timeval *timeout)
    DARWIN_SYMBOL(select);
int darwin_select(int count, fd_set *read, fd_set *write, fd_set *error, struct darwin_timeval *timeout) {
    if (count > 0 && count <= FD_SETSIZE && unconnected_in(count, read, write, NULL, NULL))
        return select_unconnected(count, read, write, error, timeout);
    if (!timeout)
        return select(count, read, write, error, NULL);
    struct timeval linux_timeout = { .tv_sec = timeout->tv_sec, .tv_usec = timeout->tv_usec };
    int result = select(count, read, write, error, &linux_timeout);
    timeout->tv_sec = linux_timeout.tv_sec;
    timeout->tv_usec = (int32_t)linux_timeout.tv_usec;
    return result;
}

// select with Darwin's extended semantics (sets larger than FD_SETSIZE),
// which glibc's select has too.
int darwin_select_extsn(int count, fd_set *read, fd_set *write, fd_set *error, struct darwin_timeval *timeout)
    __asm__("_select$DARWIN_EXTSN") __attribute__((visibility("default"), used));
int darwin_select_extsn(int count, fd_set *read, fd_set *write, fd_set *error, struct darwin_timeval *timeout) {
    return darwin_select(count, read, write, error, timeout);
}

// MARK: - Network numbers

/// A network number with its prefix length, "10.1/16" or "fe80::/10", into
/// `size` bytes: the number of bits, or -1. glibc's libresolv parses IPv4's
/// (looked up when first asked, so libSystem doesn't need libresolv); IPv6's
/// is parsed as Darwin's libc parses it, with BIND's rules: no more than 128
/// bits, no leading zeros in them, and a "::" must stand for at least one
/// group within the prefix's (so "fe80::1/10" is refused). ENOENT for a
/// malformed number, EMSGSIZE for too small a buffer.
typedef int (*inet_net_pton_function)(int family, const char *text, void *out, size_t size);
static inet_net_pton_function resolv_inet_net_pton(void) {
    static _Atomic(inet_net_pton_function) found;
    inet_net_pton_function function = atomic_load(&found);
    if (!function) {
        void *resolv = dlopen("libresolv.so.2", RTLD_NOW | RTLD_LOCAL);
        function = resolv ? (inet_net_pton_function)dlsym(resolv, "inet_net_pton") : NULL;
        atomic_store(&found, function);
    }
    return function;
}

/// A prefix length, 0 to 128 without leading zeros: 1, or 0 for none.
static int net_bits(const char *text, int *bits) {
    int value = 0, digits = 0;
    for (; *text; text++) {
        if (*text < '0' || *text > '9')
            return 0;
        if (digits++ != 0 && value == 0)
            return 0;
        value = value * 10 + (*text - '0');
        if (value > 128)
            return 0;
    }
    if (!digits)
        return 0;
    *bits = value;
    return 1;
}

/// An IPv4 address ending an IPv6 one, with an optional prefix length.
static int net_v4_tail(const char *text, unsigned char *out, int *bits) {
    unsigned char *start = out;
    int value = 0, digits = 0;
    for (char c; (c = *text++);) {
        if (c >= '0' && c <= '9') {
            if (digits++ != 0 && value == 0)
                return 0;
            value = value * 10 + (c - '0');
            if (value > 255)
                return 0;
        } else if (c == '.' || c == '/') {
            if (out - start > 3)
                return 0;
            *out++ = (unsigned char)value;
            if (c == '/')
                return net_bits(text, bits);
            value = 0, digits = 0;
        } else {
            return 0;
        }
    }
    if (!digits || out - start > 3)
        return 0;
    *out++ = (unsigned char)value;
    return 1;
}

static int net_v6(const char *text, unsigned char *out, size_t size) {
    unsigned char parsed[16] = {0}, *at = parsed, *end = parsed + 16, *gap = NULL;
    const char *token = text;
    unsigned value = 0;
    int digits = 0, saw_digit = 0, bits = -1, v4 = 0;
    if (*text == ':' && *++text != ':')
        goto malformed;
    token = text;
    for (char c; (c = *text++);) {
        const char *hex = strchr("0123456789abcdef", c >= 'A' && c <= 'F' ? c + 32 : c);
        if (c && hex) {
            value = value << 4 | (unsigned)(hex - "0123456789abcdef");
            if (++digits > 4)
                goto malformed;
            saw_digit = 1;
            continue;
        }
        if (c == ':') {
            token = text;
            if (!saw_digit) {
                if (gap)
                    goto malformed;
                gap = at;
                continue;
            }
            if (*text == 0 || at + 2 > end)
                goto malformed;
            *at++ = (unsigned char)(value >> 8), *at++ = (unsigned char)value;
            saw_digit = 0, digits = 0, value = 0;
            continue;
        }
        if (c == '.' && at + 4 <= end && net_v4_tail(token, at, &bits) > 0) {
            at += 4, saw_digit = 0, v4 = 1;
            break;
        }
        if (c == '/' && net_bits(text, &bits) > 0)
            break;
        goto malformed;
    }
    if (saw_digit) {
        if (at + 2 > end)
            goto malformed;
        *at++ = (unsigned char)(value >> 8), *at++ = (unsigned char)value;
    }
    if (bits == -1)
        bits = 128;
    int words = (bits + 15) / 16;
    if (words < 2)
        words = 2;
    if (v4)
        words = 8;
    end = parsed + 2 * words;
    if (gap) {
        long moved = at - gap;
        if (at == end)
            goto malformed;
        for (long i = 1; i <= moved; i++) {
            end[-i] = gap[moved - i];
            gap[moved - i] = 0;
        }
        at = end;
    }
    if (at != end)
        goto malformed;
    size_t bytes = ((size_t)bits + 7) / 8;
    if (bytes > size) {
        errno = EMSGSIZE;
        return -1;
    }
    memcpy(out, parsed, bytes);
    return bits;
malformed:
    errno = ENOENT;
    return -1;
}

int darwin_inet_net_pton(int family, const char *text, void *out, size_t size) DARWIN_SYMBOL(inet_net_pton);
int darwin_inet_net_pton(int family, const char *text, void *out, size_t size) {
    if (family == DARWIN_AF_INET6)
        return net_v6(text, out, size);
    inet_net_pton_function parse = resolv_inet_net_pton();
    if (!parse) {
        errno = EAFNOSUPPORT;
        return -1;
    }
    return parse(family_to_linux(family), text, out, size);
}

// MARK: - sendfile

/// Darwin's sf_hdtr: data sent before and after the file's.
struct darwin_sf_hdtr {
    struct iovec *headers;
    int header_count;
    struct iovec *trailers;
    int trailer_count;
};

/// Writes all of an array of buffers to a socket, adding what was sent to
/// `sent`; 0, or -1 with errno set.
static int send_all(int socket, struct iovec *buffers, int count, off_t *sent) {
    for (int i = 0; i < count; i++) {
        const char *bytes = buffers[i].iov_base;
        size_t left = buffers[i].iov_len;
        while (left) {
            ssize_t written = write(socket, bytes, left);
            if (written < 0) {
                if (errno == EINTR)
                    continue;
                return -1;
            }
            bytes += written, left -= (size_t)written, *sent += written;
        }
    }
    return 0;
}

/// A file's bytes from `offset` to a socket, between the headers and
/// trailers given, which are sent whole. `*length` is how many bytes to
/// send, headers included (0: the headers and the file to its end), and
/// becomes how many were sent, headers and trailers included, also on
/// failure.
int darwin_sendfile(int fd, int socket, off_t offset, off_t *length, struct darwin_sf_hdtr *hdtr, int flags)
    DARWIN_SYMBOL(sendfile);
int darwin_sendfile(int fd, int socket, off_t offset, off_t *length, struct darwin_sf_hdtr *hdtr, int flags) {
    (void)flags;
    off_t asked = length ? *length : 0;
    off_t header_bytes = 0;
    for (int i = 0; hdtr && i < hdtr->header_count; i++)
        header_bytes += (off_t)hdtr->headers[i].iov_len;
    bool to_end = asked == 0;
    off_t wanted = to_end ? 0 : asked > header_bytes ? asked - header_bytes : 0;
    off_t sent = 0;
    int result = 0;
    if (hdtr && send_all(socket, hdtr->headers, hdtr->header_count, &sent) != 0)
        result = -1;
    off_t from_file = 0;
    while (result == 0 && (to_end || from_file < wanted)) {
        size_t chunk = to_end ? (size_t)1 << 30 : (size_t)(wanted - from_file);
        ssize_t moved = sendfile(socket, fd, &offset, chunk);
        if (moved < 0) {
            if (errno == EINTR)
                continue;
            result = -1;
        } else if (moved == 0) {
            break;      // the file's end
        } else {
            from_file += moved, sent += moved;
        }
    }
    if (result == 0 && hdtr && send_all(socket, hdtr->trailers, hdtr->trailer_count, &sent) != 0)
        result = -1;
    if (length)
        *length = sent;
    return result;
}

// select with a struct timespec and a signal mask, which is set around the
// wait rather than atomically with it.
int darwin_sigprocmask(int how, const uint32_t *set, uint32_t *old) __asm__("_sigprocmask");
int darwin_pselect(int count, fd_set *read, fd_set *write, fd_set *error, const struct timespec *timeout, const uint32_t *mask)
    DARWIN_SYMBOL(pselect);
int darwin_pselect(int count, fd_set *read, fd_set *write, fd_set *error, const struct timespec *timeout, const uint32_t *mask) {
    uint32_t previous = 0;
    if (mask)
        darwin_sigprocmask(3, mask, &previous);    // SIG_SETMASK
    struct timeval linux_timeout;
    if (timeout) {
        linux_timeout.tv_sec = timeout->tv_sec;
        linux_timeout.tv_usec = timeout->tv_nsec / 1000;
    }
    int result = select(count, read, write, error, timeout ? &linux_timeout : NULL);
    int saved = errno;
    if (mask)
        darwin_sigprocmask(3, &previous, NULL);
    errno = saved;
    return result;
}

// The check FD_SET makes on Darwin: nonzero when the descriptor fits.
int darwin_check_fd_set_overflow(int fd, const void *set, int unlimited) DARWIN_SYMBOL(__darwin_check_fd_set_overflow);
int darwin_check_fd_set_overflow(int fd, const void *set, int unlimited) {
    (void)set;
    return unlimited || (fd >= 0 && fd < FD_SETSIZE);
}

// POLLWRNORM is POLLOUT on Darwin (4) but its own bit on Linux, and
// POLLWRBAND is 0x100 rather than 0x200; the others agree.
/// poll, which leaves out the sockets Darwin wouldn't report: it skips a
/// negative number, whose revents are 0.
static int poll_unconnected(struct pollfd *descriptors, nfds_t count, int timeout) {
    bool found = false;
    for (nfds_t i = 0; i < count && !found; i++)
        found = waits_unconnected(descriptors[i].fd);
    if (!found)
        return poll(descriptors, count, timeout);
    struct pollfd few[64], *copies = few;
    if (count > sizeof(few) / sizeof(few[0]) && !(copies = malloc(count * sizeof(*copies))))
        return fail(ENOMEM);
    int64_t deadline = monotonic_us() + (int64_t)(timeout > 0 ? timeout : 0) * 1000;
    int result;
    for (;;) {
        found = false;
        for (nfds_t i = 0; i < count; i++) {
            copies[i] = descriptors[i];
            if (waits_unconnected(copies[i].fd)) {
                copies[i].fd = -1;
                found = true;
            }
        }
        int64_t left = deadline - monotonic_us();
        int wait = timeout < 0 ? -1 : left > 0 ? (int)((left + 999) / 1000) : 0;
        int slice = found && (wait < 0 || wait > UNCONNECTED_SLICE_US / 1000) ? UNCONNECTED_SLICE_US / 1000 : wait;
        result = poll(copies, count, slice);
        if (result != 0 || slice == wait)
            break;
    }
    if (result >= 0)
        for (nfds_t i = 0; i < count; i++)
            descriptors[i].revents = copies[i].revents;
    int saved = errno;
    if (copies != few)
        free(copies);
    errno = saved;
    return result;
}

int darwin_poll(struct pollfd *descriptors, nfds_t count, int timeout) DARWIN_SYMBOL(poll);
int darwin_poll(struct pollfd *descriptors, nfds_t count, int timeout) {
    for (nfds_t i = 0; i < count; i++) {
        short events = descriptors[i].events;
        if (events & 0x100) events = (short)((events & ~0x100) | POLLWRBAND);
        descriptors[i].events = events;
    }
    int result = poll_unconnected(descriptors, count, timeout);
    for (nfds_t i = 0; i < count; i++) {
        short events = descriptors[i].events, revents = descriptors[i].revents;
        if (events & POLLWRBAND) events = (short)((events & ~POLLWRBAND) | 0x100);
        if (revents & POLLWRBAND) revents = (short)((revents & ~POLLWRBAND) | 0x100);
        if (revents & POLLWRNORM) revents = (short)((revents & ~POLLWRNORM) | POLLOUT);
        descriptors[i].events = events;
        descriptors[i].revents = revents;
    }
    return result;
}

// MARK: - Addresses as text

int darwin_inet_pton(int family, const char *text, void *address) DARWIN_SYMBOL(inet_pton);
int darwin_inet_pton(int family, const char *text, void *address) {
    return inet_pton(family_to_linux(family), text, address);
}

const char *darwin_inet_ntop(int family, const void *address, char *text, socklen_t size) DARWIN_SYMBOL(inet_ntop);
const char *darwin_inet_ntop(int family, const void *address, char *text, socklen_t size) {
    return inet_ntop(family_to_linux(family), address, text, size);
}

// MARK: - Name resolution

// EAI_* codes in Darwin's numbering.
static int gai_error_to_darwin(int error) {
    switch (error) {
    case 0: return 0;
    case EAI_AGAIN: return 2;
    case EAI_BADFLAGS: return 3;
    case EAI_FAIL: return 4;
    case EAI_FAMILY: return 5;
    case EAI_MEMORY: return 6;
    case EAI_NONAME: return 8;
    case EAI_SERVICE: return 9;
    case EAI_SOCKTYPE: return 10;
    case EAI_SYSTEM: return 11;
    case EAI_OVERFLOW: return 14;
    default: return 4;
    }
}

// Darwin's flags: NI_NOFQDN 1, NI_NUMERICHOST 2, NI_NAMEREQD 4,
// NI_NUMERICSERV 8, NI_DGRAM 16.
int darwin_getnameinfo(const void *address, socklen_t length, char *host, socklen_t host_length, char *service,
                       socklen_t service_length, int flags) DARWIN_SYMBOL(getnameinfo);
int darwin_getnameinfo(const void *address, socklen_t length, char *host, socklen_t host_length, char *service,
                       socklen_t service_length, int flags) {
    struct sockaddr_storage linux_address;
    socklen_t linux_length = address_to_linux(address, length, &linux_address);
    int linux_flags = (flags & 1 ? NI_NOFQDN : 0) | (flags & 2 ? NI_NUMERICHOST : 0) | (flags & 4 ? NI_NAMEREQD : 0) |
                      (flags & 8 ? NI_NUMERICSERV : 0) | (flags & 16 ? NI_DGRAM : 0);
    return gai_error_to_darwin(getnameinfo((struct sockaddr *)&linux_address, linux_length, host, host_length, service,
                                           service_length, linux_flags));
}

int darwin_getaddrinfo(const char *node, const char *service, const struct darwin_addrinfo *hints,
                       struct darwin_addrinfo **result) DARWIN_SYMBOL(getaddrinfo);
int darwin_getaddrinfo(const char *node, const char *service, const struct darwin_addrinfo *hints,
                       struct darwin_addrinfo **result) {
    struct addrinfo linux_hints, *found = NULL;
    memset(&linux_hints, 0, sizeof(linux_hints));
    if (hints) {
        // AI_PASSIVE, AI_CANONNAME and AI_NUMERICHOST agree; Darwin's
        // AI_NUMERICSERV (0x1000), AI_ADDRCONFIG (0x400) and AI_V4MAPPED
        // (0x800) do not.
        int flags = hints->ai_flags & 0x7;
        if (hints->ai_flags & 0x1000) flags |= AI_NUMERICSERV;
        if (hints->ai_flags & 0x400) flags |= AI_ADDRCONFIG;
        if (hints->ai_flags & 0x800) flags |= AI_V4MAPPED;
        linux_hints.ai_flags = flags;
        linux_hints.ai_family = family_to_linux(hints->ai_family);
        linux_hints.ai_socktype = hints->ai_socktype;
        linux_hints.ai_protocol = hints->ai_protocol;
    }
    int error = getaddrinfo(node, service, hints ? &linux_hints : NULL, &found);
    if (error) {
        *result = NULL;
        return gai_error_to_darwin(error);
    }
    struct darwin_addrinfo *head = NULL, **tail = &head;
    for (struct addrinfo *entry = found; entry; entry = entry->ai_next) {
        // One allocation per entry: the entry, its address, its name.
        size_t name = entry->ai_canonname ? strlen(entry->ai_canonname) + 1 : 0;
        struct darwin_addrinfo *darwin = calloc(1, sizeof(*darwin) + sizeof(struct sockaddr_storage) + name);
        if (!darwin)
            break;
        darwin->ai_flags = entry->ai_flags;
        darwin->ai_family = family_to_darwin(entry->ai_family);
        darwin->ai_socktype = entry->ai_socktype;
        darwin->ai_protocol = entry->ai_protocol;
        darwin->ai_addr = (struct darwin_sockaddr *)(darwin + 1);
        socklen_t length = sizeof(struct sockaddr_storage);
        address_to_darwin(entry->ai_addr, entry->ai_addrlen, darwin->ai_addr, &length);
        darwin->ai_addrlen = length;
        if (name) {
            darwin->ai_canonname = (char *)darwin->ai_addr + sizeof(struct sockaddr_storage);
            memcpy(darwin->ai_canonname, entry->ai_canonname, name);
        }
        *tail = darwin;
        tail = &darwin->ai_next;
    }
    freeaddrinfo(found);
    *result = head;
    return 0;
}

void darwin_freeaddrinfo(struct darwin_addrinfo *list) DARWIN_SYMBOL(freeaddrinfo);
void darwin_freeaddrinfo(struct darwin_addrinfo *list) {
    while (list) {
        struct darwin_addrinfo *next = list->ai_next;
        free(list);
        list = next;
    }
}

const char *darwin_gai_strerror(int error) DARWIN_SYMBOL(gai_strerror);
const char *darwin_gai_strerror(int error) {
    static const char *const messages[] = {
        "Success", "Address family for hostname not supported", "Temporary failure in name resolution",
        "Invalid value for ai_flags", "Non-recoverable failure in name resolution", "ai_family not supported",
        "Memory allocation failure", "No address associated with hostname", "nodename nor servname provided, or not known",
        "servname not supported for ai_socktype", "ai_socktype not supported", "System error returned in errno",
        "Invalid value for hints", "Resolved protocol is unknown", "Argument buffer overflow",
    };
    return error >= 0 && error < (int)(sizeof(messages) / sizeof(messages[0])) ? messages[error] : "Unknown error";
}

// MARK: - IPv6 addresses

// netinet6/in6.h's well-known addresses, which Darwin exports as data.
const struct in6_addr darwin_in6addr_any DARWIN_SYMBOL(in6addr_any) = IN6ADDR_ANY_INIT;
const struct in6_addr darwin_in6addr_loopback DARWIN_SYMBOL(in6addr_loopback) = IN6ADDR_LOOPBACK_INIT;
const struct in6_addr darwin_in6addr_nodelocal_allnodes DARWIN_SYMBOL(in6addr_nodelocal_allnodes) =
    { { { 0xff, 0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01 } } };
const struct in6_addr darwin_in6addr_linklocal_allnodes DARWIN_SYMBOL(in6addr_linklocal_allnodes) =
    { { { 0xff, 0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01 } } };
const struct in6_addr darwin_in6addr_linklocal_allrouters DARWIN_SYMBOL(in6addr_linklocal_allrouters) =
    { { { 0xff, 0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x02 } } };
const struct in6_addr darwin_in6addr_linklocal_allv2routers DARWIN_SYMBOL(in6addr_linklocal_allv2routers) =
    { { { 0xff, 0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x6a } } };
