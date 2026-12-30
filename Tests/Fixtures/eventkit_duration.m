// Run with TZ=America/New_York and PERRY_EVENTKIT_ICS pointing to eventkit_duration.ics.
#import <EventKit/EventKit.h>

static int matches(EKEvent *event, int allDay, double start, double seconds) {
    return [event isAllDay] == allDay &&
           [[event startDate] timeIntervalSince1970] == start &&
           [[event endDate] timeIntervalSince1970] == start + seconds;
}

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        NSPredicate *predicate = [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:1767225600]
                                                               endDate:[NSDate dateWithTimeIntervalSince1970:1798761600]
                                                             calendars:nil];
        NSArray *events = [store eventsMatchingPredicate:predicate];
        if ([events count] != 5) return 1;
        // P1D crosses the spring gap, while PT24H always adds 86400 seconds.
        if (!matches([events objectAtIndex:0], 1, 1772946000, 23 * 3600)) return 2;
        if (!matches([events objectAtIndex:1], 0, 1772947800, 24 * 3600)) return 3;
        // Apply the calendar day in Los Angeles before the elapsed time.
        if (!matches([events objectAtIndex:2], 0, 1772960400, 24 * 3600 + 930)) return 4;
        if (!matches([events objectAtIndex:3], 0, 1782907200, 45 * 60)) return 5;
        if (!matches([events objectAtIndex:4], 1, 1793505600, 169 * 3600)) return 6;
    }
    return 0;
}
