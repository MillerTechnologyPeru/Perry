// More of libSystem where Darwin's numbering or layouts differ from glibc's:
// signal masks and numbers, locale categories, resource limits, password
// entries, scheduling priorities, sysctl names, ioctl requests; and
// Darwin's own functions (asl_log, OSAtomic, __maskrune); UUIDs, and POSIX
// regular expressions in Darwin's layouts.

#define _GNU_SOURCE
#include "PerrySystem.h"

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <locale.h>
#include <langinfo.h>
#include <net/if.h>
#include <pthread.h>
#include <pty.h>
#include <pwd.h>
#include <regex.h>
#include <sched.h>
#include <semaphore.h>
#include <signal.h>
#include <stdarg.h>
#include <time.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <stdatomic.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <unistd.h>

#ifdef __ANDROID__
// What Bionic at API 28 lacks, as glibc has it.
#define _CS_PATH 0
#define program_invocation_short_name getprogname()
static size_t confstr(int name, char *buffer, size_t length) {
    (void)name;
    static const char path[] = "/system/bin:/system/xbin";
    if (buffer && length) {
        strncpy(buffer, path, length - 1);
        buffer[length - 1] = '\0';
    }
    return sizeof path;
}
static long gethostid(void) { return 0; }

// Bionic's toupper and tolower are inline and call inline _toupper and _tolower, which are also the assembler names
// of the Darwin functions defined here: unoptimised, they would call these. ASCII is all Bionic's do too.
static int perry_toupper(int c) { return c >= 'a' && c <= 'z' ? c - 'a' + 'A' : c; }
static int perry_tolower(int c) { return c >= 'A' && c <= 'Z' ? c - 'A' + 'a' : c; }
#define PERRY_TOUPPER perry_toupper
#define PERRY_TOLOWER perry_tolower

static _Thread_local int (*sort_compare)(const void *, const void *, void *);
static _Thread_local void *sort_context;
static int sort_trampoline(const void *a, const void *b) { return sort_compare(a, b, sort_context); }
static void qsort_r(void *base, size_t count, size_t size, int (*compare)(const void *, const void *, void *),
                    void *context) {
    int (*saved_compare)(const void *, const void *, void *) = sort_compare;
    void *saved_context = sort_context;
    sort_compare = compare;
    sort_context = context;
    qsort(base, count, size, sort_trampoline);
    sort_compare = saved_compare;
    sort_context = saved_context;
}
#endif
#ifndef PERRY_TOUPPER
#define PERRY_TOUPPER toupper
#define PERRY_TOLOWER tolower
#endif
#include <ttyent.h>
#include <wchar.h>
#include <wctype.h>

// MARK: - Signals

// Linux's number for a Darwin signal, or -1 where Linux has none.
int perry_signal_to_linux(int signal) {
    switch (signal) {
    case 7: return -1;          // SIGEMT
    case 10: return SIGBUS;
    case 12: return SIGSYS;
    case 16: return SIGURG;
    case 17: return SIGSTOP;
    case 18: return SIGTSTP;
    case 19: return SIGCONT;
    case 20: return SIGCHLD;
    case 23: return SIGIO;
    case 29: return -1;         // SIGINFO
    case 30: return SIGUSR1;
    case 31: return SIGUSR2;
    default: return signal >= 0 && signal <= 31 ? signal : -1;
    }
}

static int signal_to_darwin(int signal) {
    for (int darwin = 1; darwin <= 31; darwin++)
        if (perry_signal_to_linux(darwin) == signal)
            return darwin;
    return -1;
}

static void signal_mask_to_linux(sigset_t *mask, uint32_t bits) {
    sigemptyset(mask);
    for (int signal = 1; signal <= 31; signal++) {
        int mapped = perry_signal_to_linux(signal);
        if (mapped > 0 && (bits & (1u << (signal - 1)))) sigaddset(mask, mapped);
    }
}

// Atomically unblock the signals a job is waiting for and sleep. The
// kernel restores the original mask after the handler returns.
int darwin_sigsuspend(const uint32_t *set) DARWIN_SYMBOL(sigsuspend);
int darwin_sigsuspend(const uint32_t *set) {
    if (!set) {
        errno = EFAULT;
        return -1;
    }
    sigset_t mask;
    signal_mask_to_linux(&mask, *set);
    return sigsuspend(&mask);
}

// SIG_BLOCK 1, SIG_UNBLOCK 2, SIG_SETMASK 3; a mask is a word, bit n-1 for signal n.
int darwin_sigprocmask(int how, const uint32_t *set, uint32_t *old) DARWIN_SYMBOL(sigprocmask);
int darwin_sigprocmask(int how, const uint32_t *set, uint32_t *old) {
    sigset_t linux_set, linux_old;
    if (set) signal_mask_to_linux(&linux_set, *set);
    int linux_how = how == 1 ? SIG_BLOCK : how == 2 ? SIG_UNBLOCK : SIG_SETMASK;
    if (pthread_sigmask(linux_how, set ? &linux_set : NULL, &linux_old) != 0) {
        errno = EINVAL;
        return -1;
    }
    if (old) {
        *old = 0;
        for (int signal = 1; signal < 32; signal++)
            if (sigismember(&linux_old, signal) == 1 && signal_to_darwin(signal) > 0)
                *old |= 1u << (signal_to_darwin(signal) - 1);
    }
    return 0;
}

// A signal set is a word, bit n-1 for signal n.
int darwin_sigemptyset(uint32_t *set) DARWIN_SYMBOL(sigemptyset);
int darwin_sigemptyset(uint32_t *set) {
    *set = 0;
    return 0;
}

int darwin_sigfillset(uint32_t *set) DARWIN_SYMBOL(sigfillset);
int darwin_sigfillset(uint32_t *set) {
    *set = ~0u;
    return 0;
}

int darwin_sigaddset(uint32_t *set, int signal) DARWIN_SYMBOL(sigaddset);
int darwin_sigaddset(uint32_t *set, int signal) {
    if (signal < 1 || signal > 31) {
        errno = EINVAL;
        return -1;
    }
    *set |= 1u << (signal - 1);
    return 0;
}

int darwin_sigdelset(uint32_t *set, int signal) DARWIN_SYMBOL(sigdelset);
int darwin_sigdelset(uint32_t *set, int signal) {
    if (signal < 1 || signal > 31) {
        errno = EINVAL;
        return -1;
    }
    *set &= ~(1u << (signal - 1));
    return 0;
}

int darwin_sigismember(const uint32_t *set, int signal) DARWIN_SYMBOL(sigismember);
int darwin_sigismember(const uint32_t *set, int signal) {
    if (signal < 1 || signal > 31) {
        errno = EINVAL;
        return -1;
    }
    return (*set >> (signal - 1)) & 1;
}

int darwin_sigpending(uint32_t *set) DARWIN_SYMBOL(sigpending);
int darwin_sigpending(uint32_t *set) {
    sigset_t linux_set;
    if (sigpending(&linux_set) != 0)
        return -1;
    *set = 0;
    for (int signal = 1; signal < 32; signal++)
        if (sigismember(&linux_set, signal) == 1 && signal_to_darwin(signal) > 0)
            *set |= 1u << (signal_to_darwin(signal) - 1);
    return 0;
}

int darwin_pthread_sigmask(int how, const uint32_t *set, uint32_t *old) DARWIN_SYMBOL(pthread_sigmask);
int darwin_pthread_sigmask(int how, const uint32_t *set, uint32_t *old) {
    return darwin_sigprocmask(how, set, old) == 0 ? 0 : EINVAL;
}

// signal(): sigaction with SA_RESTART, as BSD's has it.
struct darwin_sigaction_struct { void *handler; uint32_t mask; int flags; };
int darwin_sigaction(int signal, const struct darwin_sigaction_struct *action, struct darwin_sigaction_struct *previous)
    __asm__("_sigaction");

void *darwin_signal(int signal, void *handler) DARWIN_SYMBOL(signal);
void *darwin_signal(int number, void *handler) {
    struct darwin_sigaction_struct action = { handler, 0, 0x2 }, previous;
    if (darwin_sigaction(number, &action, &previous) != 0)
        return SIG_ERR;
    return previous.handler;
}

void *darwin_bsd_signal(int number, void *handler) DARWIN_SYMBOL(bsd_signal);
void *darwin_bsd_signal(int number, void *handler) { return darwin_signal(number, handler); }

int darwin_raise(int signal) DARWIN_SYMBOL(raise);
int darwin_raise(int signal) {
    int linux_signal = perry_signal_to_linux(signal);
    if (linux_signal < 0) {
        errno = EINVAL;
        return -1;
    }
    return raise(linux_signal);
}

int darwin_kill(pid_t pid, int signal) DARWIN_SYMBOL(kill);
int darwin_kill(pid_t pid, int signal) {
    int linux_signal = perry_signal_to_linux(signal);
    if (linux_signal < 0) {
        errno = EINVAL;
        return -1;
    }
    return kill(pid, linux_signal);
}

int darwin_killpg(pid_t group, int signal) DARWIN_SYMBOL(killpg);
int darwin_killpg(pid_t group, int signal) {
    // Linux kill(-1, ...) targets all permitted processes, not group 1.
    if (group < 0 || group == 1) {
        errno = EINVAL;
        return -1;
    }
    return darwin_kill(-group, signal);
}

int darwin_pthread_kill(pthread_t thread, int signal) DARWIN_SYMBOL(pthread_kill);
int darwin_pthread_kill(pthread_t thread, int signal) {
    int linux_signal = perry_signal_to_linux(signal);
    if (linux_signal < 0) return EINVAL;
    // A runtime may try to preempt a worker without a pthread handle.
    // glibc dereferences the handle even for a signal-zero probe.
    if (!thread) return ESRCH;
    return pthread_kill(perry_pthread_to_linux(thread), linux_signal);
}

// MARK: - Threads

// Darwin gives a stack's top, the address it grows down from.
void *darwin_pthread_get_stackaddr_np(pthread_t thread) DARWIN_SYMBOL(pthread_get_stackaddr_np);
void *darwin_pthread_get_stackaddr_np(pthread_t thread) {
    pthread_attr_t attributes;
    void *bottom = NULL;
    size_t size = 0;
    if (pthread_getattr_np(perry_pthread_to_linux(thread), &attributes) == 0) {
        pthread_attr_getstack(&attributes, &bottom, &size);
        pthread_attr_destroy(&attributes);
    }
    return (char *)bottom + size;
}

size_t darwin_pthread_get_stacksize_np(pthread_t thread) DARWIN_SYMBOL(pthread_get_stacksize_np);
size_t darwin_pthread_get_stacksize_np(pthread_t thread) {
    pthread_attr_t attributes;
    void *bottom = NULL;
    size_t size = 0;
    if (pthread_getattr_np(perry_pthread_to_linux(thread), &attributes) == 0) {
        pthread_attr_getstack(&attributes, &bottom, &size);
        pthread_attr_destroy(&attributes);
    }
    // With an unlimited RLIMIT_STACK glibc reports the main thread's stack as
    // everything below it, terabytes, which callers pass to
    // pthread_attr_setstacksize for new threads (Go's cgo does) and so fail to
    // map. macOS's main thread stack is 8 MB.
    if (size > ((size_t)1 << 30)) size = (size_t)8 << 20;
    return size;
}

// Darwin's policies (SCHED_OTHER 1, SCHED_RR 2, SCHED_FIFO 4) share its
// priorities, 15 to 47, 31 by default. Threads keep Linux's scheduling.
int darwin_sched_get_priority_min(int policy) DARWIN_SYMBOL(sched_get_priority_min);
int darwin_sched_get_priority_min(int policy) { (void)policy; return 15; }

int darwin_sched_get_priority_max(int policy) DARWIN_SYMBOL(sched_get_priority_max);
int darwin_sched_get_priority_max(int policy) { (void)policy; return 47; }

struct darwin_sched_param { int priority; char opaque[4]; };

int darwin_pthread_getschedparam(pthread_t thread, int *policy, struct darwin_sched_param *param) DARWIN_SYMBOL(pthread_getschedparam);
int darwin_pthread_getschedparam(pthread_t thread, int *policy, struct darwin_sched_param *param) {
    (void)thread;
    if (policy)
        *policy = 1;
    if (param)
        param->priority = 31;
    return 0;
}

int darwin_pthread_setschedparam(pthread_t thread, int policy, const struct darwin_sched_param *param) DARWIN_SYMBOL(pthread_setschedparam);
int darwin_pthread_setschedparam(pthread_t thread, int policy, const struct darwin_sched_param *param) {
    (void)thread; (void)policy; (void)param;
    return 0;
}

// A thread attribute's priority: threads all run at the default one, 31,
// whatever is asked for.
int darwin_pthread_attr_getschedparam(const pthread_attr_t *attributes, struct darwin_sched_param *param)
    DARWIN_SYMBOL(pthread_attr_getschedparam);
int darwin_pthread_attr_getschedparam(const pthread_attr_t *attributes, struct darwin_sched_param *param) {
    (void)attributes;
    if (param)
        param->priority = 31;
    return 0;
}

// MARK: - Sorting with a context or block

// Darwin passes the context before the comparator, and as its first
// argument. Keep both on the stack so nested sorts are independent.
typedef int (*darwin_context_comparator)(void *, const void *, const void *);
struct sort_arguments {
    void *context;
    darwin_context_comparator compare;
};

static int compare_with_context(const void *a, const void *b, void *opaque) {
    struct sort_arguments *args = opaque;
    int order;
    PERRY_KEEP_R9(order = PERRY_DARWIN_FUNCTION(args->compare)(args->context, a, b));
    return order;
}

void darwin_qsort_r(void *base, size_t count, size_t size, void *context, darwin_context_comparator compare)
    DARWIN_SYMBOL(qsort_r);
void darwin_qsort_r(void *base, size_t count, size_t size, void *context, darwin_context_comparator compare) {
    struct sort_arguments args = { context, compare };
    qsort_r(base, count, size, compare_with_context, &args);
}

// qsort_b: the comparator is a block, whose invoke function takes the
// block and then the two elements.
struct compare_block {
    void *isa;
    int flags;
    int reserved;
    int (*invoke)(void *block, const void *a, const void *b);
};

static int compare_with_block(const void *a, const void *b, void *context) {
    struct compare_block *block = context;
    int order;
    PERRY_KEEP_R9(order = PERRY_DARWIN_FUNCTION(block->invoke)(block, a, b));
    return order;
}

void darwin_qsort_b(void *base, size_t count, size_t size, void *block) DARWIN_SYMBOL(qsort_b);
void darwin_qsort_b(void *base, size_t count, size_t size, void *block) {
    qsort_r(base, count, size, compare_with_block, block);
}

// atexit_b: the block, copied, runs at exit as atexit's functions do.
struct exit_block {
    void *isa;
    int flags;
    int reserved;
    void (*invoke)(void *block);
};

void *darwin_Block_copy(const void *block) DARWIN_SYMBOL(_Block_copy);
int __cxa_atexit(void (*)(void *), void *, void *);

static void run_exit_block(void *context) {
    struct exit_block *block = context;
    PERRY_KEEP_R9(PERRY_DARWIN_FUNCTION(block->invoke)(block));
}

int darwin_atexit_b(void *block) DARWIN_SYMBOL(atexit_b);
int darwin_atexit_b(void *block) {
    void *copy = darwin_Block_copy(block);
    return copy ? __cxa_atexit(run_exit_block, copy, NULL) : -1;
}

// bsearch_b: the block compares the key, first, with an element.
void *darwin_bsearch_b(const void *key, const void *base, size_t count, size_t size, void *block) DARWIN_SYMBOL(bsearch_b);
void *darwin_bsearch_b(const void *key, const void *base, size_t count, size_t size, void *block) {
    size_t low = 0, high = count;
    while (low < high) {
        size_t middle = low + (high - low) / 2;
        const void *element = (const char *)base + middle * size;
        int order = compare_with_block(key, element, block);
        if (order == 0) return (void *)element;
        if (order < 0) high = middle; else low = middle + 1;
    }
    return NULL;
}

// MARK: - Merge sort

// mergesort: a stable sort, merging halves through a buffer the size of
// half the array. As BSD's, which Darwin's is, an element smaller than half
// a pointer is EINVAL; a buffer that can't be had is ENOMEM.
typedef int (*darwin_comparator)(const void *, const void *);

static void merge_sorted(char *base, char *scratch, size_t count, size_t size, darwin_comparator compare) {
    if (count < 2)
        return;
    size_t half = count / 2;
    merge_sorted(base, scratch, half, size, compare);
    merge_sorted(base + half * size, scratch, count - half, size, compare);
    // Halves already in order need no merge.
    if (compare(base + (half - 1) * size, base + half * size) <= 0)
        return;
    memcpy(scratch, base, half * size);
    char *left = scratch, *left_end = scratch + half * size;
    char *right = base + half * size, *right_end = base + count * size, *out = base;
    // An element of the right half goes first only when it is smaller, so
    // equal elements keep their order. `out` stays behind `right`.
    while (left < left_end && right < right_end) {
        if (compare(right, left) < 0) {
            memcpy(out, right, size);
            right += size;
        } else {
            memcpy(out, left, size);
            left += size;
        }
        out += size;
    }
    memcpy(out, left, (size_t)(left_end - left));
}

int darwin_mergesort(void *base, size_t count, size_t size, darwin_comparator compare) DARWIN_SYMBOL(mergesort);
int darwin_mergesort(void *base, size_t count, size_t size, darwin_comparator compare) {
    if (size < sizeof(void *) / 2) {
        errno = EINVAL;
        return -1;
    }
    if (count < 2)
        return 0;
    if (count / 2 > SIZE_MAX / size) {
        errno = ENOMEM;
        return -1;
    }
    char *scratch = malloc(count / 2 * size);
    if (!scratch) {
        errno = ENOMEM;
        return -1;
    }
    merge_sorted(base, scratch, count, size, PERRY_DARWIN_FUNCTION(compare));
    free(scratch);
    return 0;
}

// MARK: - Hash tables of strings (<strhash.h>)

// The old BSD table that <strhash.h> lays out: a size and that many buckets,
// each a chain of nodes { key, data, next }. A key is copied in; the data is
// the caller's. Only how a key picks its bucket is Perry's own.
struct darwin_hash_node {
    char *key;
    void *data;
    struct darwin_hash_node *next;
};

struct darwin_hash_table {
    int size;
    struct darwin_hash_node **buckets;
};

// A table of `size` buckets, or HASH_SZ's 97 for none.
struct darwin_hash_table *darwin_hash_create(int size) DARWIN_SYMBOL(hash_create);
struct darwin_hash_table *darwin_hash_create(int size) {
    if (size <= 0)
        size = 97;
    struct darwin_hash_table *table = malloc(sizeof(*table));
    if (!table)
        return NULL;
    table->buckets = calloc((size_t)size, sizeof(*table->buckets));
    if (!table->buckets) {
        free(table);
        return NULL;
    }
    table->size = size;
    return table;
}

// FNV-1a over the key's bytes.
static struct darwin_hash_node **hash_bucket(struct darwin_hash_table *table, const char *key) {
    uint32_t hash = 2166136261u;
    for (const unsigned char *c = (const unsigned char *)key; *c; c++)
        hash = (hash ^ *c) * 16777619u;
    return &table->buckets[hash % (uint32_t)table->size];
}

// Looks a key up. A key in the table keeps its data unless there is a
// replace function, which is given the old data before `datum` takes its
// place; the result is the key's data then. A key not in the table is added
// with `datum`, unless that is NULL; the result is `datum` (NULL when the
// node could not be made).
void *darwin_hash_search(struct darwin_hash_table *table, char *key, void *datum, void (*replace)(void *))
    DARWIN_SYMBOL(hash_search);
void *darwin_hash_search(struct darwin_hash_table *table, char *key, void *datum, void (*replace)(void *)) {
    if (!table || !key)
        return NULL;
    struct darwin_hash_node **bucket = hash_bucket(table, key);
    for (struct darwin_hash_node *node = *bucket; node; node = node->next) {
        if (strcmp(node->key, key) != 0)
            continue;
        if (replace) {
            PERRY_DARWIN_FUNCTION(replace)(node->data);
            node->data = datum;
        }
        return node->data;
    }
    if (!datum)
        return NULL;
    struct darwin_hash_node *node = malloc(sizeof(*node));
    char *copy = strdup(key);
    if (!node || !copy) {
        free(node);
        free(copy);
        return NULL;
    }
    *node = (struct darwin_hash_node){ copy, datum, *bucket };
    *bucket = node;
    return datum;
}

// MARK: - Locale

// __mb_cur_max: the longest character of the global locale's encoding, a
// variable that MB_CUR_MAX read before Mac OS X 10.4's ___mb_cur_max().
// Darwin keeps it up to date as setlocale changes LC_CTYPE; so does
// setlocale here. A program starts in the C locale, whose characters are
// single bytes.
int darwin_mb_cur_max_variable DARWIN_SYMBOL(__mb_cur_max) = 1;

// Darwin: LC_ALL 0, LC_COLLATE 1, LC_CTYPE 2, LC_MONETARY 3, LC_NUMERIC 4, LC_TIME 5, LC_MESSAGES 6.
char *darwin_setlocale(int category, const char *locale) DARWIN_SYMBOL(setlocale);
char *darwin_setlocale(int category, const char *locale) {
    static const int categories[] = { LC_ALL, LC_COLLATE, LC_CTYPE, LC_MONETARY, LC_NUMERIC, LC_TIME, LC_MESSAGES };
    if (category < 0 || category > 6) {
        errno = EINVAL;
        return NULL;
    }
    char *result = setlocale(categories[category], locale);
    // A locale this system lacks is the C locale's, as on a device without it.
    if (!result && locale && *locale)
        result = setlocale(categories[category], "C");
    if (result && locale) {
        // The global locale's, whatever locale this thread has taken.
        locale_t previous = uselocale(LC_GLOBAL_LOCALE);
        darwin_mb_cur_max_variable = (int)MB_CUR_MAX;
        uselocale(previous);
    }
    return result;
}

// MARK: - Resources

// Darwin: RLIMIT_AS 5, RLIMIT_MEMLOCK 6, RLIMIT_NPROC 7, RLIMIT_NOFILE 8.
static int resource_to_linux(int resource) {
    switch (resource) {
    case 5: return RLIMIT_AS;
    case 6: return RLIMIT_MEMLOCK;
    case 7: return RLIMIT_NPROC;
    case 8: return RLIMIT_NOFILE;
    default: return resource >= 0 && resource <= 4 ? resource : -1;
    }
}

// Darwin's struct rlimit is two 64-bit values on every architecture, and its
// RLIM_INFINITY the largest signed one, where Linux's is the largest
// unsigned: Chromium stops at a limit it takes to be negative.
struct darwin_rlimit { uint64_t cur, max; };
#define DARWIN_RLIM_INFINITY 0x7fffffffffffffffULL

static uint64_t limit_to_darwin(uint64_t value) {
    return value > DARWIN_RLIM_INFINITY ? DARWIN_RLIM_INFINITY : value;
}

static uint64_t limit_to_linux(uint64_t value) {
    return value >= DARWIN_RLIM_INFINITY ? RLIM64_INFINITY : value;
}

int darwin_getrlimit(int resource, struct darwin_rlimit *limit) DARWIN_SYMBOL(getrlimit);
int darwin_getrlimit(int resource, struct darwin_rlimit *limit) {
    int linux_resource = resource_to_linux(resource);
    if (linux_resource < 0) {
        errno = EINVAL;
        return -1;
    }
    struct rlimit64 value;
    if (getrlimit64(linux_resource, &value) != 0)
        return -1;
    limit->cur = limit_to_darwin(value.rlim_cur);
    limit->max = limit_to_darwin(value.rlim_max);
    return 0;
}

int darwin_setrlimit(int resource, const struct darwin_rlimit *limit) DARWIN_SYMBOL(setrlimit);
int darwin_setrlimit(int resource, const struct darwin_rlimit *limit) {
    int linux_resource = resource_to_linux(resource);
    if (linux_resource < 0) {
        errno = EINVAL;
        return -1;
    }
    struct rlimit64 value = { limit_to_linux(limit->cur), limit_to_linux(limit->max) };
    return setrlimit64(linux_resource, &value);
}

// MARK: - Users

struct darwin_passwd {
    char *pw_name, *pw_passwd;
    uid_t pw_uid;
    gid_t pw_gid;
    long pw_change;
    char *pw_class, *pw_gecos, *pw_dir, *pw_shell;
    long pw_expire;
};

#ifdef __ANDROID__
// An app's passwd entry names `/` as its home, which it cannot write, and Bionic
// gives some users none: the entry is the app's own, living in $HOME.
static const struct passwd *host_getpwuid(uid_t uid) {
    static __thread struct passwd entry;
    static __thread char name[32];
    const struct passwd *found = getpwuid(uid);
    if (uid != getuid())
        return found;
    if (found) {
        entry = *found;
    } else {
        snprintf(name, sizeof name, "u0_a%u", (unsigned)(uid % 100000) - 10000u);
        entry = (struct passwd){ .pw_name = name, .pw_passwd = "*", .pw_uid = uid, .pw_gid = getgid(),
                                 .pw_gecos = "", .pw_shell = "/system/bin/sh" };
    }
    const char *home = getenv("HOME");
    entry.pw_dir = (char *)(home && *home ? home : "/");
    return &entry;
}
#else
#define host_getpwuid getpwuid
#endif

static struct darwin_passwd *passwd_to_darwin(const struct passwd *entry) {
    static __thread struct darwin_passwd result;
    if (!entry)
        return NULL;
    result = (struct darwin_passwd){ entry->pw_name, entry->pw_passwd, entry->pw_uid, entry->pw_gid, 0, "",
                                     entry->pw_gecos, entry->pw_dir, entry->pw_shell, 0 };
    return &result;
}

struct darwin_passwd *darwin_getpwuid(uid_t uid) DARWIN_SYMBOL(getpwuid);
struct darwin_passwd *darwin_getpwuid(uid_t uid) { return passwd_to_darwin(host_getpwuid(uid)); }

struct darwin_passwd *darwin_getpwnam(const char *name) DARWIN_SYMBOL(getpwnam);
struct darwin_passwd *darwin_getpwnam(const char *name) { return passwd_to_darwin(getpwnam(name)); }

// Keep the host database cursor, converting each borrowed record just
// as for a lookup by name. Darwin inserts fields before pw_gecos.
void darwin_setpwent(void) DARWIN_SYMBOL(setpwent);
void darwin_setpwent(void) { setpwent(); }

struct darwin_passwd *darwin_getpwent(void) DARWIN_SYMBOL(getpwent);
struct darwin_passwd *darwin_getpwent(void) { return passwd_to_darwin(getpwent()); }

void darwin_endpwent(void) DARWIN_SYMBOL(endpwent);
void darwin_endpwent(void) { endpwent(); }

// getlogin(): the session's user, as a Mac always has one. Without a
// terminal glibc's has none, so the user of the process's uid, or $USER.
char *darwin_getlogin(void) DARWIN_SYMBOL(getlogin);
char *darwin_getlogin(void) {
    char *name = getlogin();
    if (name) return name;
    const struct passwd *entry = host_getpwuid(getuid());
    if (entry) return entry->pw_name;
    return getenv("USER");
}

/// The entry in the caller's storage: the host's strings in the buffer.
static int passwd_r_to_darwin(int status, const struct passwd *entry, struct darwin_passwd *out, struct darwin_passwd **result) {
    *result = NULL;
    if (status || !entry) return status;
    *out = (struct darwin_passwd){ entry->pw_name, entry->pw_passwd, entry->pw_uid, entry->pw_gid, 0, "",
                                   entry->pw_gecos, entry->pw_dir, entry->pw_shell, 0 };
    *result = out;
    return 0;
}

int darwin_getpwuid_r(uid_t uid, struct darwin_passwd *out, char *buffer, size_t size, struct darwin_passwd **result)
    DARWIN_SYMBOL(getpwuid_r);
int darwin_getpwuid_r(uid_t uid, struct darwin_passwd *out, char *buffer, size_t size, struct darwin_passwd **result) {
    struct passwd entry, *found = NULL;
    int status = getpwuid_r(uid, &entry, buffer, size, &found);
    if (!status)
        found = (struct passwd *)host_getpwuid(uid);
    return passwd_r_to_darwin(status, found, out, result);
}

int darwin_getpwnam_r(const char *name, struct darwin_passwd *out, char *buffer, size_t size, struct darwin_passwd **result)
    DARWIN_SYMBOL(getpwnam_r);
int darwin_getpwnam_r(const char *name, struct darwin_passwd *out, char *buffer, size_t size, struct darwin_passwd **result) {
    struct passwd entry, *found = NULL;
    return passwd_r_to_darwin(getpwnam_r(name, &entry, buffer, size, &found), found, out, result);
}

// BSD's name lookups return borrowed strings. Keep the two results
// separate so a caller can format the user and group together.
static const char *owner_name(unsigned int number, bool group, int no_fallback) {
    static __thread char names[2][256];
    char *name = names[group];
    char local[1024], *buffer = local;
    size_t size = sizeof local;
    for (;;) {
        struct passwd user, *pw = NULL;
        struct group entry, *gr = NULL;
        int status = group ? getgrgid_r(number, &entry, buffer, size, &gr)
                           : getpwuid_r(number, &user, buffer, size, &pw);
        if (!status && (gr || pw)) {
            snprintf(name, sizeof names[0], "%s", group ? gr->gr_name : pw->pw_name);
            if (buffer != local) free(buffer);
            return name;
        }
        if (buffer != local) free(buffer);
        // Groups with many members can require a large scratch buffer.
        if (status != ERANGE || size > SIZE_MAX / 2) break;
        size *= 2;
        buffer = malloc(size);
        if (!buffer) break;
    }
    if (no_fallback) return NULL;
    snprintf(name, sizeof names[0], "%u", number);
    return name;
}

const char *darwin_user_from_uid(uid_t uid, int nouser) DARWIN_SYMBOL(user_from_uid);
const char *darwin_user_from_uid(uid_t uid, int nouser) { return owner_name(uid, false, nouser); }

const char *darwin_group_from_gid(gid_t gid, int nogroup) DARWIN_SYMBOL(group_from_gid);
const char *darwin_group_from_gid(gid_t gid, int nogroup) { return owner_name(gid, true, nogroup); }

// Group entries: Darwin's layout is glibc's (name, password, ID, members).
// Both interfaces update the count, including on a short buffer.
// Darwin reports success with zero rather than the number of groups.
int darwin_getgrouplist(const char *name, gid_t base, gid_t *groups, int *count)
    DARWIN_SYMBOL(getgrouplist);
int darwin_getgrouplist(const char *name, gid_t base, gid_t *groups, int *count) {
    if (!name || !count || *count < 0 || (*count && !groups)) {
        errno = EINVAL;
        return -1;
    }
    return getgrouplist(name, base, groups, count) < 0 ? -1 : 0;
}

struct group *darwin_getgrgid(gid_t gid) DARWIN_SYMBOL(getgrgid);
struct group *darwin_getgrgid(gid_t gid) { return getgrgid(gid); }

struct group *darwin_getgrnam(const char *name) DARWIN_SYMBOL(getgrnam);
struct group *darwin_getgrnam(const char *name) { return getgrnam(name); }

void darwin_setgrent(void) DARWIN_SYMBOL(setgrent);
void darwin_setgrent(void) { setgrent(); }

struct group *darwin_getgrent(void) DARWIN_SYMBOL(getgrent);
struct group *darwin_getgrent(void) { return getgrent(); }

void darwin_endgrent(void) DARWIN_SYMBOL(endgrent);
void darwin_endgrent(void) { endgrent(); }

// The reentrant forms return an error number, which is Darwin's here (ERANGE
// for a buffer too small); a group not found is 0 and no result, on both.
int darwin_getgrgid_r(gid_t gid, struct group *out, char *buffer, size_t size, struct group **result)
    DARWIN_SYMBOL(getgrgid_r);
int darwin_getgrgid_r(gid_t gid, struct group *out, char *buffer, size_t size, struct group **result) {
    return perry_darwin_errno_from_linux(getgrgid_r(gid, out, buffer, size, result));
}

int darwin_getgrnam_r(const char *name, struct group *out, char *buffer, size_t size, struct group **result)
    DARWIN_SYMBOL(getgrnam_r);
int darwin_getgrnam_r(const char *name, struct group *out, char *buffer, size_t size, struct group **result) {
    return perry_darwin_errno_from_linux(getgrnam_r(name, out, buffer, size, result));
}

long darwin_gethostid(void) DARWIN_SYMBOL(gethostid);
long darwin_gethostid(void) { return gethostid(); }

// A locale object: glibc's, opaque to the program. Darwin's category masks
// are bits 0 to 5 for collate, ctype, messages, monetary, numeric and time.
locale_t darwin_newlocale(int mask, const char *name, locale_t base) DARWIN_SYMBOL(newlocale);
locale_t darwin_newlocale(int mask, const char *name, locale_t base) {
    static const int masks[] = { LC_COLLATE_MASK, LC_CTYPE_MASK, LC_MESSAGES_MASK, LC_MONETARY_MASK, LC_NUMERIC_MASK, LC_TIME_MASK };
    int linux_mask = 0;
    for (int i = 0; i < 6; i++)
        if (mask & (1 << i))
            linux_mask |= masks[i];
    locale_t made = newlocale(linux_mask, name ? name : "C", base);
    // A locale this system lacks is the C locale's, as with setlocale.
    return made ? made : newlocale(linux_mask, "C", base);
}

// Darwin's querylocale takes the first set bit, in the same alphabetical
// order as newlocale. A null locale queries the calling thread.
const char *darwin_querylocale(int mask, locale_t locale) DARWIN_SYMBOL(querylocale);
const char *darwin_querylocale(int mask, locale_t locale) {
    static const int categories[] = { LC_COLLATE, LC_CTYPE, LC_MESSAGES, LC_MONETARY, LC_NUMERIC, LC_TIME };
    int bit = __builtin_ffs(mask) - 1;
    if (bit < 0 || bit >= 6)
        return NULL;
    if (!locale)
        locale = uselocale(NULL);
    if (locale == LC_GLOBAL_LOCALE)
        return setlocale(categories[bit], NULL);
#ifdef _NL_LOCALE_NAME
    return nl_langinfo_l(_NL_LOCALE_NAME(categories[bit]), locale);
#else
    // Bionic has no per-category locale name query.
    return NULL;
#endif
}

void darwin_freelocale(locale_t locale) DARWIN_SYMBOL(freelocale);
void darwin_freelocale(locale_t locale) {
    if (locale)
        freelocale(locale);
}

locale_t darwin_duplocale(locale_t locale) DARWIN_SYMBOL(duplocale);
locale_t darwin_duplocale(locale_t locale) { return duplocale(locale ? locale : LC_GLOBAL_LOCALE); }

locale_t darwin_uselocale(locale_t locale) DARWIN_SYMBOL(uselocale);
locale_t darwin_uselocale(locale_t locale) { return uselocale(locale); }

// MARK: - Locale conventions

/// Darwin's lconv: glibc's, but with the international fields ordered
/// p_cs_precedes, n_cs_precedes, p_sep_by_space, n_sep_by_space.
struct darwin_lconv {
    char *decimal_point, *thousands_sep, *grouping, *int_curr_symbol, *currency_symbol;
    char *mon_decimal_point, *mon_thousands_sep, *mon_grouping, *positive_sign, *negative_sign;
    char int_frac_digits, frac_digits, p_cs_precedes, p_sep_by_space, n_cs_precedes, n_sep_by_space, p_sign_posn, n_sign_posn;
    char int_p_cs_precedes, int_n_cs_precedes, int_p_sep_by_space, int_n_sep_by_space, int_p_sign_posn, int_n_sign_posn;
};

struct darwin_lconv *darwin_localeconv(void) DARWIN_SYMBOL(localeconv);
struct darwin_lconv *darwin_localeconv(void) {
    static __thread struct darwin_lconv result;
    const struct lconv *l = localeconv();
    result = (struct darwin_lconv){
        l->decimal_point, l->thousands_sep, l->grouping, l->int_curr_symbol, l->currency_symbol,
        l->mon_decimal_point, l->mon_thousands_sep, l->mon_grouping, l->positive_sign, l->negative_sign,
        l->int_frac_digits, l->frac_digits, l->p_cs_precedes, l->p_sep_by_space, l->n_cs_precedes, l->n_sep_by_space,
        l->p_sign_posn, l->n_sign_posn,
        l->int_p_cs_precedes, l->int_n_cs_precedes, l->int_p_sep_by_space, l->int_n_sep_by_space,
        l->int_p_sign_posn, l->int_n_sign_posn,
    };
    return &result;
}

// MARK: - xlocale

// The forms of libc's functions that name their locale, which libc++ is
// built on. A locale is glibc's (newlocale's), so each runs glibc's
// function with that locale as the thread's; no locale is the C locale's,
// as xlocale takes NULL.
static locale_t c_locale(void) {
    static locale_t made;
    if (!made)
        made = newlocale(LC_ALL_MASK, "C", NULL);
    return made;
}

#define IN_LOCALE(locale, expression) ({ \
    locale_t previous_locale = uselocale((locale) ? (locale) : c_locale()); \
    __typeof__(expression) locale_result = (expression); \
    uselocale(previous_locale); \
    locale_result; })

int darwin_mb_cur_max_l(locale_t locale) DARWIN_SYMBOL(___mb_cur_max_l);
int darwin_mb_cur_max_l(locale_t locale) { return IN_LOCALE(locale, (int)MB_CUR_MAX); }

// What MB_CUR_MAX calls: the thread's locale's, as uselocale set it, or
// the global one's.
int darwin_mb_cur_max_function(void) DARWIN_SYMBOL(___mb_cur_max);
int darwin_mb_cur_max_function(void) { return (int)MB_CUR_MAX; }

struct darwin_lconv *darwin_localeconv_l(locale_t locale) DARWIN_SYMBOL(localeconv_l);
struct darwin_lconv *darwin_localeconv_l(locale_t locale) { return IN_LOCALE(locale, darwin_localeconv()); }

wint_t darwin_btowc_l(int c, locale_t locale) DARWIN_SYMBOL(btowc_l);
wint_t darwin_btowc_l(int c, locale_t locale) { return IN_LOCALE(locale, btowc(c)); }

int darwin_wctob_l(wint_t c, locale_t locale) DARWIN_SYMBOL(wctob_l);
int darwin_wctob_l(wint_t c, locale_t locale) { return IN_LOCALE(locale, wctob(c)); }

int darwin_mbtowc(wchar_t *out, const char *s, size_t n) DARWIN_SYMBOL(mbtowc);
int darwin_mbtowc(wchar_t *out, const char *s, size_t n) { return mbtowc(out, s, n); }

size_t darwin_wcsrtombs(char *out, const wchar_t **source, size_t length, mbstate_t *state) DARWIN_SYMBOL(wcsrtombs);
size_t darwin_wcsrtombs(char *out, const wchar_t **source, size_t length, mbstate_t *state) {
    return wcsrtombs(out, source, length, state);
}

int darwin_mbtowc_l(wchar_t *out, const char *s, size_t n, locale_t locale) DARWIN_SYMBOL(mbtowc_l);
int darwin_mbtowc_l(wchar_t *out, const char *s, size_t n, locale_t locale) { return IN_LOCALE(locale, mbtowc(out, s, n)); }

// A conversion state is Darwin's 128 bytes, which glibc's 8 fit in, and
// both start as zeros.
size_t darwin_mbrlen(const char *s, size_t n, mbstate_t *state) DARWIN_SYMBOL(mbrlen);
size_t darwin_mbrlen(const char *s, size_t n, mbstate_t *state) { return mbrlen(s, n, state); }

size_t darwin_mbrlen_l(const char *s, size_t n, mbstate_t *state, locale_t locale) DARWIN_SYMBOL(mbrlen_l);
size_t darwin_mbrlen_l(const char *s, size_t n, mbstate_t *state, locale_t locale) {
    return IN_LOCALE(locale, mbrlen(s, n, state));
}

int darwin_mbsinit(const mbstate_t *state) DARWIN_SYMBOL(mbsinit);
int darwin_mbsinit(const mbstate_t *state) { return mbsinit(state); }

size_t darwin_wcrtomb(char *out, wchar_t c, mbstate_t *state) DARWIN_SYMBOL(wcrtomb);
size_t darwin_wcrtomb(char *out, wchar_t c, mbstate_t *state) { return wcrtomb(out, c, state); }

size_t darwin_mbrtowc(wchar_t *out, const char *s, size_t n, mbstate_t *state) DARWIN_SYMBOL(mbrtowc);
size_t darwin_mbrtowc(wchar_t *out, const char *s, size_t n, mbstate_t *state) { return mbrtowc(out, s, n, state); }

size_t darwin_mbrtowc_l(wchar_t *out, const char *s, size_t n, mbstate_t *state, locale_t locale) DARWIN_SYMBOL(mbrtowc_l);
size_t darwin_mbrtowc_l(wchar_t *out, const char *s, size_t n, mbstate_t *state, locale_t locale) {
    return IN_LOCALE(locale, mbrtowc(out, s, n, state));
}

size_t darwin_mbsrtowcs_l(wchar_t *out, const char **source, size_t length, mbstate_t *state, locale_t locale)
    DARWIN_SYMBOL(mbsrtowcs_l);
size_t darwin_mbsrtowcs_l(wchar_t *out, const char **source, size_t length, mbstate_t *state, locale_t locale) {
    return IN_LOCALE(locale, mbsrtowcs(out, source, length, state));
}

size_t darwin_mbsnrtowcs_l(wchar_t *out, const char **source, size_t bytes, size_t length, mbstate_t *state, locale_t locale)
    DARWIN_SYMBOL(mbsnrtowcs_l);
size_t darwin_mbsnrtowcs_l(wchar_t *out, const char **source, size_t bytes, size_t length, mbstate_t *state, locale_t locale) {
    return IN_LOCALE(locale, mbsnrtowcs(out, source, bytes, length, state));
}

size_t darwin_wcrtomb_l(char *out, wchar_t c, mbstate_t *state, locale_t locale) DARWIN_SYMBOL(wcrtomb_l);
size_t darwin_wcrtomb_l(char *out, wchar_t c, mbstate_t *state, locale_t locale) { return IN_LOCALE(locale, wcrtomb(out, c, state)); }

size_t darwin_wcsnrtombs_l(char *out, const wchar_t **source, size_t characters, size_t length, mbstate_t *state, locale_t locale)
    DARWIN_SYMBOL(wcsnrtombs_l);
size_t darwin_wcsnrtombs_l(char *out, const wchar_t **source, size_t characters, size_t length, mbstate_t *state, locale_t locale) {
    return IN_LOCALE(locale, wcsnrtombs(out, source, characters, length, state));
}

int darwin_strcoll_l(const char *a, const char *b, locale_t locale) DARWIN_SYMBOL(strcoll_l);
int darwin_strcoll_l(const char *a, const char *b, locale_t locale) { return IN_LOCALE(locale, strcoll(a, b)); }

size_t darwin_strxfrm_l(char *out, const char *s, size_t n, locale_t locale) DARWIN_SYMBOL(strxfrm_l);
size_t darwin_strxfrm_l(char *out, const char *s, size_t n, locale_t locale) { return IN_LOCALE(locale, strxfrm(out, s, n)); }

int darwin_wcscoll_l(const wchar_t *a, const wchar_t *b, locale_t locale) DARWIN_SYMBOL(wcscoll_l);
int darwin_wcscoll_l(const wchar_t *a, const wchar_t *b, locale_t locale) { return IN_LOCALE(locale, wcscoll(a, b)); }

size_t darwin_wcsxfrm_l(wchar_t *out, const wchar_t *s, size_t n, locale_t locale) DARWIN_SYMBOL(wcsxfrm_l);
size_t darwin_wcsxfrm_l(wchar_t *out, const wchar_t *s, size_t n, locale_t locale) { return IN_LOCALE(locale, wcsxfrm(out, s, n)); }

size_t darwin_strftime_l(char *out, size_t size, const char *format, const struct tm *time, locale_t locale) DARWIN_SYMBOL(strftime_l);
size_t darwin_strftime_l(char *out, size_t size, const char *format, const struct tm *time, locale_t locale) {
    return IN_LOCALE(locale, strftime(out, size, format, time));
}

long darwin_strtol_l(const char *s, char **end, int base, locale_t locale) DARWIN_SYMBOL(strtol_l);
long darwin_strtol_l(const char *s, char **end, int base, locale_t locale) { return IN_LOCALE(locale, strtol(s, end, base)); }

unsigned long darwin_strtoul_l(const char *s, char **end, int base, locale_t locale) DARWIN_SYMBOL(strtoul_l);
unsigned long darwin_strtoul_l(const char *s, char **end, int base, locale_t locale) { return IN_LOCALE(locale, strtoul(s, end, base)); }

long long darwin_strtoll_l(const char *s, char **end, int base, locale_t locale) DARWIN_SYMBOL(strtoll_l);
long long darwin_strtoll_l(const char *s, char **end, int base, locale_t locale) { return IN_LOCALE(locale, strtoll(s, end, base)); }

unsigned long long darwin_strtoull_l(const char *s, char **end, int base, locale_t locale) DARWIN_SYMBOL(strtoull_l);
unsigned long long darwin_strtoull_l(const char *s, char **end, int base, locale_t locale) {
    return IN_LOCALE(locale, strtoull(s, end, base));
}

// MARK: - Terminals

int perry_open_flags_to_linux(int flags);

int darwin_posix_openpt(int flags) DARWIN_SYMBOL(posix_openpt);
int darwin_posix_openpt(int flags) { return posix_openpt(perry_open_flags_to_linux(flags)); }

/// A pseudo-terminal pair (Xcode gives a program it runs one for its
/// console). Its window size is laid out alike on both systems; Darwin's
/// termios isn't, so the terminal keeps Linux's default settings.
int darwin_openpty(int *master, int *slave, char *name, const void *attributes, const struct winsize *size)
    DARWIN_SYMBOL(openpty);
int darwin_openpty(int *master, int *slave, char *name, const void *attributes, const struct winsize *size) {
    (void)attributes;
    return openpty(master, slave, name, NULL, size);
}

/// Darwin's termios: its flags and speeds are unsigned longs, its speeds the
/// baud rates themselves (B9600 is 9600), after 20 control characters.
struct darwin_termios {
    unsigned long c_iflag, c_oflag, c_cflag, c_lflag;
    unsigned char c_cc[20];
    unsigned long c_ispeed, c_ospeed;
};

unsigned long darwin_cfgetispeed(const struct darwin_termios *t) DARWIN_SYMBOL(cfgetispeed);
unsigned long darwin_cfgetispeed(const struct darwin_termios *t) { return t->c_ispeed; }
unsigned long darwin_cfgetospeed(const struct darwin_termios *t) DARWIN_SYMBOL(cfgetospeed);
unsigned long darwin_cfgetospeed(const struct darwin_termios *t) { return t->c_ospeed; }
int darwin_cfsetispeed(struct darwin_termios *t, unsigned long speed) DARWIN_SYMBOL(cfsetispeed);
int darwin_cfsetispeed(struct darwin_termios *t, unsigned long speed) { t->c_ispeed = speed; return 0; }
int darwin_cfsetospeed(struct darwin_termios *t, unsigned long speed) DARWIN_SYMBOL(cfsetospeed);
int darwin_cfsetospeed(struct darwin_termios *t, unsigned long speed) { t->c_ospeed = speed; return 0; }

/// Raw mode, with Darwin's flags: no input processing, no output
/// processing, no echo, canonical mode or signals, eight-bit characters,
/// and reads that return each byte.
void darwin_cfmakeraw(struct darwin_termios *t) DARWIN_SYMBOL(cfmakeraw);
void darwin_cfmakeraw(struct darwin_termios *t) {
    // IMAXBEL IXOFF INPCK BRKINT PARMRK ISTRIP INLCR IGNCR ICRNL IXON IGNPAR
    t->c_iflag &= ~(0x2000UL | 0x400 | 0x10 | 0x2 | 0x8 | 0x20 | 0x40 | 0x80 | 0x100 | 0x200 | 0x4);
    t->c_iflag |= 0x1;                                      // IGNBRK
    t->c_oflag &= ~0x1UL;                                   // OPOST
    // ECHO ECHOE ECHOK ECHONL ICANON ISIG IEXTEN NOFLSH TOSTOP PENDIN
    t->c_lflag &= ~(0x8UL | 0x2 | 0x4 | 0x10 | 0x100 | 0x80 | 0x400 | 0x80000000UL | 0x400000 | 0x20000000);
    t->c_cflag &= ~(0x300UL | 0x1000);                      // CSIZE PARENB
    t->c_cflag |= 0x300 | 0x800;                            // CS8 CREAD
    t->c_cc[16] = 1;                                        // VMIN
    t->c_cc[17] = 0;                                        // VTIME
}

/// A flag's bit in Darwin's termios and in Linux's.
struct termios_flag { unsigned long darwin; tcflag_t host; };

static const struct termios_flag termios_input_flags[] = {
    { 0x1, IGNBRK }, { 0x2, BRKINT }, { 0x4, IGNPAR }, { 0x8, PARMRK }, { 0x10, INPCK },
    { 0x20, ISTRIP }, { 0x40, INLCR }, { 0x80, IGNCR }, { 0x100, ICRNL }, { 0x200, IXON },
    { 0x400, IXOFF }, { 0x800, IXANY }, { 0x2000, IMAXBEL }, { 0x4000, IUTF8 },
};
static const struct termios_flag termios_output_flags[] = {
    { 0x1, OPOST }, { 0x2, ONLCR }, { 0x4, XTABS }, { 0x10, OCRNL }, { 0x20, ONOCR },
    { 0x40, ONLRET }, { 0x80, OFILL }, { 0x20000, OFDEL },
};
static const struct termios_flag termios_control_flags[] = {
    { 0x100, CS6 }, { 0x200, CS7 }, { 0x400, CSTOPB }, { 0x800, CREAD }, { 0x1000, PARENB },
    { 0x2000, PARODD }, { 0x4000, HUPCL }, { 0x8000, CLOCAL }, { 0x30000, CRTSCTS },
};
static const struct termios_flag termios_local_flags[] = {
    { 0x1, ECHOKE }, { 0x2, ECHOE }, { 0x4, ECHOK }, { 0x8, ECHO }, { 0x10, ECHONL },
    { 0x20, ECHOPRT }, { 0x40, ECHOCTL }, { 0x80, ISIG }, { 0x100, ICANON }, { 0x400, IEXTEN },
    { 0x800, EXTPROC }, { 0x400000, TOSTOP }, { 0x800000, FLUSHO }, { 0x20000000, PENDIN },
    { 0x80000000UL, NOFLSH },
};

/// Darwin's control characters' indices and Linux's.
static const struct { int darwin, host; } termios_characters[] = {
    { 0, VEOF }, { 1, VEOL }, { 2, VEOL2 }, { 3, VERASE }, { 4, VWERASE }, { 5, VKILL },
    { 6, VREPRINT }, { 8, VINTR }, { 9, VQUIT }, { 10, VSUSP }, { 12, VSTART }, { 13, VSTOP },
    { 14, VLNEXT }, { 15, VDISCARD }, { 16, VMIN }, { 17, VTIME },
};

/// Darwin's speeds are the baud rates; Linux's are codes.
static const struct { unsigned long baud; speed_t code; } termios_speeds[] = {
    { 0, B0 }, { 50, B50 }, { 75, B75 }, { 110, B110 }, { 134, B134 }, { 150, B150 }, { 200, B200 },
    { 300, B300 }, { 600, B600 }, { 1200, B1200 }, { 1800, B1800 }, { 2400, B2400 }, { 4800, B4800 },
    { 9600, B9600 }, { 19200, B19200 }, { 38400, B38400 }, { 57600, B57600 }, { 115200, B115200 },
    { 230400, B230400 },
};

#define COUNT(array) (sizeof(array) / sizeof((array)[0]))

static unsigned long termios_to_darwin(tcflag_t flags, const struct termios_flag *table, size_t count) {
    unsigned long result = 0;
    for (size_t i = 0; i < count; i++)
        if ((flags & table[i].host) == table[i].host && table[i].host)
            result |= table[i].darwin;
    return result;
}

static tcflag_t termios_to_linux(unsigned long flags, const struct termios_flag *table, size_t count) {
    tcflag_t result = 0;
    for (size_t i = 0; i < count; i++)
        if ((flags & table[i].darwin) == table[i].darwin)
            result |= table[i].host;
    return result;
}

/// A terminal's settings, in Darwin's termios. A disabled control character
/// is 0 on Linux and 0xff (_POSIX_VDISABLE) on Darwin.
int darwin_tcgetattr(int fd, struct darwin_termios *t) DARWIN_SYMBOL(tcgetattr);
int darwin_tcgetattr(int fd, struct darwin_termios *t) {
    struct termios linux_t;
    if (tcgetattr(fd, &linux_t) != 0)
        return -1;
    memset(t, 0, sizeof(*t));
    t->c_iflag = termios_to_darwin(linux_t.c_iflag, termios_input_flags, COUNT(termios_input_flags));
    t->c_oflag = termios_to_darwin(linux_t.c_oflag, termios_output_flags, COUNT(termios_output_flags));
    t->c_cflag = termios_to_darwin(linux_t.c_cflag, termios_control_flags, COUNT(termios_control_flags));
    t->c_lflag = termios_to_darwin(linux_t.c_lflag, termios_local_flags, COUNT(termios_local_flags));
    memset(t->c_cc, 0xff, sizeof(t->c_cc));
    for (size_t i = 0; i < COUNT(termios_characters); i++) {
        cc_t value = linux_t.c_cc[termios_characters[i].host];
        bool counted = termios_characters[i].darwin >= 16;    // VMIN and VTIME are numbers
        t->c_cc[termios_characters[i].darwin] = (value == 0 && !counted) ? 0xff : value;
    }
    speed_t input = cfgetispeed(&linux_t), output = cfgetospeed(&linux_t);
    for (size_t i = 0; i < COUNT(termios_speeds); i++) {
        if (termios_speeds[i].code == input)
            t->c_ispeed = termios_speeds[i].baud;
        if (termios_speeds[i].code == output)
            t->c_ospeed = termios_speeds[i].baud;
    }
    return 0;
}

static void apply_termios(struct termios *linux_t, const struct darwin_termios *t) {
    linux_t->c_iflag = termios_to_linux(t->c_iflag, termios_input_flags, COUNT(termios_input_flags));
    linux_t->c_oflag = termios_to_linux(t->c_oflag, termios_output_flags, COUNT(termios_output_flags));
    linux_t->c_cflag = termios_to_linux(t->c_cflag, termios_control_flags, COUNT(termios_control_flags));
    linux_t->c_lflag = termios_to_linux(t->c_lflag, termios_local_flags, COUNT(termios_local_flags));
    for (size_t i = 0; i < COUNT(termios_characters); i++) {
        cc_t value = t->c_cc[termios_characters[i].darwin];
        bool counted = termios_characters[i].darwin >= 16;
        linux_t->c_cc[termios_characters[i].host] = (value == 0xff && !counted) ? 0 : value;
    }
    for (size_t i = 0; i < COUNT(termios_speeds); i++) {
        if (termios_speeds[i].baud == t->c_ispeed)
            cfsetispeed(linux_t, termios_speeds[i].code);
        if (termios_speeds[i].baud == t->c_ospeed)
            cfsetospeed(linux_t, termios_speeds[i].code);
    }
}

/// Sets a terminal's settings from Darwin's termios: now (TCSANOW 0), after
/// output drains (1) or after it drains and input is discarded (2), alike on
/// both; TCSASOFT (0x10), which keeps the hardware settings, isn't kept.
int darwin_tcsetattr(int fd, int action, const struct darwin_termios *t) DARWIN_SYMBOL(tcsetattr);
int darwin_tcsetattr(int fd, int action, const struct darwin_termios *t) {
    struct termios linux_t;
    if (tcgetattr(fd, &linux_t) != 0)
        return -1;
    apply_termios(&linux_t, t);
    return tcsetattr(fd, action & ~0x10, &linux_t);
}

/// The child's standard streams share the slave as its controlling terminal.
/// Convert the guest settings before forking. A null pointer requests the
/// host's normal terminal defaults.
pid_t darwin_forkpty(int *master, char *name, const struct darwin_termios *attributes, const struct winsize *size)
    DARWIN_SYMBOL(forkpty);
pid_t darwin_forkpty(int *master, char *name, const struct darwin_termios *attributes, const struct winsize *size) {
    struct termios settings = {0};
    if (attributes)
        apply_termios(&settings, attributes);
    return forkpty(master, name, attributes ? &settings : NULL, size);
}

#undef COUNT

/// Discards a terminal's queued input or output: Darwin numbers the
/// queues 1 (TCIFLUSH), 2 (TCOFLUSH) and 3 (TCIOFLUSH), Linux from 0.
int darwin_tcflush(int fd, int queue) DARWIN_SYMBOL(tcflush);
int darwin_tcflush(int fd, int queue) {
    if (queue < 1 || queue > 3) {
        errno = EINVAL;
        return -1;
    }
    return tcflush(fd, queue - 1);
}

int darwin_tcsetpgrp(int fd, pid_t group) DARWIN_SYMBOL(tcsetpgrp);
int darwin_tcsetpgrp(int fd, pid_t group) { return tcsetpgrp(fd, group); }

struct ttyent *darwin_getttynam(const char *name) DARWIN_SYMBOL(getttynam);
struct ttyent *darwin_getttynam(const char *name) { return getttynam(name); }

char *darwin_ttyname(int fd) DARWIN_SYMBOL(ttyname);
char *darwin_ttyname(int fd) { return ttyname(fd); }

/// A terminal's name into the caller's buffer; the error is returned, in
/// Darwin's numbers.
int darwin_ttyname_r(int fd, char *buffer, size_t size) DARWIN_SYMBOL(ttyname_r);
int darwin_ttyname_r(int fd, char *buffer, size_t size) {
    return perry_darwin_errno_from_linux(ttyname_r(fd, buffer, size));
}

// MARK: - Groups

/// The process's supplementary groups: Darwin's count is an int, glibc's a
/// size_t, so a negative one is refused rather than widened.
int darwin_setgroups(int count, const gid_t *groups) DARWIN_SYMBOL(setgroups);
int darwin_setgroups(int count, const gid_t *groups) {
    if (count < 0) {
        errno = EINVAL;
        return -1;
    }
    return setgroups((size_t)count, groups);
}

// MARK: - Strings

// dirname_r: the directory part of a path, as dirname gives it, into the
// caller's buffer of Darwin's PATH_MAX (1024) bytes; the path is left as it
// is. "." for a path without a slash, "/" for the root's. ENAMETOOLONG for
// a result too long for the buffer.
char *darwin_dirname_r(const char *path, char *buffer) DARWIN_SYMBOL(dirname_r);
char *darwin_dirname_r(const char *path, char *buffer) {
    const char *result = ".";
    size_t length = 1;
    if (path && *path) {
        const char *end = path + strlen(path) - 1;
        // Past slashes at the end, then the last name.
        while (end > path && *end == '/')
            end--;
        while (end > path && *end != '/')
            end--;
        if (*end == '/') {
            // Past the slashes before the last name; the root keeps one.
            while (end > path && *end == '/')
                end--;
            result = path;
            length = (size_t)(end - path) + 1;
        }
    }
    if (length >= 1024) {
        errno = ENAMETOOLONG;
        return NULL;
    }
    memcpy(buffer, result, length);
    buffer[length] = '\0';
    return buffer;
}

// basename_r: the last name of a path, as basename gives it, into the
// caller's buffer of Darwin's PATH_MAX (1024) bytes (Swift Testing names its
// source files with it). "." for an empty path, "/" for the root's.
// ENAMETOOLONG for a result too long for the buffer.
char *darwin_basename_r(const char *path, char *buffer) DARWIN_SYMBOL(basename_r);
char *darwin_basename_r(const char *path, char *buffer) {
    const char *result = ".";
    size_t length = 1;
    if (path && *path) {
        const char *end = path + strlen(path) - 1;
        // Past slashes at the end; the root keeps one.
        while (end > path && *end == '/')
            end--;
        const char *start = end;
        while (start > path && start[-1] != '/')
            start--;
        result = start;
        length = (size_t)(end - start) + 1;
    }
    if (length >= 1024) {
        errno = ENAMETOOLONG;
        return NULL;
    }
    memcpy(buffer, result, length);
    buffer[length] = '\0';
    return buffer;
}

// Darwin callers may free the input before using the directory.
#if !defined(__aarch64__)
char *darwin_dirname(const char *path) DARWIN_SYMBOL(dirname);
char *darwin_dirname(const char *path) {
    static _Thread_local char buffer[1024];
    return darwin_dirname_r(path, buffer);
}
#endif

#if !defined(__aarch64__) && !defined(__x86_64__)
char *darwin_basename(const char *path) DARWIN_SYMBOL(basename);
char *darwin_basename(const char *path) {
    static _Thread_local char buffer[1024];
    return darwin_basename_r(path, buffer);
}
#endif

// The XSI form, returning an error number.
int darwin_strerror_r(int error, char *buffer, size_t length) DARWIN_SYMBOL(strerror_r);
int darwin_strerror_r(int error, char *buffer, size_t length) {
    const char *message = strerror(perry_linux_errno_from_darwin(error));
    if (!buffer || length == 0)
        return ERANGE;
    snprintf(buffer, length, "%s", message);
    return strlen(message) < length ? 0 : ERANGE;
}

// Darwin's ctype: a character's class bits, from _DefaultRuneLocale.
extern struct { char magic[8]; char encoding[32]; void *get, *put; int32_t invalid; uint32_t runetype[256]; }
    darwin_DefaultRuneLocale __asm__("__DefaultRuneLocale");

unsigned long darwin_maskrune(int c, unsigned long mask) DARWIN_SYMBOL(__maskrune);
unsigned long darwin_maskrune(int c, unsigned long mask) {
    return c >= 0 && c < 256 ? darwin_DefaultRuneLocale.runetype[c] & mask : 0;
}

int darwin___tolower(int c) DARWIN_SYMBOL(__tolower);
int darwin___tolower(int c) { return c >= 0 && c < 256 ? PERRY_TOLOWER(c) : c; }

int darwin___toupper(int c) DARWIN_SYMBOL(__toupper);
int darwin___toupper(int c) { return c >= 0 && c < 256 ? PERRY_TOUPPER(c) : c; }

// The same in a locale given: a character or a wide character, whose
// classes past the first 256 none here has.
unsigned long darwin_maskrune_l(int c, unsigned long mask, locale_t locale) DARWIN_SYMBOL(__maskrune_l);
unsigned long darwin_maskrune_l(int c, unsigned long mask, locale_t locale) { (void)locale; return darwin_maskrune(c, mask); }

int darwin___tolower_l(int c, locale_t locale) DARWIN_SYMBOL(___tolower_l);
int darwin___tolower_l(int c, locale_t locale) { return IN_LOCALE(locale, (int)(c >= 0 && c < 256 ? PERRY_TOLOWER(c) : towlower(c))); }

int darwin___toupper_l(int c, locale_t locale) DARWIN_SYMBOL(___toupper_l);
int darwin___toupper_l(int c, locale_t locale) { return IN_LOCALE(locale, (int)(c >= 0 && c < 256 ? PERRY_TOUPPER(c) : towupper(c))); }

// The fortified strlcpy and strlcat: abort if the size given exceeds the
// destination's.
size_t darwin_strlcpy_chk(char *destination, const char *source, size_t size, size_t destination_size)
    DARWIN_SYMBOL(__strlcpy_chk);
size_t darwin_strlcpy_chk(char *destination, const char *source, size_t size, size_t destination_size) {
    if (size > destination_size) abort();
    return strlcpy(destination, source, size);
}

size_t darwin_strlcat_chk(char *destination, const char *source, size_t size, size_t destination_size)
    DARWIN_SYMBOL(__strlcat_chk);
size_t darwin_strlcat_chk(char *destination, const char *source, size_t size, size_t destination_size) {
    if (size > destination_size) abort();
    return strlcat(destination, source, size);
}

// Darwin returns NULL for an empty needle, where glibc returns the haystack.
void *darwin_memmem(const void *haystack, size_t length, const void *needle, size_t size) DARWIN_SYMBOL(memmem);
void *darwin_memmem(const void *haystack, size_t length, const void *needle, size_t size) {
    if (!size || size > length) return NULL;
    return memmem(haystack, length, needle, size);
}

// strnstr: the first place the needle occurs in at most `length` bytes of the
// haystack, which also ends at its null (glibc has no strnstr). Xcode's
// documentation preferences look a path up with it.
char *darwin_strnstr(const char *haystack, const char *needle, size_t length) DARWIN_SYMBOL(strnstr);
char *darwin_strnstr(const char *haystack, const char *needle, size_t length) {
    size_t needle_length = strlen(needle);
    if (needle_length == 0) return (char *)haystack;
    for (; length >= needle_length && *haystack; haystack++, length--) {
        if (*haystack == *needle && strncmp(haystack, needle, needle_length) == 0) return (char *)haystack;
    }
    return NULL;
}

// MARK: - Configuration strings

enum {
    DARWIN_CS_PATH = 1,
    DARWIN_CS_DARWIN_USER_DIR = 65536,
    DARWIN_CS_DARWIN_USER_TEMP_DIR = 65537,
    DARWIN_CS_DARWIN_USER_CACHE_DIR = 65538,
};

// The per-user directories are the temporary directory, as NSTemporaryDirectory
// gives it, and its caches; each ends in a slash, as on Darwin.
size_t darwin_confstr(int name, char *buffer, size_t length) DARWIN_SYMBOL(confstr);
size_t darwin_confstr(int name, char *buffer, size_t length) {
    char value[PATH_MAX];
    const char *temporary = getenv("TMPDIR");
    if (!temporary || !*temporary) temporary = "/tmp/";
    const char *slash = temporary[strlen(temporary) - 1] == '/' ? "" : "/";
    switch (name) {
    case DARWIN_CS_PATH:
        return confstr(_CS_PATH, buffer, length);
    case DARWIN_CS_DARWIN_USER_DIR:
    case DARWIN_CS_DARWIN_USER_TEMP_DIR:
        snprintf(value, sizeof value, "%s%s", temporary, slash);
        break;
    case DARWIN_CS_DARWIN_USER_CACHE_DIR:
        snprintf(value, sizeof value, "%s%sCaches/", temporary, slash);
        break;
    default:
        errno = EINVAL;
        return 0;
    }
    if (buffer && length) snprintf(buffer, length, "%s", value);
    return strlen(value) + 1;
}

// libSystem's _dirhelper, which gives a program its per-user directories
// by number as confstr does by name: 0 the user's, 1 the temporary one and
// 2 the caches. Chromium asks for them this way. The caches directory is
// made, as the Mac's is before it is handed out.
char *darwin_dirhelper(int which, char *buffer, size_t length) DARWIN_SYMBOL(_dirhelper);
char *darwin_dirhelper(int which, char *buffer, size_t length) {
    static const int names[] = { DARWIN_CS_DARWIN_USER_DIR, DARWIN_CS_DARWIN_USER_TEMP_DIR, DARWIN_CS_DARWIN_USER_CACHE_DIR };
    if (which < 0 || which > 2 || !buffer) {
        errno = EINVAL;
        return NULL;
    }
    size_t needed = darwin_confstr(names[which], buffer, length);
    if (!needed || needed > length) {
        errno = ERANGE;
        return NULL;
    }
    if (which == 2) {
        char directory[PATH_MAX];
        snprintf(directory, sizeof directory, "%s", buffer);
        directory[strlen(directory) - 1] = '\0';
        mkdir(directory, 0700);
    }
    return buffer;
}

// MARK: - Random numbers

void darwin_srandomdev(void) DARWIN_SYMBOL(srandomdev);
void darwin_srandomdev(void) { srandom(arc4random()); }

// arc4random_stir: glibc's arc4random takes the kernel's randomness for
// itself as it needs it, so there is nothing to stir in.
void darwin_arc4random_stir(void) DARWIN_SYMBOL(arc4random_stir);
void darwin_arc4random_stir(void) {}

// MARK: - sysctl

enum { CTL_KERN = 1, CTL_HW = 6, CTL_USER = 8, USER_CS_PATH = 1, KERN_OSTYPE = 1, KERN_OSRELEASE = 2, KERN_PROC = 14, KERN_BOOTTIME = 21,
       KERN_EXEC = 45, KERN_OSVERSION = 65, KERN_MEMORYSTATUS_LEVEL = 0x10000,
       HW_MACHINE = 1, HW_MODEL = 2, HW_NCPU = 3, HW_PHYSMEM = 5, HW_PAGESIZE = 7, HW_MEMSIZE = 24, HW_AVAILCPU = 25 };

// Dynamic nodes such as kern.memorystatus_level have no fixed Darwin
// number. Their identifiers need only be stable across lookup and use.
int darwin_sysctlnametomib(const char *name, int *mib, size_t *length) DARWIN_SYMBOL(sysctlnametomib);
int darwin_sysctlnametomib(const char *name, int *mib, size_t *length) {
    static const struct { const char *name; int path[2]; } nodes[] = {
        {"kern.memorystatus_level", {CTL_KERN, KERN_MEMORYSTATUS_LEVEL}},
        {"kern.ostype", {CTL_KERN, KERN_OSTYPE}},
        {"kern.osrelease", {CTL_KERN, KERN_OSRELEASE}},
        {"kern.osversion", {CTL_KERN, KERN_OSVERSION}},
        {"kern.boottime", {CTL_KERN, KERN_BOOTTIME}},
        {"hw.machine", {CTL_HW, HW_MACHINE}},
        {"hw.model", {CTL_HW, HW_MODEL}},
        {"hw.ncpu", {CTL_HW, HW_NCPU}},
        {"hw.memsize", {CTL_HW, HW_MEMSIZE}},
        {"hw.physmem", {CTL_HW, HW_PHYSMEM}},
        {"hw.pagesize", {CTL_HW, HW_PAGESIZE}},
    };
    if (!name || !length) {
        errno = EINVAL;
        return -1;
    }
    for (size_t i = 0; i < sizeof(nodes) / sizeof(nodes[0]); i++) {
        if (strcmp(name, nodes[i].name) != 0)
            continue;
        if (mib && *length < 2) {
            errno = ENOMEM;
            return -1;
        }
        if (mib)
            memcpy(mib, nodes[i].path, sizeof(nodes[i].path));
        *length = 2;
        return 0;
    }
    errno = ENOENT;
    return -1;
}

int darwin_sysctlbyname(const char *name, void *old, size_t *old_length, const void *new_value, size_t new_length)
    __asm__("_sysctlbyname");

// Darwin names its network interfaces en0, en1...: apps look for the Wi-Fi
// one as en0, which here is the first interface that is not the loopback.
unsigned darwin_if_nametoindex(const char *name) DARWIN_SYMBOL(if_nametoindex);
unsigned darwin_if_nametoindex(const char *name) {
    unsigned index = if_nametoindex(name);
    if (index || !name || strcmp(name, "en0") != 0)
        return index;
    struct if_nameindex *all = if_nameindex();
    if (!all)
        return 0;
    for (struct if_nameindex *entry = all; entry->if_index; entry++) {
        if (strcmp(entry->if_name, "lo") != 0) {
            index = entry->if_index;
            break;
        }
    }
    if_freenameindex(all);
    return index;
}

// The route table's interface list for one interface (CTL_NET, PF_ROUTE, 0,
// AF_LINK, NET_RT_IFLIST, index), which apps read a MAC address from: an
// if_msghdr (112 bytes) and its link-level sockaddr_dl. As on iOS 7 and later
// the address is always 02:00:00:00:00:00.
static int interface_list(const int *names, void *old, size_t *old_length) {
    char name[IF_NAMESIZE];
    if (!old_length || !if_indextoname((unsigned)names[5], name)) {
        errno = ENOENT;
        return -1;
    }
    unsigned char message[112 + 20];
    memset(message, 0, sizeof(message));
    uint16_t message_length = sizeof(message), index = (uint16_t)names[5];
    memcpy(message, &message_length, 2);
    message[2] = 5;   // RTM_VERSION
    message[3] = 0xe; // RTM_IFINFO
    int32_t addresses = 0x10; // RTA_IFP
    memcpy(message + 4, &addresses, 4);
    memcpy(message + 12, &index, 2);
    unsigned char *link = message + 112;
    link[0] = 20;   // sdl_len
    link[1] = 18;   // AF_LINK
    memcpy(link + 2, &index, 2);
    link[4] = 6;    // IFT_ETHER
    link[5] = 0;    // sdl_nlen
    link[6] = 6;    // sdl_alen
    link[8] = 0x02;
    if (old && *old_length < sizeof(message)) {
        errno = ENOMEM;
        return -1;
    }
    if (old)
        memcpy(old, message, sizeof(message));
    *old_length = sizeof(message);
    return 0;
}

// The names sysctlbyname answers, by number, and the standard utilities'
// path (user.cs_path); and a process's information, by its id.

#if defined(__LP64__)
int darwin_proc_pidpath(int pid, char *buffer, uint32_t size) DARWIN_SYMBOL(proc_pidpath);

// Darwin's PROC_PIDTBSDINFO record. The two names have different limits.
struct darwin_proc_bsdinfo {
    uint32_t flags, status, xstatus, pid, ppid;
    uint32_t uid, gid, ruid, rgid, svuid, svgid, reserved;
    char comm[16], name[32];
    uint32_t nfiles, pgid, jobc, tdev, tpgid;
    int32_t nice;
    uint64_t start_sec, start_usec;
};
_Static_assert(sizeof(struct darwin_proc_bsdinfo) == 136, "proc_bsdinfo layout");

// Read /proc once for either a zeroed kinfo_proc or a proc_bsdinfo.
static int process_information(int pid, unsigned char *info, struct darwin_proc_bsdinfo *bsd) {
    char path[64], line[256], name[33] = "", state = 0;
    int parent = 0, tracer = 0, found = 0;
    unsigned uid[3] = {0}, gid[3] = {0}, slots = 0;
    snprintf(path, sizeof(path), "/proc/%d/status", pid);
    FILE *status = fopen(path, "r");
    if (!status)
        return 0;
    while (fgets(line, sizeof(line), status)) {
        if (sscanf(line, "Name: %16[^\n]", name) == 1 || sscanf(line, "State: %c", &state) == 1)
            found = 1;
        sscanf(line, "FDSize: %u", &slots);
        sscanf(line, "PPid: %d", &parent);
        sscanf(line, "TracerPid: %d", &tracer);
        sscanf(line, "Uid: %u %u %u", &uid[0], &uid[1], &uid[2]);
        sscanf(line, "Gid: %u %u %u", &gid[0], &gid[1], &gid[2]);
    }
    fclose(status);
    if (!found)
        return 0;
    // The program's own name, not that of the loader running it.
    char own[4096];
    if (pid == getpid() && darwin_proc_pidpath(pid, own, sizeof(own)) > 0) {
        const char *last = strrchr(own, '/');
        snprintf(name, sizeof(name), "%.32s", last ? last + 1 : own);
    }

    // The start, in ticks since boot, is the 20th field after the name.
    unsigned long long ticks = 0;
    char text[1024];
    snprintf(path, sizeof(path), "/proc/%d/stat", pid);
    FILE *stat = fopen(path, "r");
    if (stat) {
        size_t length = fread(text, 1, sizeof(text) - 1, stat);
        text[length] = 0;
        fclose(stat);
        char *field = strrchr(text, ')');
        for (int i = 0; field && i < 20; i++)
            field = strchr(field + 1, ' ');
        if (field)
            ticks = strtoull(field + 1, NULL, 10);
    }
    struct timespec now, boot;
    clock_gettime(CLOCK_REALTIME, &now);
    clock_gettime(CLOCK_BOOTTIME, &boot);
    double started = (now.tv_sec - boot.tv_sec) + (now.tv_nsec - boot.tv_nsec) / 1e9 + (double)ticks / sysconf(_SC_CLK_TCK);
    int64_t seconds = (int64_t)started;
    int32_t microseconds = (int32_t)((started - seconds) * 1e6);

    // P_LP64 and P_EXEC; P_TRACED while a debugger is attached.
    int32_t flags = 0x4 | 0x4000 | (tracer ? 0x800 : 0);
    // SRUN, SSTOP, SZOMB.
    unsigned char proc_state = state == 'T' || state == 't' ? 4 : state == 'Z' ? 5 : 2;
    int32_t group = getpgid(pid), terminal = -1;
    if (bsd) {
        // PROC_FLAG_LP64 and PROC_FLAG_TRACED differ from kinfo_proc's flags.
        *bsd = (struct darwin_proc_bsdinfo){
            .flags = 0x10 | (tracer ? 2 : 0), .status = proc_state,
            .pid = pid, .ppid = parent, .pgid = group,
            .uid = uid[1], .gid = gid[1], .ruid = uid[0], .rgid = gid[0],
            .svuid = uid[2], .svgid = gid[2], .nfiles = slots,
            .tdev = terminal, .nice = getpriority(PRIO_PROCESS, pid),
            .start_sec = seconds, .start_usec = microseconds,
        };
        snprintf(bsd->comm, sizeof(bsd->comm), "%.15s", name);
        snprintf(bsd->name, sizeof(bsd->name), "%.31s", name);
        return 1;
    }
    info[36] = proc_state;
    int16_t groups = 1;
    memcpy(info, &seconds, 8);
    memcpy(info + 8, &microseconds, 4);
    memcpy(info + 32, &flags, 4);
    memcpy(info + 40, &pid, 4);
    memcpy(info + 243, name, strnlen(name, 16));
    memcpy(info + 392, &uid[0], 4);
    memcpy(info + 396, &uid[2], 4);
    memcpy(info + 400, &gid[0], 4);
    memcpy(info + 404, &gid[2], 4);
    memcpy(info + 420, &uid[1], 4);
    memcpy(info + 424, &groups, 2);
    memcpy(info + 428, &gid[1], 4);
    memcpy(info + 560, &parent, 4);
    memcpy(info + 564, &group, 4);
    memcpy(info + 572, &terminal, 4);
    return 1;
}

int darwin_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int size) DARWIN_SYMBOL(proc_pidinfo);
int darwin_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int size) {
    struct darwin_proc_bsdinfo info;
    if (flavor != 3) { // PROC_PIDTBSDINFO
        errno = EINVAL;
        return 0;
    }
    if (size < (int)sizeof(info) || !buffer) {
        errno = size < (int)sizeof(info) ? ENOMEM : EFAULT;
        return 0;
    }
    if (!process_information(pid, NULL, &info)) {
        if (errno == ENOENT)
            errno = ESRCH;
        return 0;
    }
    memcpy(buffer, &info, sizeof(info));
    return sizeof(info);
}

/// int proc_listallpids(void *buffer, int buffersize): the ids of the
/// processes there are, those /proc lists, as many as fit. With no buffer,
/// how many there are; else how many were written; -1 where /proc cannot
/// be read.
int darwin_proc_listallpids(void *buffer, int size) DARWIN_SYMBOL(proc_listallpids);
int darwin_proc_listallpids(void *buffer, int size) {
    DIR *processes = opendir("/proc");
    if (!processes)
        return -1;
    int count = 0, room = buffer && size > 0 ? size / (int)sizeof(int) : 0;
    struct dirent *entry;
    while ((entry = readdir(processes))) {
        char *end = NULL;
        long pid = strtol(entry->d_name, &end, 10);
        if (end == entry->d_name || *end || pid <= 0)
            continue;
        if (buffer) {
            if (count == room)
                break;
            ((int *)buffer)[count] = (int)pid;
        }
        count++;
    }
    closedir(processes);
    return count;
}
#endif

int darwin_sysctl(const int *names, unsigned count, void *old, size_t *old_length, void *new_value, size_t new_length)
    DARWIN_SYMBOL(sysctl);
int darwin_sysctl(const int *names, unsigned count, void *old, size_t *old_length, void *new_value, size_t new_length) {
    if (count < 2) {
        errno = EINVAL;
        return -1;
    }
    const char *name = NULL;
    if (names[0] == 4 && count == 6 && names[1] == 17 && names[3] == 18 && names[4] == 3)
        return interface_list(names, old, old_length);
    if (names[0] == CTL_KERN) {
        switch (names[1]) {
        case KERN_MEMORYSTATUS_LEVEL: name = "kern.memorystatus_level"; break;
        case KERN_OSTYPE: name = "kern.ostype"; break;
        case KERN_OSRELEASE: name = "kern.osrelease"; break;
        case KERN_OSVERSION: name = "kern.osversion"; break;
        case KERN_BOOTTIME: name = "kern.boottime"; break;
        case KERN_EXEC: {
            // Rosetta's path, as Mac OS X 10.5's kernel on Intel has it for
            // the PowerPC handler (kern.exec): its libobjc reads no image's
            // categories when the answer is empty.
            static const char handler[] = "/usr/libexec/oah/translate";
            if (!old_length)
                return -1;
            if (old) {
                if (*old_length < sizeof(handler)) {
                    errno = ENOMEM;
                    return -1;
                }
                memcpy(old, handler, sizeof(handler));
            }
            *old_length = sizeof(handler) - 1;
            return 0;
        }
        case KERN_PROC: {
            // struct kinfo_proc is 648 bytes on arm64, 492 on armv7.
            if (!old_length)
                return -1;
            if (old)
                memset(old, 0, *old_length < PERRY_KINFO_PROC_SIZE ? *old_length : PERRY_KINFO_PROC_SIZE);
#if defined(__LP64__)
            // KERN_PROC_PID: nothing for a process there isn't.
            if (count == 4 && names[2] == 1 && old && *old_length >= PERRY_KINFO_PROC_SIZE
                && !process_information(names[3], old, NULL)) {
                *old_length = 0;
                return 0;
            }
#endif
            *old_length = PERRY_KINFO_PROC_SIZE;
            return 0;
        }
        }
    } else if (names[0] == CTL_USER && names[1] == USER_CS_PATH) {
        // The standard utilities' search path, as confstr gives it.
        if (!old_length)
            return -1;
        size_t length = confstr(_CS_PATH, NULL, 0);
        if (old && *old_length < length) {
            errno = ENOMEM;
            return -1;
        }
        if (old)
            confstr(_CS_PATH, old, length);
        *old_length = length;
        return 0;
    } else if (names[0] == CTL_HW) {
        switch (names[1]) {
        case HW_MACHINE: name = "hw.machine"; break;
        case HW_MODEL: name = "hw.model"; break;
        case HW_NCPU: case HW_AVAILCPU: name = "hw.ncpu"; break;
        case HW_PHYSMEM: name = "hw.physmem"; break;
        case HW_MEMSIZE: name = "hw.memsize"; break;
        case HW_PAGESIZE: {
            int32_t size = PERRY_PAGE_SIZE;
            if (!old_length)
                return -1;
            if (old && *old_length >= sizeof(size))
                memcpy(old, &size, sizeof(size));
            *old_length = sizeof(size);
            return 0;
        }
        }
    }
    if (!name) {
        errno = ENOENT;
        return -1;
    }
    return darwin_sysctlbyname(name, old, old_length, new_value, new_length);
}

// MARK: - ioctl

// The requests whose numbers differ, called through a variadic thunk.
int perry_ioctl(int fd, unsigned long request, va_list arguments) {
    unsigned long linux_request;
    switch (request) {
    case 0x4004667f: linux_request = FIONREAD; break;
    case 0x8004667e: linux_request = FIONBIO; break;
    case 0x8004667d: linux_request = FIOASYNC; break;
    case 0x20006601: return ioctl(fd, FIOCLEX);
    case 0x20006602: return ioctl(fd, FIONCLEX);
    case 0x40087468: linux_request = TIOCGWINSZ; break;
    case 0x80087467: linux_request = TIOCSWINSZ; break;
    case 0x40047477: linux_request = TIOCGPGRP; break;
    case 0x80047476: linux_request = TIOCSPGRP; break;
    case 0x20007454: return grantpt(fd);  // TIOCPTYGRANT
    case 0x20007452: return unlockpt(fd); // TIOCPTYUNLK
    case 0x40807453: { // TIOCPTYGNAME has a 128-byte output buffer.
        char *name = va_arg(arguments, char *);
        if (!name) {
            errno = EFAULT;
            return -1;
        }
        int error = ptsname_r(fd, name, 128);
        if (!error) return 0;
        errno = error;
        return -1;
    }
    case 0x20007471: return ioctl(fd, TIOCNOTTY);
    // Darwin's takes no argument; Linux's 0 doesn't take the terminal from
    // another session.
    case 0x20007461: return ioctl(fd, TIOCSCTTY, 0);
    default:
        errno = ENOTTY;
        return -1;
    }
    return ioctl(fd, linux_request, va_arg(arguments, void *));
}

// MARK: - Logging and atomics

// The Apple System Log: messages go to stderr.
int perry_asl_log(void *client, void *message, int level, const char *format, va_list arguments) {
    (void)client; (void)message; (void)level;
    vfprintf(stderr, format, arguments);
    fputc('\n', stderr);
    return 0;
}

void *darwin_asl_new(uint32_t type) DARWIN_SYMBOL(asl_new);
void darwin_asl_release(void *object) DARWIN_SYMBOL(asl_release);

// A client only identifies the caller; its messages go to stderr too, and
// files added as outputs get nothing more.
void *darwin_asl_open(const char *ident, const char *facility, uint32_t options) DARWIN_SYMBOL(asl_open);
void *darwin_asl_open(const char *ident, const char *facility, uint32_t options) {
    (void)ident; (void)facility; (void)options;
    return darwin_asl_new(5); // ASL_TYPE_CLIENT
}

void darwin_asl_close(void *client) DARWIN_SYMBOL(asl_close);
void darwin_asl_close(void *client) { darwin_asl_release(client); }

// Every level passes the filter; the previous filter is reported as that.
int darwin_asl_set_filter(void *client, int filter) DARWIN_SYMBOL(asl_set_filter);
int darwin_asl_set_filter(void *client, int filter) {
    (void)client; (void)filter;
    return 0xff;
}

int darwin_asl_add_output_file(void *client, int fd, const char *message_format, const char *time_format, int filter,
                               int encoding) DARWIN_SYMBOL(asl_add_output_file);
int darwin_asl_add_output_file(void *client, int fd, const char *message_format, const char *time_format, int filter,
                               int encoding) {
    (void)client; (void)fd; (void)message_format; (void)time_format; (void)filter; (void)encoding;
    return 0;
}

int darwin_asl_add_log_file(void *client, int fd) DARWIN_SYMBOL(asl_add_log_file);
int darwin_asl_add_log_file(void *client, int fd) {
    (void)client; (void)fd;
    return 0;
}

int darwin_asl_remove_log_file(void *client, int fd) DARWIN_SYMBOL(asl_remove_log_file);
int darwin_asl_remove_log_file(void *client, int fd) {
    (void)client; (void)fd;
    return 0;
}

int32_t darwin_OSAtomicOr32Barrier(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicOr32Barrier);
int32_t darwin_OSAtomicOr32Barrier(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_or_fetch(value, mask, __ATOMIC_SEQ_CST); }

// Bit n counts from the most significant bit of the first byte, as Darwin's.
bool darwin_OSAtomicTestAndClearBarrier(uint32_t n, volatile void *address) DARWIN_SYMBOL(OSAtomicTestAndClearBarrier);
bool darwin_OSAtomicTestAndClearBarrier(uint32_t n, volatile void *address) {
    volatile uint8_t *byte = (volatile uint8_t *)address + (n >> 3);
    uint8_t mask = (uint8_t)(0x80u >> (n & 7));
    return (__atomic_fetch_and(byte, (uint8_t)~mask, __ATOMIC_SEQ_CST) & mask) != 0;
}

// The rest of OSAtomic's value operations, all sequentially consistent: those
// that give the new value, those that give the old (Orig), and the bit
// operations.
int32_t darwin_OSAtomicAnd32(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicAnd32);
int32_t darwin_OSAtomicAnd32(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_and_fetch(value, mask, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicAnd32Orig(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicAnd32Orig);
int32_t darwin_OSAtomicAnd32Orig(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_fetch_and(value, mask, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicOr32(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicOr32);
int32_t darwin_OSAtomicOr32(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_or_fetch(value, mask, __ATOMIC_SEQ_CST); }

// The generic atomics compiler-rt has in libSystem, which compilers call for
// objects of any size: __atomic_load(size, source, destination, order) and
// the rest. Sizes the processor does atomically use its instructions, as
// inline atomics on the same objects do; other sizes take one of a set of
// locks chosen by the object's address. Every access to such an object goes
// through these, so they agree.
enum { ATOMIC_LOCK_COUNT = 64 };
static pthread_mutex_t atomic_locks[ATOMIC_LOCK_COUNT];
static pthread_once_t atomic_locks_once = PTHREAD_ONCE_INIT;

static void atomic_locks_init(void) {
    for (int i = 0; i < ATOMIC_LOCK_COUNT; i++)
        pthread_mutex_init(&atomic_locks[i], NULL);
}

static pthread_mutex_t *atomic_lock_for(const void *address) {
    pthread_once(&atomic_locks_once, atomic_locks_init);
    return &atomic_locks[((uintptr_t)address >> 4) % ATOMIC_LOCK_COUNT];
}

static bool atomic_lock_free(size_t size, const void *address) {
    return (size == 1 || size == 2 || size == 4 || size == 8) && ((uintptr_t)address & (size - 1)) == 0;
}

void darwin_atomic_load(size_t size, void *source, void *destination, int order) DARWIN_SYMBOL(__atomic_load);
void darwin_atomic_load(size_t size, void *source, void *destination, int order) {
    (void)order;
    if (atomic_lock_free(size, source)) {
        switch (size) {
        case 1: *(uint8_t *)destination = __atomic_load_n((uint8_t *)source, __ATOMIC_SEQ_CST); return;
        case 2: *(uint16_t *)destination = __atomic_load_n((uint16_t *)source, __ATOMIC_SEQ_CST); return;
        case 4: *(uint32_t *)destination = __atomic_load_n((uint32_t *)source, __ATOMIC_SEQ_CST); return;
        default: *(uint64_t *)destination = __atomic_load_n((uint64_t *)source, __ATOMIC_SEQ_CST); return;
        }
    }
    pthread_mutex_t *lock = atomic_lock_for(source);
    pthread_mutex_lock(lock);
    memcpy(destination, source, size);
    pthread_mutex_unlock(lock);
}

void darwin_atomic_store(size_t size, void *destination, void *source, int order) DARWIN_SYMBOL(__atomic_store);
void darwin_atomic_store(size_t size, void *destination, void *source, int order) {
    (void)order;
    if (atomic_lock_free(size, destination)) {
        switch (size) {
        case 1: __atomic_store_n((uint8_t *)destination, *(uint8_t *)source, __ATOMIC_SEQ_CST); return;
        case 2: __atomic_store_n((uint16_t *)destination, *(uint16_t *)source, __ATOMIC_SEQ_CST); return;
        case 4: __atomic_store_n((uint32_t *)destination, *(uint32_t *)source, __ATOMIC_SEQ_CST); return;
        default: __atomic_store_n((uint64_t *)destination, *(uint64_t *)source, __ATOMIC_SEQ_CST); return;
        }
    }
    pthread_mutex_t *lock = atomic_lock_for(destination);
    pthread_mutex_lock(lock);
    memcpy(destination, source, size);
    pthread_mutex_unlock(lock);
}

void darwin_atomic_exchange(size_t size, void *object, void *value, void *old, int order) DARWIN_SYMBOL(__atomic_exchange);
void darwin_atomic_exchange(size_t size, void *object, void *value, void *old, int order) {
    (void)order;
    if (atomic_lock_free(size, object)) {
        switch (size) {
        case 1: *(uint8_t *)old = __atomic_exchange_n((uint8_t *)object, *(uint8_t *)value, __ATOMIC_SEQ_CST); return;
        case 2: *(uint16_t *)old = __atomic_exchange_n((uint16_t *)object, *(uint16_t *)value, __ATOMIC_SEQ_CST); return;
        case 4: *(uint32_t *)old = __atomic_exchange_n((uint32_t *)object, *(uint32_t *)value, __ATOMIC_SEQ_CST); return;
        default: *(uint64_t *)old = __atomic_exchange_n((uint64_t *)object, *(uint64_t *)value, __ATOMIC_SEQ_CST); return;
        }
    }
    pthread_mutex_t *lock = atomic_lock_for(object);
    pthread_mutex_lock(lock);
    memcpy(old, object, size);
    memcpy(object, value, size);
    pthread_mutex_unlock(lock);
}

/// Stores `desired` if the object holds `expected`; else the object's value
/// goes to `expected`. Whether it stored.
bool darwin_atomic_compare_exchange(size_t size, void *object, void *expected, void *desired, int success, int failure)
    DARWIN_SYMBOL(__atomic_compare_exchange);
bool darwin_atomic_compare_exchange(size_t size, void *object, void *expected, void *desired, int success, int failure) {
    (void)success;
    (void)failure;
    if (atomic_lock_free(size, object)) {
        switch (size) {
        case 1: return __atomic_compare_exchange_n((uint8_t *)object, (uint8_t *)expected, *(uint8_t *)desired, false,
                                                   __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        case 2: return __atomic_compare_exchange_n((uint16_t *)object, (uint16_t *)expected, *(uint16_t *)desired, false,
                                                   __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        case 4: return __atomic_compare_exchange_n((uint32_t *)object, (uint32_t *)expected, *(uint32_t *)desired, false,
                                                   __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        default: return __atomic_compare_exchange_n((uint64_t *)object, (uint64_t *)expected, *(uint64_t *)desired, false,
                                                    __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        }
    }
    pthread_mutex_t *lock = atomic_lock_for(object);
    pthread_mutex_lock(lock);
    bool equal = memcmp(object, expected, size) == 0;
    if (equal)
        memcpy(object, desired, size);
    else
        memcpy(expected, object, size);
    pthread_mutex_unlock(lock);
    return equal;
}

int32_t darwin_OSAtomicOr32Orig(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicOr32Orig);
int32_t darwin_OSAtomicOr32Orig(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_fetch_or(value, mask, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicXor32(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicXor32);
int32_t darwin_OSAtomicXor32(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_xor_fetch(value, mask, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicXor32Orig(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicXor32Orig);
int32_t darwin_OSAtomicXor32Orig(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_fetch_xor(value, mask, __ATOMIC_SEQ_CST); }

bool darwin_OSAtomicTestAndSet(uint32_t n, volatile void *address) DARWIN_SYMBOL(OSAtomicTestAndSet);
bool darwin_OSAtomicTestAndSet(uint32_t n, volatile void *address) { volatile uint8_t *byte = (volatile uint8_t *)address + (n >> 3); uint8_t mask = (uint8_t)(0x80u >> (n & 7)); return (__atomic_fetch_or(byte, mask, __ATOMIC_SEQ_CST) & mask) != 0; }

bool darwin_OSAtomicTestAndClear(uint32_t n, volatile void *address) DARWIN_SYMBOL(OSAtomicTestAndClear);
bool darwin_OSAtomicTestAndClear(uint32_t n, volatile void *address) { volatile uint8_t *byte = (volatile uint8_t *)address + (n >> 3); uint8_t mask = (uint8_t)(0x80u >> (n & 7)); return (__atomic_fetch_and(byte, (uint8_t)~mask, __ATOMIC_SEQ_CST) & mask) != 0; }

int64_t darwin_OSAtomicIncrement64(volatile int64_t *value) DARWIN_SYMBOL(OSAtomicIncrement64);
int64_t darwin_OSAtomicIncrement64(volatile int64_t *value) { return __atomic_add_fetch(value, 1, __ATOMIC_SEQ_CST); }

int64_t darwin_OSAtomicDecrement64(volatile int64_t *value) DARWIN_SYMBOL(OSAtomicDecrement64);
int64_t darwin_OSAtomicDecrement64(volatile int64_t *value) { return __atomic_sub_fetch(value, 1, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicAnd32Barrier(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicAnd32Barrier);
int32_t darwin_OSAtomicAnd32Barrier(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_and_fetch(value, mask, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicAnd32OrigBarrier(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicAnd32OrigBarrier);
int32_t darwin_OSAtomicAnd32OrigBarrier(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_fetch_and(value, mask, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicOr32OrigBarrier(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicOr32OrigBarrier);
int32_t darwin_OSAtomicOr32OrigBarrier(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_fetch_or(value, mask, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicXor32Barrier(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicXor32Barrier);
int32_t darwin_OSAtomicXor32Barrier(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_xor_fetch(value, mask, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicXor32OrigBarrier(uint32_t mask, volatile uint32_t *value) DARWIN_SYMBOL(OSAtomicXor32OrigBarrier);
int32_t darwin_OSAtomicXor32OrigBarrier(uint32_t mask, volatile uint32_t *value) { return (int32_t)__atomic_fetch_xor(value, mask, __ATOMIC_SEQ_CST); }

bool darwin_OSAtomicTestAndSetBarrier(uint32_t n, volatile void *address) DARWIN_SYMBOL(OSAtomicTestAndSetBarrier);
bool darwin_OSAtomicTestAndSetBarrier(uint32_t n, volatile void *address) { volatile uint8_t *byte = (volatile uint8_t *)address + (n >> 3); uint8_t mask = (uint8_t)(0x80u >> (n & 7)); return (__atomic_fetch_or(byte, mask, __ATOMIC_SEQ_CST) & mask) != 0; }

int64_t darwin_OSAtomicIncrement64Barrier(volatile int64_t *value) DARWIN_SYMBOL(OSAtomicIncrement64Barrier);
int64_t darwin_OSAtomicIncrement64Barrier(volatile int64_t *value) { return __atomic_add_fetch(value, 1, __ATOMIC_SEQ_CST); }

int64_t darwin_OSAtomicDecrement64Barrier(volatile int64_t *value) DARWIN_SYMBOL(OSAtomicDecrement64Barrier);
int64_t darwin_OSAtomicDecrement64Barrier(volatile int64_t *value) { return __atomic_sub_fetch(value, 1, __ATOMIC_SEQ_CST); }

// Nor a run-time one: libraries here are not versioned, so -1, as for one
// that is not loaded.
int32_t darwin_NSVersionOfRunTimeLibrary(const char *name) DARWIN_SYMBOL(NSVersionOfRunTimeLibrary);
int32_t darwin_NSVersionOfRunTimeLibrary(const char *name) { (void)name; return -1; }

// No library has a link-time version here: -1, as for one not linked.
int32_t darwin_NSVersionOfLinkTimeLibrary(const char *name) DARWIN_SYMBOL(NSVersionOfLinkTimeLibrary);
int32_t darwin_NSVersionOfLinkTimeLibrary(const char *name) { (void)name; return -1; }

const char *darwin_mach_error_string(int error) DARWIN_SYMBOL(mach_error_string);
const char *darwin_mach_error_string(int error) { return error == 0 ? "(os/kern) successful" : "(os/kern) failure"; }

int32_t darwin_OSAtomicAdd32(int32_t amount, volatile int32_t *value) DARWIN_SYMBOL(OSAtomicAdd32);
int32_t darwin_OSAtomicAdd32(int32_t amount, volatile int32_t *value) { return __atomic_add_fetch(value, amount, __ATOMIC_RELAXED); }

int32_t darwin_OSAtomicAdd32Barrier(int32_t amount, volatile int32_t *value) DARWIN_SYMBOL(OSAtomicAdd32Barrier);
int32_t darwin_OSAtomicAdd32Barrier(int32_t amount, volatile int32_t *value) { return __atomic_add_fetch(value, amount, __ATOMIC_SEQ_CST); }

int64_t darwin_OSAtomicAdd64(int64_t amount, volatile int64_t *value) DARWIN_SYMBOL(OSAtomicAdd64);
int64_t darwin_OSAtomicAdd64(int64_t amount, volatile int64_t *value) { return __atomic_add_fetch(value, amount, __ATOMIC_RELAXED); }

int64_t darwin_OSAtomicAdd64Barrier(int64_t amount, volatile int64_t *value) DARWIN_SYMBOL(OSAtomicAdd64Barrier);
int64_t darwin_OSAtomicAdd64Barrier(int64_t amount, volatile int64_t *value) { return __atomic_add_fetch(value, amount, __ATOMIC_SEQ_CST); }

// OSAtomicCompareAndSwap: whether *value was old and is now new.
#define COMPARE_AND_SWAP(name, type, order) \
    bool darwin_##name(type old, type new, type volatile *value) DARWIN_SYMBOL(name); \
    bool darwin_##name(type old, type new, type volatile *value) { \
        return __atomic_compare_exchange_n(value, &old, new, false, order, __ATOMIC_RELAXED); \
    }

COMPARE_AND_SWAP(OSAtomicCompareAndSwap32, int32_t, __ATOMIC_RELAXED)
COMPARE_AND_SWAP(OSAtomicCompareAndSwap32Barrier, int32_t, __ATOMIC_SEQ_CST)
COMPARE_AND_SWAP(OSAtomicCompareAndSwapInt, int, __ATOMIC_RELAXED)
COMPARE_AND_SWAP(OSAtomicCompareAndSwapIntBarrier, int, __ATOMIC_SEQ_CST)
COMPARE_AND_SWAP(OSAtomicCompareAndSwap64, int64_t, __ATOMIC_RELAXED)
COMPARE_AND_SWAP(OSAtomicCompareAndSwap64Barrier, int64_t, __ATOMIC_SEQ_CST)
COMPARE_AND_SWAP(OSAtomicCompareAndSwapLong, long, __ATOMIC_RELAXED)
COMPARE_AND_SWAP(OSAtomicCompareAndSwapLongBarrier, long, __ATOMIC_SEQ_CST)
COMPARE_AND_SWAP(OSAtomicCompareAndSwapPtr, void *, __ATOMIC_RELAXED)
COMPARE_AND_SWAP(OSAtomicCompareAndSwapPtrBarrier, void *, __ATOMIC_SEQ_CST)

// MARK: - Feature flags and tracing

// Features implemented by the compatibility frameworks that ship enabled on Tahoe.
bool darwin_os_feature_enabled_impl(const char *domain, const char *feature) DARWIN_SYMBOL(_os_feature_enabled_impl);
bool darwin_os_feature_enabled_impl(const char *domain, const char *feature) {
    return domain && feature && !strcmp(domain, "Clock") && !strcmp(feature, "SnoozeDuration");
}

// Feature flags are as they ship: each one's default.
bool darwin_os_feature_enabled_simple_impl(const char *domain, const char *feature, bool enabled)
    DARWIN_SYMBOL(_os_feature_enabled_simple_impl);
bool darwin_os_feature_enabled_simple_impl(const char *domain, const char *feature, bool enabled) {
    (void)domain;
    (void)feature;
    return enabled;
}

// Swift's runtime traces through os_log once the tracing system has
// started, which it never does here.
bool darwin_os_trace_lazy_init_completed_4swift(void) DARWIN_SYMBOL(_os_trace_lazy_init_completed_4swift);
bool darwin_os_trace_lazy_init_completed_4swift(void) { return false; }

// MARK: - UUIDs

int darwin_digittoint(int c) DARWIN_SYMBOL(digittoint);

// uuid_t is 16 bytes. Darwin unparses in upper case.
void darwin_uuid_generate_random(uint8_t *uuid) DARWIN_SYMBOL(uuid_generate_random);
void darwin_uuid_generate_random(uint8_t *uuid) {
    arc4random_buf(uuid, 16);
    uuid[6] = (uuid[6] & 0x0f) | 0x40;      // version 4
    uuid[8] = (uuid[8] & 0x3f) | 0x80;      // RFC 4122 variant
}

void darwin_uuid_generate(uint8_t *uuid) DARWIN_SYMBOL(uuid_generate);
void darwin_uuid_generate(uint8_t *uuid) { darwin_uuid_generate_random(uuid); }

// uuid_generate_time: a version 1 UUID, of the time in 100 ns intervals
// since the Gregorian calendar began (15 October 1582), a clock sequence and
// a node. Darwin's node is the Mac's network address; here it is a random
// one with the multicast bit set, which RFC 4122 gives for a host that
// doesn't use its own, chosen once per process with the clock sequence. The
// time only rises from one UUID to the next, so none repeats.
void darwin_uuid_generate_time(uint8_t *uuid) DARWIN_SYMBOL(uuid_generate_time);
void darwin_uuid_generate_time(uint8_t *uuid) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static bool started;
    static uint64_t last;
    static uint16_t sequence;
    static uint8_t node[6];
    struct timespec now;
    clock_gettime(CLOCK_REALTIME, &now);
    uint64_t stamp = (uint64_t)now.tv_sec * 10000000u + (uint64_t)now.tv_nsec / 100 + 0x01B21DD213814000ull;
    pthread_mutex_lock(&lock);
    if (!started) {
        arc4random_buf(node, sizeof(node));
        node[0] |= 0x01;
        sequence = (uint16_t)arc4random();
        started = true;
    }
    if (stamp <= last)
        stamp = last + 1;
    last = stamp;
    pthread_mutex_unlock(&lock);
    uint32_t low = (uint32_t)stamp;
    uint16_t middle = (uint16_t)(stamp >> 32), high = (uint16_t)((stamp >> 48) & 0x0fff) | 0x1000;    // version 1
    uuid[0] = (uint8_t)(low >> 24);
    uuid[1] = (uint8_t)(low >> 16);
    uuid[2] = (uint8_t)(low >> 8);
    uuid[3] = (uint8_t)low;
    uuid[4] = (uint8_t)(middle >> 8);
    uuid[5] = (uint8_t)middle;
    uuid[6] = (uint8_t)(high >> 8);
    uuid[7] = (uint8_t)high;
    uuid[8] = (uint8_t)(((sequence >> 8) & 0x3f) | 0x80);    // RFC 4122 variant
    uuid[9] = (uint8_t)sequence;
    memcpy(uuid + 10, node, sizeof(node));
}

static void uuid_format(const uint8_t *uuid, char *out, const char *digits) {
    for (int i = 0, j = 0; i < 16; i++) {
        if (i == 4 || i == 6 || i == 8 || i == 10)
            out[j++] = '-';
        out[j++] = digits[uuid[i] >> 4];
        out[j++] = digits[uuid[i] & 15];
        out[j] = 0;
    }
}

void darwin_uuid_unparse_upper(const uint8_t *uuid, char *out) DARWIN_SYMBOL(uuid_unparse_upper);
void darwin_uuid_unparse_upper(const uint8_t *uuid, char *out) { uuid_format(uuid, out, "0123456789ABCDEF"); }

void darwin_uuid_unparse_lower(const uint8_t *uuid, char *out) DARWIN_SYMBOL(uuid_unparse_lower);
void darwin_uuid_unparse_lower(const uint8_t *uuid, char *out) { uuid_format(uuid, out, "0123456789abcdef"); }

void darwin_uuid_unparse(const uint8_t *uuid, char *out) DARWIN_SYMBOL(uuid_unparse);
void darwin_uuid_unparse(const uint8_t *uuid, char *out) { darwin_uuid_unparse_upper(uuid, out); }

// 0 for a string in the 8-4-4-4-12 form, else -1.
int darwin_uuid_parse(const char *in, uint8_t *uuid) DARWIN_SYMBOL(uuid_parse);
int darwin_uuid_parse(const char *in, uint8_t *uuid) {
    if (strlen(in) != 36)
        return -1;
    for (int i = 0, j = 0; i < 16; i++) {
        if (j == 8 || j == 13 || j == 18 || j == 23) {
            if (in[j] != '-')
                return -1;
            j++;
        }
        int high = darwin_digittoint(in[j]), low = darwin_digittoint(in[j + 1]);
        if (!isxdigit((unsigned char)in[j]) || !isxdigit((unsigned char)in[j + 1]))
            return -1;
        uuid[i] = (uint8_t)(high << 4 | low);
        j += 2;
    }
    return 0;
}

void darwin_uuid_copy(uint8_t *destination, const uint8_t *source) DARWIN_SYMBOL(uuid_copy);
void darwin_uuid_copy(uint8_t *destination, const uint8_t *source) { memcpy(destination, source, 16); }

void darwin_uuid_clear(uint8_t *uuid) DARWIN_SYMBOL(uuid_clear);
void darwin_uuid_clear(uint8_t *uuid) { memset(uuid, 0, 16); }

int darwin_uuid_compare(const uint8_t *a, const uint8_t *b) DARWIN_SYMBOL(uuid_compare);
int darwin_uuid_compare(const uint8_t *a, const uint8_t *b) { return memcmp(a, b, 16); }

int darwin_uuid_is_null(const uint8_t *uuid) DARWIN_SYMBOL(uuid_is_null);
int darwin_uuid_is_null(const uint8_t *uuid) {
    static const uint8_t zero[16];
    return memcmp(uuid, zero, 16) == 0;
}

// MARK: - Regular expressions

// Darwin's regex_t is { re_magic, re_nsub, re_endp, re_g }, 32 bytes,
// smaller than glibc's: re_g holds a glibc regex_t. Match offsets are
// 64-bit on Darwin and 32-bit in glibc.
struct darwin_regex {
    int magic;
    size_t nsub;
    const char *endp;
    regex_t *linux_regex;
};

struct darwin_regmatch { int64_t so, eo; };

enum { DARWIN_REGEX_MAGIC = 0xf265 };

int darwin_regcomp(struct darwin_regex *regex, const char *pattern, int flags) DARWIN_SYMBOL(regcomp);
int darwin_regcomp(struct darwin_regex *regex, const char *pattern, int flags) {
    int linux_flags = (flags & 1 ? REG_EXTENDED : 0) | (flags & 2 ? REG_ICASE : 0) | (flags & 4 ? REG_NOSUB : 0) |
                      (flags & 8 ? REG_NEWLINE : 0);
    regex_t *compiled = calloc(1, sizeof(*compiled));
    int error = regcomp(compiled, pattern, linux_flags);
    if (error) {
        free(compiled);
        return error;
    }
    regex->magic = DARWIN_REGEX_MAGIC;
    regex->nsub = compiled->re_nsub;
    regex->endp = NULL;
    regex->linux_regex = compiled;
    return 0;
}

int darwin_regexec(const struct darwin_regex *regex, const char *string, size_t count, struct darwin_regmatch *matches,
                   int flags) DARWIN_SYMBOL(regexec);
int darwin_regexec(const struct darwin_regex *regex, const char *string, size_t count, struct darwin_regmatch *matches,
                   int flags) {
    if (regex->magic != DARWIN_REGEX_MAGIC)
        return REG_BADPAT;
    regmatch_t *linux_matches = count ? calloc(count, sizeof(*linux_matches)) : NULL;
    // REG_STARTEND reads the range from the first match.
    if (count && (flags & REG_STARTEND)) {
        linux_matches[0].rm_so = (regoff_t)matches[0].so;
        linux_matches[0].rm_eo = (regoff_t)matches[0].eo;
    }
    int result = regexec(regex->linux_regex, string, count, linux_matches, flags & (REG_NOTBOL | REG_NOTEOL | REG_STARTEND));
    for (size_t i = 0; result == 0 && i < count; i++) {
        matches[i].so = linux_matches[i].rm_so;
        matches[i].eo = linux_matches[i].rm_eo;
    }
    free(linux_matches);
    return result;
}

void darwin_regfree(struct darwin_regex *regex) DARWIN_SYMBOL(regfree);
void darwin_regfree(struct darwin_regex *regex) {
    if (regex->magic != DARWIN_REGEX_MAGIC)
        return;
    regfree(regex->linux_regex);
    free(regex->linux_regex);
    regex->magic = 0;
    regex->linux_regex = NULL;
}

size_t darwin_regerror(int error, const struct darwin_regex *regex, char *buffer, size_t size) DARWIN_SYMBOL(regerror);
size_t darwin_regerror(int error, const struct darwin_regex *regex, char *buffer, size_t size) {
    return regerror(error, regex && regex->magic == DARWIN_REGEX_MAGIC ? regex->linux_regex : NULL, buffer, size);
}

// MARK: - Tracing and OS variants

// kdebug: kernel trace points, which nothing records here.
bool darwin_kdebug_is_enabled(uint32_t debugid) DARWIN_SYMBOL(kdebug_is_enabled);
bool darwin_kdebug_is_enabled(uint32_t debugid) {
    (void)debugid;
    return false;
}

int darwin_kdebug_trace(uint32_t debugid, uint64_t arg1, uint64_t arg2, uint64_t arg3, uint64_t arg4)
    DARWIN_SYMBOL(kdebug_trace);
int darwin_kdebug_trace(uint32_t debugid, uint64_t arg1, uint64_t arg2, uint64_t arg3, uint64_t arg4) {
    (void)debugid, (void)arg1, (void)arg2, (void)arg3, (void)arg4;
    return 0;
}

uint64_t darwin_kdebug_trace_string(uint32_t debugid, uint64_t string_id, const char *string)
    DARWIN_SYMBOL(kdebug_trace_string);
uint64_t darwin_kdebug_trace_string(uint32_t debugid, uint64_t string_id, const char *string) {
    (void)debugid, (void)string;
    return string_id;
}

// A customer build of the OS: no internal content or policies.
bool darwin_os_variant_has_internal_content(const char *subsystem) DARWIN_SYMBOL(os_variant_has_internal_content);
bool darwin_os_variant_has_internal_content(const char *subsystem) {
    (void)subsystem;
    return false;
}

bool darwin_os_variant_has_internal_ui(const char *subsystem) DARWIN_SYMBOL(os_variant_has_internal_ui);
bool darwin_os_variant_has_internal_ui(const char *subsystem) {
    (void)subsystem;
    return false;
}

bool darwin_os_variant_has_internal_diagnostics(const char *subsystem)
    DARWIN_SYMBOL(os_variant_has_internal_diagnostics);
bool darwin_os_variant_has_internal_diagnostics(const char *subsystem) {
    (void)subsystem;
    return false;
}

bool darwin_os_variant_allows_internal_security_policies(const char *subsystem)
    DARWIN_SYMBOL(os_variant_allows_internal_security_policies);
bool darwin_os_variant_allows_internal_security_policies(const char *subsystem) {
    (void)subsystem;
    return false;
}

// MARK: - Crash reports

// Perry does not automatically submit crash reports to Apple.
bool darwin_CRIsAutoSubmitEnabled(void) DARWIN_SYMBOL(CRIsAutoSubmitEnabled);
bool darwin_CRIsAutoSubmitEnabled(void) { return false; }

// Apple's sanitizer uses rules for Darwin system paths. For Perry's host
// paths, use a single redaction so reports cannot disclose local file names.
void *darwin_CRCopySanitizedPath(const void *path, uint64_t options) DARWIN_SYMBOL(CRCopySanitizedPath);
void *darwin_CRCopySanitizedPath(const void *path, uint64_t options) {
    (void)options;
    if (!path || !perry_system_lookup)
        return NULL;

    typedef void *(*create_string_fn)(const void *, const char *, uint32_t);
    create_string_fn create_string = (create_string_fn)perry_system_lookup(
        "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation",
        "_CFStringCreateWithCString");
    return create_string ? create_string(NULL, "<redacted>", 0x08000100) : NULL;
}

// MobileGestalt's device properties are unavailable. Its unknown-key path
// returns no Core Foundation object and writes status 5 when given storage.
void *darwin_MGCopyAnswerWithError(const void *key, const void *options, int32_t *status)
    DARWIN_SYMBOL(MGCopyAnswerWithError);
void *darwin_MGCopyAnswerWithError(const void *key, const void *options, int32_t *status) {
    (void)key;
    (void)options;
    if (status) *status = 5;
    return NULL;
}

void *darwin_MGCopyAnswer(const void *key, const void *options) DARWIN_SYMBOL(MGCopyAnswer);
void *darwin_MGCopyAnswer(const void *key, const void *options) {
    return darwin_MGCopyAnswerWithError(key, options, NULL);
}

const void *darwin_MGGetStringAnswer(const void *key) DARWIN_SYMBOL(MGGetStringAnswer);
const void *darwin_MGGetStringAnswer(const void *key) {
    (void)key;
    return NULL;
}

bool darwin_MGGetBoolAnswer(const void *key) DARWIN_SYMBOL(MGGetBoolAnswer);
bool darwin_MGGetBoolAnswer(const void *key) {
    // A device property without a MobileGestalt answer is false.
    (void)key;
    return false;
}

// Unknown numeric properties preserve the caller's default value.
int32_t darwin_MGGetSInt32Answer(const void *key, int32_t default_value) DARWIN_SYMBOL(MGGetSInt32Answer);
int32_t darwin_MGGetSInt32Answer(const void *key, int32_t default_value) {
    (void)key;
    return default_value;
}

int darwin_os_eligibility_get_domain_answer(uint64_t domain, uint64_t *answer,
                                           void *source, void *status, void *context)
    DARWIN_SYMBOL(os_eligibility_get_domain_answer);
int darwin_os_eligibility_get_domain_answer(uint64_t domain, uint64_t *answer,
                                           void *source, void *status, void *context) {
    (void)domain;
    (void)answer;
    (void)source;
    (void)status;
    (void)context;
    // Eligibility decisions are made by a Darwin system service.
    return perry_darwin_errno_from_linux(ENOTSUP);
}

void darwin_abort_report_np(const char *format, ...) DARWIN_SYMBOL(abort_report_np);
void darwin_abort_report_np(const char *format, ...) {
    va_list args;
    va_start(args, format);
    vfprintf(stderr, format, args);
    va_end(args);
    fputc('\n', stderr);
    abort();
}

// Each address's image UUID and offset, which crash reports use; none here.
struct darwin_image_offset {
    uint8_t uuid[16];
    uint32_t offset;
};

void darwin_backtrace_image_offsets(void *const *array, struct darwin_image_offset *offsets, int size)
    DARWIN_SYMBOL(backtrace_image_offsets);
void darwin_backtrace_image_offsets(void *const *array, struct darwin_image_offset *offsets, int size) {
    (void)array;
    if (size > 0)
        memset(offsets, 0, (size_t)size * sizeof(*offsets));
}

// The return addresses of the calling thread, and of the async task it
// runs if any (Swift Testing's backtraces of issues): the thread's, as
// glibc's backtrace walks no task. No task ID is reported.
int backtrace(void **array, int size);
size_t darwin_backtrace_async(void **array, size_t length, uint32_t *task_id) DARWIN_SYMBOL(backtrace_async);
size_t darwin_backtrace_async(void **array, size_t length, uint32_t *task_id) {
    if (task_id)
        *task_id = 0;
    int count = backtrace(array, length > INT32_MAX ? INT32_MAX : (int)length);
    return count > 0 ? (size_t)count : 0;
}

// Signal names by Darwin's numbers, without the SIG prefix, as BSD's
// sys_signame has them (Swift Testing names a test's exit signal with it).
const char *const darwin_sys_signame[32] DARWIN_SYMBOL(sys_signame) = {
    "Signal 0", "hup", "int", "quit", "ill", "trap", "abrt", "emt", "fpe", "kill", "bus", "segv", "sys", "pipe",
    "alrm", "term", "urg", "stop", "tstp", "cont", "chld", "ttin", "ttou", "io", "xcpu", "xfsz", "vtalrm",
    "prof", "winch", "info", "usr1", "usr2",
};

// dyld's thread-local variable bootstrap, which descriptors are bound to
// until the loader points them at its own (PerryLoaderCore's tlv.c).
void darwin_tlv_bootstrap(void) DARWIN_SYMBOL(_tlv_bootstrap);
void darwin_tlv_bootstrap(void) {
    fprintf(stderr, "perry: thread-local variable used before its image was set up\n");
    abort();
}

// C++ thread_local destructors: dyld runs them when the thread exits, or at
// exit for the main thread, in reverse order, as glibc's
// __cxa_thread_atexit_impl does. glibc runs them before pthread keys'
// destructors, so the thread's copy of the variable (tlv.c) is still there.
extern int __cxa_thread_atexit_impl(void (*func)(void *), void *object, void *dso_symbol);
extern void *__dso_handle;
void darwin_tlv_atexit(void (*func)(void *), void *object) DARWIN_SYMBOL(_tlv_atexit);
void darwin_tlv_atexit(void (*func)(void *), void *object) {
    __cxa_thread_atexit_impl(func, object, &__dso_handle);
}

// MARK: - More atomics

int32_t darwin_OSAtomicIncrement32(volatile int32_t *value) DARWIN_SYMBOL(OSAtomicIncrement32);
int32_t darwin_OSAtomicIncrement32(volatile int32_t *value) { return __atomic_add_fetch(value, 1, __ATOMIC_RELAXED); }

int32_t darwin_OSAtomicIncrement32Barrier(volatile int32_t *value) DARWIN_SYMBOL(OSAtomicIncrement32Barrier);
int32_t darwin_OSAtomicIncrement32Barrier(volatile int32_t *value) { return __atomic_add_fetch(value, 1, __ATOMIC_SEQ_CST); }

int32_t darwin_OSAtomicDecrement32(volatile int32_t *value) DARWIN_SYMBOL(OSAtomicDecrement32);
int32_t darwin_OSAtomicDecrement32(volatile int32_t *value) { return __atomic_sub_fetch(value, 1, __ATOMIC_RELAXED); }

int32_t darwin_OSAtomicDecrement32Barrier(volatile int32_t *value) DARWIN_SYMBOL(OSAtomicDecrement32Barrier);
int32_t darwin_OSAtomicDecrement32Barrier(volatile int32_t *value) { return __atomic_sub_fetch(value, 1, __ATOMIC_SEQ_CST); }

void darwin_OSMemoryBarrier(void) DARWIN_SYMBOL(OSMemoryBarrier);
void darwin_OSMemoryBarrier(void) { __atomic_thread_fence(__ATOMIC_SEQ_CST); }

// OSSpinLock: an int, 0 when unlocked.
bool darwin_OSSpinLockTry(volatile int32_t *lock) DARWIN_SYMBOL(OSSpinLockTry);
bool darwin_OSSpinLockTry(volatile int32_t *lock) {
    int32_t expected = 0;
    return __atomic_compare_exchange_n(lock, &expected, 1, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED);
}

void darwin_OSSpinLockLock(volatile int32_t *lock) DARWIN_SYMBOL(OSSpinLockLock);
void darwin_OSSpinLockLock(volatile int32_t *lock) {
    while (!darwin_OSSpinLockTry(lock))
        sched_yield();
}

void darwin_OSSpinLockUnlock(volatile int32_t *lock) DARWIN_SYMBOL(OSSpinLockUnlock);
void darwin_OSSpinLockUnlock(volatile int32_t *lock) { __atomic_store_n(lock, 0, __ATOMIC_RELEASE); }

// The older names of the same lock, which Mac OS X 10.5's libobjc and
// libauto call.
bool darwin_spin_lock_try(volatile int32_t *lock) DARWIN_SYMBOL(_spin_lock_try);
bool darwin_spin_lock_try(volatile int32_t *lock) { return darwin_OSSpinLockTry(lock); }

void darwin_spin_lock(volatile int32_t *lock) DARWIN_SYMBOL(_spin_lock);
void darwin_spin_lock(volatile int32_t *lock) { darwin_OSSpinLockLock(lock); }

void darwin_spin_unlock(volatile int32_t *lock) DARWIN_SYMBOL(_spin_unlock);
void darwin_spin_unlock(volatile int32_t *lock) { darwin_OSSpinLockUnlock(lock); }

// MARK: - launchd's process settings

/// One of launchd's settings for this process (vproc_gsk_t), swapped: none
/// is kept, so each reads 0 and a new value is dropped. Mac OS X 10.5's
/// CoreFoundation asks whether launchd manages the process.
void *darwin_vproc_swap_integer(void *vproc, int key, const int64_t *in, int64_t *out) DARWIN_SYMBOL(vproc_swap_integer);
void *darwin_vproc_swap_integer(void *vproc, int key, const int64_t *in, int64_t *out) {
    (void)vproc, (void)key, (void)in;
    if (out)
        *out = 0;
    return NULL;
}

// MARK: - Bits

// The last (most significant) bit set, counted from 1; 0 for none. BSD's,
// which glibc lacks.
int darwin_fls(int value) DARWIN_SYMBOL(fls);
int darwin_fls(int value) { return value ? 32 - __builtin_clz((unsigned)value) : 0; }

int darwin_flsl(long value) DARWIN_SYMBOL(flsl);
int darwin_flsl(long value) { return value ? (int)(8 * sizeof(long)) - __builtin_clzl((unsigned long)value) : 0; }

int darwin_flsll(long long value) DARWIN_SYMBOL(flsll);
int darwin_flsll(long long value) { return value ? 64 - __builtin_clzll((unsigned long long)value) : 0; }

// MARK: - More of the Apple System Log

// Perry sends log output to stderr and has no system ASL database.
// Callers can still build, search and page through in-memory lists.
enum { asl_message = 0, asl_query = 1, asl_list = 2 };
enum {
    asl_equal = 1, asl_greater = 2, asl_greater_equal = 3, asl_less = 4,
    asl_less_equal = 5, asl_not_equal = 6, asl_present = 7, asl_numeric = 0x80
};
typedef struct {
    char *key, *value;
    uint32_t op;
} asl_field;

typedef struct asl_object {
    atomic_uint refs;
    uint32_t type;
    size_t count, cursor;
    union {
        asl_field *fields;
        struct asl_object **items;
    };
} asl_object;

void *darwin_asl_new(uint32_t type) {
    asl_object *obj = calloc(1, sizeof(*obj));
    if (obj) {
        atomic_init(&obj->refs, 1);
        obj->type = type;
    }
    return obj;
}

asl_object *darwin_asl_retain(asl_object *obj) DARWIN_SYMBOL(asl_retain);
asl_object *darwin_asl_retain(asl_object *obj) {
    if (obj)
        atomic_fetch_add(&obj->refs, 1);
    return obj;
}

void darwin_asl_release(void *object) {
    asl_object *obj = object;
    if (!obj || atomic_fetch_sub(&obj->refs, 1) != 1)
        return;
    if (obj->type == asl_list) {
        for (size_t i = 0; i < obj->count; i++)
            darwin_asl_release(obj->items[i]);
        free(obj->items);
    } else {
        for (size_t i = 0; i < obj->count; i++) {
            free(obj->fields[i].key);
            free(obj->fields[i].value);
        }
        free(obj->fields);
    }
    free(obj);
}

void darwin_asl_free(void *obj) DARWIN_SYMBOL(asl_free);
void darwin_asl_free(void *obj) { darwin_asl_release(obj); }

size_t darwin_asl_count(asl_object *obj) DARWIN_SYMBOL(asl_count);
size_t darwin_asl_count(asl_object *obj) { return obj ? obj->count : 0; }

static asl_field *asl_find(asl_object *obj, const char *key) {
    if (obj && obj->type <= asl_query && key)
        for (size_t i = 0; i < obj->count; i++)
            if (strcmp(obj->fields[i].key, key) == 0)
                return &obj->fields[i];
    return NULL;
}

int darwin_asl_set_query(asl_object *obj, const char *key, const char *value, uint32_t op) DARWIN_SYMBOL(asl_set_query);
int darwin_asl_set_query(asl_object *obj, const char *key, const char *value, uint32_t op) {
    if (!obj || obj->type > asl_query || !key)
        return -1;
    char *copy = value ? strdup(value) : NULL;
    if (value && !copy)
        return -1;
    asl_field *field = asl_find(obj, key);
    if (!field) {
        char *name = strdup(key);
        asl_field *fields = name && obj->count < SIZE_MAX / sizeof(*fields)
            ? realloc(obj->fields, (obj->count + 1) * sizeof(*fields)) : NULL;
        if (!fields) {
            free(copy);
            free(name);
            return -1;
        }
        obj->fields = fields;
        field = &fields[obj->count++];
        *field = (asl_field){ .key = name };
    }
    free(field->value);
    field->value = copy;
    field->op = op;
    return 0;
}

int darwin_asl_set(asl_object *obj, const char *key, const char *value) DARWIN_SYMBOL(asl_set);
int darwin_asl_set(asl_object *obj, const char *key, const char *value) {
    return darwin_asl_set_query(obj, key, value, value ? asl_equal : asl_present);
}

const char *darwin_asl_get(asl_object *obj, const char *key) DARWIN_SYMBOL(asl_get);
const char *darwin_asl_get(asl_object *obj, const char *key) {
    asl_field *field = asl_find(obj, key);
    return field ? field->value : NULL;
}

const char *darwin_asl_key(asl_object *obj, uint32_t index) DARWIN_SYMBOL(asl_key);
const char *darwin_asl_key(asl_object *obj, uint32_t index) {
    return obj && obj->type <= asl_query && index < obj->count ? obj->fields[index].key : NULL;
}

int darwin_asl_send(void *client, asl_object *message) DARWIN_SYMBOL(asl_send);
int darwin_asl_send(void *client, asl_object *message) {
    (void)client;
    const char *text = darwin_asl_get(message, "Message");
    if (text)
        fprintf(stderr, "%s\n", text);
    return 0;
}

void darwin_asl_append(asl_object *list, asl_object *item) DARWIN_SYMBOL(asl_append);
void darwin_asl_append(asl_object *list, asl_object *item) {
    if (!list || list->type != asl_list || !item || item->type > asl_list)
        return;
    size_t n = item->type == asl_list ? item->count : 1;
    if (!n || n > SIZE_MAX / sizeof(*list->items) - list->count)
        return;
    asl_object **items = realloc(list->items, (list->count + n) * sizeof(*items));
    if (!items)
        return;
    list->items = items;
    for (size_t i = 0; i < n; i++)
        items[list->count++] = darwin_asl_retain(item->type == asl_list ? item->items[i] : item);
}

asl_object *darwin_asl_get_index(asl_object *list, size_t index) DARWIN_SYMBOL(asl_get_index);
asl_object *darwin_asl_get_index(asl_object *list, size_t index) {
    return list && list->type == asl_list && index < list->count ? list->items[index] : NULL;
}

void *darwin_asl_next(asl_object *list) DARWIN_SYMBOL(asl_next);
void *darwin_asl_next(asl_object *list) {
    return list && list->type == asl_list && list->cursor < list->count ? list->items[list->cursor++] : NULL;
}

// ASL accepts signed decimal integers, without whitespace or trailing text.
static bool asl_integer(const char *text, long long *value) {
    if (!text)
        return false;
    const char *digits = text + (*text == '+' || *text == '-');
    if (*digits < '0' || *digits > '9')
        return false;
    char *end;
    *value = strtoll(text, &end, 10);
    return *end == 0;
}

static bool asl_numeric_match(const asl_field *field, const asl_field *term) {
    uint32_t op = term->op & ~asl_numeric;
    long long actual, expected;
    if (!field || !asl_integer(field->value, &actual) || !asl_integer(term->value, &expected))
        return op == asl_not_equal;
    switch (op) {
        case asl_equal: return actual == expected;
        case asl_greater: return actual > expected;
        case asl_greater_equal: return actual >= expected;
        case asl_less: return actual < expected;
        case asl_less_equal: return actual <= expected;
        case asl_not_equal: return actual != expected;
        default: return false;
    }
}

// A list of queries is a disjunction. Within a query, every field must
// match. Unsupported comparisons must not silently broaden the result.
static bool asl_matches(asl_object *message, asl_object *query) {
    if (!query)
        return true;
    if (query->type == asl_list) {
        for (size_t i = 0; i < query->count; i++)
            if (asl_matches(message, query->items[i]))
                return true;
        return query->count == 0;
    }
    if (query->type > asl_query)
        return false;
    for (size_t i = 0; i < query->count; i++) {
        asl_field *term = &query->fields[i], *field = asl_find(message, term->key);
        if (term->op & asl_numeric) {
            if (!asl_numeric_match(field, term))
                return false;
            continue;
        }
        if (!field)
            return false;
        if (term->op == asl_present)
            continue;
        if (term->op != asl_equal || !field->value || !term->value || strcmp(field->value, term->value))
            return false;
    }
    return true;
}

static uint64_t asl_time_us(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (uint64_t)now.tv_sec * 1000000 + now.tv_nsec / 1000;
}

void *darwin_asl_match(asl_object *data, asl_object *queries, size_t *last, size_t start, size_t count,
                       uint32_t duration, int32_t direction) DARWIN_SYMBOL(asl_match);
void *darwin_asl_match(asl_object *data, asl_object *queries, size_t *last, size_t start, size_t count,
                       uint32_t duration, int32_t direction) {
    if (last)
        *last = 0;
    if (!data || data->type != asl_list || !data->count)
        return NULL;
    uint64_t deadline = duration ? asl_time_us() + duration : 0;
    asl_object *result = NULL;
    size_t index = start == SIZE_MAX ? data->count - 1 : start;
    while (index < data->count) {
        if (last)
            *last = index;
        if (asl_matches(data->items[index], queries)) {
            if (!result)
                result = darwin_asl_new(asl_list);
            darwin_asl_append(result, data->items[index]);
            if (count && darwin_asl_count(result) >= count)
                break;
        }
        if (deadline && asl_time_us() >= deadline)
            break;
        if (direction < 0) {
            if (!index)
                break;
            index--;
        } else {
            index++;
        }
    }
    return result;
}

void *darwin_asl_search(asl_object *data, asl_object *query) DARWIN_SYMBOL(asl_search);
void *darwin_asl_search(asl_object *data, asl_object *query) {
    if (data && data->type == asl_list)
        return darwin_asl_match(data, query, NULL, 0, 0, 0, 1);
    return darwin_asl_new(asl_list);
}

void *darwin_aslresponse_next(asl_object *response) DARWIN_SYMBOL(aslresponse_next);
void *darwin_aslresponse_next(asl_object *response) { return darwin_asl_next(response); }

void darwin_aslresponse_free(void *response) DARWIN_SYMBOL(aslresponse_free);
void darwin_aslresponse_free(void *response) { darwin_asl_release(response); }

// MARK: - Notifications

// notify(3): a registration gets a token, and no notification comes.
static _Atomic int notify_tokens;

int darwin_mach_port_allocate(unsigned task, int right, unsigned *name) DARWIN_SYMBOL(mach_port_allocate);
int darwin_mach_port_destroy(unsigned task, unsigned name) DARWIN_SYMBOL(mach_port_destroy);

struct notify_port_registration {
    struct notify_port_registration *next;
    unsigned port;
    int token;
};
static pthread_mutex_t notify_ports_lock = PTHREAD_MUTEX_INITIALIZER;
static struct notify_port_registration *notify_ports;

// The notify(3) name whose state is the Mac's thermal pressure level
// (OSThermalNotification.h). Linux has no such level: nothing posts to the
// name and its state reads 0, kOSThermalPressureLevelNominal, as on a Mac
// that is not under thermal pressure.
const char *const darwin_kOSThermalNotificationPressureLevelName DARWIN_SYMBOL(kOSThermalNotificationPressureLevelName) =
    "com.apple.system.thermalpressurelevel";

// The Apple diagnostic collector is unavailable here. Report the same
// zero handle that os_state_add_handler returns when collection is disabled.
uint64_t darwin_os_state_add_handler(void *queue, const void *handler) DARWIN_SYMBOL(os_state_add_handler);
uint64_t darwin_os_state_add_handler(void *queue, const void *handler) {
    (void)queue;
    (void)handler;
    return 0;
}

void darwin_os_state_remove_handler(uint64_t handle) DARWIN_SYMBOL(os_state_remove_handler);
void darwin_os_state_remove_handler(uint64_t handle) { (void)handle; }

uint32_t darwin_notify_register_dispatch(const char *name, int *token, void *queue, void *handler)
    DARWIN_SYMBOL(notify_register_dispatch);
uint32_t darwin_notify_register_dispatch(const char *name, int *token, void *queue, void *handler) {
    (void)name, (void)queue, (void)handler;
    if (token)
        *token = atomic_fetch_add(&notify_tokens, 1) + 1;
    return 0;
}

uint32_t darwin_notify_cancel(int token) DARWIN_SYMBOL(notify_cancel);
uint32_t darwin_notify_cancel(int token) {
    pthread_mutex_lock(&notify_ports_lock);
    struct notify_port_registration **link = &notify_ports;
    while (*link && (*link)->token != token)
        link = &(*link)->next;
    struct notify_port_registration *registration = *link;
    if (registration) {
        *link = registration->next;
        struct notify_port_registration *other = notify_ports;
        while (other && other->port != registration->port)
            other = other->next;
        if (!other)
            darwin_mach_port_destroy(0, registration->port);
        free(registration);
    }
    pthread_mutex_unlock(&notify_ports_lock);
    return 0;
}

// Keep a receive port available for run-loop clients. Like the other
// registration modes here, this never receives a notification.
uint32_t darwin_notify_register_mach_port(const char *name, unsigned *port, int flags, int *token)
    DARWIN_SYMBOL(notify_register_mach_port);
uint32_t darwin_notify_register_mach_port(const char *name, unsigned *port, int flags, int *token) {
    if (!port || !token)
        return 6; // NOTIFY_STATUS_INVALID_REQUEST
    if (!name)
        return 1; // NOTIFY_STATUS_INVALID_NAME
    struct notify_port_registration *registration = malloc(sizeof(*registration));
    if (!registration)
        return 1000000; // NOTIFY_STATUS_FAILED

    pthread_mutex_lock(&notify_ports_lock);
    if (flags & 1) { // NOTIFY_REUSE
        struct notify_port_registration *other = notify_ports;
        while (other && other->port != *port)
            other = other->next;
        if (!other) {
            pthread_mutex_unlock(&notify_ports_lock);
            free(registration);
            return 3; // NOTIFY_STATUS_INVALID_PORT
        }
    } else if (darwin_mach_port_allocate(0, 1, port) != 0) { // MACH_PORT_RIGHT_RECEIVE
        pthread_mutex_unlock(&notify_ports_lock);
        free(registration);
        return 1000000; // NOTIFY_STATUS_FAILED
    }
    registration->port = *port;
    registration->token = atomic_fetch_add(&notify_tokens, 1) + 1;
    registration->next = notify_ports;
    notify_ports = registration;
    *token = registration->token;
    pthread_mutex_unlock(&notify_ports_lock);
    return 0;
}

// A token to poll, which no notification is ever posted to: a check finds
// none.
uint32_t darwin_notify_register_check(const char *name, int *token) DARWIN_SYMBOL(notify_register_check);
uint32_t darwin_notify_register_check(const char *name, int *token) {
    (void)name;
    if (token)
        *token = atomic_fetch_add(&notify_tokens, 1) + 1;
    return 0;
}

// Whether a token was handed out by a registration above, which never
// forgets one.
bool darwin_notify_is_valid_token(int token) DARWIN_SYMBOL(notify_is_valid_token);
bool darwin_notify_is_valid_token(int token) { return token > 0 && token <= atomic_load(&notify_tokens); }

uint32_t darwin_notify_check(int token, int *check) DARWIN_SYMBOL(notify_check);
uint32_t darwin_notify_check(int token, int *check) {
    (void)token;
    if (check)
        *check = 0;
    return 0;
}

// A name's state, which nothing here sets: zero.
uint32_t darwin_notify_get_state(int token, uint64_t *state) DARWIN_SYMBOL(notify_get_state);
uint32_t darwin_notify_get_state(int token, uint64_t *state) {
    (void)token;
    if (state)
        *state = 0;
    return 0;
}

uint32_t darwin_notify_post(const char *name) DARWIN_SYMBOL(notify_post);
uint32_t darwin_notify_post(const char *name) { (void)name; return 0; }

/// A token whose notifications would be written to a descriptor: a pipe's
/// read end, or with NOTIFY_REUSE (1) the descriptor given. None is posted,
/// so it never becomes readable; the write end stays open, as an end of
/// file would read as one.
uint32_t darwin_notify_register_file_descriptor(const char *name, int *notify_fd, int flags, int *token)
    DARWIN_SYMBOL(notify_register_file_descriptor);
uint32_t darwin_notify_register_file_descriptor(const char *name, int *notify_fd, int flags, int *token) {
    (void)name;
    if (!notify_fd)
        return 1; // NOTIFY_STATUS_INVALID_REQUEST
    if (!(flags & 1)) {
        int ends[2];
        if (pipe2(ends, O_CLOEXEC) != 0)
            return 1000000; // NOTIFY_STATUS_FAILED
        *notify_fd = ends[0];
    }
    if (token)
        *token = atomic_fetch_add(&notify_tokens, 1) + 1;
    return 0;
}

// MARK: - Extended attributes

// Darwin's take a position and options (XATTR_NOFOLLOW 1); Linux keeps an
// app's attributes in its user namespace.
static void xattr_name(const char *name, char *out, size_t size) { snprintf(out, size, "user.%s", name); }

ssize_t darwin_getxattr(const char *path, const char *name, void *value, size_t size, uint32_t position, int options)
    DARWIN_SYMBOL(getxattr);
ssize_t darwin_getxattr(const char *path, const char *name, void *value, size_t size, uint32_t position, int options) {
    (void)position;
    char linux_name[512];
    xattr_name(name, linux_name, sizeof(linux_name));
    ssize_t length = (options & 1) ? lgetxattr(path, linux_name, value, size) : getxattr(path, linux_name, value, size);
    if (length < 0 && errno == ENODATA)
        perry_set_darwin_errno(ENODATA, 93);    // ENOATTR
    return length;
}

int darwin_setxattr(const char *path, const char *name, const void *value, size_t size, uint32_t position, int options)
    DARWIN_SYMBOL(setxattr);
int darwin_setxattr(const char *path, const char *name, const void *value, size_t size, uint32_t position, int options) {
    (void)position;
    char linux_name[512];
    xattr_name(name, linux_name, sizeof(linux_name));
    // XATTR_CREATE 2 and XATTR_REPLACE 4 are Linux's 1 and 2.
    int flags = ((options & 2) ? XATTR_CREATE : 0) | ((options & 4) ? XATTR_REPLACE : 0);
    return (options & 1) ? lsetxattr(path, linux_name, value, size, flags) : setxattr(path, linux_name, value, size, flags);
}

int darwin_removexattr(const char *path, const char *name, int options) DARWIN_SYMBOL(removexattr);
int darwin_removexattr(const char *path, const char *name, int options) {
    char linux_name[512];
    xattr_name(name, linux_name, sizeof(linux_name));
    int result = (options & 1) ? lremovexattr(path, linux_name) : removexattr(path, linux_name);
    if (result < 0 && errno == ENODATA)
        perry_set_darwin_errno(ENODATA, 93);    // ENOATTR
    return result;
}

ssize_t darwin_fgetxattr(int fd, const char *name, void *value, size_t size, uint32_t position, int options)
    DARWIN_SYMBOL(fgetxattr);
ssize_t darwin_fgetxattr(int fd, const char *name, void *value, size_t size, uint32_t position, int options) {
    (void)position, (void)options;
    char linux_name[512];
    xattr_name(name, linux_name, sizeof(linux_name));
    ssize_t length = fgetxattr(fd, linux_name, value, size);
    if (length < 0 && errno == ENODATA)
        perry_set_darwin_errno(ENODATA, 93);    // ENOATTR
    return length;
}

int darwin_fsetxattr(int fd, const char *name, const void *value, size_t size, uint32_t position, int options)
    DARWIN_SYMBOL(fsetxattr);
int darwin_fsetxattr(int fd, const char *name, const void *value, size_t size, uint32_t position, int options) {
    (void)position;
    char linux_name[512];
    xattr_name(name, linux_name, sizeof(linux_name));
    int flags = ((options & 2) ? XATTR_CREATE : 0) | ((options & 4) ? XATTR_REPLACE : 0);
    return fsetxattr(fd, linux_name, value, size, flags);
}

int darwin_fremovexattr(int fd, const char *name, int options) DARWIN_SYMBOL(fremovexattr);
int darwin_fremovexattr(int fd, const char *name, int options) {
    (void)options;
    char linux_name[512];
    xattr_name(name, linux_name, sizeof(linux_name));
    int result = fremovexattr(fd, linux_name);
    if (result < 0 && errno == ENODATA)
        perry_set_darwin_errno(ENODATA, 93);    // ENOATTR
    return result;
}

// Linux's list of a file's attribute names, in a buffer to free; its length,
// or -1. The list can grow between asking its size and reading it: then
// again.
static ssize_t linux_xattr_names(const char *path, int fd, bool follow, char **names) {
    *names = NULL;
    for (int attempt = 0; attempt < 8; attempt++) {
        ssize_t size = path ? (follow ? listxattr(path, NULL, 0) : llistxattr(path, NULL, 0)) : flistxattr(fd, NULL, 0);
        if (size <= 0)
            return size;
        char *buffer = malloc((size_t)size);
        if (!buffer) {
            errno = ENOMEM;
            return -1;
        }
        ssize_t length = path ? (follow ? listxattr(path, buffer, (size_t)size) : llistxattr(path, buffer, (size_t)size))
                              : flistxattr(fd, buffer, (size_t)size);
        if (length >= 0) {
            *names = buffer;
            return length;
        }
        free(buffer);
        if (errno != ERANGE)
            return -1;
    }
    errno = ERANGE;
    return -1;
}

// listxattr: the names setxattr gave, each ending in a NUL, which Linux
// keeps in its user namespace: without "user.". Linux's own namespaces
// (security., system., trusted.) aren't the program's and aren't listed. A
// file system that keeps no attributes has none, as a Mac's do through
// AppleDouble files, where Linux says ENOTSUP. With no buffer or a size of 0,
// the size the names take; ERANGE for a buffer too small. XATTR_NOFOLLOW (1)
// lists a link's own; XATTR_NOSECURITY (8) and XATTR_NODEFAULT (0x10) are
// EINVAL, as on Darwin.
static ssize_t xattr_list_to_darwin(const char *path, int fd, char *out, size_t size, int options) {
    if (options & (0x8 | 0x10)) {
        errno = EINVAL;
        return -1;
    }
    char *names;
    ssize_t length = linux_xattr_names(path, fd, !(options & (0x1 | 0x40)), &names);
    if (length < 0)
        return errno == ENOTSUP ? 0 : -1;
    size_t needed = 0;
    for (ssize_t at = 0; at < length; at += (ssize_t)strlen(names + at) + 1) {
        const char *name = names + at;
        if (strncmp(name, "user.", 5) != 0 || name[5] == '\0')
            continue;
        size_t name_size = strlen(name + 5) + 1;
        if (out && size) {
            if (needed + name_size > size) {
                free(names);
                errno = ERANGE;
                return -1;
            }
            memcpy(out + needed, name + 5, name_size);
        }
        needed += name_size;
    }
    free(names);
    return (ssize_t)needed;
}

ssize_t darwin_listxattr(const char *path, char *names, size_t size, int options) DARWIN_SYMBOL(listxattr);
ssize_t darwin_listxattr(const char *path, char *names, size_t size, int options) {
    return xattr_list_to_darwin(path, -1, names, size, options);
}

ssize_t darwin_flistxattr(int fd, char *names, size_t size, int options) DARWIN_SYMBOL(flistxattr);
ssize_t darwin_flistxattr(int fd, char *names, size_t size, int options) {
    return xattr_list_to_darwin(NULL, fd, names, size, options & ~0x41);
}

// MARK: - Access control lists

// Darwin's ACLs are its own extended kind (ACL_TYPE_EXTENDED, 0x100), the
// only kind it supports, kept by the file system beside a file's mode. Linux
// has no such ACLs (its POSIX ACLs are another model, and libacl isn't
// linked), so every file here has none: acl_get_file says ENOENT, as Darwin
// does for a file without one, and acl_set_file can give a file an empty ACL,
// which it has already, but not one with entries (ENOTSUP). An ACL object
// holds no entries; nothing here adds any.
enum { DARWIN_ACL_TYPE_EXTENDED = 0x100, DARWIN_ACL_MAX_ENTRIES = 128, DARWIN_ACL_MAGIC = 0x50414331 };

struct darwin_acl {
    uint32_t magic;
    int capacity;
    int count;
};

void *darwin_acl_init(int count) DARWIN_SYMBOL(acl_init);
void *darwin_acl_init(int count) {
    if (count < 0) {
        errno = EINVAL;
        return NULL;
    }
    if (count > DARWIN_ACL_MAX_ENTRIES) {
        errno = ENOMEM;
        return NULL;
    }
    struct darwin_acl *acl = calloc(1, sizeof(*acl));
    if (!acl) {
        errno = ENOMEM;
        return NULL;
    }
    *acl = (struct darwin_acl){ DARWIN_ACL_MAGIC, count, 0 };
    return acl;
}

// Frees an ACL, or anything else the ACL functions handed out (text).
int darwin_acl_free(void *object) DARWIN_SYMBOL(acl_free);
int darwin_acl_free(void *object) {
    struct darwin_acl *acl = object;
    if (acl && acl->magic == DARWIN_ACL_MAGIC)
        acl->magic = 0;
    free(object);
    return 0;
}

void *darwin_acl_get_file(const char *path, int type) DARWIN_SYMBOL(acl_get_file);
void *darwin_acl_get_file(const char *path, int type) {
    struct stat64 info;
    if (type != DARWIN_ACL_TYPE_EXTENDED) {
        errno = EINVAL;
        return NULL;
    }
    if (stat64(path, &info) != 0)
        return NULL;
    errno = ENOENT;
    return NULL;
}

int darwin_acl_set_file(const char *path, int type, void *object) DARWIN_SYMBOL(acl_set_file);
int darwin_acl_set_file(const char *path, int type, void *object) {
    const struct darwin_acl *acl = object;
    struct stat64 info;
    if (type != DARWIN_ACL_TYPE_EXTENDED || !acl || acl->magic != DARWIN_ACL_MAGIC) {
        errno = EINVAL;
        return -1;
    }
    if (stat64(path, &info) != 0)
        return -1;
    if (acl->count != 0) {
        errno = ENOTSUP;
        return -1;
    }
    return 0;
}

// MARK: - Signal stacks and the rest

// Darwin's stack_t is { ss_sp, ss_size, ss_flags }; Linux's { ss_sp,
// ss_flags, ss_size }. SS_ONSTACK is 1 on both; SS_DISABLE is 4 on Darwin
// and 2 on Linux, which a Go runtime tells a thread with no signal stack by.
#define DARWIN_SS_DISABLE 4
struct darwin_stack { void *sp; size_t size; int flags; };

int darwin_sigaltstack(const struct darwin_stack *stack, struct darwin_stack *previous) DARWIN_SYMBOL(sigaltstack);
int darwin_sigaltstack(const struct darwin_stack *stack, struct darwin_stack *previous) {
    stack_t linux_stack, linux_previous;
    if (stack) {
        linux_stack.ss_sp = stack->sp;
        linux_stack.ss_size = stack->size;
        linux_stack.ss_flags = stack->flags & DARWIN_SS_DISABLE ? SS_DISABLE : 0;
    }
    int result = sigaltstack(stack ? &linux_stack : NULL, previous ? &linux_previous : NULL);
    if (result == 0 && stack && !(stack->flags & DARWIN_SS_DISABLE))
        perry_note_signal_stack(stack->sp, stack->size);
    if (result == 0 && previous) {
        previous->sp = linux_previous.ss_sp;
        previous->size = linux_previous.ss_size;
        previous->flags = (linux_previous.ss_flags & SS_ONSTACK ? 1 : 0) | (linux_previous.ss_flags & SS_DISABLE ? DARWIN_SS_DISABLE : 0);
    }
    return result;
}

const char *darwin_getprogname(void) DARWIN_SYMBOL(getprogname);
const char *darwin_getprogname(void) { return program_invocation_short_name; }

// MARK: - Semaphores

// Darwin's sem_t is an int, too small for glibc's: each semaphore sem_init
// makes is glibc's, found by the address of the app's. (Darwin itself
// fails sem_init, but games written against other systems' semaphores
// count on them.) Named ones, from sem_open, are glibc's pointers.

typedef struct semaphore_entry { const void *key; sem_t *semaphore; } semaphore_entry;
static pthread_mutex_t semaphores_lock = PTHREAD_MUTEX_INITIALIZER;
static semaphore_entry *semaphore_table;
static size_t semaphore_count, semaphore_capacity;

static sem_t *unnamed(const void *key) {
    sem_t *found = NULL;
    pthread_mutex_lock(&semaphores_lock);
    for (size_t i = 0; i < semaphore_count && !found; i++)
        if (semaphore_table[i].key == key) found = semaphore_table[i].semaphore;
    pthread_mutex_unlock(&semaphores_lock);
    return found;
}

int darwin_sem_init(void *semaphore, int shared, unsigned value) DARWIN_SYMBOL(sem_init);
int darwin_sem_init(void *semaphore, int shared, unsigned value) {
    (void)shared;
    if (!semaphore) { errno = EINVAL; return -1; }
    sem_t *existing = unnamed(semaphore);
    if (existing) return sem_init(existing, 0, value);
    sem_t *made = malloc(sizeof *made);
    if (!made || sem_init(made, 0, value) != 0) { free(made); errno = ENOSPC; return -1; }
    pthread_mutex_lock(&semaphores_lock);
    if (semaphore_count == semaphore_capacity) {
        size_t capacity = semaphore_capacity ? semaphore_capacity * 2 : 16;
        semaphore_entry *grown = realloc(semaphore_table, capacity * sizeof *grown);
        if (!grown) { pthread_mutex_unlock(&semaphores_lock); sem_destroy(made); free(made); errno = ENOSPC; return -1; }
        semaphore_table = grown;
        semaphore_capacity = capacity;
    }
    semaphore_table[semaphore_count++] = (semaphore_entry){ semaphore, made };
    pthread_mutex_unlock(&semaphores_lock);
    *(int *)semaphore = 0;
    return 0;
}

int darwin_sem_destroy(void *semaphore) DARWIN_SYMBOL(sem_destroy);
int darwin_sem_destroy(void *semaphore) {
    sem_t *found = NULL;
    pthread_mutex_lock(&semaphores_lock);
    for (size_t i = 0; i < semaphore_count; i++) {
        if (semaphore_table[i].key == semaphore) {
            found = semaphore_table[i].semaphore;
            semaphore_table[i] = semaphore_table[--semaphore_count];
            break;
        }
    }
    pthread_mutex_unlock(&semaphores_lock);
    if (!found) { errno = EINVAL; return -1; }
    sem_destroy(found);
    free(found);
    return 0;
}

/// The glibc semaphore for an app's: an unnamed one's, or a named one's own.
static sem_t *semaphore_for(void *semaphore) {
    sem_t *found = unnamed(semaphore);
    return found ? found : semaphore;
}

int darwin_sem_post(void *semaphore) DARWIN_SYMBOL(sem_post);
int darwin_sem_post(void *semaphore) { return sem_post(semaphore_for(semaphore)); }

int darwin_sem_wait(void *semaphore) DARWIN_SYMBOL(sem_wait);
int darwin_sem_wait(void *semaphore) { return sem_wait(semaphore_for(semaphore)); }

int darwin_sem_trywait(void *semaphore) DARWIN_SYMBOL(sem_trywait);
int darwin_sem_trywait(void *semaphore) { return sem_trywait(semaphore_for(semaphore)); }

/// A named semaphore's name for glibc: one slash, then the rest without any.
static void semaphore_name(const char *name, char *out, size_t size) {
    while (*name == '/') name++;
    snprintf(out, size, "/%s", name);
    for (char *c = out + 1; *c; c++)
        if (*c == '/') *c = '_';
}

// sem_open(name, flags, mode, value): glibc's semaphore, with Darwin's
// O_CREAT and O_EXCL. Darwin's SEM_FAILED is -1, where glibc's is 0.
sem_t *perry_vsem_open(const char *name, int flags, va_list arguments) {
    enum { DARWIN_O_CREAT = 0x200, DARWIN_O_EXCL = 0x800 };
    int linux_flags = 0;
    mode_t mode = 0;
    unsigned value = 0;
    if (flags & DARWIN_O_CREAT) {
        linux_flags |= O_CREAT;
        mode = (mode_t)va_arg(arguments, int);
        value = va_arg(arguments, unsigned);
    }
    if (flags & DARWIN_O_EXCL) linux_flags |= O_EXCL;
    if (!name) { errno = EINVAL; return (sem_t *)-1; }
    char path[256];
    semaphore_name(name, path, sizeof path);
    sem_t *opened = sem_open(path, linux_flags, mode, value);
    return opened == SEM_FAILED ? (sem_t *)-1 : opened;
}

int darwin_sem_close(void *semaphore) DARWIN_SYMBOL(sem_close);
int darwin_sem_close(void *semaphore) { return sem_close(semaphore); }

int darwin_sem_unlink(const char *name) DARWIN_SYMBOL(sem_unlink);
int darwin_sem_unlink(const char *name) {
    if (!name) { errno = EINVAL; return -1; }
    char path[256];
    semaphore_name(name, path, sizeof path);
    return sem_unlink(path);
}

// Compares in time that depends only on the length: 0 when equal.
int darwin_timingsafe_bcmp(const void *a, const void *b, size_t length) DARWIN_SYMBOL(timingsafe_bcmp);
int darwin_timingsafe_bcmp(const void *a, const void *b, size_t length) {
    const unsigned char *x = a, *y = b;
    unsigned char difference = 0;
    for (size_t i = 0; i < length; i++)
        difference |= x[i] ^ y[i];
    return difference != 0;
}

// MARK: - Atomic queues

// OSAtomicEnqueue and OSAtomicDequeue: a last-in, first-out list threaded
// through its elements, `offset` bytes into each. Darwin's are lock-free;
// here one lock guards every list, as the calls are short.
typedef struct {
    void *first;
    long unused;
} darwin_queue_head;

static pthread_mutex_t queue_lock = PTHREAD_MUTEX_INITIALIZER;

void darwin_OSAtomicEnqueue(darwin_queue_head *list, void *element, size_t offset) DARWIN_SYMBOL(OSAtomicEnqueue);
void darwin_OSAtomicEnqueue(darwin_queue_head *list, void *element, size_t offset) {
    pthread_mutex_lock(&queue_lock);
    *(void **)((char *)element + offset) = list->first;
    list->first = element;
    pthread_mutex_unlock(&queue_lock);
}

void *darwin_OSAtomicDequeue(darwin_queue_head *list, size_t offset) DARWIN_SYMBOL(OSAtomicDequeue);
void *darwin_OSAtomicDequeue(darwin_queue_head *list, size_t offset) {
    pthread_mutex_lock(&queue_lock);
    void *element = list->first;
    if (element)
        list->first = *(void **)((char *)element + offset);
    pthread_mutex_unlock(&queue_lock);
    return element;
}

// MARK: - The floating-point environment

// Darwin's arm64 fenv_t is the status and control registers as two 64-bit
// words, status first; glibc's is two 32-bit words, control first.
typedef struct {
    uint64_t status;
    uint64_t control;
} darwin_fenv;

/// FE_DFL_ENV: nothing raised, round to nearest.
const darwin_fenv darwin_FE_DFL_ENV DARWIN_SYMBOL(_FE_DFL_ENV) = { 0, 0 };

int darwin_fegetenv(darwin_fenv *environment) DARWIN_SYMBOL(fegetenv);
int darwin_fegetenv(darwin_fenv *environment) {
#if defined(__aarch64__)
    uint64_t status, control;
    __asm__("mrs %0, fpsr" : "=r"(status));
    __asm__("mrs %0, fpcr" : "=r"(control));
    environment->status = status;
    environment->control = control;
#else
    environment->status = environment->control = 0;
#endif
    return 0;
}

int darwin_fesetenv(const darwin_fenv *environment) DARWIN_SYMBOL(fesetenv);
int darwin_fesetenv(const darwin_fenv *environment) {
#if defined(__aarch64__)
    uint64_t status = environment->status, control = environment->control;
    __asm__("msr fpsr, %0" : : "r"(status));
    __asm__("msr fpcr, %0" : : "r"(control));
#else
    (void)environment;
#endif
    return 0;
}

// math.h's classification macros, as older SDKs compile them: calls to
// these for each type. A long double's is the only argument, so the
// difference between Darwin's i386 long double (16 bytes on the stack) and
// glibc's (12) doesn't move it.
#define CLASSIFIER(name, type, test) \
    DARWIN_FLOAT_ABI int darwin_##name(type value) DARWIN_SYMBOL(name); \
    int darwin_##name(type value) { return test(value) != 0; }
CLASSIFIER(finite, double, __builtin_isfinite)
CLASSIFIER(__isfinitef, float, __builtin_isfinite)
CLASSIFIER(__isfinited, double, __builtin_isfinite)
CLASSIFIER(__isfinitel, long double, __builtin_isfinite)
CLASSIFIER(__isinff, float, __builtin_isinf)
CLASSIFIER(__isinfd, double, __builtin_isinf)
CLASSIFIER(__isinfl, long double, __builtin_isinf)
CLASSIFIER(__isnanf, float, __builtin_isnan)
CLASSIFIER(__isnand, double, __builtin_isnan)
CLASSIFIER(__isnanl, long double, __builtin_isnan)
CLASSIFIER(__isnormalf, float, __builtin_isnormal)
CLASSIFIER(__isnormald, double, __builtin_isnormal)
CLASSIFIER(__isnormall, long double, __builtin_isnormal)
CLASSIFIER(__signbitf, float, __builtin_signbit)
CLASSIFIER(__signbitd, double, __builtin_signbit)
CLASSIFIER(__signbitl, long double, __builtin_signbit)
#undef CLASSIFIER

// MARK: - System calls by number

// syscall(2) with Darwin's numbers: the few that ask who is calling are
// answered; any other fails with ENOSYS, as one the kernel lacks does.
long darwin_syscall(long number) DARWIN_SYMBOL(syscall);
long darwin_syscall(long number) {
    switch (number) {
    case 20: return getpid();           // SYS_getpid
    case 24: return getuid();           // SYS_getuid
    case 25: return geteuid();          // SYS_geteuid
    case 39: return getppid();          // SYS_getppid
    case 286:                           // SYS_gettid: the thread's, as thread_selfid
    case 372: return gettid();          // SYS_thread_selfid
    default: break;
    }
    static _Atomic int warned;
    if (!atomic_exchange(&warned, 1))
        fprintf(stderr, "perry: warning: syscall %ld is not implemented\n", number);
    errno = ENOSYS;
    return -1;
}

// MARK: - Time zones

// time.h's zone globals, Darwin's own: tzset fills them from Linux's.
char *darwin_tzname[2] DARWIN_SYMBOL(tzname) = { "GMT", "GMT" };
long darwin_timezone DARWIN_SYMBOL(timezone) = 0;
int darwin_daylight DARWIN_SYMBOL(daylight) = 0;

void darwin_tzset(void) DARWIN_SYMBOL(tzset);
void darwin_tzset(void) {
    tzset();
    darwin_tzname[0] = tzname[0];
    darwin_tzname[1] = tzname[1];
    darwin_timezone = timezone;
    darwin_daylight = daylight;
}

#if defined(__i386__) || (defined(__powerpc__) && !defined(__powerpc64__))
#include <fnmatch.h>

// Darwin's FNM_NOESCAPE and FNM_PATHNAME are the other way round from glibc's.
int darwin_fnmatch(const char *pattern, const char *string, int flags) __asm__("_fnmatch$UNIX2003")
    __attribute__((visibility("default"), used));
int darwin_fnmatch(const char *pattern, const char *string, int flags) {
    int linux_flags = flags & ~3;
    if (flags & 1) linux_flags |= FNM_NOESCAPE;
    if (flags & 2) linux_flags |= FNM_PATHNAME;
    return fnmatch(pattern, string, linux_flags);
}

#if defined(__powerpc__)
// Mac OS X 10.4's name, which ppc code built for it calls; thunks.S has
// it on the 64-bit architectures.
int darwin_fnmatch_1040(const char *pattern, const char *string, int flags) __asm__("_fnmatch")
    __attribute__((visibility("default"), used));
int darwin_fnmatch_1040(const char *pattern, const char *string, int flags) { return darwin_fnmatch(pattern, string, flags); }
#endif
#endif

// MARK: - Bootstrap

// The Mach registry resolves both local and remote ports. Keep one
// registration per receive right so destroying it releases the name.
unsigned darwin_bootstrap_port DARWIN_SYMBOL(bootstrap_port) = 0;

enum { BOOTSTRAP_UNKNOWN_SERVICE = 1102 };
static pthread_mutex_t bootstrap_lock = PTHREAD_MUTEX_INITIALIZER;

int darwin_bootstrap_look_up(unsigned port, const char *name, unsigned *service) DARWIN_SYMBOL(bootstrap_look_up);
int darwin_bootstrap_look_up(unsigned port, const char *name, unsigned *service) {
    (void)port;
    unsigned found = name ? perry_mach_lookup(name) : 0;
    if (service) *service = found;
    return found ? 0 : BOOTSTRAP_UNKNOWN_SERVICE;
}

/// bootstrap_look_up with the launchd of Mac OS X 10.5's options (a pid
/// whose per-process service is wanted, flags), which this namespace has no
/// use for.
int darwin_bootstrap_look_up2(unsigned port, const char *name, unsigned *service, int pid, uint64_t flags)
    DARWIN_SYMBOL(bootstrap_look_up2);
int darwin_bootstrap_look_up2(unsigned port, const char *name, unsigned *service, int pid, uint64_t flags) {
    (void)pid, (void)flags;
    return darwin_bootstrap_look_up(port, name, service);
}

/// Checks a service in: a new port, with its receive right, under the
/// name, which another check-in of it is refused.
int darwin_bootstrap_check_in(unsigned port, const char *name, unsigned *service) DARWIN_SYMBOL(bootstrap_check_in);
int darwin_bootstrap_check_in(unsigned port, const char *name, unsigned *service) {
    (void)port;
    if (!name || strlen(name) >= 128)
        return BOOTSTRAP_UNKNOWN_SERVICE;
    pthread_mutex_lock(&bootstrap_lock);
    unsigned made = 0;
    int result = darwin_mach_port_allocate(0, 1, &made); // MACH_PORT_RIGHT_RECEIVE
    if (result == 0) {
        result = perry_mach_publish(name, made);
        if (result != 0)
            darwin_mach_port_destroy(0, made);
    }
    pthread_mutex_unlock(&bootstrap_lock);
    if (service) *service = result == 0 ? made : 0;
    return result;
}

/// A bootstrap or Mach error's message, as launchd's library words them.
const char *darwin_bootstrap_strerror(int error) DARWIN_SYMBOL(bootstrap_strerror);
const char *darwin_bootstrap_strerror(int error) {
    switch (error) {
    case 0: return "Success";
    case 1100: return "Permission denied";
    case 1101: return "Service name already exists";
    case 1102: return "Unknown service name";
    case 1103: return "Service not active";
    case 1104: return "Bad service type";
    case 1105: return "Service is not privileged";
    case 1106: return "No memory";
    case 1107: return "Out of resources";
    default: return "(os/kern) unknown error code";
    }
}

// MARK: - Fileports

// A descriptor as a port, to send in a message: a port standing for a
// duplicate of the descriptor, which a descriptor made from it duplicates
// again. Sent to another process, it stands for a duplicate there.
int darwin_fileport_makeport(int fd, unsigned *port) DARWIN_SYMBOL(fileport_makeport);
int darwin_fileport_makeport(int fd, unsigned *port) {
    int copy = fcntl(fd, F_DUPFD_CLOEXEC, 0);
    if (copy < 0)
        return -1;
    unsigned made = 0;
    if (darwin_mach_port_allocate(0, 1, &made) != 0 || perry_mach_port_set_fd(made, copy) != 0) {
        close(copy);
        errno = ENOMEM;
        return -1;
    }
    *port = made;
    return 0;
}

int darwin_fileport_makefd(unsigned port) DARWIN_SYMBOL(fileport_makefd);
int darwin_fileport_makefd(unsigned port) {
    int fd = perry_mach_port_fd(port);
    if (fd < 0) {
        errno = EINVAL;
        return -1;
    }
    return fcntl(fd, F_DUPFD_CLOEXEC, 0);
}

// MARK: - launch.h

// Legacy launchd clients construct a request before discovering whether
// the service is reachable. Dictionaries own their values, but lookups
// return borrowed references. The wire protocol is not available here.
enum { launch_dictionary = 1, launch_string = 7 };
struct launch_entry {
    char *key;
    struct launch_value *value;
    struct launch_entry *next;
};
struct launch_value {
    int type;
    union {
        char *string;
        struct launch_entry *entries;
    };
};

struct launch_value *darwin_launch_data_alloc(int type) DARWIN_SYMBOL(launch_data_alloc);
struct launch_value *darwin_launch_data_alloc(int type) {
    if (type != launch_dictionary && type != launch_string) { errno = EINVAL; return NULL; }
    struct launch_value *data = calloc(1, sizeof(*data));
    if (data) data->type = type;
    return data;
}

void darwin_launch_data_free(struct launch_value *data) DARWIN_SYMBOL(launch_data_free);
void darwin_launch_data_free(struct launch_value *data) {
    if (!data) return;
    if (data->type == launch_string) {
        free(data->string);
    } else {
        while (data->entries) {
            struct launch_entry *entry = data->entries;
            data->entries = entry->next;
            free(entry->key);
            darwin_launch_data_free(entry->value);
            free(entry);
        }
    }
    free(data);
}

int darwin_launch_data_get_type(const struct launch_value *data) DARWIN_SYMBOL(launch_data_get_type);
int darwin_launch_data_get_type(const struct launch_value *data) { return data ? data->type : 0; }

bool darwin_launch_data_set_string(struct launch_value *data, const char *value) DARWIN_SYMBOL(launch_data_set_string);
bool darwin_launch_data_set_string(struct launch_value *data, const char *value) {
    if (!data || data->type != launch_string || !value) return false;
    char *copy = strdup(value);
    if (!copy) return false;
    free(data->string);
    data->string = copy;
    return true;
}

struct launch_value *darwin_launch_data_new_string(const char *value) DARWIN_SYMBOL(launch_data_new_string);
struct launch_value *darwin_launch_data_new_string(const char *value) {
    struct launch_value *data = darwin_launch_data_alloc(launch_string);
    if (darwin_launch_data_set_string(data, value)) return data;
    darwin_launch_data_free(data);
    return NULL;
}

const char *darwin_launch_data_get_string(const struct launch_value *data) DARWIN_SYMBOL(launch_data_get_string);
const char *darwin_launch_data_get_string(const struct launch_value *data) {
    return data && data->type == launch_string ? data->string : NULL;
}

static struct launch_entry *launch_find(const struct launch_value *dict, const char *key) {
    if (!dict || dict->type != launch_dictionary || !key) return NULL;
    for (struct launch_entry *entry = dict->entries; entry; entry = entry->next)
        if (!strcasecmp(entry->key, key)) return entry;
    return NULL;
}

struct launch_value *darwin_launch_data_dict_lookup(const struct launch_value *dict, const char *key) DARWIN_SYMBOL(launch_data_dict_lookup);
struct launch_value *darwin_launch_data_dict_lookup(const struct launch_value *dict, const char *key) {
    struct launch_entry *entry = launch_find(dict, key);
    return entry ? entry->value : NULL;
}

bool darwin_launch_data_dict_insert(struct launch_value *dict, struct launch_value *value, const char *key) DARWIN_SYMBOL(launch_data_dict_insert);
bool darwin_launch_data_dict_insert(struct launch_value *dict, struct launch_value *value, const char *key) {
    if (!dict || dict->type != launch_dictionary || !value || value == dict || !key) return false;
    struct launch_entry *entry = launch_find(dict, key);
    if (entry) {
        if (entry->value != value) darwin_launch_data_free(entry->value);
    } else {
        entry = calloc(1, sizeof(*entry));
        if (!entry) return false;
        entry->key = strdup(key);
        if (!entry->key) { free(entry); return false; }
        entry->next = dict->entries;
        dict->entries = entry;
    }
    entry->value = value;
    return true;
}

void *darwin_launch_msg(void *message) DARWIN_SYMBOL(launch_msg);
void *darwin_launch_msg(void *message) {
    (void)message;
    errno = ENOTCONN;
    return NULL;
}

// MARK: - Sandbox

// Perry supplies an application home directory without a Darwin sandbox.
bool darwin_sandbox_in_a_container(void) DARWIN_SYMBOL(_sandbox_in_a_container);
bool darwin_sandbox_in_a_container(void) { return false; }

// A caller must not continue under the assumption that its Seatbelt
// policy is active. Return the API's failure result even in continue mode.
int darwin_sandbox_init_with_parameters(const char *profile, uint64_t flags, const char *const *parameters,
                                         char **error) DARWIN_SYMBOL(sandbox_init_with_parameters);
int darwin_sandbox_init_with_parameters(const char *profile, uint64_t flags, const char *const *parameters,
                                         char **error) {
    (void)profile, (void)flags, (void)parameters;
    if (error)
        *error = strdup("Sandbox unsupported");
    errno = ENOTSUP;
    return -1;
}

void darwin_sandbox_free_error(char *error) DARWIN_SYMBOL(sandbox_free_error);
void darwin_sandbox_free_error(char *error) {
    free(error);
}

/// Whether the sandbox would refuse a process an operation (or, with none
/// named, whether the process is sandboxed): no process is here. The
/// arguments after the filter type are the filter's, unread.
int darwin_sandbox_check(int pid, const char *operation, int type, ...) DARWIN_SYMBOL(sandbox_check);
int darwin_sandbox_check(int pid, const char *operation, int type, ...) {
    (void)pid, (void)operation, (void)type;
    return 0;
}

// MARK: - Sandbox extensions

// A program asks the sandbox for a token that lets another process open a
// file (Swift Playgrounds' PGNSandboxExtension), and names the kind with
// these strings. There is no sandbox here to ask: the token is a made-up one,
// the consuming of it succeeds, and nothing is released. The kinds are
// pointers to their names, as libsystem_sandbox's are.
const char *darwin_APP_SANDBOX_READ DARWIN_SYMBOL(APP_SANDBOX_READ) = "com.apple.app-sandbox.read";
const char *darwin_APP_SANDBOX_READ_WRITE DARWIN_SYMBOL(APP_SANDBOX_READ_WRITE) = "com.apple.app-sandbox.read-write";

char *darwin_sandbox_extension_issue_file(const char *extension_class, const char *path, uint32_t flags)
    DARWIN_SYMBOL(sandbox_extension_issue_file);
char *darwin_sandbox_extension_issue_file(const char *extension_class, const char *path, uint32_t flags) {
    (void)extension_class; (void)path; (void)flags;
    return strdup("perry-sandbox-extension");
}

int64_t darwin_sandbox_extension_consume(const char *token) DARWIN_SYMBOL(sandbox_extension_consume);
int64_t darwin_sandbox_extension_consume(const char *token) { (void)token; return 1; }

int darwin_sandbox_extension_release(int64_t handle) DARWIN_SYMBOL(sandbox_extension_release);
int darwin_sandbox_extension_release(int64_t handle) { (void)handle; return 0; }

// getopt: glibc's, in POSIX's order (Darwin's doesn't move the operands
// to the end), with Darwin's own optind, optarg, opterr, optopt and
// optreset kept in step with glibc's around each call.
#include <getopt.h>

int darwin_optind DARWIN_SYMBOL(optind) = 1;
int darwin_opterr DARWIN_SYMBOL(opterr) = 1;
int darwin_optopt DARWIN_SYMBOL(optopt);
int darwin_optreset DARWIN_SYMBOL(optreset);
char *darwin_optarg DARWIN_SYMBOL(optarg);

int darwin_getopt(int argc, char *const argv[], const char *options) DARWIN_SYMBOL(getopt);
int darwin_getopt(int argc, char *const argv[], const char *options) {
    char posix[256];
    snprintf(posix, sizeof posix, "+%s", options ? options : "");
    // optreset, or optind set back to 0, starts over (glibc's way is 0).
    optind = darwin_optreset || darwin_optind == 0 ? 0 : darwin_optind;
    darwin_optreset = 0;
    opterr = darwin_opterr;
    int result = getopt(argc, argv, posix);
    darwin_optind = optind;
    darwin_optarg = optarg;
    darwin_optopt = optopt;
    return result;
}

int darwin_getopt_unix2003(int argc, char *const argv[], const char *options) __asm__("_getopt$UNIX2003")
    __attribute__((visibility("default"), used));
int darwin_getopt_unix2003(int argc, char *const argv[], const char *options) { return darwin_getopt(argc, argv, options); }

// getopt_long and getopt_long_only: glibc's, which move operands to the
// end as Darwin's (FreeBSD's) do; struct option is laid out the same.
static void darwin_getopt_enter(void) {
    optind = darwin_optreset || darwin_optind == 0 ? 0 : darwin_optind;
    darwin_optreset = 0;
    opterr = darwin_opterr;
}

static int darwin_getopt_leave(int result) {
    darwin_optind = optind;
    darwin_optarg = optarg;
    darwin_optopt = optopt;
    return result;
}

int darwin_getopt_long(int argc, char *const argv[], const char *options, const struct option *longs, int *index)
    DARWIN_SYMBOL(getopt_long);
int darwin_getopt_long(int argc, char *const argv[], const char *options, const struct option *longs, int *index) {
    darwin_getopt_enter();
    return darwin_getopt_leave(getopt_long(argc, argv, options ? options : "", longs, index));
}

int darwin_getopt_long_only(int argc, char *const argv[], const char *options, const struct option *longs, int *index)
    DARWIN_SYMBOL(getopt_long_only);
int darwin_getopt_long_only(int argc, char *const argv[], const char *options, const struct option *longs, int *index) {
    darwin_getopt_enter();
    return darwin_getopt_leave(getopt_long_only(argc, argv, options ? options : "", longs, index));
}

// MARK: - Odds and ends the GNU toolchain uses

#include <sys/wait.h>

int darwin_putenv(char *string) DARWIN_SYMBOL(putenv);
int darwin_putenv(char *string) { return putenv(string); }

// A signal's description, by Darwin's number.
char *darwin_strsignal(int signal) DARWIN_SYMBOL(strsignal);
char *darwin_strsignal(int signal) {
    int linux_signal = perry_signal_to_linux(signal);
    return strsignal(linux_signal > 0 ? linux_signal : signal);
}

int darwin_wcswidth(const wchar_t *string, size_t count) DARWIN_SYMBOL(wcswidth);
int darwin_wcswidth(const wchar_t *string, size_t count) { return wcswidth(string, count); }

int darwin_toupper(int c) DARWIN_SYMBOL(toupper);
int darwin_toupper(int c) { return c >= -1 && c < 256 ? PERRY_TOUPPER(c) : c; }

int darwin_tolower(int c) DARWIN_SYMBOL(tolower);
int darwin_tolower(int c) { return c >= -1 && c < 256 ? PERRY_TOLOWER(c) : c; }

int darwin_iswalnum(wint_t c) DARWIN_SYMBOL(iswalnum);
int darwin_iswalnum(wint_t c) { return iswalnum(c) != 0; }

int darwin_iswalpha(wint_t c) DARWIN_SYMBOL(iswalpha);
int darwin_iswalpha(wint_t c) { return iswalpha(c) != 0; }

int darwin_iswdigit(wint_t c) DARWIN_SYMBOL(iswdigit);
int darwin_iswdigit(wint_t c) { return iswdigit(c) != 0; }

int darwin_iswspace(wint_t c) DARWIN_SYMBOL(iswspace);
int darwin_iswspace(wint_t c) { return iswspace(c) != 0; }

wint_t darwin_towlower(wint_t c) DARWIN_SYMBOL(towlower);
wint_t darwin_towlower(wint_t c) { return towlower(c); }

wint_t darwin_towupper(wint_t c) DARWIN_SYMBOL(towupper);
wint_t darwin_towupper(wint_t c) { return towupper(c); }

char *darwin_rindex(const char *string, int c) DARWIN_SYMBOL(rindex);
char *darwin_rindex(const char *string, int c) { return strrchr(string, c); }

char *darwin_index(const char *string, int c) DARWIN_SYMBOL(index);
char *darwin_index(const char *string, int c) { return strchr(string, c); }

int darwin_nice(int increment) DARWIN_SYMBOL(nice);
int darwin_nice(int increment) { return nice(increment); }

// Darwin uses 0x10 for WCONTINUED and reports SIGCONT as a stopped
// status. Translate the signal number for the selected child only.
static pid_t wait_for_child(pid_t pid, int *status, int options, struct rusage *usage) {
    if (options & ~0x13) {
        errno = EINVAL;
        return -1;
    }
    int flags = (options & 1 ? WNOHANG : 0) | (options & 2 ? WUNTRACED : 0) |
                (options & 0x10 ? WCONTINUED : 0);
    int result;
    pid_t child = wait4(pid, &result, flags, usage);
    if (child <= 0) return child;
    // Darwin reports maximum resident size in bytes, Linux in KiB.
    if (usage) usage->ru_maxrss *= 1024;
    if (status) {
        if (WIFCONTINUED(result)) result = (19 << 8) | 0x7f;
        else if (WIFSTOPPED(result)) {
            int signal = signal_to_darwin(WSTOPSIG(result));
            if (signal > 0) result = (signal << 8) | 0x7f;
        } else if (WIFSIGNALED(result)) {
            int signal = signal_to_darwin(WTERMSIG(result));
            if (signal > 0) result = (result & 0x80) | signal;
        }
        *status = result;
    }
    return child;
}

pid_t darwin_wait(int *status) DARWIN_SYMBOL(wait);
pid_t darwin_wait(int *status) { return wait_for_child(-1, status, 0, NULL); }

pid_t darwin_wait3(int *status, int options, struct rusage *usage) DARWIN_SYMBOL(wait3);
pid_t darwin_wait3(int *status, int options, struct rusage *usage) {
    return wait_for_child(-1, status, options, usage);
}

#if defined(__x86_64__)
pid_t darwin_waitpid(pid_t pid, int *status, int options) DARWIN_SYMBOL(waitpid);
pid_t darwin_waitpid(pid_t pid, int *status, int options) {
    return wait_for_child(pid, status, options, NULL);
}

pid_t darwin_wait4(pid_t pid, int *status, int options, struct rusage *usage) DARWIN_SYMBOL(wait4);
pid_t darwin_wait4(pid_t pid, int *status, int options, struct rusage *usage) {
    return wait_for_child(pid, status, options, usage);
}
#endif

// MARK: - File modes (BSD's setmode and getmode)

// What setmode returns, for the caller to free: chmod's mode string, and
// the umask, whose bits a clause naming no one leaves alone.
typedef struct {
    mode_t mask;
    char text[];
} darwin_mode_set;

// A mode string applied to `mode`: octal digits, or clauses such as
// "u+rwX,g-w,o=". False when it is neither.
static bool apply_mode(const char *text, mode_t mask, mode_t *mode) {
    if (*text >= '0' && *text <= '7') {
        char *end;
        unsigned long octal = strtoul(text, &end, 8);
        if (*end || octal > 07777) return false;
        *mode = (*mode & ~07777u) | (mode_t)octal;
        return true;
    }
    mode_t result = *mode;
    do {
        mode_t who = 0;
        for (; *text && strchr("ugoa", *text); text++)
            who |= *text == 'u' ? 04700 : *text == 'g' ? 02070 : *text == 'o' ? 00007 : 07777;
        mode_t affected = who ? who : 07777;
        if (!*text || !strchr("+-=", *text)) return false;
        while (*text && strchr("+-=", *text)) {
            char operation = *text++;
            mode_t bits = 0;
            mode_t added = 0;
            bool copied = false;
            if (*text && strchr("ugo", *text)) {
                // Another class's permissions, copied.
                int shift = *text == 'u' ? 6 : *text == 'g' ? 3 : 0;
                bits = ((result >> shift) & 7) * 0111;
                copied = true;
                text++;
            } else {
                for (; *text && strchr("rwxXst", *text); text++) {
                    if (*text == 'r') bits |= 0444;
                    else if (*text == 'w') bits |= 0222;
                    else if (*text == 'x') bits |= 0111;
                    // Execute for a directory, or a file someone may run,
                    // added whatever the operator, as BSD does.
                    else if (*text == 'X') added = S_ISDIR(*mode) || (*mode & 0111) ? 0111 : 0;
                    else if (*text == 's') bits |= 06000;
                    else bits |= 01000;
                }
            }
            bits &= affected;
            if (!who) bits &= ~mask;
            if (operation == '+') result |= bits;
            else if (operation == '-') result &= ~bits;
            // A copy of permissions leaves the set-ID and sticky bits,
            // and when it names no one, the umask's bits.
            else result = (result & ~(!copied ? affected : who ? affected & 0777 : 0777 & ~mask)) | bits;
            result |= added & affected & (who ? 07777u : ~(unsigned)mask);
        }
    } while (*text == ',' && *++text);
    if (*text) return false;
    *mode = result;
    return true;
}

void *darwin_setmode(const char *text) DARWIN_SYMBOL(setmode);
void *darwin_setmode(const char *text) {
    mode_t mode = 0;
    if (!text || !apply_mode(text, 0, &mode)) {
        errno = EINVAL;
        return NULL;
    }
    size_t length = strlen(text) + 1;
    darwin_mode_set *set = malloc(sizeof *set + length);
    if (!set) return NULL;
    set->mask = umask(0);
    umask(set->mask);
    memcpy(set->text, text, length);
    return set;
}

// Darwin's mode_t is 16 bits.
uint16_t darwin_getmode(const void *opaque, uint16_t old) DARWIN_SYMBOL(getmode);
uint16_t darwin_getmode(const void *opaque, uint16_t old) {
    const darwin_mode_set *set = opaque;
    mode_t mode = old;
    apply_mode(set->text, set->mask, &mode);
    return (uint16_t)mode;
}

// libgcc's population count, which Darwin's libSystem carries.
int darwin_popcountdi2(int64_t value) DARWIN_SYMBOL(__popcountdi2);
int darwin_popcountdi2(int64_t value) { return __builtin_popcountll((uint64_t)value); }

// MARK: - Architectures (<mach-o/arch.h>)

typedef struct {
    const char *name;
    int32_t cputype;
    int32_t cpusubtype;
    int byteorder;   // NX_LittleEndian 1, NX_BigEndian 2
    const char *description;
} darwin_arch_info;

enum { ARCH_ABI64 = 0x01000000, LITTLE = 1, BIG = 2 };

// Darwin's table: each family's generic entry first, then particular CPUs.
static const darwin_arch_info darwin_arch_infos[] = {
    {"hppa", 11, 0, BIG, "HP-PA"},
    {"i386", 7, 3, LITTLE, "Intel 80x86"},
    {"x86_64", 7 | ARCH_ABI64, 3, LITTLE, "Intel x86-64"},
    {"i860", 15, 0, BIG, "Intel 860"},
    {"m68k", 6, 1, BIG, "Motorola 68K"},
    {"m88k", 5, 0, BIG, "Motorola 88K"},
    {"ppc", 18, 0, BIG, "PowerPC"},
    {"ppc64", 18 | ARCH_ABI64, 0, BIG, "PowerPC 64-bit"},
    {"sparc", 14, 0, BIG, "SPARC"},
    {"arm", 12, 0, LITTLE, "ARM"},
    {"any", -1, -1, 0, "Architecture Independent"},
    {"veo", 255, 2, BIG, "veo"},
    {"little", -1, 0, LITTLE, "Little Endian"},
    {"big", -1, 1, BIG, "Big Endian"},
    {"i486", 7, 4, LITTLE, "Intel 80486"},
    {"i486SX", 7, 0x84, LITTLE, "Intel 80486SX"},
    {"pentium", 7, 5, LITTLE, "Intel Pentium"},
    {"i586", 7, 5, LITTLE, "Intel 80586"},
    {"pentpro", 7, 0x16, LITTLE, "Intel Pentium Pro"},
    {"i686", 7, 0x16, LITTLE, "Intel Pentium Pro"},
    {"pentIIm3", 7, 0x36, LITTLE, "Intel Pentium II Model 3"},
    {"pentIIm5", 7, 0x56, LITTLE, "Intel Pentium II Model 5"},
    {"pentium4", 7, 0x0a, LITTLE, "Intel Pentium 4"},
    {"ppc601", 18, 1, BIG, "PowerPC 601"},
    {"ppc603", 18, 3, BIG, "PowerPC 603"},
    {"ppc603e", 18, 4, BIG, "PowerPC 603e"},
    {"ppc603ev", 18, 5, BIG, "PowerPC 603ev"},
    {"ppc604", 18, 6, BIG, "PowerPC 604"},
    {"ppc604e", 18, 7, BIG, "PowerPC 604e"},
    {"ppc750", 18, 9, BIG, "PowerPC 750"},
    {"ppc7400", 18, 10, BIG, "PowerPC 7400"},
    {"ppc7450", 18, 11, BIG, "PowerPC 7450"},
    {"ppc970", 18, 100, BIG, "PowerPC 970"},
    {"ppc970-64", 18 | ARCH_ABI64, 100, BIG, "PowerPC 970 64-bit"},
    {"armv4t", 12, 5, LITTLE, "arm v4t"},
    {"armv5", 12, 7, LITTLE, "arm v5"},
    {"xscale", 12, 8, LITTLE, "arm xscale"},
    {"armv6", 12, 6, LITTLE, "arm v6"},
    {"armv7", 12, 9, LITTLE, "arm v7"},
    {NULL, 0, 0, 0, NULL},
};

const darwin_arch_info *darwin_NXGetAllArchInfos(void) DARWIN_SYMBOL(NXGetAllArchInfos);
const darwin_arch_info *darwin_NXGetAllArchInfos(void) { return darwin_arch_infos; }

const darwin_arch_info *darwin_NXGetArchInfoFromName(const char *name) DARWIN_SYMBOL(NXGetArchInfoFromName);
const darwin_arch_info *darwin_NXGetArchInfoFromName(const char *name) {
    for (const darwin_arch_info *info = darwin_arch_infos; name && info->name; info++)
        if (strcmp(info->name, name) == 0) return info;
    return NULL;
}

// Another architecture's entry, for NXGetArchInfoFromCpuType (mach.c).
const void *perry_arch_info_from_cpu_type(int32_t cputype, int32_t cpusubtype) {
    for (const darwin_arch_info *info = darwin_arch_infos; info->name; info++)
        if (info->cputype == cputype && (cpusubtype == -1 || (info->cpusubtype & 0x00ffffff) == (cpusubtype & 0x00ffffff))) return info;
    for (const darwin_arch_info *info = darwin_arch_infos; info->name; info++)
        if (info->cputype == cputype) return info;
    return NULL;
}

// MARK: - Old BSD interfaces the assembler uses

char *darwin_getwd(char *buffer) DARWIN_SYMBOL(getwd);
char *darwin_getwd(char *buffer) {
    if (getcwd(buffer, PATH_MAX)) return buffer;
    snprintf(buffer, PATH_MAX, "%s", strerror(errno));
    return NULL;
}

// The error messages by Darwin's errno, as sys_errlist lists them (10.6's
// list runs to EQFULL, 106).
int perry_darwin_errno_from_linux(int value);
enum { DARWIN_NERR = 107 };
// glibc exports _sys_errlist and _sys_nerr too, and a reference from here
// through the global offset table would bind to its (read-only) copies. The
// storage is static, so nothing interposes it, and Darwin's names are
// aliases of it.
static const char *sys_errlist_storage[DARWIN_NERR];
static const int sys_nerr_storage = DARWIN_NERR;
extern const char *darwin_sys_errlist[DARWIN_NERR] __asm__("_sys_errlist") __attribute__((alias("sys_errlist_storage"), visibility("default"), used));
extern const int darwin_sys_nerr __asm__("_sys_nerr") __attribute__((alias("sys_nerr_storage"), visibility("default"), used));

__attribute__((constructor)) static void init_sys_errlist(void) {
    sys_errlist_storage[0] = "Undefined error: 0";
    for (int value = 1; value < 134; value++) {
        int darwin = perry_darwin_errno_from_linux(value);
        if (darwin > 0 && darwin < DARWIN_NERR && !sys_errlist_storage[darwin]) sys_errlist_storage[darwin] = strerror(value);
    }
    for (int darwin = 1; darwin < DARWIN_NERR; darwin++)
        if (!sys_errlist_storage[darwin]) sys_errlist_storage[darwin] = "Unknown error";
}
