// Intel macOS, link AppKit. Legacy menu drawing objects used by iTerm.
#import <AppKit/AppKit.h>

@interface MenuDrawing : NSObject
- (void)setMenu:(NSMenu *)menu;
@end

static NSMenu *owner;
static int calls;

@implementation MenuDrawing
- (void)setMenu:(NSMenu *)menu {
    owner = menu;
    calls++;
}
@end

int main(void) {
    [NSApplication sharedApplication];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Terminal"];
    NSMenu *other = [[NSMenu alloc] initWithTitle:@"Other"];
    MenuDrawing *drawing = [MenuDrawing new];
    NSObject *plain = [NSObject new];
    [menu setMenuRepresentation:drawing];
    if ([menu menuRepresentation] != drawing || owner != menu || calls != 1) return 1;
    [menu setContextMenuRepresentation:plain];
    [menu setTearOffMenuRepresentation:drawing];
    if ([menu contextMenuRepresentation] != plain || [menu tearOffMenuRepresentation] != drawing) return 2;
    if (calls != 2 || owner != menu) return 3;
    [other setMenuRepresentation:drawing];
    if (calls != 3 || owner != other || [other contextMenuRepresentation]) return 4;
    [menu setMenuRepresentation:nil];
    if ([menu menuRepresentation] || [other menuRepresentation] != drawing) return 5;
    if ([menu contextMenuRepresentation] != plain || [menu tearOffMenuRepresentation] != drawing) return 6;
    return 0;
}
