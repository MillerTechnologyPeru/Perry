// Intel macOS. Set TZ=America/New_York and PERRY_EVENTKIT_ICS to eventkit_yearly.ics.
#import <EventKit/EventKit.h>

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        NSPredicate *range = [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:3976232400]
                                                            endDate:[NSDate dateWithTimeIntervalSince1970:4260229200]
                                                          calendars:nil];
        NSArray *events = [store eventsMatchingPredicate:range];
        if ([events count] != 4) return 1;
        // February 29 in 2096 and 2104 (2100 is not a leap year), with
        // December reviews in 2098 and 2102. The 2100 review is excluded.
        double starts[] = {3981330000, 4070887200, 4197031200, 4233704400};
        for (int i = 0; i < 4; ++i) {
            int leap = i == 0 || i == 3;
            EKEvent *event = [events objectAtIndex:i];
            if ([[event startDate] timeIntervalSince1970] != starts[i]) return 2;
            EKRecurrenceRule *rule = [[event recurrenceRules] firstObject];
            EKRecurrenceEnd *end = [rule recurrenceEnd];
            if (!end || [rule frequency] != 3 || [rule interval] != (leap ? 1 : 2)) return 3;
            if ([end occurrenceCount] != (leap ? 2 : 0)) return 4;
            if (!leap && [[end endDate] timeIntervalSince1970] != starts[2]) return 5;
        }
    }
    return 0;
}
