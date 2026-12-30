#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSRulerView *ruler = [[NSRulerView alloc] initWithScrollView:nil orientation:NSHorizontalRuler];
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(10, 8)];
    NSRulerMarker *marker = [[NSRulerMarker alloc] initWithRulerView:ruler markerLocation:30
        image:image imageOrigin:NSMakePoint(2, 3)];
    if ([marker ruler] != ruler || [marker image] != image) return 1;
    if (![marker isMovable] || [marker isRemovable] || [marker isDragging]) return 2;
    [ruler addMarker:marker];
    [marker setMarkerLocation:42];
    [marker setMovable:NO];
    [marker setRemovable:YES];
    [marker setRepresentedObject:@"guide"];
    if ([marker markerLocation] != 42 || [marker isMovable] || ![marker isRemovable]) return 3;
    if (![[marker representedObject] isEqualToString:@"guide"]) return 4;
    NSRect frame = [marker imageRectInRuler];
    if (frame.origin.x != 40 || frame.origin.y != [ruler baselineLocation] - 5) return 5;
    if (frame.size.width != 10 || frame.size.height != 8 || [marker thicknessRequiredInRuler] != 8) return 6;
    [ruler removeMarker:marker];
    NSRulerView *vertical = [[NSRulerView alloc] initWithScrollView:nil orientation:NSVerticalRuler];
    NSRulerMarker *second = [[NSRulerMarker alloc] initWithRulerView:vertical markerLocation:30
        image:image imageOrigin:NSMakePoint(2, 3)];
    if ([second thicknessRequiredInRuler] != 10) return 7;
    frame = [second imageRectInRuler];
    return frame.origin.x == [vertical baselineLocation] - 2 && frame.origin.y == 25 ? 0 : 8;
}
