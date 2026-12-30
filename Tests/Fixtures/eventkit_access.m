// clang -fblocks -framework EventKit -framework Foundation eventkit_access.m
// Exercise the restricted store on Perry with the macOS 14 SDK.
#import <EventKit/EventKit.h>
#import <dispatch/dispatch.h>

static int replies[4], invalid;

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        if (!store || !EKEventStoreChangedNotification) return 1;
        if ([EKEventStore authorizationStatusForEntityType:EKEntityTypeEvent] != EKAuthorizationStatusRestricted ||
            [EKEventStore authorizationStatusForEntityType:EKEntityTypeReminder] != EKAuthorizationStatusRestricted) return 2;

        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        for (int i = 0; i < 4; i++) {
            EKEventStoreRequestAccessCompletionHandler reply = ^(BOOL granted, NSError *error) {
                if (granted || error) __atomic_store_n(&invalid, 1, __ATOMIC_RELAXED);
                __atomic_add_fetch(&replies[i], 1, __ATOMIC_RELAXED);
                dispatch_semaphore_signal(done);
            };
            switch (i) {
                case 0: [store requestFullAccessToEventsWithCompletion:reply]; break;
                case 1: [store requestFullAccessToRemindersWithCompletion:reply]; break;
                case 2: [store requestWriteOnlyAccessToEventsWithCompletion:reply]; break;
                case 3: [store requestAccessToEntityType:EKEntityTypeEvent completion:reply]; break;
            }
        }
        NSDate *start = [NSDate dateWithTimeIntervalSince1970:0];
        NSDate *end = [NSDate dateWithTimeIntervalSince1970:86400];
        NSPredicate *predicate = [store predicateForEventsWithStartDate:start endDate:end calendars:nil];
        NSArray *events = [store eventsMatchingPredicate:predicate];
        NSArray *calendars = [store calendarsForEntityType:EKEntityTypeEvent];
        if (!predicate || !events || events.count || !calendars || calendars.count || store.defaultCalendarForNewEvents) return 3;
        for (int i = 0; i < 4; i++) {
            if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC))) return 4;
        }
        for (int i = 0; i < 4; i++) {
            if (__atomic_load_n(&replies[i], __ATOMIC_RELAXED) != 1) return 5;
        }
        if (__atomic_load_n(&invalid, __ATOMIC_RELAXED)) return 6;
    }
    return 0;
}
