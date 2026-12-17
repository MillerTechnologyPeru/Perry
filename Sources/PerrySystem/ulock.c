// Process-local Darwin compare-and-wait, used by libc++ atomics. Linux futexes
// compare only 32 bits; serialize full-width comparison and registration with
// wakeup to avoid losing changes in the upper word. Conditions are per waiter.
#define _GNU_SOURCE
#include "PerrySystem.h"
#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <time.h>

#ifdef __ANDROID__
// Bionic has no thread cancellation, so there is no state to disable.
#define PTHREAD_CANCEL_DISABLE 0
static int pthread_setcancelstate(int state, int *old) {
    if (old) *old = 0;
    return 0;
}
#endif

enum { COMPARE32 = 1, COMPARE64 = 5, WAKE_ALL = 0x100, NO_ERRNO = 0x01000000 };
struct waiter {
    void *address;
    uint32_t opcode;
    bool notified;
    pthread_cond_t condition;
    struct waiter *next;
};
static pthread_mutex_t wait_lock = PTHREAD_MUTEX_INITIALIZER;
static struct waiter *waiters;

static int fail(uint32_t operation, int error) {
    if (operation & NO_ERRNO) return -perry_darwin_errno_from_linux(error);
    errno = error;
    return -1;
}

static bool valid_address(uint32_t opcode, void *address) {
    size_t alignment = opcode == COMPARE64 ? 8 : 4;
    return address && ((uintptr_t)address % alignment) == 0;
}

// Waits until woken while *address is value, for at most timeout
// nanoseconds, or with no limit when it's 0.
static int wait(uint32_t operation, void *address, uint64_t value, uint64_t timeout, int *others) {
    uint32_t opcode = operation & 0xff;
    // Shared waits, ownership and cancellation flags need separate semantics.
    if ((opcode != COMPARE32 && opcode != COMPARE64) || (operation & ~(0xffu | NO_ERRNO)))
        return fail(operation, EINVAL);
    if (!valid_address(opcode, address)) return fail(operation, EINVAL);
    int cancellation;
    pthread_setcancelstate(PTHREAD_CANCEL_DISABLE, &cancellation);
    pthread_mutex_lock(&wait_lock);
    uint64_t actual = opcode == COMPARE64 ? __atomic_load_n((uint64_t *)address, __ATOMIC_ACQUIRE)
                                         : __atomic_load_n((uint32_t *)address, __ATOMIC_ACQUIRE);
    if (actual != (opcode == COMPARE64 ? value : (uint32_t)value)) {
        pthread_mutex_unlock(&wait_lock);
        pthread_setcancelstate(cancellation, NULL);
        return 0;
    }
    struct waiter waiter = { .address = address, .opcode = opcode, .next = waiters };
    pthread_condattr_t attributes;
    pthread_condattr_init(&attributes);
    pthread_condattr_setclock(&attributes, CLOCK_MONOTONIC);
    int error = pthread_cond_init(&waiter.condition, &attributes);
    pthread_condattr_destroy(&attributes);
    if (error) {
        pthread_mutex_unlock(&wait_lock);
        pthread_setcancelstate(cancellation, NULL);
        return fail(operation, error);
    }
    struct timespec deadline;
    if (timeout) {
        clock_gettime(CLOCK_MONOTONIC, &deadline);
        deadline.tv_sec += (time_t)(timeout / 1000000000);
        deadline.tv_nsec += (long)(timeout % 1000000000);
        if (deadline.tv_nsec >= 1000000000) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000; }
    }
    waiters = &waiter;
    while (!waiter.notified && !error) {
        error = timeout ? pthread_cond_timedwait(&waiter.condition, &wait_lock, &deadline)
                        : pthread_cond_wait(&waiter.condition, &wait_lock);
    }
    struct waiter **link = &waiters;
    while (*link != &waiter) link = &(*link)->next;
    *link = waiter.next;
    if (others) {
        *others = 0;
        for (struct waiter *other = waiters; other; other = other->next)
            if (other->address == address && !other->notified) (*others)++;
    }
    pthread_cond_destroy(&waiter.condition);
    pthread_mutex_unlock(&wait_lock);
    pthread_setcancelstate(cancellation, NULL);
    return error ? fail(operation, error) : 0;
}

/// Its timeout in microseconds.
int darwin_ulock_wait(uint32_t operation, void *address, uint64_t value, uint32_t timeout)
    DARWIN_SYMBOL(__ulock_wait);
int darwin_ulock_wait(uint32_t operation, void *address, uint64_t value, uint32_t timeout) {
    return wait(operation, address, value, (uint64_t)timeout * 1000, NULL);
}

/// macOS 11's, with its timeout in nanoseconds (Zig's futexes use it). The
/// second value is for adaptive spinning on a lock's owner, which isn't done.
int darwin_ulock_wait2(uint32_t operation, void *address, uint64_t value, uint64_t timeout, uint64_t value2)
    DARWIN_SYMBOL(__ulock_wait2);
int darwin_ulock_wait2(uint32_t operation, void *address, uint64_t value, uint64_t timeout, uint64_t value2) {
    (void)value2;
    return wait(operation, address, value, timeout, NULL);
}

int darwin_ulock_wake(uint32_t operation, void *address, uint64_t wake_value) DARWIN_SYMBOL(__ulock_wake);
int darwin_ulock_wake(uint32_t operation, void *address, uint64_t wake_value) {
    (void)wake_value;
    uint32_t opcode = operation & 0xff;
    if ((opcode != COMPARE32 && opcode != COMPARE64) || (operation & ~(0xffu | NO_ERRNO | WAKE_ALL)))
        return fail(operation, EINVAL);
    if (!valid_address(opcode, address)) return fail(operation, EINVAL);
    bool found = false;
    pthread_mutex_lock(&wait_lock);
    for (struct waiter *waiter = waiters; waiter; waiter = waiter->next) {
        if (waiter->address != address || waiter->opcode != opcode || waiter->notified) continue;
        waiter->notified = found = true;
        pthread_cond_signal(&waiter->condition);
        if (!(operation & WAKE_ALL)) break;
    }
    pthread_mutex_unlock(&wait_lock);
    return found ? 0 : fail(operation, ENOENT);
}

// MARK: os_sync_wait_on_address (<os/os_sync_wait_on_address.h>)
//
// The public form of the same waits: a 4- or 8-byte word, its size given, no
// shared-memory waits, and a timeout or deadline on the Mach absolute clock.

enum { OS_SYNC_SHARED = 1, OS_CLOCK_MACH_ABSOLUTE_TIME = 32 };

uint64_t darwin_mach_absolute_time(void) DARWIN_SYMBOL(mach_absolute_time);
int darwin_mach_timebase_info(uint32_t info[2]) DARWIN_SYMBOL(mach_timebase_info);

static bool sync_arguments_valid(void *address, size_t size, uint32_t flags) {
    return (size == 4 || size == 8) && address && ((uintptr_t)address % size) == 0 && flags == 0;
}

static int sync_wait(void *address, uint64_t value, size_t size, uint32_t flags, uint64_t timeout) {
    if (!sync_arguments_valid(address, size, flags)) { errno = EINVAL; return -1; }
    int others = 0;
    int result = wait(size == 8 ? COMPARE64 : COMPARE32, address, value, timeout, &others);
    return result < 0 ? -1 : others;
}

/// A timeout in nanoseconds; 0 would mean no limit to the wait, and here means none to be had.
static uint64_t sync_timeout(uint64_t nanoseconds) { return nanoseconds ? nanoseconds : 1; }

int darwin_os_sync_wait_on_address(void *address, uint64_t value, size_t size, uint32_t flags)
    DARWIN_SYMBOL(os_sync_wait_on_address);
int darwin_os_sync_wait_on_address(void *address, uint64_t value, size_t size, uint32_t flags) {
    return sync_wait(address, value, size, flags, 0);
}

int darwin_os_sync_wait_on_address_with_timeout(void *address, uint64_t value, size_t size, uint32_t flags,
                                                uint32_t clock, uint64_t timeout)
    DARWIN_SYMBOL(os_sync_wait_on_address_with_timeout);
int darwin_os_sync_wait_on_address_with_timeout(void *address, uint64_t value, size_t size, uint32_t flags,
                                                uint32_t clock, uint64_t timeout) {
    if (clock != OS_CLOCK_MACH_ABSOLUTE_TIME) { errno = EINVAL; return -1; }
    return sync_wait(address, value, size, flags, sync_timeout(timeout));
}

int darwin_os_sync_wait_on_address_with_deadline(void *address, uint64_t value, size_t size, uint32_t flags,
                                                 uint32_t clock, uint64_t deadline)
    DARWIN_SYMBOL(os_sync_wait_on_address_with_deadline);
int darwin_os_sync_wait_on_address_with_deadline(void *address, uint64_t value, size_t size, uint32_t flags,
                                                 uint32_t clock, uint64_t deadline) {
    if (clock != OS_CLOCK_MACH_ABSOLUTE_TIME) { errno = EINVAL; return -1; }
    uint64_t now = darwin_mach_absolute_time();
    uint64_t ticks = deadline > now ? deadline - now : 0;
    uint32_t timebase[2] = { 1, 1 };
    darwin_mach_timebase_info(timebase);
    uint64_t nanoseconds = ticks / timebase[1] * timebase[0] + ticks % timebase[1] * timebase[0] / timebase[1];
    return sync_wait(address, value, size, flags, sync_timeout(nanoseconds));
}

static int sync_wake(void *address, size_t size, uint32_t flags, bool all) {
    if ((size != 4 && size != 8) || !address || flags != 0) { errno = EINVAL; return -1; }
    // Waits are aligned, so nobody waits on an address that is not: macOS's answer, as for any address without waiters.
    if ((uintptr_t)address % size) { errno = ENOENT; return -1; }
    return darwin_ulock_wake((size == 8 ? COMPARE64 : COMPARE32) | (all ? WAKE_ALL : 0), address, 0);
}

int darwin_os_sync_wake_by_address_any(void *address, size_t size, uint32_t flags)
    DARWIN_SYMBOL(os_sync_wake_by_address_any);
int darwin_os_sync_wake_by_address_any(void *address, size_t size, uint32_t flags) {
    return sync_wake(address, size, flags, false);
}

int darwin_os_sync_wake_by_address_all(void *address, size_t size, uint32_t flags)
    DARWIN_SYMBOL(os_sync_wake_by_address_all);
int darwin_os_sync_wake_by_address_all(void *address, size_t size, uint32_t flags) {
    return sync_wake(address, size, flags, true);
}
