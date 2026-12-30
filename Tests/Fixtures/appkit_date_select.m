#import <AppKit/AppKit.h>
static NSEvent *key(NSString *text, unsigned long flags, unsigned short code) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                       modifierFlags:flags timestamp:0 windowNumber:0 context:nil
                          characters:text charactersIgnoringModifiers:text
                           isARepeat:NO keyCode:code];
}

static void typeDate(NSDatePicker *picker, const char *text) {
    NSString *digits[] = {@"0", @"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9"};
    for (; *text; ++text) {
        NSString *character = *text == '-' ? @"-" : *text == '\b' ? @"\177" : digits[*text - '0'];
        [picker keyDown:key(character, 0, 0)];
    }
}

int main(void) {
    [NSApplication sharedApplication];
    NSDatePicker *picker = [NSDatePicker new];
    [picker setDatePickerStyle:NSDatePickerStyleTextField];
    [picker setDatePickerElements:NSDatePickerElementFlagYearMonthDay];
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US"]];
    // Run in UTC. Selecting a partial entry must not commit it.
    double leapDay = 1709208000;
    [picker setDateValue:[NSDate dateWithTimeIntervalSince1970:leapDay + 86400]];
    NSEvent *select = key(@"a", NSEventModifierFlagCommand, 0);
    NSEvent *one = key(@"1", 0, 18);
    NSEvent *two = key(@"2", 0, 19);
    NSEvent *slash = key(@"/", 0, 44);
    [picker keyDown:one];
    [picker keyDown:two];
    [picker keyDown:select];
    if ([[picker dateValue] timeIntervalSince1970] != leapDay + 86400) return 1;
    [picker keyDown:two];
    [picker keyDown:slash];
    [picker keyDown:two];
    [picker keyDown:key(@"9", 0, 25)];
    [picker keyDown:slash];
    [picker keyDown:two];
    [picker keyDown:key(@"0", 0, 29)];
    [picker keyDown:two];
    [picker keyDown:key(@"4", 0, 21)];
    if ([[picker dateValue] timeIntervalSince1970] != leapDay) return 2;

    [picker keyDown:one];
    [picker keyDown:select];
    [picker keyDown:key(@"\177", 0, 51)];
    if ([[picker dateValue] timeIntervalSince1970] != leapDay) return 3;
    typeDate(picker, "2024-03-01");
    if ([[picker dateValue] timeIntervalSince1970] != leapDay + 86400) return 4;
    typeDate(picker, "2023-02-29");
    if ([[picker dateValue] timeIntervalSince1970] != leapDay + 86400) return 5;
    typeDate(picker, "02-29-2024");
    if ([[picker dateValue] timeIntervalSince1970] != leapDay) return 6;
    typeDate(picker, "2024-");
    [picker keyDown:select];
    typeDate(picker, "03-01-2024");
    if ([[picker dateValue] timeIntervalSince1970] != leapDay + 86400) return 7;
    typeDate(picker, "0228-\b\b-29-2024");
    if ([[picker dateValue] timeIntervalSince1970] != leapDay) return 8;
    return 0;
}
