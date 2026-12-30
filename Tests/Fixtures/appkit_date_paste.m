// Run on an isolated display with TZ=UTC. This exercises the general pasteboard.
#import <AppKit/AppKit.h>

@interface NSDatePicker (DatePaste)
- (void)paste:(id)sender;
@end

static void paste(NSDatePicker *picker, NSString *text) {
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    [board clearContents];
    [board setString:text forType:NSPasteboardTypeString];
    [picker paste:nil];
}

static double timeOf(NSDatePicker *picker) {
    return [[picker dateValue] timeIntervalSince1970];
}

int main(void) {
    [NSApplication sharedApplication];
    NSDatePicker *picker = [NSDatePicker new];
    [picker setDatePickerStyle:NSDatePickerStyleTextField];
    [picker setDatePickerElements:NSDatePickerElementFlagYearMonthDay];
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US"]];
    double start = 1709121600; // February 28, 2024 at noon UTC.
    [picker setDateValue:[NSDate dateWithTimeIntervalSince1970:start]];
    [picker setMinDate:[picker dateValue]];
    [picker setMaxDate:[NSDate dateWithTimeIntervalSince1970:start + 2 * 86400]];
    paste(picker, @" 2024-02-29\n");
    if (timeOf(picker) != start + 86400) return 1;
    paste(picker, @"2/30/2024");
    paste(picker, @"3/2/2024");
    paste(picker, @"2/27/2024");
    paste(picker, @"3/1/2024 10:00");
    paste(picker, @"03.01/2024");
    paste(picker, @"0/301/2024");
    if (timeOf(picker) != start + 86400) return 2;
    paste(picker, @"3/1/2024");
    if (timeOf(picker) != start + 2 * 86400) return 3;
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_GB"]];
    paste(picker, @"28.2.2024");
    if (timeOf(picker) != start) return 4;
    paste(picker, @"29022024");
    if (timeOf(picker) != start + 86400) return 5;
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"ja_JP"]];
    paste(picker, @"2024/3/1");
    if (timeOf(picker) != start + 2 * 86400) return 6;
    return 0;
}
