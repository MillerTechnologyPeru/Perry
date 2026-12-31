// Run with TZ=America/New_York and PERRY_EVENTKIT_ICS pointing to eventkit_rdate.ics.
#import <EventKit/EventKit.h>

static NSArray *query(EKEventStore *store, double start, double end) {
    NSPredicate *predicate = [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:start]
                                                           endDate:[NSDate dateWithTimeIntervalSince1970:end]
                                                         calendars:nil];
    return [store eventsMatchingPredicate:predicate];
}

static int matches(EKEvent *event, int allDay, double start, double duration) {
    return [event isAllDay] == allDay &&
           [[event startDate] timeIntervalSince1970] == start &&
           [[event endDate] timeIntervalSince1970] == start + duration;
}

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        NSArray *march = query(store, 1772323200, 1775001600);
        if ([march count] != 5) return 1;
        // March 8 is repeated and crosses the spring clock change. March 9 is excluded.
        if (!matches([march objectAtIndex:0], 1, 1772859600, 86400)) return 2;
        if (!matches([march objectAtIndex:1], 1, 1772946000, 23 * 3600)) return 3;
        // The local and UTC occurrences on March 11 coincide. March 13 extends COUNT.
        if (!matches([march objectAtIndex:2], 0, 1773234000, 1800)) return 4;
        if (!matches([march objectAtIndex:3], 0, 1773406800, 1800)) return 5;
        // An open series has an extra occurrence before its first rule date.
        if (!matches([march objectAtIndex:4], 0, 1773491400, 3600)) return 6;
        if ([query(store, 1773491401, 1773491402) count] != 1) return 7;
        NSArray *april = query(store, 1775001600, 1775088000);
        if ([april count] != 1 || !matches([april objectAtIndex:0], 0, 1775046600, 3600)) return 8;
    }
    return 0;
}
