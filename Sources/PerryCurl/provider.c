// libPerrycurl: the provider for /usr/lib/libcurl.4.dylib, over Linux's
// libcurl 4. Its handles are opaque and the structures a program sees
// (CURLMsg, curl_slist, the fd_sets curl_multi_fdset fills, 1024 bits on
// both) are laid out alike, its option and info numbers are curl's own on
// every system, and its callbacks have the C calling convention. Its
// variadic functions (curl_easy_setopt, curl_easy_getinfo, curl_multi_setopt,
// curl_share_setopt) take their one argument after the option as both
// systems pass variadic arguments on i386 and x86_64. arm64's Darwin passes
// it in an 8-byte stack slot where Linux uses a general register: the
// argument is a long, a pointer or a curl_off_t, never a double, so
// thunks.S reads the slot and the functions below pass it on as a word.
// curl_formadd, with as many arguments as its form has parts, and
// curl_mprintf are not bound there. libcurl is opened by its soname, so
// where it isn't installed its imports stay unresolved and only fail if
// called.

#include "PerryCurl.h"
#include "perry_wrapped.h"

#include <stdarg.h>
#include <stdint.h>
#include <string.h>

static perry_wrapped_library curl = PERRY_WRAPPED_SONAME("libcurl.so.4");

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
#if defined(__aarch64__)
    if (name && (strcmp(name, "_curl_formadd") == 0 || strcmp(name, "_curl_mprintf") == 0))
        return NULL;
#endif
    return perry_wrapped_symbol(&curl, name, NULL);
}

#if defined(__aarch64__)

#define INTERNAL __attribute__((visibility("hidden")))

typedef int (*one_argument)(void *handle, int option, ...);

/// Calls libcurl's `name` with the one argument in Darwin's next slot.
/// `unavailable` is the function's own code for a call that can't be made.
static int forward(const char *name, void *handle, int option, va_list ap, int unavailable) {
    one_argument function = (one_argument)perry_wrapped_symbol(&curl, name, NULL);
    if (!function) return unavailable;
    return function(handle, option, va_arg(ap, uint64_t));
}

// CURLE_FAILED_INIT, CURLM_INTERNAL_ERROR and CURLSHE_NOT_BUILT_IN.

INTERNAL int perry_curl_easy_setopt_v(void *handle, int option, va_list ap) {
    return forward("_curl_easy_setopt", handle, option, ap, 2);
}

INTERNAL int perry_curl_easy_getinfo_v(void *handle, int info, va_list ap) {
    return forward("_curl_easy_getinfo", handle, info, ap, 2);
}

INTERNAL int perry_curl_multi_setopt_v(void *handle, int option, va_list ap) {
    return forward("_curl_multi_setopt", handle, option, ap, 4);
}

INTERNAL int perry_curl_share_setopt_v(void *handle, int option, va_list ap) {
    return forward("_curl_share_setopt", handle, option, ap, 5);
}

#endif
