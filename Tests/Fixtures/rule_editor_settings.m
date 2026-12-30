// Intel macOS. Predicate editors inherit their configuration from NSRuleEditor.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

int main(void) {
    [NSApplication sharedApplication];
    if (class_getSuperclass([NSPredicateEditor class]) != [NSRuleEditor class]) return 1;
    NSRuleEditor *a = [[NSPredicateEditor alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    NSRuleEditor *b = [[NSRuleEditor alloc] initWithFrame:NSMakeRect(0, 0, 100, 80)];
    if (![a respondsToSelector:@selector(setCanRemoveAllRows:)]) return 2;
    [a setCanRemoveAllRows:1];
    [b setCanRemoveAllRows:0];
    [a setEditable:0];
    [b setEditable:1];
    if (![a canRemoveAllRows] || [b canRemoveAllRows] || [a isEditable] || ![b isEditable]) return 3;
    [a setNestingMode:NSRuleEditorNestingModeCompound];
    [a setRowHeight:31.5];
    if ([a nestingMode] != NSRuleEditorNestingModeCompound || [a rowHeight] != 31.5) return 4;
    [a setDelegate:(id)b];
    if ((id)[a delegate] != b) return 5;
    [a setDelegate:nil];
    return [a delegate] ? 6 : 0;
}
