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

    // A decomposed accent and a joined emoji occupy two and five UTF-16 units.
    [view setAllowsUndo:NO];
    [view setSelectedRange:NSMakeRange(0, 4)];
    [view insertText:@"e\u0301👩‍💻x"];
    [view setSelectedRange:NSMakeRange(0, 0)];
    [view moveRight:nil];
    if ([view selectedRange].location != 2) return 10;
    [view moveRightAndModifySelection:nil];
    selection = [view selectedRange];
    if (selection.location != 2 || selection.length != 5) return 11;
    [view moveRight:nil];
    [view moveLeft:nil];
    if ([view selectedRange].location != 2) return 12;
    [view deleteBackward:nil];
    if (![[view string] isEqualToString:@"👩‍💻x"]) return 13;
    [view deleteForward:nil];
    if (![[view string] isEqualToString:@"x"]) return 14;
    [view deleteBackward:nil];
    if (![[view string] isEqualToString:@"x"]) return 15;

    // The accent belongs to the first word. The Deseret letter takes
    // two UTF-16 units and starts the second word after a space.
    [view setSelectedRange:NSMakeRange(0, 1)];
    [view insertText:@"e\u0301clair \U00010400ab"];
    [view setSelectedRange:NSMakeRange(0, 0)];
    [view moveWordRight:nil];
    if ([view selectedRange].location != 7) return 16;
    [view moveWordRightAndModifySelection:nil];
    selection = [view selectedRange];
    if (selection.location != 7 || selection.length != 5) return 17;
    [view setSelectedRange:NSMakeRange(12, 0)];
    [view moveWordLeft:nil];
    if ([view selectedRange].location != 8) return 18;
    // A programmatic caret can fall inside a surrogate pair.
    [view setSelectedRange:NSMakeRange(9, 0)];
    [view moveWordRight:nil];
    if ([view selectedRange].location != 12) return 19;
    [view setSelectedRange:NSMakeRange(9, 0)];
    [view moveWordLeft:nil];
    if ([view selectedRange].location != 8) return 20;
    [view deleteWordBackward:nil];
    if (![[view string] isEqualToString:@"\U00010400ab"]) return 21;
    [view deleteWordForward:nil];
    if (![[view string] isEqualToString:@""]) return 22;

    // Transpose whole characters without crossing a paragraph break.
    [view insertText:@"e\u0301👩‍💻\r\nab"];
    [view setSelectedRange:NSMakeRange(2, 0)];
    [view setAllowsUndo:YES];
    [history beginUndoGrouping];
    [view transpose:nil];
    [history endUndoGrouping];
    if (![[view string] isEqualToString:@"👩‍💻e\u0301\r\nab"]) return 23;
    if ([view selectedRange].location != 7) return 24;
    [history undo];
    if (![[view string] isEqualToString:@"e\u0301👩‍💻\r\nab"]) return 25;
    [history redo];
    [view setAllowsUndo:NO];
    [view setSelectedRange:NSMakeRange(7, 0)];
    [view transpose:nil];
    if (![[view string] isEqualToString:@"e\u0301👩‍💻\r\nab"]) return 26;
    [view setSelectedRange:NSMakeRange(9, 0)];
    [view transpose:nil];
    [view setSelectedRange:NSMakeRange(3, 0)];
    [view transpose:nil];
    [view setSelectedRange:NSMakeRange(9, 2)];
    [view transpose:nil];
    if (![[view string] isEqualToString:@"e\u0301👩‍💻\r\nab"]) return 27;
    [view setSelectedRange:NSMakeRange(11, 0)];
    [view transpose:nil];
    if (![[view string] isEqualToString:@"e\u0301👩‍💻\r\nba"]) return 28;
    return 0;
}
