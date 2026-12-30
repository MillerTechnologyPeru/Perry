// Intel macOS. Set PERRY_EVENTKIT_LOCAL_DIR to an empty private directory.
// Run twice to check persistence across processes. Leave PERRY_EVENTKIT_ICS unset.
#import <EventKit/EventKit.h>

static NSArray *events(EKEventStore *store) {
    NSDate *a = [NSDate dateWithTimeIntervalSince1970:1798606800];
    NSDate *b = [NSDate dateWithTimeIntervalSince1970:1798693200];
    return [store eventsMatchingPredicate:[store predicateForEventsWithStartDate:a endDate:b calendars:nil]];
}

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        EKCalendar *calendar = [store defaultCalendarForNewEvents];
        if (![calendar allowsContentModifications]) return 1;
        NSArray *all = events(store);
        NSError *error = nil;
        if (![all count]) {
            EKEvent *event = [EKEvent eventWithEventStore:store];
            [event setCalendar:calendar];
            [event setTitle:@"Planning"];
            [event setNotes:@"Agenda"];
            [event setLocation:@"Studio"];
            [event setStartDate:[NSDate dateWithTimeIntervalSince1970:1798639200]];
            if ([store saveEvent:event span:EKSpanThisEvent commit:YES error:&error] || !error) return 2;
            [event setEndDate:[NSDate dateWithTimeIntervalSince1970:1798642800]];
            EKEventStore *other = [EKEventStore new];
            if ([other saveEvent:event span:EKSpanThisEvent commit:YES error:&error]) return 11;
            if ([store saveEvent:event span:EKSpanThisEvent commit:NO error:&error]) return 12;
            if ([events(store) count]) return 13;
            error = nil;
            if (![store saveEvent:event span:EKSpanThisEvent commit:YES error:&error] || error) return 3;
            if (![event eventIdentifier] || [events(store) count] != 1) return 4;
        } else {
            if ([all count] != 1) return 5;
            EKEvent *event = [all firstObject];
            if (![[event title] isEqualToString:@"Planning"] ||
                ![[event location] isEqualToString:@"Studio"] ||
                ![[event notes] isEqualToString:@"Agenda"]) return 6;
            [event setTitle:@"Review"];
            if (![store saveEvent:event span:EKSpanThisEvent commit:YES error:&error]) return 7;
            EKEvent *updated = [events(store) firstObject];
            if (![[updated title] isEqualToString:@"Review"] ||
                ![[updated eventIdentifier] isEqualToString:[event eventIdentifier]]) return 8;
            if (![store removeEvent:updated span:EKSpanThisEvent commit:YES error:&error]) return 9;
            if ([events(store) count]) return 10;
        }
    }
    return 0;
}
