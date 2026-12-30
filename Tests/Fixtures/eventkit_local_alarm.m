// Intel macOS, link EventKit. Run twice with PERRY_EVENTKIT_LOCAL_DIR
// pointing to the same initially empty private directory.
#import <EventKit/EventKit.h>

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        NSDate *start = [NSDate dateWithTimeIntervalSince1970:1804946400];
        NSDate *end = [NSDate dateWithTimeIntervalSince1970:1804950000];
        NSPredicate *query = [store predicateForEventsWithStartDate:start endDate:end calendars:nil];
        NSArray *matches = [store eventsMatchingPredicate:query];
        if (![matches count]) {
            EKEvent *event = [EKEvent eventWithEventStore:store];
            [event setCalendar:[store defaultCalendarForNewEvents]];
            [event setTitle:@"Planning"];
            [event setStartDate:start];
            [event setEndDate:end];
            if ([event hasAlarms] || [[event alarms] count]) return 1;
            [event addAlarm:[EKAlarm alarmWithRelativeOffset:-900]];
            [event addAlarm:[EKAlarm alarmWithRelativeOffset:-900]];
            NSArray *snapshot = [event alarms];
            [event removeAlarm:[snapshot firstObject]];
            if ([snapshot count] != 2 || [[event alarms] count] != 1) return 2;
            EKAlarm *remaining = [[event alarms] firstObject];
            if (remaining != [snapshot objectAtIndex:1]) return 3;
            [remaining setRelativeOffset:-600.5];
            [event addAlarm:[EKAlarm alarmWithRelativeOffset:0]];
            NSError *error = nil;
            if (![store saveEvent:event span:EKSpanThisEvent commit:YES error:&error] || error) return 4;
            matches = [store eventsMatchingPredicate:query];
        }
        if ([matches count] != 1) return 5;
        EKEvent *saved = [matches firstObject];
        NSArray *alarms = [saved alarms];
        if (![saved hasAlarms] || [alarms count] != 2) return 6;
        EKAlarm *first = [alarms firstObject], *second = [alarms objectAtIndex:1];
        if ([first absoluteDate] || [first relativeOffset] != -600.5 || [second relativeOffset] != 0) return 7;
    }
    return 0;
}
