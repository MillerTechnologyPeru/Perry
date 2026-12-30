// Intel macOS, link AppKit.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSWindow *window = [NSWindow new];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 320, 120)];
    [[window contentView] addSubview:view];
    [view setAllowsUndo:NO];
    [view insertText:@"a😀b"];
    NSUndoManager *history = [view undoManager];
    if (!history || [history canUndo]) return 1;

    [view setAllowsUndo:YES];
    [view setSelectedRange:NSMakeRange(1, 2)];
    [history beginUndoGrouping];
    [view insertText:@"xy!"];
    [history endUndoGrouping];
    if (![[view string] isEqualToString:@"axy!b"] || ![history canUndo]) return 2;
    [history undo];
    if (![[view string] isEqualToString:@"a😀b"] || ![history canRedo]) return 3;
    NSRange selection = [view selectedRange];
    if (selection.location != 1 || selection.length != 2) return 4;
    [history redo];
    if (![[view string] isEqualToString:@"axy!b"]) return 5;
    selection = [view selectedRange];
    if (selection.location != 4 || selection.length != 0) return 6;
    [view setSelectedRange:NSMakeRange(1, 3)];
    [history beginUndoGrouping];
    [view insertText:@""];
    [history endUndoGrouping];
    if (![[view string] isEqualToString:@"ab"]) return 7;
    [history undo];
    if (![[view string] isEqualToString:@"axy!b"]) return 8;
    [history undo];
    if (![[view string] isEqualToString:@"a😀b"]) return 9;
    return 0;
}
