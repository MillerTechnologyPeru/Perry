// Assertions, signals, sysctl, interface addresses and memory helpers that
// Darwin's libSystem has and glibc lacks or defines differently. Signal
// handlers get Darwin's signal frames.

#define _GNU_SOURCE
#include "PerrySystem.h"
#include "PerryContext.h"

#if defined(__x86_64__) || defined(__i386__)
#include <cpuid.h>
#endif
#include <errno.h>
#include <math.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/auxv.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>

// MARK: - Assertions

// assert() on Darwin calls __assert_rtn(function, file, line, expression).
_Noreturn void darwin_assert_rtn(const char *function, const char *file, int line, const char *expression)
    DARWIN_SYMBOL(__assert_rtn);
_Noreturn void darwin_assert_rtn(const char *function, const char *file, int line, const char *expression) {
    fflush(stdout);
    if (function)
        fprintf(stderr, "Assertion failed: (%s), function %s, file %s, line %d.\n", expression, function, file, line);
    else
        fprintf(stderr, "Assertion failed: (%s), file %s, line %d.\n", expression, file, line);
    abort();
}

// MARK: - Memory

void *darwin_realloc(void *ptr, size_t size) DARWIN_SYMBOL(realloc);

// realloc that frees the block when it cannot grow it.
void *darwin_reallocf(void *pointer, size_t size) DARWIN_SYMBOL(reallocf);
void *darwin_reallocf(void *pointer, size_t size) {
    void *resized = darwin_realloc(pointer, size);
    if (!resized && size)
        free(pointer);
    return resized;
}

// Fills `length` bytes with a repeated 16-byte pattern; a partial copy of it at the end.
void darwin_memset_pattern16(void *bytes, const void *pattern, size_t length) DARWIN_SYMBOL(memset_pattern16);
void darwin_memset_pattern16(void *bytes, const void *pattern, size_t length) {
    uint8_t *out = bytes;
    while (length >= 16) {
        memcpy(out, pattern, 16);
        out += 16;
        length -= 16;
    }
    memcpy(out, pattern, length);
}

// C11's memset that the compiler may not drop: sets min(count, size)
// bytes, and fails when count exceeds the destination.
int darwin_memset_s(void *bytes, size_t size, int value, size_t count) DARWIN_SYMBOL(memset_s);
int darwin_memset_s(void *bytes, size_t size, int value, size_t count) {
    if (!bytes)
        return EINVAL;
    volatile uint8_t *out = bytes;
    for (size_t i = 0; i < (count < size ? count : size); i++)
        out[i] = (uint8_t)value;
    return count > size ? 84 /* Darwin EOVERFLOW */ : 0;
}

void darwin_memset_pattern8(void *bytes, const void *pattern, size_t length) DARWIN_SYMBOL(memset_pattern8);
void darwin_memset_pattern8(void *bytes, const void *pattern, size_t length) {
    uint8_t *out = bytes;
    while (length >= 8) {
        memcpy(out, pattern, 8);
        out += 8;
        length -= 8;
    }
    memcpy(out, pattern, length);
}

void darwin_memset_pattern4(void *bytes, const void *pattern, size_t length) DARWIN_SYMBOL(memset_pattern4);
void darwin_memset_pattern4(void *bytes, const void *pattern, size_t length) {
    uint8_t *out = bytes;
    while (length >= 4) {
        memcpy(out, pattern, 4);
        out += 4;
        length -= 4;
    }
    memcpy(out, pattern, length);
}

// MARK: - Floating point

// fpclassify's out-of-line forms, in Darwin's numbering: FP_NAN 1,
// FP_INFINITE 2, FP_ZERO 3, FP_NORMAL 4, FP_SUBNORMAL 5.
static int darwin_fp_class(int linux_class) {
    switch (linux_class) {
    case FP_NAN: return 1;
    case FP_INFINITE: return 2;
    case FP_ZERO: return 3;
    case FP_SUBNORMAL: return 5;
    default: return 4;
    }
}

DARWIN_FLOAT_ABI int darwin_fpclassifyd(double x) DARWIN_SYMBOL(__fpclassifyd);
int darwin_fpclassifyd(double x) { return darwin_fp_class(fpclassify(x)); }

DARWIN_FLOAT_ABI int darwin_fpclassifyf(float x) DARWIN_SYMBOL(__fpclassifyf);
int darwin_fpclassifyf(float x) { return darwin_fp_class(fpclassify(x)); }

// math_errhandling in Apple's math.h: MATH_ERREXCEPT, as libm reports
// errors by raising floating-point exceptions and not by setting errno.
int darwin_math_errhandling(void) DARWIN_SYMBOL(__math_errhandling);
int darwin_math_errhandling(void) { return 2; }

// MARK: - Credentials

// Whether the process runs with privileges it was not started with.
int darwin_issetugid(void) DARWIN_SYMBOL(issetugid);
int darwin_issetugid(void) { return getauxval(AT_SECURE) != 0; }

// csops(pid, ops, buffer, size), the code signing status Darwin keeps for a
// process, which Swift's runtime reads at startup. CS_OPS_STATUS (0)
// reports a valid signature that allows debugging (CS_VALID |
// CS_GET_TASK_ALLOW), as for an app built for development; other
// operations fail.
int darwin_csops(int pid, unsigned int ops, void *buffer, size_t size) DARWIN_SYMBOL(csops);
int darwin_csops(int pid, unsigned int ops, void *buffer, size_t size) {
    (void)pid;
    if (ops == 0 && buffer && size >= sizeof(uint32_t)) {
        memset(buffer, 0, size);
        *(uint32_t *)buffer = 0x1 | 0x4;
        return 0;
    }
    errno = EINVAL;
    return -1;
}

// csr_get_active_config(&config): which of System Integrity Protection's
// restrictions are lifted, as CSR_ALLOW_* bits. The answer is a Mac's as it
// ships, with SIP on and none lifted, so programs see the system as they
// would on a Mac.
int darwin_csr_get_active_config(uint32_t *config) DARWIN_SYMBOL(csr_get_active_config);
int darwin_csr_get_active_config(uint32_t *config) {
    if (!config) {
        errno = EINVAL;
        return -1;
    }
    *config = 0;
    return 0;
}

// pthread_getugid_np: the user and group a thread took on for itself with
// pthread_setugid_np, which no thread can here (Linux's credentials are
// the process's as glibc keeps them): ESRCH, as Darwin's system call says
// for a thread without its own.
int darwin_pthread_getugid_np(uid_t *uid, gid_t *gid) DARWIN_SYMBOL(pthread_getugid_np);
int darwin_pthread_getugid_np(uid_t *uid, gid_t *gid) {
    (void)uid, (void)gid;
    errno = ESRCH;
    return -1;
}

pid_t darwin_getpgid(pid_t pid) DARWIN_SYMBOL(getpgid);
pid_t darwin_getpgid(pid_t pid) { return getpgid(pid); }

// MARK: - Interval timers

// The timer selectors agree, but Darwin stores microseconds in 32 bits
// even on LP64. Ignore padding on input and clear it on output.
struct darwin_itimerval {
    struct {
        long seconds;
        int32_t microseconds;
    } interval, value;
};

static void export_timer(struct darwin_itimerval *out, const struct itimerval *timer) {
    memset(out, 0, sizeof(*out));
    out->interval.seconds = timer->it_interval.tv_sec;
    out->interval.microseconds = (int32_t)timer->it_interval.tv_usec;
    out->value.seconds = timer->it_value.tv_sec;
    out->value.microseconds = (int32_t)timer->it_value.tv_usec;
}

int darwin_getitimer(int which, struct darwin_itimerval *out) DARWIN_SYMBOL(getitimer);
int darwin_getitimer(int which, struct darwin_itimerval *out) {
    if (!out) { errno = EFAULT; return -1; }
    struct itimerval timer;
    if (getitimer(which, &timer) < 0) return -1;
    export_timer(out, &timer);
    return 0;
}

int darwin_setitimer(int which, const struct darwin_itimerval *in, struct darwin_itimerval *old)
    DARWIN_SYMBOL(setitimer);
int darwin_setitimer(int which, const struct darwin_itimerval *in, struct darwin_itimerval *old) {
    if (!in) { errno = EFAULT; return -1; }
    struct itimerval timer = {
        .it_interval = { .tv_sec = in->interval.seconds, .tv_usec = in->interval.microseconds },
        .it_value = { .tv_sec = in->value.seconds, .tv_usec = in->value.microseconds },
    };
    struct itimerval previous;
    if (setitimer(which, &timer, old ? &previous : NULL) < 0) return -1;
    if (old) export_timer(old, &previous);
    return 0;
}

// MARK: - Signals

typedef struct darwin_sigaction {
    void *handler;
    uint32_t mask;
    int flags;
} darwin_sigaction;

enum {
    DARWIN_SA_ONSTACK = 0x1, DARWIN_SA_RESTART = 0x2, DARWIN_SA_RESETHAND = 0x4, DARWIN_SA_NODEFER = 0x10,
    DARWIN_SA_SIGINFO = 0x40,
};

// Darwin's signal frame: siginfo_t, ucontext_t and the machine context it
// points to (PerryContext.h's states, for arm64 or armv7).
// (Fields named without si_, which glibc defines as macros.)
typedef struct {
    int signo, error, code;
    pid_t pid;
    uid_t uid;
    int status;
    void *address;
    void *value;
    long band;
    unsigned long pad[7];
} darwin_siginfo;

// waitid uses Darwin's own option bits and siginfo layout. The CLD_
// codes match Linux, but the status is a signal number unless the child
// exited normally. WNOWAIT lets a caller inspect it before reaping.
int darwin_waitid(int type, id_t id, darwin_siginfo *result, int options) DARWIN_SYMBOL(waitid);
int darwin_waitid(int type, id_t id, darwin_siginfo *result, int options) {
    if (!result) { errno = EFAULT; return -1; }
    if (type < 0 || type > 2 || (options & ~0x3d)) { errno = EINVAL; return -1; }
    int flags = 0;
    if (options & 0x01) flags |= WNOHANG;
    if (options & 0x04) flags |= WEXITED;
    if (options & 0x08) flags |= WSTOPPED;
    if (options & 0x10) flags |= WCONTINUED;
    if (options & 0x20) flags |= WNOWAIT;
    siginfo_t info = {0};
    if (waitid(type == 0 ? P_ALL : type == 1 ? P_PID : P_PGID, id, &info, flags) < 0) return -1;
    memset(result, 0, sizeof *result);
    if (!info.si_pid) return 0;
    result->signo = 20; // Darwin SIGCHLD
    result->code = info.si_code;
    result->pid = info.si_pid;
    result->uid = info.si_uid;
    result->status = info.si_status;
    if (info.si_code != CLD_EXITED) {
        for (int signal = 1; signal <= 31; signal++) {
            if (perry_signal_to_linux(signal) == info.si_status) {
                result->status = signal;
                break;
            }
        }
    }
    return 0;
}

typedef struct {
    darwin_exception_state es;
    darwin_thread_state ss;
    darwin_float_state fs;
} darwin_mcontext;

typedef struct {
    int uc_onstack;
    uint32_t uc_sigmask;
    struct { void *ss_sp; size_t ss_size; int ss_flags; } uc_stack;
    void *uc_link;
    size_t uc_mcsize;
    darwin_mcontext *uc_mcontext;
} darwin_ucontext;

// The apps' handlers, by Linux signal number.
static darwin_sigaction handlers[65];

// Calls the app's handler with Darwin's signal frame, made from Linux's,
// then copies back the registers it changed: runtimes such as Mono turn
// a fault into an exception by sending the thread elsewhere.
static void deliver(int linux_signal, siginfo_t *info, void *raw_context) {
    darwin_sigaction action = handlers[linux_signal];
    int darwin_signal = 0;
    for (int candidate = 1; candidate <= 31; candidate++)
        if (perry_signal_to_linux(candidate) == linux_signal)
            darwin_signal = candidate;
    if (!(action.flags & DARWIN_SA_SIGINFO)) {
        PERRY_DARWIN_FUNCTION((void (*)(int))action.handler)(darwin_signal);
        return;
    }
    ucontext_t *context = raw_context;
    darwin_siginfo darwin_info;
    memset(&darwin_info, 0, sizeof(darwin_info));
    darwin_info.signo = darwin_signal;
    darwin_info.error = info->si_errno;
    darwin_info.code = info->si_code;
    darwin_info.pid = info->si_pid;
    darwin_info.uid = info->si_uid;
    darwin_info.address = info->si_addr;
    darwin_mcontext darwin_machine;
    memset(&darwin_machine, 0, sizeof(darwin_machine));
    perry_context_get_exception(context, &darwin_machine.es);
    perry_context_get_thread(context, &darwin_machine.ss);
    perry_context_get_float(context, &darwin_machine.fs);
    darwin_ucontext darwin_context;
    memset(&darwin_context, 0, sizeof(darwin_context));
    darwin_context.uc_mcsize = sizeof(darwin_machine);
    darwin_context.uc_mcontext = &darwin_machine;
    PERRY_DARWIN_FUNCTION((void (*)(int, darwin_siginfo *, darwin_ucontext *))action.handler)(darwin_signal, &darwin_info,
                                                                                              &darwin_context);
    perry_context_set_thread(context, &darwin_machine.ss);
    perry_context_set_float(context, &darwin_machine.fs);
}

// MARK: - Instructions the core lacks

#if defined(__aarch64__) || defined(__arm__)
// Perry owns SIGILL: an instruction Apple silicon has and this core lacks
// is rewritten the first time it runs (isa.c), and runs again, and on armv7
// SWP and SWPB are done in the handler; every other
// SIGILL goes to the app's handler, or to the handler before Perry's (the
// crash reporter), or the default.
int perry_isa_rewrite(void *context);

static struct sigaction previous_illegal;
static int illegal_kept;

static void illegal_instruction(int linux_signal, siginfo_t *info, void *raw_context) {
    // PERRY_ISA_TRACE names each instruction rewritten.
    if (getenv("PERRY_ISA_TRACE")) {
#if defined(__aarch64__)
        uintptr_t pc = (uintptr_t)((ucontext_t *)raw_context)->uc_mcontext.pc;
#else
        uintptr_t pc = (uintptr_t)((ucontext_t *)raw_context)->uc_mcontext.arm_pc;
#endif
        char line[160];
        int n = snprintf(line, sizeof(line), "perry: SIGILL at %p: %08x\n", (void *)pc, *(const uint32_t *)pc);
        write(2, line, (size_t)n);
    }
    if (perry_isa_rewrite(raw_context))
        return;
    void *app = handlers[SIGILL].handler;
    if (!illegal_kept && app && app != (void *)SIG_DFL && app != (void *)SIG_IGN) {
        deliver(linux_signal, info, raw_context);
        return;
    }
    if (app == (void *)SIG_IGN && !illegal_kept)
        return;
    if (previous_illegal.sa_flags & SA_SIGINFO) {
        previous_illegal.sa_sigaction(linux_signal, info, raw_context);
        return;
    }
    if (previous_illegal.sa_handler != SIG_DFL && previous_illegal.sa_handler != SIG_IGN) {
        previous_illegal.sa_handler(linux_signal);
        return;
    }
    // The default: the instruction runs again, and the process ends.
    signal(SIGILL, SIG_DFL);
}

__attribute__((constructor)) static void own_illegal_instruction(void) {
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = illegal_instruction;
    action.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;
    sigemptyset(&action.sa_mask);
    sigaction(SIGILL, &action, &previous_illegal);
}
#endif

// MARK: - The thread pointer

#if defined(__x86_64__)
// Perry owns SIGSEGV: a thread's first read through %gs gives it Darwin's
// thread slots (pthread.c), and the instruction runs again; every other
// fault goes to the app's handler, or to the handler behind Perry's (the
// crash reporter's, given by perry_signal_chain), or the default.
int perry_thread_pointer_fault(void *context, void *address);

static struct sigaction previous_fault;
static int fault_kept;

static void segmentation_fault(int linux_signal, siginfo_t *info, void *raw_context) {
    if (perry_thread_pointer_fault(raw_context, info->si_addr))
        return;
    void *app = handlers[SIGSEGV].handler;
    if (!fault_kept && app && app != (void *)SIG_DFL && app != (void *)SIG_IGN) {
        deliver(linux_signal, info, raw_context);
        return;
    }
    if (previous_fault.sa_flags & SA_SIGINFO) {
        previous_fault.sa_sigaction(linux_signal, info, raw_context);
        return;
    }
    if (previous_fault.sa_handler != SIG_DFL && previous_fault.sa_handler != SIG_IGN) {
        previous_fault.sa_handler(linux_signal);
        return;
    }
    // The default: the instruction runs again, and the process ends.
    signal(SIGSEGV, SIG_DFL);
}

__attribute__((constructor)) static void own_segmentation_fault(void) {
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = segmentation_fault;
    action.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;
    sigemptyset(&action.sa_mask);
    sigaction(SIGSEGV, &action, &previous_fault);
}
#endif

// The crash reporter, installed after libSystem is loaded, hands its
// handler here for a signal Perry owns, to be the one that signal falls
// back to. Whether Perry's handler is still the signal's.
__attribute__((visibility("default"))) int perry_signal_chain(int linux_signal, const struct sigaction *action);
__attribute__((visibility("default"))) int perry_signal_chain(int linux_signal, const struct sigaction *action) {
    struct sigaction current;
    if (sigaction(linux_signal, NULL, &current) != 0 || !(current.sa_flags & SA_SIGINFO))
        return 0;
#if defined(__x86_64__)
    if (linux_signal == SIGSEGV && current.sa_sigaction == segmentation_fault) {
        previous_fault = *action;
        return 1;
    }
#endif
    (void)action;
    return 0;
}

// The handlers for SIGEMT (7) and SIGINFO (29), which Linux has no signal
// for. Nothing raises them there, so a handler is recorded and never called:
// xz sets one for SIGINFO, to report its progress, and stops if that fails.
static darwin_sigaction unmapped_handlers[32];

// An app's handler is installed behind a translation of the signal frame.
int darwin_sigaction_function(int signal, const darwin_sigaction *action, darwin_sigaction *previous) DARWIN_SYMBOL(sigaction);
int darwin_sigaction_function(int signal, const darwin_sigaction *action, darwin_sigaction *previous) {
    int linux_signal = perry_signal_to_linux(signal);
    if (linux_signal < 0 && (signal == 7 || signal == 29)) {
        if (previous)
            *previous = unmapped_handlers[signal];
        if (action)
            unmapped_handlers[signal] = *action;
        return 0;
    }
    if (linux_signal <= 0) {
        errno = EINVAL;
        return -1;
    }
    if (previous)
        *previous = handlers[linux_signal];
    if (!action)
        return 0;
    // PERRY_KEEP_CRASH_HANDLERS keeps the crash signals' handlers Perry
    // started with, so a crash reporter in the app does not hide where a
    // crash happened: the app's handler is recorded but not installed. Its
    // value may name the signals kept (segv,bus,ill,abrt,trap,fpe), leaving
    // the others to the app, as OpenSSL needs SIGILL to probe the CPU;
    // otherwise all of them are kept.
    static int kept = -1;
    if (kept < 0) {
        kept = 0;
        const char *setting = getenv("PERRY_KEEP_CRASH_HANDLERS");
        if (setting) {
            static const struct { const char *name; int signal; } names[] = {
                { "segv", SIGSEGV }, { "bus", SIGBUS }, { "ill", SIGILL }, { "abrt", SIGABRT }, { "trap", SIGTRAP }, { "fpe", SIGFPE },
            };
            for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++)
                if (strstr(setting, names[i].name))
                    kept |= 1 << names[i].signal;
            if (!kept)
                for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++)
                    kept |= 1 << names[i].signal;
        }
    }
    if (kept & (1 << linux_signal)) {
        handlers[linux_signal] = *action;
#if defined(__aarch64__)
        if (linux_signal == SIGILL)
            illegal_kept = 1;
#endif
#if defined(__x86_64__)
        if (linux_signal == SIGSEGV)
            fault_kept = 1;
#endif
        return 0;
    }
#if defined(__aarch64__)
    // Perry's SIGILL handler stays, and calls the app's.
    if (linux_signal == SIGILL) {
        handlers[linux_signal] = *action;
        return 0;
    }
#endif
#if defined(__x86_64__)
    // Perry's SIGSEGV handler stays, and calls the app's.
    if (linux_signal == SIGSEGV) {
        handlers[linux_signal] = *action;
        return 0;
    }
#endif
    struct sigaction linux_action;
    memset(&linux_action, 0, sizeof(linux_action));
    for (int darwin = 1; darwin <= 31; darwin++)
        if (action->mask & (1u << (darwin - 1)) && perry_signal_to_linux(darwin) > 0)
            sigaddset(&linux_action.sa_mask, perry_signal_to_linux(darwin));
    if (action->handler == (void *)SIG_IGN || action->handler == (void *)SIG_DFL) {
        linux_action.sa_handler = (void (*)(int))action->handler;
    } else {
        linux_action.sa_sigaction = PERRY_SIGNAL_ENTRY(deliver);
        linux_action.sa_flags = SA_SIGINFO;
    }
    if (action->flags & DARWIN_SA_ONSTACK) linux_action.sa_flags |= SA_ONSTACK;
    if (action->flags & DARWIN_SA_RESTART) linux_action.sa_flags |= SA_RESTART;
    if (action->flags & DARWIN_SA_NODEFER) linux_action.sa_flags |= SA_NODEFER;
    if (action->flags & DARWIN_SA_RESETHAND) linux_action.sa_flags |= SA_RESETHAND;
    handlers[linux_signal] = *action;
    return sigaction(linux_signal, &linux_action, NULL);
}

// MARK: - sysctl

static int sysctl_value(void *old, size_t *old_length, const void *value, size_t length) {
    if (!old_length) {
        errno = EINVAL;
        return -1;
    }
    if (old) {
        if (*old_length < length) {
            *old_length = length;
            errno = ENOMEM;
            return -1;
        }
        memcpy(old, value, length);
    }
    *old_length = length;
    return 0;
}

static int sysctl_string(void *old, size_t *old_length, const char *value) {
    return sysctl_value(old, old_length, value, strlen(value) + 1);
}

// A program built for Mac OS X 10.4 to 10.6 (its LC_VERSION_MIN_MACOSX's SDK)
// sees that system: its Darwin release and build, which kern.osrelease and
// kern.osversion give (10.6.8 is Darwin 10.8.0, build 10K549), as Xcode 3's
// compilers find the system's version from them. NULL for other programs.
typedef struct { int major, minor; const char *release, *build; } perry_legacy_release;

static const perry_legacy_release *legacy_release(void) {
    static const perry_legacy_release releases[] = {
        { 10, 4, "8.11.1", "8S2167" },
        { 10, 5, "9.8.0", "9L31a" },
        { 10, 6, "10.8.0", "10K549" },
    };
    const uint8_t *header = perry_system_main_header;
    if (!header) return NULL;
    uint32_t count = *(const uint32_t *)(header + 16);
    const uint8_t *command = header + (*(const uint32_t *)header == 0xfeedface ? 28 : 32);
    for (uint32_t i = 0; i < count; i++) {
        uint32_t cmd = *(const uint32_t *)command, size = *(const uint32_t *)(command + 4);
        // LC_VERSION_MIN_MACOSX: the least system (xxxx.yy.zz in nibbles),
        // then the SDK, which is 0 for the oldest binaries.
        if (cmd == 0x24) {
            uint32_t sdk = *(const uint32_t *)(command + 12);
            if (!sdk) sdk = *(const uint32_t *)(command + 8);
            int major = (int)(sdk >> 16), minor = (int)((sdk >> 8) & 0xff);
            for (size_t index = 0; index < sizeof releases / sizeof *releases; index++)
                if (releases[index].major == major && releases[index].minor == minor) return &releases[index];
            return NULL;
        }
        // Any other platform's version: not a legacy program.
        if (cmd == 0x25 || cmd == 0x2f || cmd == 0x30 || cmd == 0x32) return NULL;
        if (size == 0) break;
        command += size;
    }
#if defined(__x86_64__) || defined(__i386__)
    // No version at all: Mac OS X 10.5, as NSProcessInfo takes it to be.
    return &releases[1];
#else
    return NULL;
#endif
}

// A macOS program's system, from its LC_BUILD_VERSION: the Darwin release
// of the macOS its SDK is (macOS 26 is Darwin 25, macOS 11 to 15 Darwin
// 20 to 24) and an Apple-silicon Mac, as apps that check the OS read it
// from kern.osrelease. Zero for other programs.
perry_macos_release perry_system_macos_release(void) {
#if defined(__arm__)
    // armv7 runs only iOS programs.
    return (perry_macos_release){ 0, 0 };
#else
    const uint8_t *header = perry_system_main_header;
    if (!header) return (perry_macos_release){ 0, 0 };
    uint32_t count = *(const uint32_t *)(header + 16);
    // The load commands follow the header: 32 bytes, or 28 in a 32-bit image
    // (MH_MAGIC), which has no reserved word.
    const uint8_t *command = header + (*(const uint32_t *)header == 0xfeedface ? 28 : 32);
    for (uint32_t i = 0; i < count; i++) {
        uint32_t cmd = *(const uint32_t *)command, size = *(const uint32_t *)(command + 4);
        // LC_BUILD_VERSION: platform, minos, sdk (xxxx.yy.zz in nibbles).
        if (cmd == 0x32 && *(const uint32_t *)(command + 8) == 1) {   // PLATFORM_MACOS
            uint32_t sdk = *(const uint32_t *)(command + 16);
            int major = (int)(sdk >> 16), minor = (int)((sdk >> 8) & 0xff);
            return (perry_macos_release){ major >= 26 ? major - 1 : major + 9, minor };
        }
        if (size == 0) break;
        command += size;
    }
    return (perry_macos_release){ 0, 0 };
#endif
}

// The names apps read to identify the device: an iPhone 14 running iOS 15,
// as UIDevice reports, or for a macOS program an Apple-silicon Mac running
// the macOS of its SDK; with this machine's processors and memory.
int darwin_sysctlbyname(const char *name, void *old, size_t *old_length, const void *new_value, size_t new_length)
    DARWIN_SYMBOL(sysctlbyname);
int darwin_sysctlbyname(const char *name, void *old, size_t *old_length, const void *new_value, size_t new_length) {
    (void)new_value;
    (void)new_length;
    if (!name) {
        errno = EINVAL;
        return -1;
    }
    perry_macos_release mac = perry_system_macos_release();
    // Match host_info's Mach CPU identifiers, as crash reporters expect.
    if (strcmp(name, "hw.cputype") == 0 || strcmp(name, "hw.cpusubtype") == 0) {
        int32_t value = strcmp(name, "hw.cputype") == 0 ? PERRY_CPU_TYPE : PERRY_CPU_SUBTYPE;
        return sysctl_value(old, old_length, &value, sizeof(value));
    }
#if defined(__x86_64__) || defined(__i386__)
    // Darwin exposes the x86 vendor ID and processor brand through sysctl.
    if (strcmp(name, "machdep.cpu.features") == 0) {
        // CPUID leaf 1, EDX followed by ECX, with Darwin's feature names.
        // Dart queries this string for instruction set support during startup.
        static const char names[64][10] = {
            "FPU", "VME", "DE", "PSE", "TSC", "MSR", "PAE", "MCE",
            "CX8", "APIC", "", "SEP", "MTRR", "PGE", "MCA", "CMOV",
            "PAT", "PSE36", "PSN", "CLFSH", "", "DS", "ACPI", "MMX",
            "FXSR", "SSE", "SSE2", "SS", "HTT", "TM", "", "PBE",
            "SSE3", "PCLMULQDQ", "DTES64", "MON", "DSCPL", "VMX", "SMX", "EST",
            "TM2", "SSSE3", "CID", "", "FMA", "CX16", "TPR", "PDCM",
            "", "PCID", "", "SSE4.1", "SSE4.2", "x2APIC", "MOVBE", "POPCNT",
            "TSCTMR", "AES", "XSAVE", "OSXSAVE", "AVX1.0", "F16C", "RDRAND", "VMM"
        };
        unsigned int eax, ebx, ecx, edx;
        if (!__get_cpuid(1, &eax, &ebx, &ecx, &edx)) {
            errno = ENOENT;
            return -1;
        }
        uint64_t bits = ((uint64_t)ecx << 32) | edx;
        char text[sizeof(names)] = {0};
        size_t length = 0;
        for (unsigned int bit = 0; bit < 64; bit++) {
            if (!(bits & (UINT64_C(1) << bit)) || !names[bit][0]) continue;
            if (length) text[length++] = ' ';
            size_t count = strlen(names[bit]);
            memcpy(text + length, names[bit], count);
            length += count;
        }
        return sysctl_string(old, old_length, text);
    }
    if (strcmp(name, "machdep.cpu.vendor") == 0) {
        unsigned int max_leaf, vendor[3];
        __cpuid(0, max_leaf, vendor[0], vendor[2], vendor[1]);
        (void)max_leaf;
        char text[13] = {0};
        memcpy(text, vendor, sizeof vendor);
        return sysctl_string(old, old_length, text);
    }
    if (strcmp(name, "machdep.cpu.brand_string") == 0 && __get_cpuid_max(0x80000000, NULL) >= 0x80000004) {
        char brand[49] = {0};
        for (unsigned int i = 0; i < 3; i++) {
            unsigned int words[4];
            __cpuid(0x80000002 + i, words[0], words[1], words[2], words[3]);
            memcpy(brand + i * sizeof words, words, sizeof words);
        }
        size_t length = strlen(brand);
        while (length && brand[length - 1] == ' ') brand[--length] = 0;
        return sysctl_string(old, old_length, brand + strspn(brand, " "));
    }
#endif
    if (strcmp(name, "hw.machine") == 0) {
        const char *model = getenv("PERRY_DEVICE_MODEL");
        return sysctl_string(old, old_length, mac.darwin ? "arm64" : model && *model ? model : PERRY_HW_MACHINE);
    }
    if (strcmp(name, "hw.model") == 0)
        return sysctl_string(old, old_length, mac.darwin ? "Mac14,2" : PERRY_HW_MODEL);
    if (strcmp(name, "kern.ostype") == 0)
        return sysctl_string(old, old_length, "Darwin");
    const perry_legacy_release *legacy = legacy_release();
    if (strcmp(name, "kern.osrelease") == 0) {
        if (legacy) return sysctl_string(old, old_length, legacy->release);
        if (!mac.darwin) return sysctl_string(old, old_length, "21.0.0");
        char release[16];
        snprintf(release, sizeof(release), "%d.%d.0", mac.darwin, mac.minor);
        return sysctl_string(old, old_length, release);
    }
    if (strcmp(name, "kern.version") == 0) {
        char release[32], version[96];
        size_t size = sizeof(release);
        if (darwin_sysctlbyname("kern.osrelease", release, &size, NULL, 0) != 0)
            return -1;
        snprintf(version, sizeof(version), "Darwin Kernel Version %s: Perry on Linux", release);
        return sysctl_string(old, old_length, version);
    }
    if (strcmp(name, "kern.osproductversion") == 0) {
        // The system's own version, which Chromium reads and takes to be
        // there: PERRY_OS_VERSION's, else the one kern.osrelease is of.
        const char *setting = getenv("PERRY_OS_VERSION");
        if (setting && *setting) return sysctl_string(old, old_length, setting);
        char version[24];
        if (legacy) snprintf(version, sizeof(version), "%d.%d", legacy->major, legacy->minor);
        else if (!mac.darwin) snprintf(version, sizeof(version), "15.0");
        else snprintf(version, sizeof(version), "%d.%d", mac.darwin >= 25 ? mac.darwin + 1 : mac.darwin - 9, mac.minor);
        return sysctl_string(old, old_length, version);
    }
    if (strcmp(name, "kern.osversion") == 0) {
        if (legacy) return sysctl_string(old, old_length, legacy->build);
        if (!mac.darwin) return sysctl_string(old, old_length, "19A346");
        // A build number of that release: its Darwin major, a letter for its
        // minor version, and a build.
        char build[16];
        snprintf(build, sizeof(build), "%d%c100", mac.darwin, 'A' + (mac.minor % 26));
        return sysctl_string(old, old_length, build);
    }
    if (strcmp(name, "kern.boottime") == 0) {
        // When the system started: now less the time since boot, as Darwin's
        // struct timeval (a long's seconds, then 32-bit microseconds).
        struct timespec now, up;
        clock_gettime(CLOCK_REALTIME, &now);
        clock_gettime(CLOCK_BOOTTIME, &up);
        int64_t microseconds = ((int64_t)now.tv_sec - up.tv_sec) * 1000000 + (now.tv_nsec - up.tv_nsec) / 1000;
        struct { long seconds; int32_t microseconds; } boot = {
            (long)(microseconds / 1000000), (int32_t)(microseconds % 1000000)
        };
        if (boot.microseconds < 0) {
            boot.seconds -= 1;
            boot.microseconds += 1000000;
        }
        return sysctl_value(old, old_length, &boot, sizeof(boot));
    }
    if (strcmp(name, "kern.hostname") == 0) {
        char host[256] = "localhost";
        gethostname(host, sizeof(host) - 1);
        return sysctl_string(old, old_length, host);
    }
    if (strcmp(name, "hw.ncpu") == 0 || strcmp(name, "hw.activecpu") == 0 || strcmp(name, "hw.physicalcpu") == 0 ||
        strcmp(name, "hw.logicalcpu") == 0 || strcmp(name, "hw.physicalcpu_max") == 0 ||
        strcmp(name, "hw.logicalcpu_max") == 0) {
        int32_t count = (int32_t)sysconf(_SC_NPROCESSORS_ONLN);
        return sysctl_value(old, old_length, &count, sizeof(count));
    }
    // Whether a hypervisor runs this: no, as on the Mac Perry stands in for.
    // Chromium checks that the sysctl exists.
    if (strcmp(name, "kern.hv_vmm_present") == 0) {
        int32_t present = 0;
        return sysctl_value(old, old_length, &present, sizeof(present));
    }
    // An Apple-silicon Mac's processor topology: one cluster of this
    // machine's processors (so one performance level) and the caches of an
    // M2's performance cores.
    if (strcmp(name, "hw.nperflevels") == 0 || strcmp(name, "hw.packages") == 0) {
        int32_t one = 1;
        return sysctl_value(old, old_length, &one, sizeof(one));
    }
    if (strncmp(name, "hw.perflevel0.", 14) == 0 &&
        (strcmp(name + 14, "physicalcpu") == 0 || strcmp(name + 14, "logicalcpu") == 0 ||
         strcmp(name + 14, "physicalcpu_max") == 0 || strcmp(name + 14, "logicalcpu_max") == 0)) {
        int32_t count = (int32_t)sysconf(_SC_NPROCESSORS_ONLN);
        return sysctl_value(old, old_length, &count, sizeof(count));
    }
    if (strcmp(name, "hw.cachelinesize") == 0) {
        int64_t size = 128;
        return sysctl_value(old, old_length, &size, sizeof(size));
    }
    const char *cache = strncmp(name, "hw.perflevel0.", 14) == 0 ? name + 14 : strncmp(name, "hw.", 3) == 0 ? name + 3 : NULL;
    if (cache && (strcmp(cache, "l1icachesize") == 0 || strcmp(cache, "l1dcachesize") == 0 ||
                  strcmp(cache, "l2cachesize") == 0)) {
        int64_t size = cache[1] == '2' ? 16 * 1024 * 1024 : cache[2] == 'i' ? 192 * 1024 : 128 * 1024;
        return sysctl_value(old, old_length, &size, sizeof(size));
    }
    // CoreCLR uses available physical memory as a percentage of hw.memsize.
    if (strcmp(name, "kern.memorystatus_level") == 0) {
        long total = sysconf(_SC_PHYS_PAGES);
        long available = sysconf(_SC_AVPHYS_PAGES);
        if (total <= 0 || available < 0) {
            errno = EIO;
            return -1;
        }
        uint32_t percent = available >= total ? 100 : (uint64_t)available * 100 / total;
        return sysctl_value(old, old_length, &percent, sizeof(percent));
    }
    // The memory pressure the system is under: normal.
    if (strcmp(name, "kern.memorystatus_vm_pressure_level") == 0) {
        int32_t level = 1;
        return sysctl_value(old, old_length, &level, sizeof(level));
    }
    if (strcmp(name, "hw.memsize") == 0 || strcmp(name, "hw.physmem") == 0) {
        uint64_t bytes = (uint64_t)sysconf(_SC_PHYS_PAGES) * (uint64_t)sysconf(_SC_PAGESIZE);
        // A 32-bit app keeps the size in 32 bits, often signed, and scales
        // what it loads by it: more than any 32-bit device had (1 GB) would
        // read as little or less than none.
        if (sizeof(void *) == 4 && bytes > (1ull << 30))
            bytes = 1ull << 30;
        if (strcmp(name, "hw.physmem") == 0) {
            uint32_t clamped = bytes > UINT32_MAX ? UINT32_MAX : (uint32_t)bytes;
            return sysctl_value(old, old_length, &clamped, sizeof(clamped));
        }
        return sysctl_value(old, old_length, &bytes, sizeof(bytes));
    }
    if (strcmp(name, "hw.pagesize") == 0) {
        // Darwin's sysctl_io_number also accepts an exact int-sized
        // destination for a representable quad. Size probes still report 8.
        if (old && old_length && *old_length == sizeof(int32_t)) {
            int32_t size = PERRY_PAGE_SIZE;
            return sysctl_value(old, old_length, &size, sizeof(size));
        }
        int64_t size = PERRY_PAGE_SIZE;
        return sysctl_value(old, old_length, &size, sizeof(size));
    }
    if (strcmp(name, "hw.cpufrequency") == 0 || strcmp(name, "hw.cpufrequency_max") == 0) {
        uint64_t hertz = PERRY_CPU_FREQUENCY;
        return sysctl_value(old, old_length, &hertz, sizeof(hertz));
    }
    errno = ENOENT;
    return -1;
}

// getifaddrs and freeifaddrs are in sockets.c, with the address conversions.

// MARK: - The host's UUID

// gethostuuid: the machine's ID, /etc/machine-id (or D-Bus's copy of it):
// 32 hexadecimal digits, the UUID's 16 bytes. EINVAL without one.
int darwin_gethostuuid(unsigned char uuid[16], const void *wait) DARWIN_SYMBOL(gethostuuid);
int darwin_gethostuuid(unsigned char uuid[16], const void *wait) {
    (void)wait;
    static const char *const paths[] = { "/etc/machine-id", "/var/lib/dbus/machine-id" };
    for (size_t p = 0; p < sizeof(paths) / sizeof(paths[0]); p++) {
        FILE *file = fopen(paths[p], "r");
        if (!file)
            continue;
        char text[64] = { 0 };
        size_t length = fread(text, 1, sizeof(text) - 1, file);
        fclose(file);
        if (length < 32)
            continue;
        int valid = 1;
        for (int i = 0; i < 16 && valid; i++) {
            unsigned int byte;
            valid = sscanf(text + 2 * i, "%2x", &byte) == 1;
            uuid[i] = (unsigned char)byte;
        }
        if (valid)
            return 0;
    }
    errno = EINVAL;
    return -1;
}

// ptrace, which programs call to keep debuggers away (PT_DENY_ATTACH, 31)
// or to ask whether one is attached (PT_TRACE_ME, 0). Nothing is traced
// here: those succeed and do nothing, and the rest fail as unsupported.
int darwin_ptrace(int request, int pid, void *address, int data) DARWIN_SYMBOL(ptrace);
int darwin_ptrace(int request, int pid, void *address, int data) {
    (void)pid, (void)address, (void)data;
    if (request == 31 || request == 0)
        return 0;
    errno = ENOTSUP;
    return -1;
}

// The process responsible for another, which launchd names: the one that
// launched it. Nothing here launches programs for them, so a process is
// responsible for itself, as an app started from a terminal is for its own.
int darwin_responsibility_get_pid_responsible_for_pid(int pid) DARWIN_SYMBOL(responsibility_get_pid_responsible_for_pid);
int darwin_responsibility_get_pid_responsible_for_pid(int pid) { return pid; }

// __mac_syscall calls a MAC policy (Sandbox, AMFI), which Linux has none of:
// no policy of that name. Chromium asks as it starts.
int darwin_mac_syscall(const char *policy, int call, void *argument) DARWIN_SYMBOL(__mac_syscall);
int darwin_mac_syscall(const char *policy, int call, void *argument) {
    (void)policy, (void)call, (void)argument;
    errno = ENOSYS;
    return -1;
}
