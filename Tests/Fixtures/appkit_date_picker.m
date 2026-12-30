// Build for Intel macOS with -framework AppKit and run with TZ=UTC.
// Use a private display with a disposable clipboard.
#import <AppKit/AppKit.h>

static NSEvent *key(NSString *characters, unsigned short code) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                       modifierFlags:0 timestamp:0 windowNumber:0 context:nil
                          characters:characters charactersIgnoringModifiers:characters
                           isARepeat:NO keyCode:code];
}

static void typeDate(NSDatePicker *picker, const char *text) {
    NSString *digits[] = {@"0", @"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9"};
    for (; *text; text++) {
        if (*text == '/') [picker keyDown:key(@"/", 44)];
        else [picker keyDown:key(digits[*text - '0'], 0)];
    }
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
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US"]];
    typeDate(picker, "02/28");
    if ([[picker dateValue] timeIntervalSince1970] != start) return 8;
    [picker keyDown:key(@"\177", 51)];
    typeDate(picker, "9/2024");
    if ([[picker dateValue] timeIntervalSince1970] != start + 86400) return 9;
    typeDate(picker, "02302024"); // Invalid day, even though March 1 is in range.
    if ([[picker dateValue] timeIntervalSince1970] != start + 86400) return 10;
    typeDate(picker, "03022024");
    if ([[picker dateValue] timeIntervalSince1970] != start + 86400) return 11;
    typeDate(picker, "02272024");
    if ([[picker dateValue] timeIntervalSince1970] != start + 86400) return 12;
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_GB"]];
    typeDate(picker, "31");
    [picker keyDown:key(@"\033", 53)];
    typeDate(picker, "01/03/2024");
    if ([[picker dateValue] timeIntervalSince1970] != start + 2 * 86400) return 13;
    [picker setDateValue:[NSDate dateWithTimeIntervalSince1970:start]];
    typeDate(picker, "1/3/2024");
    if ([[picker dateValue] timeIntervalSince1970] != start + 2 * 86400) return 14;
    typeDate(picker, "29/2/2024");
    if ([[picker dateValue] timeIntervalSince1970] != start + 86400) return 15;
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US"]];
    typeDate(picker, "2/28/2024");
    if ([[picker dateValue] timeIntervalSince1970] != start) return 16;
    typeDate(picker, "3/1/2024");
    if ([[picker dateValue] timeIntervalSince1970] != start + 2 * 86400) return 17;
    typeDate(picker, "2/30/2024");
    if ([[picker dateValue] timeIntervalSince1970] != start + 2 * 86400) return 18;
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"ja_JP"]];
    typeDate(picker, "2024/2/29");
    if ([[picker dateValue] timeIntervalSince1970] != start + 86400) return 19;

    NSEvent *previous = key(@"\uF72C", 116), *next = key(@"\uF72D", 121);
    [picker keyDown:previous];
    [picker keyDown:next];
    if ([[picker dateValue] timeIntervalSince1970] != start + 86400) return 20;

    // January 31 advances to the last day of February, still at noon.
    [picker setMinDate:nil];
    [picker setMaxDate:nil];
    [picker setDateValue:[NSDate dateWithTimeIntervalSince1970:start - 28 * 86400]];
    [picker keyDown:next];
    if ([[picker dateValue] timeIntervalSince1970] != start + 86400) return 21;
    [picker keyDown:previous];
    if ([[picker dateValue] timeIntervalSince1970] != start - 30 * 86400) return 22;
    [picker keyDown:previous];
    if ([[picker dateValue] timeIntervalSince1970] != start - 61 * 86400) return 23;

    // The combined field must copy the same localized value it draws.
    [picker setDatePickerElements:NSDatePickerElementFlagYearMonthDay | NSDatePickerElementFlagHourMinute];
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_GB"]];
    [picker setTimeZone:[NSTimeZone timeZoneWithName:@"Asia/Tokyo"]];
    [picker setDateValue:[NSDate dateWithTimeIntervalSince1970:start + 2 * 3600 + 59 * 60]];
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    NSString *type = @"public.utf8-plain-text";
    [board clearContents];
    [picker copy:nil];
    NSString *before = [board stringForType:type];
    if (![before containsString:@"28/02/2024"] || ![before containsString:@"23:59"]) return 24;
    [picker keyDown:key(@"\uF703", 124)];
    [picker keyDown:up];
    if ([[picker dateValue] timeIntervalSince1970] != start + 3 * 3600) return 25;
    [picker copy:nil];
    NSString *after = [board stringForType:type];
    if (![after containsString:@"29/02/2024"] || ![after containsString:@"00:00"]) return 26;
    [picker keyDown:key(@"\uF702", 123)];
    [picker keyDown:down];
    if ([[picker dateValue] timeIntervalSince1970] != start + 2 * 3600) return 27;
    [picker paste:nil];
    if ([[picker dateValue] timeIntervalSince1970] != start + 3 * 3600) return 28;
    [board clearContents];
    return 0;
}
