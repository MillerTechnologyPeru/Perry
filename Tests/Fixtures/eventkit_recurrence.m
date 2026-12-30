// Run with TZ=America/New_York and PERRY_EVENTKIT_ICS pointing to eventkit_recurrence.ics.
#import <EventKit/EventKit.h>

static NSArray *query(EKEventStore *store, double start, double end) {
    NSPredicate *predicate = [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:start]
                                                           endDate:[NSDate dateWithTimeIntervalSince1970:end]
                                                         calendars:nil];
    return [store eventsMatchingPredicate:predicate];
}

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        NSArray *events = query(store, 1767225600, 1798761600);
        if ([events count] != 5) return 1;
        // The first two starts are 23 hours apart. The third date was excluded.
        double starts[] = {1772893800, 1772976600, 1773149400, 1792900800, 1794114000};
        for (int i = 0; i < 5; ++i) {
            EKEvent *event = [events objectAtIndex:i];
            if (![event hasRecurrenceRules] || [event isAllDay] != (i >= 3)) return 2;
            if ([[event startDate] timeIntervalSince1970] != starts[i]) return 3;
            if ([[event endDate] timeIntervalSince1970] != starts[i] + (i < 3 ? 1800 : 86400)) return 4;
            if (i < 3 && ![[event eventIdentifier] isEqualToString:@"daily@example.invalid"]) return 5;
            EKRecurrenceRule *rule = [[event recurrenceRules] firstObject];
            if ([rule frequency] != (i < 3 ? 0 : 1) || [rule interval] != (i < 3 ? 1 : 2)) return 8;
            if ([[rule recurrenceEnd] occurrenceCount] != (i < 3 ? 6 : 2)) return 9;
        }
        if ([query(store, starts[1] + 1800, starts[2]) count]) return 6;
        if ([query(store, starts[2] + 1, starts[2] + 2) count] != 1) return 7;
        // March 14 has no 02:30 in New York. Count March 15 instead.
        NSArray *gap = query(store, 1804900000, 1805200000);
        if ([gap count] != 2 || [[[gap firstObject] startDate] timeIntervalSince1970] != 1804923000 ||
            [[[gap objectAtIndex:1] startDate] timeIntervalSince1970] != 1805092200) return 10;
    }
    return 0;
}
