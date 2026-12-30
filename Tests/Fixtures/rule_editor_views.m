// Intel macOS. The font overview resolves these private classes by name.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

int main(void) {
    [NSApplication sharedApplication];
    Class slice = objc_getClass("NSRuleEditorViewSlice");
    Class row = objc_getClass("NSRuleEditorViewSliceRow");
    if (!slice || class_getSuperclass(slice) != [NSView class]) return 1;
    if (!row || class_getSuperclass(row) != slice) return 2;
    NSView *view = [[row alloc] initWithFrame:NSMakeRect(0, 0, 140, 24)];
    return [view frame].size.width == 140 ? 0 : 3;
}
