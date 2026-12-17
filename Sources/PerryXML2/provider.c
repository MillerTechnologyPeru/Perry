// libPerryxml2: the provider for /usr/lib/libxml2.2.dylib, over Linux's
// libxml2.
//
// The iOS SDK's libxml2 (2.9.13) and Linux's (2.9.x) share their public
// structs and, on arm64, their calling convention, so most imports bind
// straight to Linux's libxml2: perry_provider_symbol looks each one up
// there. The arm64 variadic ABI differs: Darwin passes variadic arguments
// on the stack and va_list as a pointer. thunks.S converts libxml2's variadic and
// va_list functions; this file bridges the variadic error handlers that
// libxml2 calls back, much as box64's wrapper does: a fixed pool of native
// trampolines, each forwarding to one Darwin handler.

#define _GNU_SOURCE
#include "PerryXML2.h"
#include "perry_wrapped.h"

#include <dlfcn.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define DARWIN_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))
#define INTERNAL __attribute__((visibility("hidden")))

// The parts of libxml2's API this file calls, declared here rather than
// from its headers: the provider needs only these.
typedef void (*xml_generic_error_func)(void *ctx, const char *msg, ...);
extern void xmlSetGenericErrorFunc(void *ctx, xml_generic_error_func handler);
// libxml2 2.14 removed it, so it is weak: without it, the default handler,
// which prints to stderr, is fprintf with stderr as its context.
extern void initGenericErrorDefaultFunc(xml_generic_error_func *handler) __attribute__((weak));
extern xml_generic_error_func *__xmlGenericError(void);
extern void xmlParserError(void *ctx, const char *msg, ...);
extern void xmlParserWarning(void *ctx, const char *msg, ...);
extern void xmlParserValidityError(void *ctx, const char *msg, ...);
extern void xmlParserValidityWarning(void *ctx, const char *msg, ...);
extern int xmlStrlen(const unsigned char *string);

extern int xmlRegisterInputCallbacks(int (*match)(const char *), void *(*open)(const char *),
                                     int (*read)(void *, char *, int), int (*close)(void *));
extern void xmlRegisterDefaultInputCallbacks(void);
extern char *xmlURIUnescapeString(const char *string, int length, char *target);
extern void xmlFree_(void *) __asm__("free");

// Implemented below or in thunks.S on arm64.
INTERNAL extern void perry_xml_call_darwin_variadic(void *function, void *ctx, const char *format, const char *argument);
INTERNAL extern void perry_xml_generic_error_darwin(void *ctx, const char *msg, ...);

// MARK: - Binding to Linux's libxml2

static perry_wrapped_library libxml2 = PERRY_WRAPPED_LIBRARY(xmlStrlen);

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
    return perry_wrapped_symbol(&libxml2, name, NULL);
}

// MARK: - Files in any case

// A Mac's disk takes a file's name in any case, and programs ask for
// theirs as their makers wrote them: a game's data/StringTable.xml is
// data/stringtable.xml on its disc. libxml2 opens files with Linux's fopen,
// so a file it isn't given in the case it has is found here instead, with
// libSystem's fopen, which looks for it in any case.

static FILE *(*any_case_fopen)(const char *, const char *);

/// The path a file name or file: URL names, unescaped and to be freed;
/// NULL for another kind of URL.
static char *file_path(const char *name) {
    if (!name)
        return NULL;
    if (!strncmp(name, "file://localhost/", 17))
        return xmlURIUnescapeString(name + 16, 0, NULL);
    if (!strncmp(name, "file:///", 8))
        return xmlURIUnescapeString(name + 7, 0, NULL);
    if (strstr(name, "://"))
        return NULL;
    return strdup(name);
}

/// A file that isn't there by its name, which libSystem's fopen may find
/// in another case.
static int any_case_match(const char *name) {
    if (!any_case_fopen) {
        // libSystem's provider, which the loader opened with its own names.
        void *system = dlopen("libPerrySystem.so", RTLD_LAZY | RTLD_NOLOAD);
        any_case_fopen = (FILE *(*)(const char *, const char *))dlsym(system ? system : RTLD_DEFAULT, "perry_fopen");
    }
    char *path = file_path(name);
    int match = path && any_case_fopen && access(path, F_OK) != 0;
    xmlFree_(path);
    return match;
}

static void *any_case_open(const char *name) {
    char *path = file_path(name);
    FILE *file = path ? any_case_fopen(path, "rb") : NULL;
    xmlFree_(path);
    return file;
}

static int any_case_read(void *file, char *buffer, int length) {
    size_t read = fread(buffer, 1, (size_t)length, file);
    return read == 0 && ferror(file) ? -1 : (int)read;
}

static int any_case_close(void *file) { return fclose(file); }

/// The handler, tried before libxml2's own, which it takes no file from.
/// libxml2's own are registered first: it registers them only while it
/// has none.
__attribute__((constructor)) static void register_any_case_files(void) {
    xmlRegisterDefaultInputCallbacks();
    xmlRegisterInputCallbacks(any_case_match, any_case_open, any_case_read, any_case_close);
}

// MARK: - Formatting

/// The message, formatted with glibc; free it.
static char *format_message(const char *msg, va_list ap) {
    char *text = NULL;
    if (vasprintf(&text, msg ? msg : "", ap) < 0)
        return NULL;
    return text;
}

// The va_list forms of libxml2's variadic error reporters, which it lacks:
// thunks.S calls these with Darwin's arguments as a va_list.
#define REPORTER(name, function)                                        \
    INTERNAL void name(void *ctx, const char *msg, va_list ap) {        \
        char *text = format_message(msg, ap);                           \
        function(ctx, "%s", text ? text : "");                          \
        free(text);                                                     \
    }

REPORTER(perry_xml_parser_error_v, xmlParserError)
REPORTER(perry_xml_parser_warning_v, xmlParserWarning)
REPORTER(perry_xml_parser_validity_error_v, xmlParserValidityError)
REPORTER(perry_xml_parser_validity_warning_v, xmlParserValidityWarning)

// MARK: - Generic error handlers

// libxml2 calls its generic error handler as a Linux variadic function, but
// an arm64 Darwin handler reads its variadic arguments from the stack. Each
// Darwin handler gets a native trampoline that formats the message and
// calls the handler with "%s" and the text, Darwin's way.

#define HANDLER_SLOTS 8

static void *darwin_handlers[HANDLER_SLOTS];
static pthread_mutex_t slots_lock = PTHREAD_MUTEX_INITIALIZER;

static void forward(void *handler, void *ctx, const char *msg, va_list ap) {
    char *text = format_message(msg, ap);
    perry_xml_call_darwin_variadic(handler, ctx, "%s", text ? text : "");
    free(text);
}

#define SLOT(n)                                                         \
    static void slot##n(void *ctx, const char *msg, ...) {              \
        va_list ap;                                                     \
        va_start(ap, msg);                                              \
        forward(darwin_handlers[n], ctx, msg, ap);                      \
        va_end(ap);                                                     \
    }
SLOT(0) SLOT(1) SLOT(2) SLOT(3) SLOT(4) SLOT(5) SLOT(6) SLOT(7)

static const xml_generic_error_func slots[HANDLER_SLOTS] = {
    slot0, slot1, slot2, slot3, slot4, slot5, slot6, slot7,
};

/// The native handler ___xmlGenericError last showed Darwin code as
/// perry_xml_generic_error_darwin.
static __thread xml_generic_error_func shown_native_handler;

/// What Darwin code is given for perry_xml_generic_error_darwin: on ppc the
/// loader's stub, which sets r2 (Linux's thread pointer, which Darwin's code
/// may change) before entering it; elsewhere the function.
static void *generic_error_darwin_entry(void) {
#if defined(__powerpc__) && !defined(__powerpc64__)
    static void *entry;
    if (!entry) {
        // The loader's, which perry exports: RTLD_DEFAULT finds it.
        void *(*thread_stub)(void *) = (void *(*)(void *))dlsym(RTLD_DEFAULT, "perry_ppc_thread_stub");
        entry = thread_stub ? thread_stub((void *)perry_xml_generic_error_darwin) : (void *)perry_xml_generic_error_darwin;
    }
    return entry;
#else
    return (void *)perry_xml_generic_error_darwin;
#endif
}

/// The native handler for a Darwin one: its trampoline.
static xml_generic_error_func native_handler(void *handler) {
    if (!handler)
        return NULL;
    if (handler == generic_error_darwin_entry())
        return shown_native_handler;
    pthread_mutex_lock(&slots_lock);
    xml_generic_error_func result = NULL;
    for (int i = 0; i < HANDLER_SLOTS && !result; i++)
        if (darwin_handlers[i] == handler)
            result = slots[i];
    for (int i = 0; i < HANDLER_SLOTS && !result; i++)
        if (!darwin_handlers[i]) {
            darwin_handlers[i] = handler;
            result = slots[i];
        }
    pthread_mutex_unlock(&slots_lock);
    if (!result)
        fprintf(stderr, "perry: libxml2: no slot left for generic error handler %p; using the default\n", handler);
    return result;
}

/// The Darwin handler for a native one: the handler a trampoline forwards
/// to, or a Darwin-callable thunk into a native handler.
static void *darwin_handler(xml_generic_error_func handler) {
    if (!handler)
        return NULL;
    for (int i = 0; i < HANDLER_SLOTS; i++)
        if (slots[i] == handler)
            return darwin_handlers[i];
    shown_native_handler = handler;
    return generic_error_darwin_entry();
}

/// What perry_xml_generic_error_darwin runs: the message, formatted, to the
/// native handler it stands for.
INTERNAL void perry_xml_generic_error_v(void *ctx, const char *msg, va_list ap) {
    char *text = format_message(msg, ap);
    if (shown_native_handler)
        shown_native_handler(ctx, "%s", text ? text : "");
    free(text);
}

#if defined(__x86_64__) || defined(__i386__) || defined(__arm__) || \
    (defined(__powerpc__) && !defined(__powerpc64__))
// Darwin and Linux share the x86_64 and i386 variadic calling conventions.
// Darwin armv7 and Linux AAPCS also pass these word-sized arguments in
// r0-r3 and then on the stack. Only arm64 needs variadic assembly thunks.
// Darwin's ppc one takes its words in r3-r10 too, as Linux's does, but reads
// them from its caller's parameter area at 24(r1), and saves its lr at 8(r1),
// where Linux code keeps its own registers: so a Darwin handler is called
// from the loader's frame laid out as a Darwin caller's, which also keeps r2.
INTERNAL void perry_xml_call_darwin_variadic(void *function, void *ctx, const char *format, const char *argument) {
#if defined(__powerpc__)
    typedef uint32_t (*call_words)(void *, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
    static call_words call;
    if (!call)
        call = (call_words)dlsym(RTLD_DEFAULT, "perry_ppc_call_darwin_words");
    if (call) {
        call(function, (uint32_t)(uintptr_t)ctx, (uint32_t)(uintptr_t)format, (uint32_t)(uintptr_t)argument, 0, 0, 0, 0);
        return;
    }
#endif
    ((void (*)(void *, const char *, ...))function)(ctx, format, argument);
}

INTERNAL void perry_xml_generic_error_darwin(void *ctx, const char *msg, ...) {
    va_list ap;
    va_start(ap, msg);
    perry_xml_generic_error_v(ctx, msg, ap);
    va_end(ap);
}
#endif

void darwin_xmlSetGenericErrorFunc(void *ctx, void *handler) DARWIN_SYMBOL(xmlSetGenericErrorFunc);

void darwin_xmlSetGenericErrorFunc(void *ctx, void *handler) {
    xmlSetGenericErrorFunc(ctx, native_handler(handler));
}

void darwin_initGenericErrorDefaultFunc(void **handler) DARWIN_SYMBOL(initGenericErrorDefaultFunc);

void darwin_initGenericErrorDefaultFunc(void **handler) {
    xml_generic_error_func native = handler ? native_handler(*handler) : NULL;
    if (initGenericErrorDefaultFunc)
        initGenericErrorDefaultFunc(native ? &native : NULL);
    else
        xmlSetGenericErrorFunc(native ? NULL : stderr, native ? native : (xml_generic_error_func)fprintf);
}

/// The xmlGenericError macro reads the handler through this pointer and
/// calls it Darwin's way, so it points at the Darwin view of the thread's
/// handler. Assigning through it does not change libxml2's handler; use
/// xmlSetGenericErrorFunc.
void **darwin___xmlGenericError(void) DARWIN_SYMBOL(__xmlGenericError);

void **darwin___xmlGenericError(void) {
    static __thread void *view;
    view = darwin_handler(*__xmlGenericError());
    return &view;
}
