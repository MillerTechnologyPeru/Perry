// Process startup state, stack protector and dyld entry points.

#define _GNU_SOURCE
#include "PerrySystem.h"
#include "perry_interface.h"

#include <dirent.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <errno.h>
#include <limits.h>
#include <unistd.h>

// MARK: - Program variables

static int program_argc;
static char **program_argv;
static const char *program_executable_path;
static uint32_t program_platform;

char **darwin_environ DARWIN_SYMBOL(environ);
const char *darwin_progname DARWIN_SYMBOL(__progname);

// glibc defines _environ and __progname too, and this library's own uses
// of a default-visibility name bind to the first definition loaded:
// glibc's. These aliases are this library's variables.
extern char **local_environ __attribute__((alias("_environ"), visibility("hidden")));
extern const char *local_progname __attribute__((alias("___progname"), visibility("hidden")));

__attribute__((visibility("default")))
void perry_provider_startup(const perry_startup_info *info) {
    if (info->version < PERRY_STARTUP_INFO_VERSION)
        return;
    program_argc = info->argc;
    program_argv = info->argv;
    program_executable_path = info->executable_path;
    program_platform = info->main_platform;
    local_environ = info->envp;
    local_progname = info->progname;
    perry_system_lookup = info->lookup_symbol;
    perry_system_main_header = info->main_header;
    perry_system_load_library = info->version >= 3 ? info->load_library : NULL;
    perry_system_lookup_after = info->version >= 3 ? info->lookup_symbol_after : NULL;
}

void *(*perry_system_lookup)(const char *install_name, const char *name);
const void *perry_system_main_header;
bool (*perry_system_load_library)(const char *path);
void *(*perry_system_lookup_after)(const void *caller, const char *name);

uint32_t darwin_dyld_get_active_platform(void) DARWIN_SYMBOL(dyld_get_active_platform);
uint32_t darwin_dyld_get_active_platform(void) { return program_platform; }

int *darwin_NSGetArgc(void) DARWIN_SYMBOL(_NSGetArgc);
int *darwin_NSGetArgc(void) { return &program_argc; }

char ***darwin_NSGetArgv(void) DARWIN_SYMBOL(_NSGetArgv);
char ***darwin_NSGetArgv(void) { return &program_argv; }

// The loader's envp is a startup snapshot next to argv. libSystem's
// setenv, unsetenv and putenv use libc, which can replace the entire
// vector. Node workers enumerate this slot before looking up each key.
char ***darwin_NSGetEnviron(void) DARWIN_SYMBOL(_NSGetEnviron);
char ***darwin_NSGetEnviron(void) { return &environ; }

const char **darwin_NSGetProgname(void) DARWIN_SYMBOL(_NSGetProgname);
const char **darwin_NSGetProgname(void) { return &local_progname; }

int darwin_NSGetExecutablePath(char *buf, uint32_t *size) DARWIN_SYMBOL(_NSGetExecutablePath);
int darwin_NSGetExecutablePath(char *buf, uint32_t *size) {
    const char *path = program_executable_path ? program_executable_path : "";
    uint32_t needed = (uint32_t)strlen(path) + 1;
    if (*size < needed) {
        *size = needed;
        return -1;
    }
    memcpy(buf, path, needed);
    return 0;
}

/// libproc returns bytes, including for a size query. Only enumerate
/// processes visible in the caller's procfs namespace, never individual threads.
int darwin_proc_listpids(uint32_t type, uint32_t info, int *buffer, int size) DARWIN_SYMBOL(proc_listpids);
int darwin_proc_listpids(uint32_t type, uint32_t info, int *buffer, int size) {
    (void)info;
    if (type != 1 /* PROC_ALL_PIDS */ || size < 0) {
        errno = EINVAL;
        return 0;
    }
    DIR *directory = opendir("/proc");
    if (!directory) return 0;
    int count = 0;
    int capacity = (buffer ? size : INT_MAX) / (int)sizeof(int);
    struct dirent *entry;
    while (count < capacity && (entry = readdir(directory))) {
        if (entry->d_name[0] < '1' || entry->d_name[0] > '9') continue;
        char *end;
        long pid = strtol(entry->d_name, &end, 10);
        if (*end || pid <= 0 || pid > INT_MAX) continue;
        if (buffer) buffer[count] = (int)pid;
        count++;
    }
    closedir(directory);
    return count * (int)sizeof(int);
}

/// A process's executable: this one's the Darwin program it runs, as
/// _NSGetExecutablePath has it, another's its executable's link in /proc.
/// The path's length, or 0 with errno set.
int darwin_proc_pidpath(int pid, char *buffer, uint32_t size) DARWIN_SYMBOL(proc_pidpath);
int darwin_proc_pidpath(int pid, char *buffer, uint32_t size) {
    char path[PATH_MAX];
    if (pid == getpid() && program_executable_path) {
        snprintf(path, sizeof(path), "%s", program_executable_path);
    } else {
        char link[64];
        snprintf(link, sizeof(link), "/proc/%d/exe", pid);
        ssize_t length = readlink(link, path, sizeof(path) - 1);
        if (length < 0)
            return 0;
        path[length] = 0;
    }
    size_t length = strlen(path);
    if (!buffer || length + 1 > size) {
        errno = ENOMEM;
        return 0;
    }
    memcpy(buffer, path, length + 1);
    return (int)length;
}

/// A process's name, as libproc gives it: up to 32 characters
/// (2 × MAXCOMLEN) of its program's name, which for this one is the
/// Darwin program's, and for another its executable's (Sloth lists
/// processes by it), or the kernel's name for it where there's none to
/// read. The name's length, or 0.
int darwin_proc_name(int pid, char *buffer, uint32_t size) DARWIN_SYMBOL(proc_name);
int darwin_proc_name(int pid, char *buffer, uint32_t size) {
    if (!buffer || size == 0)
        return 0;
    char path[PATH_MAX];
    const char *name = NULL;
    if (darwin_proc_pidpath(pid, path, sizeof(path)) > 0) {
        const char *slash = strrchr(path, '/');
        name = slash ? slash + 1 : path;
    } else {
        char file[64];
        snprintf(file, sizeof(file), "/proc/%d/comm", pid);
        FILE *comm = fopen(file, "r");
        if (!comm)
            return 0;
        size_t length = fread(path, 1, sizeof(path) - 1, comm);
        fclose(comm);
        while (length > 0 && path[length - 1] == '\n')
            length--;
        path[length] = 0;
        name = path;
    }
    size_t length = strnlen(name, 32);
    if (length + 1 > size)
        length = size - 1;
    memmove(buffer, name, length);
    buffer[length] = 0;
    return (int)length;
}

// MARK: - Stack protector

uintptr_t darwin_stack_chk_guard DARWIN_SYMBOL(__stack_chk_guard);

__attribute__((constructor)) static void init_stack_guard(void) {
    uintptr_t value = 0;
    if (getrandom(&value, sizeof(value), 0) != sizeof(value))
        value = (uintptr_t)&value ^ 0x5a17c0de5a17c0deull;
    value &= ~(uintptr_t)0xff; // a zero byte stops string overflows from copying the canary
    darwin_stack_chk_guard = value;
}

_Noreturn void darwin_stack_chk_fail(void) DARWIN_SYMBOL(__stack_chk_fail);
_Noreturn void darwin_stack_chk_fail(void) {
    fputs("perry: stack buffer overflow detected\n", stderr);
    abort();
}

// MARK: - dyld

// Perry binds lazy pointers when the image loads, so the lazy binding
// helper should never run.
_Noreturn void darwin_dyld_stub_binder(void) __asm__("dyld_stub_binder") __attribute__((visibility("default"), used));
_Noreturn void darwin_dyld_stub_binder(void) {
    fputs("perry: dyld_stub_binder called; lazy binding is not supported\n", stderr);
    abort();
}

// MARK: - Unwinding

// The unwinder is the host's (libgcc's), which the loader describes Mach-O
// images' frames to: _Unwind_Resume, which cleanups end by calling, and the
// rest of its interface are its own, in thunks.S.

#if defined(__arm__)
// armv7's unwinder is the one below, so _Unwind_Resume, which only code
// built for the other one calls, has nothing to resume.
_Noreturn void darwin_unwind_resume(void *exception) DARWIN_SYMBOL(_Unwind_Resume);
_Noreturn void darwin_unwind_resume(void *exception) {
    fputs("perry: _Unwind_Resume called; armv7 unwinds with setjmp and longjmp\n", stderr);
    abort();
}

// MARK: - setjmp and longjmp unwinding

// Darwin's armv7 code unwinds with setjmp and longjmp: a function with
// cleanups or handlers registers a context when it starts and unregisters it
// when it returns, and stores in it the number of the call it is making.
// Raising an exception walks the registered contexts, most recent first,
// asking each one's personality routine (with its language-specific data) in
// two phases, as libunwind's Unwind-sjlj.c does: the search phase finds the
// context that handles the exception; the cleanup phase runs the cleanups of
// those before it and then that one's handler. Installing a context
// longjmps to its dispatch code with the personality's call site and
// parameters (the exception and the handler's selector) in it.
struct unwind_exception {
    uint64_t exception_class;
    void (*exception_cleanup)(int, struct unwind_exception *);
    uintptr_t private_1;        // a forced unwind's stop function: none here
    uintptr_t private_2;        // the context the search phase found
};

struct sjlj_function_context {
    struct sjlj_function_context *prev;
    uint32_t call_site;
    uintptr_t data[4];
    int (*personality)(int, int, uint64_t, struct unwind_exception *, struct sjlj_function_context *);
    uintptr_t lsda;
    void *jbuf[5];              // r7, the dispatch address, sp
};

enum {
    URC_FOREIGN_EXCEPTION_CAUGHT = 1, URC_FATAL_PHASE2_ERROR = 2, URC_FATAL_PHASE1_ERROR = 3,
    URC_END_OF_STACK = 5, URC_HANDLER_FOUND = 6, URC_INSTALL_CONTEXT = 7, URC_CONTINUE_UNWIND = 8,
};
enum { UA_SEARCH_PHASE = 1, UA_CLEANUP_PHASE = 2, UA_HANDLER_FRAME = 4 };

static __thread struct sjlj_function_context *sjlj_top;

// Restores r7 and sp from the context's buffer and jumps to its dispatch
// code (thunks_arm.S).
_Noreturn void perry_sjlj_longjmp(void **jbuf);

void darwin_sjlj_register(struct sjlj_function_context *context) DARWIN_SYMBOL(_Unwind_SjLj_Register);
void darwin_sjlj_register(struct sjlj_function_context *context) {
    context->prev = sjlj_top;
    sjlj_top = context;
}

void darwin_sjlj_unregister(struct sjlj_function_context *context) DARWIN_SYMBOL(_Unwind_SjLj_Unregister);
void darwin_sjlj_unregister(struct sjlj_function_context *context) {
    sjlj_top = context->prev;
}

static int unwind_phase2(struct unwind_exception *exception) {
    for (struct sjlj_function_context *context = sjlj_top; context; context = context->prev) {
        if (!context->personality)
            continue;
        int handler = context == (struct sjlj_function_context *)exception->private_2;
        int result = context->personality(1, UA_CLEANUP_PHASE | (handler ? UA_HANDLER_FRAME : 0),
                                          exception->exception_class, exception, context);
        if (result == URC_INSTALL_CONTEXT) {
            sjlj_top = context;
            perry_sjlj_longjmp(context->jbuf);
        }
        if (result != URC_CONTINUE_UNWIND || handler)
            return URC_FATAL_PHASE2_ERROR;
    }
    return URC_FATAL_PHASE2_ERROR;
}

// Returns only when no context handles the exception (or a personality
// fails): the thrower then reports it as uncaught.
int darwin_sjlj_raise(struct unwind_exception *exception) DARWIN_SYMBOL(_Unwind_SjLj_RaiseException);
int darwin_sjlj_raise(struct unwind_exception *exception) {
    exception->private_1 = 0;
    exception->private_2 = 0;
    for (struct sjlj_function_context *context = sjlj_top; context; context = context->prev) {
        if (!context->personality)
            continue;
        int result = context->personality(1, UA_SEARCH_PHASE, exception->exception_class, exception, context);
        if (result == URC_HANDLER_FOUND) {
            exception->private_2 = (uintptr_t)context;
            return unwind_phase2(exception);
        }
        if (result != URC_CONTINUE_UNWIND)
            return URC_FATAL_PHASE1_ERROR;
    }
    return URC_END_OF_STACK;
}

// A cleanup's end: the cleanup phase continues past its context.
_Noreturn void darwin_sjlj_resume(struct unwind_exception *exception) DARWIN_SYMBOL(_Unwind_SjLj_Resume);
_Noreturn void darwin_sjlj_resume(struct unwind_exception *exception) {
    unwind_phase2(exception);
    fputs("perry: _Unwind_SjLj_Resume could not continue unwinding\n", stderr);
    abort();
}

int darwin_sjlj_resume_or_rethrow(struct unwind_exception *exception) DARWIN_SYMBOL(_Unwind_SjLj_Resume_or_Rethrow);
int darwin_sjlj_resume_or_rethrow(struct unwind_exception *exception) {
    return darwin_sjlj_raise(exception);
}

void darwin_unwind_delete_exception(struct unwind_exception *exception) DARWIN_SYMBOL(_Unwind_DeleteException);
void darwin_unwind_delete_exception(struct unwind_exception *exception) {
    if (exception->exception_cleanup)
        exception->exception_cleanup(URC_FOREIGN_EXCEPTION_CAUGHT, exception);
}

// What a personality routine reads and sets in a context. Its instruction
// pointer is the call site's number plus one.
uintptr_t darwin_unwind_get_lsda(struct sjlj_function_context *context) DARWIN_SYMBOL(_Unwind_GetLanguageSpecificData);
uintptr_t darwin_unwind_get_lsda(struct sjlj_function_context *context) { return context->lsda; }

uintptr_t darwin_unwind_get_ip(struct sjlj_function_context *context) DARWIN_SYMBOL(_Unwind_GetIP);
uintptr_t darwin_unwind_get_ip(struct sjlj_function_context *context) { return context->call_site + 1; }

uintptr_t darwin_unwind_get_ip_info(struct sjlj_function_context *context, int *before) DARWIN_SYMBOL(_Unwind_GetIPInfo);
uintptr_t darwin_unwind_get_ip_info(struct sjlj_function_context *context, int *before) {
    *before = 0;
    return context->call_site + 1;
}

void darwin_unwind_set_ip(struct sjlj_function_context *context, uintptr_t value) DARWIN_SYMBOL(_Unwind_SetIP);
void darwin_unwind_set_ip(struct sjlj_function_context *context, uintptr_t value) { context->call_site = (uint32_t)(value - 1); }

uintptr_t darwin_unwind_get_gr(struct sjlj_function_context *context, int index) DARWIN_SYMBOL(_Unwind_GetGR);
uintptr_t darwin_unwind_get_gr(struct sjlj_function_context *context, int index) { return context->data[index & 3]; }

void darwin_unwind_set_gr(struct sjlj_function_context *context, int index, uintptr_t value) DARWIN_SYMBOL(_Unwind_SetGR);
void darwin_unwind_set_gr(struct sjlj_function_context *context, int index, uintptr_t value) { context->data[index & 3] = value; }

uintptr_t darwin_unwind_get_region_start(struct sjlj_function_context *context) DARWIN_SYMBOL(_Unwind_GetRegionStart);
uintptr_t darwin_unwind_get_region_start(struct sjlj_function_context *context) { (void)context; return 0; }

uintptr_t darwin_unwind_get_cfa(struct sjlj_function_context *context) DARWIN_SYMBOL(_Unwind_GetCFA);
uintptr_t darwin_unwind_get_cfa(struct sjlj_function_context *context) { return (uintptr_t)context->jbuf[2]; }
#endif
