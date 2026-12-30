// Clocks, Mach time, memory mapping and system information with Darwin's
// ABI over glibc's: clock IDs, mmap and msync flags, struct utsname and
// sysconf names differ.

#define _GNU_SOURCE
#include "PerrySystem.h"

#include <errno.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>

// MARK: - Clocks

enum {
    DARWIN_CLOCK_REALTIME = 0,
    DARWIN_CLOCK_MONOTONIC_RAW = 4,
    DARWIN_CLOCK_MONOTONIC_RAW_APPROX = 5,
    DARWIN_CLOCK_MONOTONIC = 6,
    DARWIN_CLOCK_UPTIME_RAW = 8,
    DARWIN_CLOCK_UPTIME_RAW_APPROX = 9,
    DARWIN_CLOCK_PROCESS_CPUTIME_ID = 12,
    DARWIN_CLOCK_THREAD_CPUTIME_ID = 16,
};

// Darwin's monotonic clocks, raw ones too, count sleep, as
// mach_continuous_time does (Linux's boot time); its uptime clocks do not
// (Linux's monotonic ones). Swift's ContinuousClock reads
// CLOCK_MONOTONIC_RAW for deadlines libdispatch compares with the boot
// time, so after a suspend a raw clock that left sleep out would put every
// deadline in the past.
static int clock_to_linux(int clock) {
    switch (clock) {
    case DARWIN_CLOCK_REALTIME: return CLOCK_REALTIME;
    case DARWIN_CLOCK_MONOTONIC:
    case DARWIN_CLOCK_MONOTONIC_RAW:
    case DARWIN_CLOCK_MONOTONIC_RAW_APPROX: return CLOCK_BOOTTIME;
    case DARWIN_CLOCK_UPTIME_RAW:
    case DARWIN_CLOCK_UPTIME_RAW_APPROX: return CLOCK_MONOTONIC;
    case DARWIN_CLOCK_PROCESS_CPUTIME_ID: return CLOCK_PROCESS_CPUTIME_ID;
    case DARWIN_CLOCK_THREAD_CPUTIME_ID: return CLOCK_THREAD_CPUTIME_ID;
    default: return -1;
    }
}

// armv7's alone: arm64's pass straight through to glibc's (thunks.S).
#if defined(__arm__)
div_t darwin_div(int numerator, int denominator) DARWIN_SYMBOL(div);
div_t darwin_div(int numerator, int denominator) { return div(numerator, denominator); }
ldiv_t darwin_ldiv(long numerator, long denominator) DARWIN_SYMBOL(ldiv);
ldiv_t darwin_ldiv(long numerator, long denominator) { return ldiv(numerator, denominator); }

wchar_t *darwin_wmemcpy(wchar_t *to, const wchar_t *from, size_t count) DARWIN_SYMBOL(wmemcpy);
wchar_t *darwin_wmemcpy(wchar_t *to, const wchar_t *from, size_t count) { return wmemcpy(to, from, count); }
#endif

int darwin_clock_gettime(int clock, struct timespec *time) DARWIN_SYMBOL(clock_gettime);
int darwin_clock_gettime(int clock, struct timespec *time) {
    int linux_clock = clock_to_linux(clock);
    if (linux_clock < 0) {
        errno = EINVAL;
        return -1;
    }
    return clock_gettime(linux_clock, time);
}

int darwin_clock_getres(int clock, struct timespec *resolution) DARWIN_SYMBOL(clock_getres);
int darwin_clock_getres(int clock, struct timespec *resolution) {
    int linux_clock = clock_to_linux(clock);
    if (linux_clock < 0) {
        errno = EINVAL;
        return -1;
    }
    return clock_getres(linux_clock, resolution);
}

static uint64_t nanoseconds(int linux_clock) {
    struct timespec time;
    clock_gettime(linux_clock, &time);
    return (uint64_t)time.tv_sec * 1000000000ull + (uint64_t)time.tv_nsec;
}

uint64_t darwin_clock_gettime_nsec_np(int clock) DARWIN_SYMBOL(clock_gettime_nsec_np);
uint64_t darwin_clock_gettime_nsec_np(int clock) {
    int linux_clock = clock_to_linux(clock);
    if (linux_clock < 0) {
        errno = EINVAL;
        return 0;
    }
    return nanoseconds(linux_clock);
}

// The processor time used, in millionths of a second on both systems. The
// clock_t is as wide as a long: a word.
unsigned long darwin_clock(void) DARWIN_SYMBOL(clock);
unsigned long darwin_clock(void) {
    return (unsigned long)clock();
}

// Locale strings by Darwin's item numbers, in the C locale's English with
// UTF-8 as the character set. Items it has no string for are empty.
const char *darwin_nl_langinfo(int item) DARWIN_SYMBOL(nl_langinfo);
const char *darwin_nl_langinfo(int item) {
    static const char *const days[] = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" };
    static const char *const short_days[] = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" };
    static const char *const months[] = { "January", "February", "March", "April", "May", "June", "July",
                                          "August", "September", "October", "November", "December" };
    static const char *const short_months[] = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep",
                                                "Oct", "Nov", "Dec" };
    switch (item) {
    case 0: return "UTF-8";                      // CODESET
    case 1: return "%a %b %e %H:%M:%S %Y";       // D_T_FMT
    case 2: return "%m/%d/%y";                   // D_FMT
    case 3: return "%H:%M:%S";                   // T_FMT
    case 4: return "%I:%M:%S %p";                // T_FMT_AMPM
    case 5: return "AM";
    case 6: return "PM";
    case 50: return ".";                         // RADIXCHAR
    case 51: return "";                          // THOUSEP
    case 52: return "^[yY]";                     // YESEXPR
    case 53: return "^[nN]";                     // NOEXPR
    default: break;
    }
    if (item >= 7 && item <= 13) return days[item - 7];
    if (item >= 14 && item <= 20) return short_days[item - 14];
    if (item >= 21 && item <= 32) return months[item - 21];
    if (item >= 33 && item <= 44) return short_months[item - 33];
    return "";
}

// MARK: - Mach time

// Mach time ticks as on Apple silicon, 24 MHz: a timebase of 125/3 (a
// tick is 125/3 nanoseconds). Apple's arm64 code takes that timebase for
// granted: Swift's concurrency runtime makes dispatch deadlines in these
// ticks without asking mach_timebase_info. libPerrydispatch converts
// dispatch_time_t values between these ticks and Linux's nanoseconds.
//
// Intel Macs tick in nanoseconds, a timebase of 1/1, and their programs
// count on that as much: Batman: Arkham Asylum turns the timebase into
// seconds upside down, which only 1/1 survives. So on x86 a tick is a
// nanosecond.
typedef struct {
    uint32_t numer;
    uint32_t denom;
} darwin_timebase_info;

#if defined(__i386__) || defined(__x86_64__)
enum { TIMEBASE_NUMER = 1, TIMEBASE_DENOM = 1 };

static uint64_t ticks(int linux_clock) {
    return nanoseconds(linux_clock);
}

static uint64_t ticks_to_nanoseconds(uint64_t ticks) {
    return ticks;
}
#else
enum { TIMEBASE_NUMER = 125, TIMEBASE_DENOM = 3 };

static uint64_t ticks(int linux_clock) {
    // n * 3 / 125 without overflow, or the 128-bit arithmetic armv7 lacks.
    uint64_t n = nanoseconds(linux_clock);
    return n / 125 * 3 + n % 125 * 3 / 125;
}

static uint64_t ticks_to_nanoseconds(uint64_t ticks) {
    // n * 125 / 3, as ticks() does the other way.
    return ticks / 3 * 125 + ticks % 3 * 125 / 3;
}
#endif

uint64_t darwin_mach_absolute_time(void) DARWIN_SYMBOL(mach_absolute_time);
uint64_t darwin_mach_absolute_time(void) {
    return ticks(CLOCK_MONOTONIC);
}

uint64_t darwin_mach_approximate_time(void) DARWIN_SYMBOL(mach_approximate_time);
uint64_t darwin_mach_approximate_time(void) {
    return ticks(CLOCK_MONOTONIC_COARSE);
}

uint64_t darwin_mach_continuous_time(void) DARWIN_SYMBOL(mach_continuous_time);
uint64_t darwin_mach_continuous_time(void) {
    return ticks(CLOCK_BOOTTIME);
}

uint64_t darwin_mach_continuous_approximate_time(void) DARWIN_SYMBOL(mach_continuous_approximate_time);
uint64_t darwin_mach_continuous_approximate_time(void) {
    return ticks(CLOCK_BOOTTIME);
}

int darwin_mach_wait_until(uint64_t deadline) DARWIN_SYMBOL(mach_wait_until);
int darwin_mach_wait_until(uint64_t deadline) {
    uint64_t now = ticks(CLOCK_MONOTONIC);
    if (deadline > now) {
        uint64_t n = ticks_to_nanoseconds(deadline - now);
        struct timespec wait = { .tv_sec = n / 1000000000, .tv_nsec = n % 1000000000 };
        while (nanosleep(&wait, &wait) != 0 && errno == EINTR) {}
    }
    return 0;   // KERN_SUCCESS
}

int darwin_mach_timebase_info(darwin_timebase_info *info) DARWIN_SYMBOL(mach_timebase_info);
int darwin_mach_timebase_info(darwin_timebase_info *info) {
    info->numer = TIMEBASE_NUMER;
    info->denom = TIMEBASE_DENOM;
    return 0;   // KERN_SUCCESS
}

// MARK: - Memory mapping

enum {
    DARWIN_MAP_NOCACHE = 0x400,
    DARWIN_MAP_JIT = 0x800,
    DARWIN_MAP_ANON = 0x1000,
    DARWIN_MAP_NORESERVE = 0x40,
    DARWIN_MAP_RESILIENT_CODESIGN = 0x2000,
    DARWIN_MAP_RESILIENT_MEDIA = 0x4000,
    DARWIN_MS_SYNC = 0x10,
    DARWIN_MS_KILLPAGES = 0x4,
    DARWIN_MS_DEACTIVATE = 0x8,
    DARWIN_MADV_FREE = 5,
    DARWIN_MADV_ZERO_WIRED_PAGES = 6,
    DARWIN_MADV_FREE_REUSABLE = 7,
    DARWIN_MADV_FREE_REUSE = 8,
    DARWIN_MADV_CAN_REUSE = 9,
};

enum { DARWIN_PAGE_SIZE = PERRY_PAGE_SIZE };

// Where a 64-bit program's mappings go when the kernel would pick the
// address: a span of addresses of their own, below where Linux puts its own
// mappings and glibc its heap. Darwin keeps what malloc gives out apart from
// what mmap and vm_allocate give out, and programs lean on that: Unreal's
// allocator notes the lowest and the highest block malloc gave it before
// its own heap was up, and takes any pointer between the two for one of
// those blocks, so a pool it maps later must not lie among them. The span
// is walked upward and not used again. Where it can't be had (a kernel with
// a smaller address space), the kernel places the mapping as before.
#if UINTPTR_MAX > 0xffffffffu
static uintptr_t map_span_next = (uintptr_t)1 << 44;
static const uintptr_t map_span_end = (uintptr_t)1 << 45;

/// `length` bytes of the span, mapped anonymously; NULL if none could be.
static void *map_in_span(size_t length, int protection, int flags) {
    for (int attempt = 0; attempt < 64; attempt++) {
        uintptr_t address = __atomic_fetch_add(&map_span_next, length, __ATOMIC_RELAXED);
        if (address + length > map_span_end || address + length < address)
            return NULL;
        void *mapped = mmap((void *)address, length, protection, flags | MAP_FIXED_NOREPLACE, -1, 0);
        if (mapped == (void *)address)
            return mapped;
        if (mapped != MAP_FAILED) {
            // A kernel that takes the address as a hint only.
            munmap(mapped, length);
            return NULL;
        }
        if (errno != EEXIST)
            return NULL;
    }
    return NULL;
}
#else
static void *map_in_span(size_t length, int protection, int flags) {
    (void)length, (void)protection, (void)flags;
    return NULL;
}
#endif

// A mapping where the kernel picks the address, placed as Darwin places
// one: apart from the heap (map_in_span), at the start of a Darwin page,
// 16 KB on arm64, which is what vm_page_size says, and running to the end
// of its last. Linux's pages may be 4 KB, and programs' own allocators
// (Unreal's, garbage collectors') find a block's page by masking its
// address. What is past a file's length, to the end of the Darwin page, is
// zeros.
void *perry_map_pages(size_t length, int protection, int flags, int fd, off_t offset) {
    const size_t darwin_page = DARWIN_PAGE_SIZE;
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
    if (length == 0)
        return mmap(NULL, length, protection, flags, fd, offset);
    size_t unit = page > darwin_page ? page : darwin_page;
    size_t whole = (length + unit - 1) & ~(unit - 1);
    if (whole < length) {
        errno = ENOMEM;
        return MAP_FAILED;
    }
    // Anonymous mappings keep the reservation itself, including its sharing mode.
    int mode = (flags & MAP_ANONYMOUS) && (flags & MAP_SHARED) ? MAP_SHARED : MAP_PRIVATE;
    int anonymous = mode | MAP_ANONYMOUS | (flags & MAP_NORESERVE);
    uint8_t *aligned = map_in_span(whole, protection, anonymous);
    if (!aligned) {
        if (page >= darwin_page)
            return mmap(NULL, length, protection, flags, fd, offset);
        // Anywhere, then: with a Darwin page to spare, cut to start on one.
        size_t reserved = whole + darwin_page - page;
        uint8_t *start = mmap(NULL, reserved, protection, anonymous, -1, 0);
        if (start == MAP_FAILED)
            return MAP_FAILED;
        aligned = (uint8_t *)(((uintptr_t)start + darwin_page - 1) & ~(uintptr_t)(darwin_page - 1));
        if (aligned > start)
            munmap(start, (size_t)(aligned - start));
        if (aligned + whole < start + reserved)
            munmap(aligned + whole, (size_t)(start + reserved - (aligned + whole)));
    }
    if (flags & MAP_ANONYMOUS)
        return aligned;
    if (mmap(aligned, length, protection, flags | MAP_FIXED, fd, offset) == MAP_FAILED) {
        int error = errno;
        munmap(aligned, whole);
        errno = error;
        return MAP_FAILED;
    }
    return aligned;
}

#if defined(__arm__) || (defined(__powerpc__) && !defined(__powerpc64__))
// Darwin's armv7 and ppc pass mmap's 64-bit offset differently from glibc's
// ABI, so the exported _mmap is an adapter (thunks_arm.S, thunks_ppc.S) that
// calls this.
#define MMAP_SYMBOL __asm__("perry_mmap") __attribute__((visibility("hidden"), used))
#else
#define MMAP_SYMBOL DARWIN_SYMBOL(mmap)
#endif

void *darwin_mmap(void *address, size_t length, int protection, int flags, int fd, off_t offset) MMAP_SYMBOL;
void *darwin_mmap(void *address, size_t length, int protection, int flags, int fd, off_t offset) {
    int linux_flags = flags & (MAP_SHARED | MAP_PRIVATE | MAP_FIXED);
    if (flags & DARWIN_MAP_ANON) {
        linux_flags |= MAP_ANONYMOUS;
        // Anonymous maps may carry a VM tag where the descriptor goes.
        fd = -1;
    }
    if (flags & DARWIN_MAP_NORESERVE)
        linux_flags |= MAP_NORESERVE;
    // An address that isn't fixed is a hint, which Darwin's own placement
    // stands in for.
    if (!(linux_flags & MAP_FIXED))
        return perry_map_pages(length, protection, linux_flags, fd, offset);
    return mmap(address, length, protection, linux_flags, fd, offset);
}

int darwin_msync(void *address, size_t length, int flags) DARWIN_SYMBOL(msync);
int darwin_msync(void *address, size_t length, int flags) {
    int linux_flags = flags & (MS_ASYNC | MS_INVALIDATE);
    if (flags & DARWIN_MS_SYNC)
        linux_flags |= MS_SYNC;
    if (!(linux_flags & (MS_SYNC | MS_ASYNC)))
        linux_flags |= MS_ASYNC;
    return msync(address, length, linux_flags);
}

// The data segment's break: Darwin's is a small emulated region that
// allocators fall back from, and the host's belongs to its malloc, so there
// is none to grow. sbrk(0) gives a break that never moves; growing it fails
// with ENOMEM, as an allocator such as tcmalloc expects and goes to mmap.
void *darwin_sbrk(intptr_t increment) DARWIN_SYMBOL(sbrk);
void *darwin_sbrk(intptr_t increment) {
    static char empty;
    if (increment == 0)
        return &empty;
    errno = ENOMEM;
    return (void *)-1;
}

int darwin_brk(const void *address) DARWIN_SYMBOL(brk);
int darwin_brk(const void *address) {
    (void)address;
    errno = ENOMEM;
    return -1;
}

int darwin_madvise(void *address, size_t length, int advice) DARWIN_SYMBOL(madvise);
int darwin_madvise(void *address, size_t length, int advice) {
    switch (advice) {
    case DARWIN_MADV_FREE:
    case DARWIN_MADV_FREE_REUSABLE:
        return madvise(address, length, MADV_FREE);
    case DARWIN_MADV_ZERO_WIRED_PAGES:
    case DARWIN_MADV_FREE_REUSE:
    case DARWIN_MADV_CAN_REUSE:
        return 0;
    default:
        return madvise(address, length, advice);  // NORMAL through DONTNEED agree
    }
}

// MARK: - System information

struct darwin_utsname {
    char sysname[256];
    char nodename[256];
    char release[256];
    char version[256];
    char machine[256];
};

// The device the program believes it runs on: an iPhone, unless
// PERRY_DEVICE_MODEL names another.
const char *perry_device_model(void) {
    const char *model = getenv("PERRY_DEVICE_MODEL");
    return model && *model ? model : "iPhone17,1";
}

int darwin_uname(struct darwin_utsname *out) DARWIN_SYMBOL(uname);
int darwin_uname(struct darwin_utsname *out) {
    struct utsname names;
    if (uname(&names) != 0)
        return -1;
    memset(out, 0, sizeof(*out));
    strncpy(out->sysname, "Darwin", sizeof(out->sysname) - 1);
    strncpy(out->nodename, names.nodename, sizeof(out->nodename) - 1);
    // A macOS program's Darwin is its SDK's macOS's, on an arm64 Mac.
    perry_macos_release mac = perry_system_macos_release();
    char release[32] = "24.0.0";
    if (mac.darwin) snprintf(release, sizeof(release), "%d.%d.0", mac.darwin, mac.minor);
    strncpy(out->release, release, sizeof(out->release) - 1);
    snprintf(out->version, sizeof(out->version), "Darwin Kernel Version %s: Perry on Linux", release);
    strncpy(out->machine, mac.darwin ? "arm64" : perry_device_model(), sizeof(out->machine) - 1);
    return 0;
}

// Darwin's sysconf names as glibc's.
static int sysconf_name_to_linux(int name) {
    switch (name) {
    case 1: return _SC_ARG_MAX;
    case 2: return _SC_CHILD_MAX;
    case 3: return _SC_CLK_TCK;
    case 4: return _SC_NGROUPS_MAX;
    case 5: return _SC_OPEN_MAX;
    case 6: return _SC_JOB_CONTROL;
    case 7: return _SC_SAVED_IDS;
    case 8: return _SC_VERSION;
    case 29: return _SC_PAGESIZE;
    case 56: return _SC_IOV_MAX;
    case 57: return _SC_NPROCESSORS_CONF;
    case 58: return _SC_NPROCESSORS_ONLN;
    case 70: return _SC_GETGR_R_SIZE_MAX;
    case 71: return _SC_GETPW_R_SIZE_MAX;
    case 72: return _SC_HOST_NAME_MAX;
    case 73: return _SC_LOGIN_NAME_MAX;
    case 93: return _SC_THREAD_STACK_MIN;
    case 101: return _SC_TTY_NAME_MAX;
    case 200: return _SC_PHYS_PAGES;
    default: return -1;
    }
}

long darwin_sysconf(int name) DARWIN_SYMBOL(sysconf);
long darwin_sysconf(int name) {
    int linux_name = sysconf_name_to_linux(name);
    if (linux_name < 0) {
        errno = EINVAL;
        return -1;
    }
    // Darwin's pages, as vm_page_size and mmap here have them; memory
    // counted in pages is counted in those.
    if (linux_name == _SC_PAGESIZE)
        return DARWIN_PAGE_SIZE;
    if (linux_name == _SC_PHYS_PAGES || linux_name == _SC_AVPHYS_PAGES)
        return (long)((uint64_t)sysconf(linux_name) * (uint64_t)sysconf(_SC_PAGESIZE) / DARWIN_PAGE_SIZE);
    return sysconf(linux_name);
}

// Darwin's pathconf names as glibc's, or -1 for those Linux has no limit
// for (_PC_MIN_HOLE_SIZE, _PC_XATTR_SIZE_BITS and the _NP ones, which are
// answered in pathconf_value).
static int pathconf_name_to_linux(int name) {
    switch (name) {
    case 1: return _PC_LINK_MAX;
    case 2: return _PC_MAX_CANON;
    case 3: return _PC_MAX_INPUT;
    case 4: return _PC_NAME_MAX;
    case 5: return _PC_PATH_MAX;
    case 6: return _PC_PIPE_BUF;
    case 7: return _PC_CHOWN_RESTRICTED;
    case 8: return _PC_NO_TRUNC;
    case 15: return _PC_2_SYMLINKS;
    case 16: return _PC_ALLOC_SIZE_MIN;
    case 17: return _PC_ASYNC_IO;
    case 18: return _PC_FILESIZEBITS;
    case 19: return _PC_PRIO_IO;
    case 20: return _PC_REC_INCR_XFER_SIZE;
    case 21: return _PC_REC_MAX_XFER_SIZE;
    case 22: return _PC_REC_MIN_XFER_SIZE;
    case 23: return _PC_REC_XFER_ALIGN;
    case 24: return _PC_SYMLINK_MAX;
    case 25: return _PC_SYNC_IO;
    default: return -1;
    }
}

// The answers that are Darwin's own: a path is at most 1024 bytes there,
// and the files here are case sensitive and keep their case, without ACLs.
// *handled says whether the name was one of them. (_PC_VDISABLE, 0xff for a
// terminal and EINVAL for any other file, is in the callers.)
static long pathconf_value(int name, int *handled) {
    *handled = 1;
    switch (name) {
    case 5: return 1024;        // _PC_PATH_MAX
    case 10: return 255;        // _PC_NAME_CHARS_MAX
    case 11: return 1;          // _PC_CASE_SENSITIVE
    case 12: return 1;          // _PC_CASE_PRESERVING
    case 13: return 0;          // _PC_EXTENDED_SECURITY_NP
    case 14: return 0;          // _PC_AUTH_OPAQUE_NP
    default: *handled = 0; return 0;
    }
}

long darwin_pathconf(const char *path, int name) DARWIN_SYMBOL(pathconf);
long darwin_pathconf(const char *path, int name) {
    if (name == 9) {
        struct stat status;
        if (stat(path, &status) != 0)
            return -1;
        if (!S_ISCHR(status.st_mode)) {
            errno = EINVAL;
            return -1;
        }
        return 0xff;
    }
    int handled;
    long value = pathconf_value(name, &handled);
    int linux_name = pathconf_name_to_linux(name);
    if (!handled && linux_name < 0) {
        errno = EINVAL;
        return -1;
    }
    // The path is still checked, as Darwin's does: ENOENT, EACCES.
    errno = 0;
    long limit = pathconf(path, linux_name >= 0 ? linux_name : _PC_NAME_MAX);
    if (handled)
        return limit < 0 && errno ? -1 : value;
    return limit;
}

long darwin_fpathconf(int fd, int name) DARWIN_SYMBOL(fpathconf);
long darwin_fpathconf(int fd, int name) {
    if (name == 9) {
        if (!isatty(fd)) {
            if (errno != EBADF)
                errno = EINVAL;
            return -1;
        }
        return 0xff;
    }
    int handled;
    long value = pathconf_value(name, &handled);
    int linux_name = pathconf_name_to_linux(name);
    if (!handled && linux_name < 0) {
        errno = EINVAL;
        return -1;
    }
    errno = 0;
    long limit = fpathconf(fd, linux_name >= 0 ? linux_name : _PC_NAME_MAX);
    if (handled)
        return limit < 0 && errno ? -1 : value;
    return limit;
}

int darwin_getpagesize(void) DARWIN_SYMBOL(getpagesize);
int darwin_getpagesize(void) { return DARWIN_PAGE_SIZE; }
