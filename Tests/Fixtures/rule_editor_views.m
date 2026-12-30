// Intel macOS. The font overview resolves these private classes by name.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@interface NSButtonCell (RuleEditorType)
- (void)setRuleEditorButtonType:(long)value;
- (long)ruleEditorButtonType;
@end

int main(void) {
    [NSApplication sharedApplication];
    Class slice = objc_getClass("NSRuleEditorViewSlice");
    Class row = objc_getClass("NSRuleEditorViewSliceRow");
    if (!slice || class_getSuperclass(slice) != [NSView class]) return 1;
    if (!row || class_getSuperclass(row) != slice) return 2;
    NSView *view = [[row alloc] initWithFrame:NSMakeRect(0, 0, 140, 24)];
    if ([view frame].size.width != 140) return 3;

    Class button = objc_getClass("NSRuleEditorButtonCell");
    if (!button || class_getSuperclass(button) != [NSButtonCell class]) return 4;
    NSButtonCell *cell = [button new];
    [cell setState:1];
    if (![cell respondsToSelector:@selector(setRuleEditorButtonType:)]) return 5;
    [cell setRuleEditorButtonType:2];
    NSButtonCell *other = [button new];
    [other setRuleEditorButtonType:1];
    if ([cell ruleEditorButtonType] != 2 || [other ruleEditorButtonType] != 1) return 6;
    return [cell state] == 1 ? 0 : 7;
}
