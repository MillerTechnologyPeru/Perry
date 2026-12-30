// Intel macOS. Font overview filters reuse mutable arrays while assembling rows.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSPredicateEditor *editor = [[NSPredicateEditor alloc] initWithFrame:NSMakeRect(0, 0, 400, 120)];
    NSPredicateEditorRowTemplate *row = [NSPredicateEditorRowTemplate alloc];
    if (![row respondsToSelector:@selector(initWithCompoundTypes:)]) return 1;
    NSMutableArray *types = [NSMutableArray array];
    [types addObject:@1];
    row = [row initWithCompoundTypes:types];
    [types removeAllObjects];
    if ([[row compoundTypes] count] != 1 || [row leftExpressions]) return 2;

    NSExpression *name = [NSExpression expressionForKeyPath:@"name"];
    NSExpression *value = [NSExpression expressionForConstantValue:@"Ring"];
    NSPredicateEditorRowTemplate *comparison = [[NSPredicateEditorRowTemplate alloc]
        initWithLeftExpressions:@[name] rightExpressions:@[value] modifier:0 operators:@[@4] options:1];
    if ([[comparison leftExpressions] objectAtIndex:0] != name ||
        [[comparison rightExpressions] objectAtIndex:0] != value || [comparison options] != 1) return 3;
    NSPredicateEditorRowTemplate *typed = [[NSPredicateEditorRowTemplate alloc]
        initWithLeftExpressions:@[name] rightExpressionAttributeType:700 modifier:2 operators:@[@4] options:0];
    if ([typed rightExpressions] || [typed rightExpressionAttributeType] != 700 ||
        [typed modifier] != 2 || [[typed operators] count] != 1) return 4;

    if (![row respondsToSelector:@selector(templateViews)]) return 5;
    NSArray *views = [comparison templateViews];
    if ([[row templateViews] count] != 1 || [views count] != 3) return 6;
    NSPopUpButton *menu = [views objectAtIndex:0];
    if (![menu isKindOfClass:[NSPopUpButton class]] || [[menu itemAtIndex:0] representedObject] != name) return 7;
    if ([[comparison templateViews] objectAtIndex:0] != menu) return 8;
    if (![[[typed templateViews] objectAtIndex:2] isKindOfClass:[NSTextField class]]) return 9;
    NSPredicateEditorRowTemplate *copy = [comparison copy];
    if ([[copy templateViews] objectAtIndex:0] == menu || [copy options] != 1) return 10;

    NSMutableArray *templates = [NSMutableArray array];
    [templates addObject:row];
    [templates addObject:comparison];
    [templates addObject:typed];
    [editor setRowTemplates:templates];
    [templates removeAllObjects];
    if ([[editor rowTemplates] count] != 3 || [[editor rowTemplates] objectAtIndex:2] != typed) return 11;
    [editor setRowTemplates:templates];
    return [[editor rowTemplates] count] ? 12 : 0;
}
