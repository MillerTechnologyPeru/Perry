// Build for Intel macOS with -framework AppKit and run with TZ=UTC.
#import <AppKit/AppKit.h>

static NSEvent *key(NSString *characters, unsigned short code) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                       modifierFlags:0 timestamp:0 windowNumber:0 context:nil
                          characters:characters charactersIgnoringModifiers:characters
                           isARepeat:NO keyCode:code];
}

int main(void) {
    [NSApplication sharedApplication];
    NSDatePicker *picker = [NSDatePicker new];
    [picker setDatePickerStyle:NSDatePickerStyleTextField];
    [picker setDatePickerElements:NSDatePickerElementFlagYearMonthDay];
    [picker setLocale:nil];
    [picker setBezeled:YES];
    [picker setBordered:NO];
    [picker setDrawsBackground:YES];
    if (![picker isBezeled] || [picker isBordered] || ![picker drawsBackground]) return 1;

    double start = 1709121600; // February 28, 2024 at noon UTC
    [picker setDateValue:[NSDate dateWithTimeIntervalSince1970:start]];
    [picker setMinDate:[picker dateValue]];
    [picker setMaxDate:[NSDate dateWithTimeIntervalSince1970:start + 2 * 86400]];
    NSEvent *up = key(@"\uF700", 126), *down = key(@"\uF701", 125);
    const int days[] = {1, 2, 2, 1, 0, 0};
    for (int i = 0; i < 6; ++i) {
        [picker keyDown:i < 3 ? up : down];
        if ([[picker dateValue] timeIntervalSince1970] != start + days[i] * 86400) return 2 + i;
    }
    return 0;
}
