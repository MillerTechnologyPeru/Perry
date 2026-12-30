// Intel macOS. Set TZ=America/New_York and PERRY_EVENTKIT_ICS to eventkit_open.ics.
#import <EventKit/EventKit.h>

static NSPredicate *range(EKEventStore *store, double start, double end) {
    return [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:start]
                                         endDate:[NSDate dateWithTimeIntervalSince1970:end]
                                       calendars:nil];
}

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        double day = 1798606800; // Dec 30, 2026, midnight in New York
        NSPredicate *today = range(store, day, day + 86400);
        NSPredicate *tomorrow = range(store, day + 86400, day + 172800);
        // Evaluate in reverse order. Only the monthly meeting remains
        // on the 31st because the daily meeting has an exclusion.
        NSArray *next = [store eventsMatchingPredicate:tomorrow];
        if ([next count] != 1) return 1;
        EKEvent *monthly = [next firstObject];
        if ([[monthly startDate] timeIntervalSince1970] != day + 40 * 3600) return 2;

        NSArray *events = [store eventsMatchingPredicate:today];
        if ([events count] != 3) return 3;
        // The overnight event overlaps the query despite starting on the 29th.
        double starts[] = {day - 3600, day, day + 36000};
        int frequencies[] = {1, 3, 0};
        for (int i = 0; i < 3; ++i) {
            EKEvent *event = [events objectAtIndex:i];
            if ([[event startDate] timeIntervalSince1970] != starts[i]) return 4;
            EKRecurrenceRule *rule = [[event recurrenceRules] firstObject];
            if (!rule || [rule frequency] != frequencies[i] || [rule recurrenceEnd]) return 5;
        }
        if ([[store eventsMatchingPredicate:today] count] != 3) return 6;
        if ([[store eventsMatchingPredicate:range(store, day - 86400, day - 82800)] count]) return 7;
    }
    return 0;
}
