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

        // Jan 5 is Wednesday. With Sunday as week start, the next
        // active week begins Jan 16. Excluding Jan 17 still consumes a slot.
        double jan5 = 1830661200, day = 86400;
        NSArray *january = query(store, jan5 - 4 * day, jan5 + 27 * day);
        if ([january count] != 4) return 11;
        int offsets[] = {0, 11, 14, 25};
        for (int i = 0; i < 4; ++i) {
            EKEvent *event = [january objectAtIndex:i];
            if ([[event startDate] timeIntervalSince1970] != jan5 + offsets[i] * day) return 12;
        }
        EKEvent *first = [january firstObject];
        EKRecurrenceRule *weekly = [[first recurrenceRules] firstObject];
        if ([weekly firstDayOfTheWeek] != 1 || [weekly interval] != 2 ||
            [[weekly recurrenceEnd] occurrenceCount] != 5) return 13;
        NSArray *days = [weekly daysOfTheWeek];
        if ([days count] != 3) return 14;
        int mask = 0;
        for (int i = 0; i < 3; ++i) {
            EKRecurrenceDayOfWeek *item = [days objectAtIndex:i];
            long weekday = [item dayOfTheWeek];
            if ([item weekNumber] || weekday < 1 || weekday > 7) return 15;
            mask |= 1 << weekday;
        }
        if (mask != ((1 << 1) | (1 << 2) | (1 << 4))) return 16;

        double feb2 = 1833080400;
        NSArray *limited = query(store, feb2, feb2 + 14 * day);
        if ([limited count] != 2 ||
            [[[limited objectAtIndex:1] startDate] timeIntervalSince1970] != feb2 + 5 * day) return 17;
        // Seek directly to a Wednesday well after the first active week.
        double wed = 1893560400;
        NSArray *later = query(store, wed, wed + 6 * day);
        if ([later count] != 3) return 18;
        int dates[] = {0, 1, 5};
        for (int i = 0; i < 3; ++i) {
            EKEvent *event = [later objectAtIndex:i];
            if ([[event startDate] timeIntervalSince1970] != wed + dates[i] * day + 13 * 3600) return 19;
        }
    }
    return 0;
}
