// Intel macOS. Set TZ=America/New_York and PERRY_EVENTKIT_ICS to eventkit_until.ics.
#import <EventKit/EventKit.h>

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        NSPredicate *range = [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:1767225600]
                                                            endDate:[NSDate dateWithTimeIntervalSince1970:1798761600]
                                                          calendars:nil];
        NSArray *events = [store eventsMatchingPredicate:range];
        if ([events count] != 6) return 1;
        // Daily across spring DST with one exclusion, fortnightly across fall
        // DST, then a floating limit one second before the next occurrence.
        double starts[] = {1772893800, 1772976600, 1773149400, 1792900800, 1794114000, 1796137200};
        for (int i = 0; i < 6; ++i) {
            EKEvent *event = [events objectAtIndex:i];
            if ([[event startDate] timeIntervalSince1970] != starts[i]) return 2;
            EKRecurrenceRule *rule = [[event recurrenceRules] firstObject];
            EKRecurrenceEnd *end = [rule recurrenceEnd];
            if (!end || [end occurrenceCount] != 0) return 3;
            double limit = i < 3 ? starts[2] : i < 5 ? starts[4] : 1796223599;
            if ([[end endDate] timeIntervalSince1970] != limit) return 4;
        }
    }
    return 0;
}
