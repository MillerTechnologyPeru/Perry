// Intel macOS, link EventKit. Use an empty PERRY_EVENTKIT_LOCAL_DIR
// and a private session bus with a recording notification service.
// Expect two Planning calls and no Cancelled calls, or none with
// PERRY_USER_NOTIFICATIONS_DESKTOP=0.
#import <EventKit/EventKit.h>
#include <time.h>
#include <unistd.h>

int main(void) {
    @autoreleasepool {
        EKEventStore *store = [EKEventStore new];
        double start = time(NULL) + 64;
        for (int i = 0; i < 2; ++i) {
            EKEvent *event = [EKEvent eventWithEventStore:store];
            [event setCalendar:[store defaultCalendarForNewEvents]];
            [event setTitle:i ? @"Planning" : @"Cancelled"];
            [event setStartDate:[NSDate dateWithTimeIntervalSince1970:start]];
            [event setEndDate:[NSDate dateWithTimeIntervalSince1970:start + 3600]];
            [event addAlarm:[EKAlarm alarmWithRelativeOffset:-60]];
            [event addAlarm:[EKAlarm alarmWithRelativeOffset:-58]];
            NSError *error = nil;
            if (![store saveEvent:event span:EKSpanThisEvent commit:YES error:&error] || error) return 1;
            if (!i && (![store removeEvent:event span:EKSpanThisEvent commit:YES error:&error] || error)) return 2;
        }
        sleep(8);
    }
    return 0;
}
