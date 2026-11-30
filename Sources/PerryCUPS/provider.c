// libPerrycups: the provider for /usr/lib/libcups.2.dylib, over Linux's
// libcups 2. CUPS's handles (http_t, ipp_t, ipp_attribute_t, cups_dinfo_t)
// are opaque, the records a program reads (cups_dest_t, cups_option_t,
// cups_job_t, cups_size_t and PPD's) are CUPS's own and laid out alike, its
// enumerations and status codes are CUPS's on every system, and its
// callbacks have the C calling convention, so its imports bind to Linux's
// library. httpConnect2 takes an address family, whose numbers differ
// (AF_INET6 is 30 on Darwin, 10 on Linux): its thunk translates it.
// libcups is opened by its soname, so where it isn't installed its imports
// stay unresolved and only fail if called.

#include "PerryCUPS.h"
#include "perry_wrapped.h"

#include <stddef.h>
#include <sys/socket.h>

#define DARWIN_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

static perry_wrapped_library cups = PERRY_WRAPPED_SONAME("libcups.so.2");

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
    return perry_wrapped_symbol(&cups, name, NULL);
}

enum { DARWIN_AF_INET6 = 30 };

typedef void *(*http_connect2_function)(const char *host, int port, void *addrlist, int family, int encryption,
                                        int blocking, int msec, int *cancel);

void *darwin_httpConnect2(const char *host, int port, void *addrlist, int family, int encryption, int blocking,
                          int msec, int *cancel) DARWIN_SYMBOL(httpConnect2);
void *darwin_httpConnect2(const char *host, int port, void *addrlist, int family, int encryption, int blocking,
                          int msec, int *cancel) {
    http_connect2_function connect = (http_connect2_function)perry_wrapped_symbol(&cups, "_httpConnect2", NULL);
    if (!connect)
        return NULL;
    if (family == DARWIN_AF_INET6)
        family = AF_INET6;
    // An address list holds Darwin's socket addresses, laid out otherwise
    // (sa_len first): CUPS looks the host up itself instead.
    (void)addrlist;
    return connect(host, port, NULL, family, encryption, blocking, msec, cancel);
}
