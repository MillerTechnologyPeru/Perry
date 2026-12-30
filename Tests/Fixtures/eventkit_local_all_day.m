// Intel macOS, link EventKit. Run twice with TZ=America/New_York and
// PERRY_EVENTKIT_LOCAL_DIR pointing to the same initially empty directory.
#import <EventKit/EventKit.h>

static NSDate *date(double seconds) {
    return [NSDate dateWithTimeIntervalSince1970:seconds];
}

static int check(EKEventStore *store, double first, double last, double start, double end) {
    // Query the first minute, well before any hidden daytime value.
    NSPredicate *query = [store predicateForEventsWithStartDate:date(first)
        endDate:date(first + 60) calendars:nil];
    NSArray *matches = [store eventsMatchingPredicate:query];
    if (![matches count]) {
        EKEvent *event = [EKEvent eventWithEventStore:store];
        [event setCalendar:[store defaultCalendarForNewEvents]];
        [event setTitle:@"Break"];
        [event setAllDay:YES];
        [event setStartDate:date(start)];
        [event setEndDate:date(end)];
        NSError *error = nil;
        if (![store saveEvent:event span:EKSpanThisEvent commit:YES error:&error] || error) return 1;
        if ([[event startDate] timeIntervalSince1970] != first ||
            [[event endDate] timeIntervalSince1970] != last) return 2;
        matches = [store eventsMatchingPredicate:query];
    }
    if ([matches count] != 1) return 3;
    EKEvent *saved = [matches firstObject];
    if (![saved isAllDay] || [[saved startDate] timeIntervalSince1970] != first ||
        [[saved endDate] timeIntervalSince1970] != last) return 4;
    query = [store predicateForEventsWithStartDate:date(last) endDate:date(last + 60) calendars:nil];
    return [[store eventsMatchingPredicate:query] count] ? 5 : 0;
}

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        // March 8 and November 1, 2026 have 23 and 25 hours respectively.
        double spring = 1772946000, fall = 1793505600;
        int result = check(store, spring, 1773028800, spring + 32400, spring + 36000);
        if (result) return result;
        result = check(store, fall, 1793595600, fall + 39600, fall + 43200);
        if (result) return 10 + result;
        // Preserve an exclusive midnight end for a two-day event.
        result = check(store, 1793682000, 1793854800, 1793682000, 1793854800);
        if (result) return 20 + result;
        // A single date can also arrive as two identical midnights.
        result = check(store, 1793941200, 1794027600, 1793941200, 1793941200);
        if (result) return 30 + result;
        // A hidden time on the last selected day includes that day.
        result = check(store, 1794114000, 1794286800, 1794150000, 1794240000);
        if (result) return 40 + result;
    }
    return 0;
}
