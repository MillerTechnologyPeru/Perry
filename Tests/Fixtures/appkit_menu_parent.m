// clang -framework AppKit appkit_menu_parent.m
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSMenu *root = [[NSMenu alloc] initWithTitle:@"Root"];
    NSMenu *child = [[NSMenu alloc] initWithTitle:@"Child"];
    NSMenuItem *leaf = [child addItemWithTitle:@"Leaf" action:NULL keyEquivalent:@""];
    NSMenuItem *owner = [root addItemWithTitle:@"Owner" action:NULL keyEquivalent:@""];
    if ([leaf parentItem] || [owner parentItem]) return 1;
    [owner setSubmenu:child];
    if ([leaf parentItem] != owner) return 2;
    [root removeItem:owner];
    if ([leaf parentItem]) return 3;
    [root addItem:owner];
    if ([leaf parentItem] != owner) return 4;
    [owner setSubmenu:nil];
    if ([leaf parentItem] || [child supermenu]) return 5;
    return 0;
}
