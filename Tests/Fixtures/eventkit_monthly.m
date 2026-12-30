// Intel macOS. Set TZ=America/New_York and PERRY_EVENTKIT_ICS to eventkit_monthly.ics.
#import <EventKit/EventKit.h>

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        NSPredicate *range = [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:1767225600]
                                                            endDate:[NSDate dateWithTimeIntervalSince1970:1798761600]
                                                          calendars:nil];
        NSArray *events = [store eventsMatchingPredicate:range];
        if ([events count] != 6) return 1;
        // Jan, May, July (March excluded, shorter months skipped), then
        // August, October and December. Each starts at 09:30 local time.
        double starts[] = {1769869800, 1780234200, 1785504600, 1788183000, 1793453400, 1798727400};
        for (int i = 0; i < 6; ++i) {
            EKEvent *event = [events objectAtIndex:i];
            if ([[event startDate] timeIntervalSince1970] != starts[i]) return 2;
            EKRecurrenceRule *rule = [[event recurrenceRules] firstObject];
            EKRecurrenceEnd *end = [rule recurrenceEnd];
            if (!end || [rule frequency] != 2 || [rule interval] != (i < 3 ? 1 : 2)) return 3;
            if ([end occurrenceCount] != (i < 3 ? 4 : 0)) return 4;
            if (i >= 3 && [[end endDate] timeIntervalSince1970] != starts[5]) return 5;
        }
    }
    return 0;
}
