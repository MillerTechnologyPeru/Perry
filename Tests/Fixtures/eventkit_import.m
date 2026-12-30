// Run with PERRY_EVENTKIT_ICS set to the absolute path of eventkit_import.ics.
#import <EventKit/EventKit.h>
#import <dispatch/dispatch.h>

static NSArray *query(EKEventStore *store, double start, double end, NSArray *calendars) {
    NSPredicate *predicate = [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:start]
                                                           endDate:[NSDate dateWithTimeIntervalSince1970:end]
                                                         calendars:calendars];
    return [store eventsMatchingPredicate:predicate];
}

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        if ([EKEventStore authorizationStatusForEntityType:EKEntityTypeEvent] != EKAuthorizationStatusFullAccess) return 1;
        if ([EKEventStore authorizationStatusForEntityType:EKEntityTypeReminder] != EKAuthorizationStatusRestricted) return 2;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [store requestFullAccessToEventsWithCompletion:^(BOOL granted, NSError *error) {
            if (granted && !error) dispatch_semaphore_signal(done);
        }];
        if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC))) return 3;
        NSArray *calendars = [store calendarsForEntityType:EKEntityTypeEvent];
        if ([calendars count] != 1 || [[calendars firstObject] allowsContentModifications]) return 4;
        if ([store defaultCalendarForNewEvents] || [[store calendarsForEntityType:EKEntityTypeReminder] count]) return 5;
        double noon = 1709208000;
        NSArray *all = query(store, noon - 86400, noon + 3 * 86400, nil);
        if ([all count] != 2 || ![[[all firstObject] title] isEqualToString:@"Design review"]) return 6;
        NSArray *overlap = query(store, noon, noon + 3600, calendars);
        EKEvent *event = [overlap firstObject];
        if ([overlap count] != 1 || [event calendar] != [calendars firstObject]) return 7;
        if (![[event location] isEqualToString:@"Studio, West"] || ![[event notes] isEqualToString:@"One\nTwo"]) return 8;
        if ([query(store, noon - 7200, noon - 3600, nil) count]) return 9;
        if ([query(store, noon, noon + 3600, [store calendarsForEntityType:EKEntityTypeReminder]) count]) return 10;
        if ([query(store, noon + 7200, noon + 10800, nil) count]) return 11;
        if ([query(store, noon, noon, nil) count]) return 12;
    }
    return 0;
}
