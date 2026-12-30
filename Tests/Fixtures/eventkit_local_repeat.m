// Intel macOS, link EventKit. Run twice with TZ=America/New_York and
// PERRY_EVENTKIT_LOCAL_DIR pointing to the same initially empty directory.
#import <EventKit/EventKit.h>

static NSDate *date(double t) {
    return [NSDate dateWithTimeIntervalSince1970:t];
}

static NSArray *query(EKEventStore *store, double start, double end) {
    return [store eventsMatchingPredicate:[store predicateForEventsWithStartDate:date(start)
        endDate:date(end) calendars:nil]];
}

static BOOL create(EKEventStore *store, double start, EKRecurrenceEnd *end) {
    EKEvent *event = [EKEvent eventWithEventStore:store];
    [event setCalendar:[store defaultCalendarForNewEvents]];
    [event setTitle:@"Planning"];
    [event setStartDate:date(start)];
    [event setEndDate:date(start + 1800)];
    EKRecurrenceRule *rule = [[EKRecurrenceRule alloc] initRecurrenceWithFrequency:EKRecurrenceFrequencyDaily
        interval:1 end:end];
    [event setRecurrenceRules:@[rule]];
    NSError *error = nil;
    return [store saveEvent:event span:EKSpanThisEvent commit:YES error:&error] && !error;
}

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        double first = 1804946400; // March 13, 2027, 9 AM in New York
        double second = first + 23 * 3600;
        double third = second + 86400;
        double later = first + 30 * 86400;
        double ongoing = later + 30 * 86400;
        BOOL fresh = ![query(store, first, third + 86400) count];
        if (fresh) {
            if (!create(store, first, [EKRecurrenceEnd recurrenceEndWithOccurrenceCount:3])) return 1;
            if (!create(store, later, [EKRecurrenceEnd recurrenceEndWithEndDate:date(later + 86400)])) return 2;
            if (!create(store, ongoing, nil)) return 3;
        }
        double early = first - 20 * 86400;
        if (fresh) {
            EKRecurrenceEnd *limit = [EKRecurrenceEnd recurrenceEndWithOccurrenceCount:5];
            if (!create(store, early, limit) || !create(store, early + 10 * 86400, limit)) return 12;
            NSArray *batch = query(store, early, first);
            if ([batch count] != 10) return 13;
            NSError *error = nil;
            if (![store removeEvent:[batch objectAtIndex:1] span:EKSpanThisEvent commit:YES error:&error]) return 14;
            EKEvent *cut = [batch objectAtIndex:3];
            [cut setStartDate:date(early)];
            if (![store removeEvent:cut span:EKSpanFutureEvents commit:YES error:&error]) return 15;
            // A stale instance must never extend an already shortened series.
            if ([store removeEvent:[batch objectAtIndex:4] span:EKSpanFutureEvents commit:YES error:&error]) return 16;
            error = nil;
            if (![store removeEvent:[batch objectAtIndex:5] span:EKSpanFutureEvents commit:YES error:&error]) return 17;
        }
        NSArray *remaining = query(store, early, first);
        if ([remaining count] != 2 || [[[remaining firstObject] startDate] timeIntervalSince1970] != early ||
            [[[remaining objectAtIndex:1] startDate] timeIntervalSince1970] != early + 2 * 86400) return 18;

        NSArray *events = query(store, first, third + 86400);
        if ([events count] != (fresh ? 3 : 2)) return 4;
        EKEvent *start = [events firstObject];
        EKRecurrenceRule *rule = [[start recurrenceRules] firstObject];
        if (![start hasRecurrenceRules] || [[rule recurrenceEnd] occurrenceCount] != 3) return 5;
        if (fresh) {
            EKEvent *middle = [events objectAtIndex:1];
            if ([[middle startDate] timeIntervalSince1970] != second) return 6;
            [middle setStartDate:date(third)];
            if ([[middle occurrenceDate] timeIntervalSince1970] != second) return 11;
            NSError *error = nil;
            if (![store removeEvent:middle span:EKSpanThisEvent commit:YES error:&error]) return 7;
        }
        NSArray *kept = query(store, first, later);
        if ([kept count] != 2 || [[[kept firstObject] startDate] timeIntervalSince1970] != first ||
            [[[kept objectAtIndex:1] startDate] timeIntervalSince1970] != third) return 8;
        NSArray *limited = query(store, later, ongoing);
        if ([limited count] != 2 || [[[limited objectAtIndex:1] endDate] timeIntervalSince1970] != later + 88200) return 9;
        // Seek well beyond the per-query limit without expanding from day one.
        double future = ongoing + 730 * 86400;
        NSArray *next = query(store, future, future + 86400);
        if ([next count] != 1 || [[[next firstObject] startDate] timeIntervalSince1970] != future) return 10;
    }
    return 0;
}
