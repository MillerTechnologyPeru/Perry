#define _GNU_SOURCE
#include "CPerryFoundation.h"

#include <dlfcn.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

// The abstract address disappears automatically when the listener closes.
// The runtime directory separates independent sessions of the same user.
static socklen_t service_address(const char *name, struct sockaddr_un *address) {
    const char *runtime = getenv("XDG_RUNTIME_DIR");
    uint64_t session = 14695981039346656037ull;
    for (const char *p = runtime; p && *p; ++p)
        session = (session ^ (unsigned char)*p) * 1099511628211ull;
    *address = (struct sockaddr_un){ .sun_family = AF_UNIX };
    int size = snprintf(address->sun_path + 1, sizeof(address->sun_path) - 1,
                        "perry-xpc-%u-%016llx-%s", geteuid(), (unsigned long long)session, name);
    if (size < 0 || (size_t)size >= sizeof(address->sun_path) - 1)
        return 0;
    return offsetof(struct sockaddr_un, sun_path) + 1 + (size_t)size;
}

bool perry_xpc_peer(int socket, int32_t *pid, uint32_t *uid, uint32_t *gid) {
    struct ucred credentials;
    socklen_t length = sizeof(credentials);
    if (getsockopt(socket, SOL_SOCKET, SO_PEERCRED, &credentials, &length) < 0 ||
        length != sizeof(credentials) || credentials.uid != geteuid())
        return false;
    if (pid) *pid = credentials.pid;
    if (uid) *uid = credentials.uid;
    if (gid) *gid = credentials.gid;
    return true;
}

int perry_xpc_listen(const char *name) {
    struct sockaddr_un address;
    socklen_t length = service_address(name, &address);
    if (!length)
        return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd >= 0 && (bind(fd, (struct sockaddr *)&address, length) < 0 || listen(fd, 16) < 0)) {
        close(fd);
        return -1;
    }
    return fd;
}

int perry_xpc_connect(const char *name) {
    struct sockaddr_un address;
    socklen_t length = service_address(name, &address);
    if (!length)
        return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd >= 0 && (connect(fd, (struct sockaddr *)&address, length) < 0 ||
                    !perry_xpc_peer(fd, NULL, NULL, NULL))) {
        close(fd);
        return -1;
    }
    return fd;
}

int perry_xpc_accept(int listener) {
    for (;;) {
        int fd = accept4(listener, NULL, NULL, SOCK_CLOEXEC);
        if (fd < 0 || perry_xpc_peer(fd, NULL, NULL, NULL))
            return fd;
        close(fd);
    }
}

// Build a block for an Objective-C reply using integer and object arguments.
// The callee can copy it if it replies asynchronously.
extern void *_NSConcreteStackBlock[];
extern void *_Block_copy(const void *);

struct reply_block {
    void *isa;
    int flags, reserved;
    void (*function)(void);
    const void *descriptor;
    void *context;
    void (*invoke)(void *, const uintptr_t *);
    void (*dispose)(void *);
};

static void invoke0(struct reply_block *block) { block->invoke(block->context, NULL); }
static void invoke1(struct reply_block *block, uintptr_t a) {
    block->invoke(block->context, (uintptr_t[]){a});
}
static void invoke2(struct reply_block *block, uintptr_t a, uintptr_t b) {
    block->invoke(block->context, (uintptr_t[]){a, b});
}
static void invoke3(struct reply_block *block, uintptr_t a, uintptr_t b, uintptr_t c) {
    block->invoke(block->context, (uintptr_t[]){a, b, c});
}
static void invoke4(struct reply_block *block, uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d) {
    block->invoke(block->context, (uintptr_t[]){a, b, c, d});
}

static void dispose_reply(struct reply_block *block) { block->dispose(block->context); }
static void copy_reply(struct reply_block *destination, const struct reply_block *source) {
    // The initial copy takes the context reference supplied by the caller.
    (void)destination;
    (void)source;
}

static const struct {
    uintptr_t reserved, size;
    void (*copy)(struct reply_block *, const struct reply_block *);
    void (*dispose)(struct reply_block *);
} reply_descriptor = {0, sizeof(struct reply_block), copy_reply, dispose_reply};

void *perry_xpc_reply_block(unsigned count, void *context,
                           void (*invoke)(void *, const uintptr_t *), void (*dispose)(void *)) {
    static void (*const functions[])(void) = {
        (void (*)(void))invoke0, (void (*)(void))invoke1, (void (*)(void))invoke2,
        (void (*)(void))invoke3, (void (*)(void))invoke4,
    };
    if (count >= sizeof(functions) / sizeof(functions[0]))
        return NULL;
    // Guest code retains and releases these blocks through Perry's runtime.
    void *system = dlopen("libPerrySystem.so", RTLD_NOW | RTLD_NOLOAD);
    void *(*copy)(const void *) = system ? (void *(*)(const void *))dlsym(system, "__Block_copy") : _Block_copy;
    void *class_storage = system ? dlsym(system, "__NSConcreteStackBlock") : _NSConcreteStackBlock;
    if (system) dlclose(system);
    if (!copy || !class_storage) return NULL;
    struct reply_block block = {
        .isa = class_storage, .flags = 1 << 25, .function = functions[count],
        .descriptor = &reply_descriptor, .context = context, .invoke = invoke, .dispose = dispose,
    };
    return copy(&block);
}
