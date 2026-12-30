// Intel macOS. Set TZ=America/New_York and PERRY_EVENTKIT_ICS to eventkit_month_day.ics.
#import <EventKit/EventKit.h>

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        NSPredicate *range = [store predicateForEventsWithStartDate:[NSDate dateWithTimeIntervalSince1970:1767225600]
                                                            endDate:[NSDate dateWithTimeIntervalSince1970:1798761600]
                                                          calendars:nil];
        NSArray *events = [store eventsMatchingPredicate:range];
        if ([events count] != 9) return 1;
        // The 21st day from the end is February 8 and March 11. March 8
        // lacks 02:30 in New York and must not shift March 11 to 03:30.
        // March 31 is excluded but still consumes a COUNT slot.
        double starts[] = {1767243600, 1769749200, 1769835600, 1770535800, 1772254800,
                           1772341200, 1773210600, 1774843200, 1777521600};
        int days[] = {-31, 30, -1, -21, -1, -31, -21, 30, -1};
        for (int i = 0; i < 9; ++i) {
            EKEvent *event = [events objectAtIndex:i];
            if ([[event startDate] timeIntervalSince1970] != starts[i]) return 2;
            EKRecurrenceRule *rule = [[event recurrenceRules] firstObject];
            NSArray *positions = [rule daysOfTheMonth];
            if ([rule frequency] != 2 || [positions count] != 1) return 3;
            if ([[positions firstObject] integerValue] != days[i]) return 4;
        }
    }
    return 0;
}
