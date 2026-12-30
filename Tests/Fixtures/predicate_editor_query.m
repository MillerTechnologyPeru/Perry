// Intel macOS. The font overview queries its filter before any rows exist.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSPredicateEditor *editor = [[NSPredicateEditor alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    if (![editor respondsToSelector:@selector(predicate)] || [editor predicate]) return 1;

    [editor setObjectValue:[NSPredicate predicateWithValue:1]];
    if (![[editor predicate] evaluateWithObject:@"A"]) return 2;
    [editor setObjectValue:[NSPredicate predicateWithValue:0]];
    if (![editor predicate] || [[editor predicate] evaluateWithObject:@"A"]) return 3;
    [editor setObjectValue:nil];
    if ([editor predicate]) return 4;

    if (![editor respondsToSelector:@selector(numberOfRows)] || [editor numberOfRows]) return 5;
    NSPredicate *yes = [NSPredicate predicateWithValue:1];
    NSPredicate *no = [NSPredicate predicateWithValue:0];
    NSPredicate *nested = [NSCompoundPredicate notPredicateWithSubpredicate:no];
    [editor setObjectValue:[NSCompoundPredicate andPredicateWithSubpredicates:@[nested, yes]]];
    if ([editor numberOfRows] != 4 || [editor parentRowForRow:0] != -1 || [editor parentRowForRow:2] != 1) return 6;
    NSIndexSet *children = [editor subrowIndexesForRow:0];
    if ([children count] != 2 || ![children containsIndex:1] || ![children containsIndex:3]) return 7;
    if ([editor rowTypeForRow:1] != NSRuleEditorRowTypeCompound || [editor rowTypeForRow:2] != NSRuleEditorRowTypeSimple) return 8;
    if (![[editor predicateForRow:1] evaluateWithObject:nil] || [[editor predicateForRow:2] evaluateWithObject:nil]) return 9;
    if (![editor respondsToSelector:@selector(removeRowsAtIndexes:includeSubrows:)]) return 12;
    [editor removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:1] includeSubrows:0];
    if ([editor numberOfRows] != 3 || [editor parentRowForRow:1] != 0 || [[editor predicate] evaluateWithObject:nil]) return 13;
    [editor removeRowAtIndex:1];
    if ([editor numberOfRows] != 2 || ![[editor predicate] evaluateWithObject:nil]) return 14;
    [editor setCanRemoveAllRows:0];
    [editor removeRowAtIndex:0];
    if ([editor numberOfRows] != 2) return 15;
    [editor setCanRemoveAllRows:1];
    [editor removeRowAtIndex:0];
    if ([editor numberOfRows] || [editor predicate]) return 16;

    [editor setObjectValue:nil];
    if ([editor numberOfRows] || [editor predicateForRow:0]) return 10;

    NSRuleEditor *rules = [[NSRuleEditor alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    [rules setObjectValue:[NSMutableArray array]];
    if ([rules predicate] || [rules numberOfRows]) return 11;
    NSDictionary *leaf = @{@"rowType": @0};
    NSDictionary *group = @{@"rowType": @1, @"subrows": @[leaf, leaf]};
    [rules setObjectValue:@[group]];
    if ([rules numberOfRows] != 3 || [rules predicate] || [rules parentRowForRow:2] != 0) return 17;
    [rules removeRowAtIndex:1];
    if ([rules numberOfRows] != 2 || [[group objectForKey:@"subrows"] count] != 2) return 18;
    return 0;
}
