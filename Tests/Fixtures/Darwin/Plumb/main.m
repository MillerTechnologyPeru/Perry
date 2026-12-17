// Waits and wakes on an address (os_sync_wait_on_address): its arguments'
// checks, a timeout, a mismatch, and a wake that reaches one waiter or all.
#import <Foundation/Foundation.h>
#import <os/os_sync_wait_on_address.h>
#import <mach/mach_time.h>
#import <errno.h>
#import <pthread.h>
#import <stdatomic.h>
#import <unistd.h>

static void print(NSString *line) {
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

static _Atomic uint32_t word32;
static _Atomic uint64_t word64;
static _Atomic int woken;

static void *wait_for_one(void *argument) {
    int result = os_sync_wait_on_address((void *)&word32, 0, 4, OS_SYNC_WAIT_ON_ADDRESS_NONE);
    atomic_fetch_add(&woken, result >= 0);
    return NULL;
}

static void *wait_for_wide(void *argument) {
    int result = os_sync_wait_on_address((void *)&word64, 0, 8, OS_SYNC_WAIT_ON_ADDRESS_NONE);
    atomic_fetch_add(&woken, result >= 0);
    return NULL;
}

int main(void) {
    @autoreleasepool {
        uint32_t narrow = 1;
        // A word that is not the value waited for: no wait.
        print([NSString stringWithFormat:@"mismatch %d", os_sync_wait_on_address(&narrow, 0, 4, OS_SYNC_WAIT_ON_ADDRESS_NONE)]);
        // The arguments are checked: a size of 4 or 8, aligned to it, and no flags.
        errno = 0;
        int bad = os_sync_wait_on_address(&narrow, 1, 2, OS_SYNC_WAIT_ON_ADDRESS_NONE);
        print([NSString stringWithFormat:@"size 2: %d errno %d", bad, errno]);
        errno = 0;
        char bytes[16] __attribute__((aligned(8)));
        bad = os_sync_wait_on_address(bytes + 1, 0, 4, OS_SYNC_WAIT_ON_ADDRESS_NONE);
        print([NSString stringWithFormat:@"misaligned: %d errno %d", bad, errno]);
        errno = 0;
        bad = os_sync_wake_by_address_any(bytes + 4, 8, OS_SYNC_WAKE_BY_ADDRESS_NONE);
        print([NSString stringWithFormat:@"wake misaligned: %d errno %d", bad, errno]);
        // A timeout on the Mach clock, in nanoseconds.
        errno = 0;
        uint64_t start = mach_absolute_time();
        int timed = os_sync_wait_on_address_with_timeout(&narrow, 1, 4, OS_SYNC_WAIT_ON_ADDRESS_NONE,
                                                         OS_CLOCK_MACH_ABSOLUTE_TIME, 50 * NSEC_PER_MSEC);
        mach_timebase_info_data_t timebase;
        mach_timebase_info(&timebase);
        uint64_t elapsed = (mach_absolute_time() - start) * timebase.numer / timebase.denom / NSEC_PER_MSEC;
        print([NSString stringWithFormat:@"timeout: %d errno %d, waited a while: %d", timed, errno, elapsed >= 40 && elapsed < 5000]);
        errno = 0;
        timed = os_sync_wait_on_address_with_deadline(&narrow, 1, 4, OS_SYNC_WAIT_ON_ADDRESS_NONE,
                                                      OS_CLOCK_MACH_ABSOLUTE_TIME, mach_absolute_time() + 30 * NSEC_PER_MSEC * timebase.denom / timebase.numer);
        print([NSString stringWithFormat:@"deadline: %d errno %d", timed, errno]);
        // Nobody is waiting.
        errno = 0;
        int none = os_sync_wake_by_address_any(&narrow, 4, OS_SYNC_WAKE_BY_ADDRESS_NONE);
        print([NSString stringWithFormat:@"wake with no waiter: %d errno %d", none, errno]);

        // One wake reaches one of two waiters, and the other is left.
        pthread_t a, b, c;
        pthread_create(&a, NULL, wait_for_one, NULL);
        pthread_create(&b, NULL, wait_for_one, NULL);
        usleep(100000);
        atomic_store(&word32, 1);
        print([NSString stringWithFormat:@"wake any: %d", os_sync_wake_by_address_any((void *)&word32, 4, OS_SYNC_WAKE_BY_ADDRESS_NONE)]);
        usleep(100000);
        print([NSString stringWithFormat:@"woken after any: %d", atomic_load(&woken)]);
        print([NSString stringWithFormat:@"wake all: %d", os_sync_wake_by_address_all((void *)&word32, 4, OS_SYNC_WAKE_BY_ADDRESS_NONE)]);
        pthread_join(a, NULL);
        pthread_join(b, NULL);
        print([NSString stringWithFormat:@"woken after all: %d", atomic_load(&woken)]);

        // The 64-bit form compares all of the word.
        atomic_store(&woken, 0);
        pthread_create(&c, NULL, wait_for_wide, NULL);
        usleep(100000);
        atomic_store(&word64, UINT64_C(1) << 32);
        os_sync_wake_by_address_all((void *)&word64, 8, OS_SYNC_WAKE_BY_ADDRESS_NONE);
        pthread_join(c, NULL);
        print([NSString stringWithFormat:@"wide: %d", atomic_load(&woken)]);
    }
    return 0;
}
