// Foundation's shared state under threads: standard directory lookups, and
// NSNumber and NSValue objects made, used and released while other threads
// do the same, through placeholders that outlive the objects they make.
#import <Foundation/Foundation.h>
#include <pthread.h>

static const int threads = 4, rounds = 2000;
static long totals[4];

static void *work(void *argument) {
    long index = (long)argument, total = 0;
    for (int i = 0; i < rounds; i++) {
        @autoreleasepool {
            NSArray *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
            NSArray *library = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask | NSLocalDomainMask, YES);
            total += documents.count * 10 + library.count;
            NSNumber *number = [[NSNumber alloc] initWithInt:i];
            NSNumber *wide = [[NSNumber alloc] initWithDouble:i + 0.5];
            NSNumber *flag = [[NSNumber alloc] initWithBool:i % 2];
            NSValue *range = [[NSValue alloc] initWithBytes:&(NSRange){(NSUInteger)i, 3} objCType:@encode(NSRange)];
            NSValue *held = [NSValue valueWithNonretainedObject:number];
            total += number.intValue + (long)wide.doubleValue + flag.boolValue + range.rangeValue.location + (held.nonretainedObjectValue == number ? 1 : 0);
            total += [number isEqualToNumber:@(i)] ? 1 : 0;
            (void)[number copy];
            (void)[range copy];
        }
    }
    totals[index] = total;
    return NULL;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        pthread_t ids[4];
        for (long t = 0; t < threads; t++) pthread_create(&ids[t], NULL, work, (void *)t);
        for (int t = 0; t < threads; t++) pthread_join(ids[t], NULL);
        for (int t = 1; t < threads; t++) printf("thread %d total equals thread 0: %d\n", t, totals[t] == totals[0]);
        printf("total %ld\n", totals[0]);
        NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        printf("documents %lu %s\n", (unsigned long)paths.count, [paths.firstObject hasSuffix:@"/Documents"] ? "ends in /Documents" : "elsewhere");
    }
    return 0;
}
