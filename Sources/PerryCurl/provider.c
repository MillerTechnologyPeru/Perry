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
#include "perry_interface.h"
#include "perry_wrapped.h"

#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static perry_wrapped_library curl = PERRY_WRAPPED_SONAME("libcurl.so.4");

#if defined(__x86_64__)
// The Intel ABIs agree on va_list, but the tool passes Darwin FILEs to
// curl_mfprintf and curl_mvfprintf for --write-out and diagnostics.
static FILE *(*host_stream)(FILE *);

__attribute__((visibility("default")))
void perry_provider_startup(const perry_startup_info *info) {
    if (info->version >= 2 && info->lookup_symbol)
        host_stream = info->lookup_symbol("/usr/lib/libSystem.B.dylib", "perry_stdio_stream");
}

// libcurl itself draws the progress meter on CURLOPT_STDERR. Other
// userdata pointers belong to callbacks and must pass through unchanged.
// Each option value occupies one integer argument slot on Intel macOS.
static int set_option(void *handle, int option, ...) {
    enum { curlopt_stderr = 10037, curle_failed_init = 2 };
    int (*function)(void *, int, ...) = perry_wrapped_symbol(&curl, "_curl_easy_setopt", NULL);
    if (!function) return curle_failed_init;
    va_list args;
    va_start(args, option);
    uintptr_t value = va_arg(args, uintptr_t);
    va_end(args);
    if (option == curlopt_stderr && value) {
        if (!host_stream) return curle_failed_init;
        return function(handle, option, host_stream((FILE *)value));
    }
    return function(handle, option, value);
}

static int print_args(FILE *stream, const char *format, va_list args) {
    int (*function)(FILE *, const char *, va_list) = perry_wrapped_symbol(&curl, "_curl_mvfprintf", NULL);
    if (!function || !host_stream) return -1;
    return function(host_stream(stream), format, args);
}

static int print_stream(FILE *stream, const char *format, ...) {
    va_list args;
    va_start(args, format);
    int result = print_args(stream, format, args);
    va_end(args);
    return result;
}
#endif

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
#if defined(__aarch64__)
    if (name && (strcmp(name, "_curl_formadd") == 0 || strcmp(name, "_curl_mprintf") == 0))
        return NULL;
#endif
    void *symbol = perry_wrapped_symbol(&curl, name, NULL);
#if defined(__x86_64__)
    if (symbol && strcmp(name, "_curl_easy_setopt") == 0) return set_option;
    if (symbol && strcmp(name, "_curl_mfprintf") == 0) return print_stream;
    if (symbol && strcmp(name, "_curl_mvfprintf") == 0) return print_args;
#endif
    return symbol;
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
