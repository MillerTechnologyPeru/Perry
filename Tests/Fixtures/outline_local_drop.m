// Intel macOS. A local drop must be validated before the data source
// receives the redirected destination, without touching the clipboard.
#import <AppKit/AppKit.h>

static int validations, accepts;
static NSDragOperation allowed;
static int expectedItems = 1;

@interface Rows : NSObject <NSOutlineViewDataSource, NSPasteboardWriting>
@end
@implementation Rows
- (NSInteger)outlineView:(NSOutlineView *)view numberOfChildrenOfItem:(id)item {
    return item ? 0 : 3;
}
- (id)outlineView:(NSOutlineView *)view child:(NSInteger)i ofItem:(id)item {
    return i == 0 ? @"feed" : (i == 1 ? @"folder" : @"second");
}
- (BOOL)outlineView:(NSOutlineView *)view isItemExpandable:(id)item { return NO; }
- (id<NSPasteboardWriting>)outlineView:(NSOutlineView *)view pasteboardWriterForItem:(id)item {
    if ([item isEqualToString:@"second"]) {
        NSPasteboardItem *writer = [NSPasteboardItem new];
        [writer setPropertyList:[NSArray arrayWithObject:@"other"] forType:@"test.feed"];
        return writer;
    }
    return [item isEqualToString:@"feed"] ? self : nil;
}
- (NSArray *)writableTypesForPasteboard:(NSPasteboard *)board {
    return [NSArray arrayWithObject:@"test.feed"];
}
- (id)pasteboardPropertyListForType:(NSPasteboardType)type {
    return [NSArray arrayWithObject:@"local"];
}
- (NSDragOperation)outlineView:(NSOutlineView *)view validateDrop:(id<NSDraggingInfo>)info
                 proposedItem:(id)item proposedChildIndex:(NSInteger)index {
    if ([info draggingSource] != view || ![item isEqualToString:@"folder"] ||
        index != NSOutlineViewDropOnItemIndex) return 0;
    NSArray *items = [[info draggingPasteboard] pasteboardItems];
    if ([items count] != expectedItems) return 0;
    if (expectedItems == 2) {
        NSArray *second = [[items objectAtIndex:1] propertyListForType:@"test.feed"];
        if (![[second firstObject] isEqualToString:@"other"]) return 0;
    }
    id snapshot = [items firstObject];
    NSArray *payload = [snapshot propertyListForType:@"test.feed"];
    if (![[payload firstObject] isEqualToString:@"local"]) return 0;
    validations++;
    [view setDropItem:item dropChildIndex:0];
    return allowed;
}
- (BOOL)outlineView:(NSOutlineView *)view acceptDrop:(id<NSDraggingInfo>)info
               item:(id)item childIndex:(NSInteger)index {
    if (index != 0 || ![item isEqualToString:@"folder"]) return NO;
    accepts++;
    return YES;
}
@end

static NSEvent *event(NSWindow *window, NSOutlineView *view, NSEventType type, int row, unsigned long flags) {
    NSRect rect = [view rectOfRow:row];
    NSPoint point = NSMakePoint(50, rect.origin.y + rect.size.height / 2);
    return [NSEvent mouseEventWithType:type location:[view convertPoint:point toView:nil]
        modifierFlags:flags timestamp:0 windowNumber:[window windowNumber] context:nil
        eventNumber:1 clickCount:1 pressure:1];
}

int main(void) {
    NSApplication *app = [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 200)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    NSOutlineView *view = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 320, 200)];
    Rows *rows = [Rows new];
    [view setDataSource:rows];
    [view registerForDraggedTypes:[NSArray arrayWithObject:@"test.feed"]];
    [view setDraggingSourceOperationMask:NSDragOperationMove forLocal:YES];
    [window setContentView:view];
    [window makeKeyAndOrderFront:nil];
    [view reloadData];
    [view setFrame:NSMakeRect(0, 0, 320, 200)];
    NSInteger count = [[NSPasteboard generalPasteboard] changeCount];
    NSDragOperation results[] = {0, NSDragOperationCopy, NSDragOperationMove};
    for (int i = 0; i < 3; ++i) {
        allowed = results[i];
        [view mouseDown:event(window, view, NSEventTypeLeftMouseDown, 0, 0)];
        [app postEvent:event(window, view, NSEventTypeLeftMouseUp, 1, 0) atStart:YES];
        [view mouseDragged:event(window, view, NSEventTypeLeftMouseDragged, 1, 0)];
        if (validations != i + 1) return 1;
        if (accepts != (i == 2)) return 2;
    }
    // Select in reverse order, then press an already-selected row.
    [view setAllowsMultipleSelection:YES];
    [view mouseDown:event(window, view, NSEventTypeLeftMouseDown, 2, 0)];
    [view mouseUp:event(window, view, NSEventTypeLeftMouseUp, 2, 0)];
    expectedItems = 2;
    [view mouseDown:event(window, view, NSEventTypeLeftMouseDown, 0, NSEventModifierFlagCommand)];
    [view mouseUp:event(window, view, NSEventTypeLeftMouseUp, 0, 0)];
    if ([view numberOfSelectedRows] != 2) return 4;
    [view mouseDown:event(window, view, NSEventTypeLeftMouseDown, 2, 0)];
    [app postEvent:event(window, view, NSEventTypeLeftMouseUp, 1, 0) atStart:YES];
    [view mouseDragged:event(window, view, NSEventTypeLeftMouseDragged, 1, 0)];
    if (validations != 4 || accepts != 2) return 5;
    [view mouseDown:event(window, view, NSEventTypeLeftMouseDown, 2, 0)];
    [view mouseUp:event(window, view, NSEventTypeLeftMouseUp, 2, 0)];
    if ([view numberOfSelectedRows] != 1 || [view selectedRow] != 2) return 6;
    return [[NSPasteboard generalPasteboard] changeCount] == count ? 0 : 3;
}
