// Run with TZ=UTC on an isolated display. This replaces the general pasteboard.
#import <AppKit/AppKit.h>

@interface NSDatePicker (DateCopy)
- (void)copy:(id)sender;
- (void)paste:(id)sender;
@end

static NSEvent *key(NSString *text, unsigned long flags, unsigned short code) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                       modifierFlags:flags timestamp:0 windowNumber:0 context:nil
                          characters:text charactersIgnoringModifiers:text
                           isARepeat:NO keyCode:code];
}

int main(void) {
    [NSApplication sharedApplication];
    NSDatePicker *picker = [NSDatePicker new];
    [picker setDatePickerStyle:NSDatePickerStyleTextField];
    [picker setDatePickerElements:NSDatePickerElementFlagYearMonthDay];
    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US"]];
    double leapDay = 1709208000; // February 29, 2024 at noon.
    [picker setDateValue:[NSDate dateWithTimeIntervalSince1970:leapDay]];
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    [board clearContents];
    NSEvent *copy = key(@"c", NSEventModifierFlagCommand, 8);
    [picker keyDown:copy];
    if (![[board stringForType:NSPasteboardTypeString] isEqualToString:@"02/29/2024"]) return 1;
    [picker setDateValue:[NSDate dateWithTimeIntervalSince1970:leapDay + 86400]];
    [picker paste:nil];
    if ([[picker dateValue] timeIntervalSince1970] != leapDay) return 2;

    [picker setLocale:[NSLocale localeWithLocaleIdentifier:@"en_GB"]];
    [picker copy:nil];
    if (![[board stringForType:NSPasteboardTypeString] isEqualToString:@"29/02/2024"]) return 3;
    [board clearContents];
    [board setString:@"keep" forType:NSPasteboardTypeString];
    [picker keyDown:key(@"1", 0, 18)];
    [picker keyDown:copy];
    if (![[board stringForType:NSPasteboardTypeString] isEqualToString:@"keep"]) return 4;
    return 0;
}
