// Switchyard: notification centers used from several threads at once, where
// observers are added, removed and posted to by all of them.

#import <Foundation/Foundation.h>
#import <stdatomic.h>

enum { threads = 8, rounds = 2000 };

static atomic_int delivered;

static void heard(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object,
                  CFDictionaryRef userInfo) {
    atomic_fetch_add(&delivered, 1);
}

@interface Listener : NSObject
@property(atomic) int count;
@end

@implementation Listener {
    atomic_int _heard;
}
- (int)count { return atomic_load(&_heard); }
- (void)setCount:(int)count { atomic_store(&_heard, count); }
- (void)hear:(NSNotification *)notification { atomic_fetch_add(&_heard, 1); }
@end

/// Runs `body` on every thread, and returns when all are done.
static void together(void (^body)(size_t thread)) {
    dispatch_apply(threads, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), body);
}

static void functions(const char *title, CFNotificationCenterRef center) {
    atomic_store(&delivered, 0);
    // Each thread's observer has its own name, so only its own posts reach it.
    together(^(size_t thread) {
        NSString *name = [NSString stringWithFormat:@"org.perry.switchyard.%zu", thread];
        const void *observer = (const void *)(thread + 1);
        for (int round = 0; round < rounds; round++) {
            CFNotificationCenterAddObserver(center, observer, heard, (__bridge CFStringRef)name, NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            if (center == CFNotificationCenterGetLocalCenter())
                CFNotificationCenterPostNotification(center, (__bridge CFStringRef)name, NULL, NULL, true);
            CFNotificationCenterRemoveObserver(center, observer, (__bridge CFStringRef)name, NULL);
        }
    });
    printf("%s: %d heard\n", title, atomic_load(&delivered));
}

static void selectors(void) {
    NSNotificationCenter *center = [NSNotificationCenter new];
    NSMutableArray<Listener *> *listeners = [NSMutableArray array];
    for (int i = 0; i < threads; i++) [listeners addObject:[Listener new]];
    Listener *always = [Listener new];
    [center addObserver:always selector:@selector(hear:) name:nil object:nil];
    together(^(size_t thread) {
        Listener *listener = listeners[thread];
        for (int round = 0; round < rounds; round++) {
            [center addObserver:listener selector:@selector(hear:) name:@"Arrival" object:listener];
            [center postNotificationName:@"Arrival" object:listener];
            [center removeObserver:listener];
        }
    });
    int each = 0;
    for (Listener *listener in listeners) each += listener.count == rounds;
    printf("selectors: %d of %d threads heard all their own, the one for everything %d\n", each, threads, always.count);
    [center postNotificationName:@"Arrival" object:listeners[0]];
    printf("after removing: %d, %d\n", listeners[0].count, always.count);
}

static void blocks(void) {
    NSNotificationCenter *center = [NSNotificationCenter new];
    atomic_int *calls = calloc(1, sizeof *calls);
    together(^(size_t thread) {
        for (int round = 0; round < rounds; round++) {
            NSObject *object = [NSObject new];
            id token = [center addObserverForName:@"Departure" object:object queue:nil usingBlock:^(NSNotification *notification) {
                if (notification.object == object) atomic_fetch_add(calls, 1);
            }];
            [center postNotificationName:@"Departure" object:object];
            [center removeObserver:token];
            [center postNotificationName:@"Departure" object:object];
        }
    });
    printf("blocks: %d calls\n", atomic_load(calls));
    free(calls);
}

/// Observers that go away without removing themselves, while others post.
static void forgotten(void) {
    NSNotificationCenter *center = [NSNotificationCenter new];
    Listener *always = [Listener new];
    [center addObserver:always selector:@selector(hear:) name:@"Whistle" object:nil];
    together(^(size_t thread) {
        for (int round = 0; round < rounds / 10; round++) @autoreleasepool {
            Listener *passing = [Listener new];
            [center addObserver:passing selector:@selector(hear:) name:@"Whistle" object:nil];
            passing = nil;
            [center postNotificationName:@"Whistle" object:nil];
        }
    });
    printf("forgotten observers: the one kept heard %d\n", always.count);
}

int main(void) {
    @autoreleasepool {
        functions("local center", CFNotificationCenterGetLocalCenter());
        functions("Darwin center", CFNotificationCenterGetDarwinNotifyCenter());
        selectors();
        blocks();
        forgotten();
    }
    return 0;
}
