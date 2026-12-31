// clang -framework AppKit menu_identifier.m
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"File"];
    if ([menu identifier]) return 1;
    [menu setIdentifier:@"player.file"];
    [menu setTitle:@"Open"];
    if (![[menu identifier] isEqualToString:@"player.file"]) return 2;
    NSMenu *copy = [menu copy];
    [menu setIdentifier:nil];
    if ([menu identifier] || ![[copy identifier] isEqualToString:@"player.file"]) return 3;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:copy];
    NSMenu *restored = [NSKeyedUnarchiver unarchiveObjectWithData:data];
    if (![[restored identifier] isEqualToString:@"player.file"]) return 4;
    if (![[restored title] isEqualToString:@"Open"]) return 5;
    return 0;
}
