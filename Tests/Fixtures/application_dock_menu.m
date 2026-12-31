// Intel macOS, link AppKit. The main nib connects the application outlet by key.
#import <AppKit/AppKit.h>

int main(void) {
    NSApplication *app = [NSApplication sharedApplication];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Document Actions"];
    [app setValue:menu forKey:@"dockMenu"];
    if ([app valueForKey:@"dockMenu"] != menu) return 1;
    NSMenu *replacement = [[NSMenu alloc] initWithTitle:@"Other Actions"];
    [app setValue:replacement forKey:@"dockMenu"];
    if ([app valueForKey:@"dockMenu"] != replacement) return 2;
    [app setValue:nil forKey:@"dockMenu"];
    if ([app valueForKey:@"dockMenu"] != nil) return 3;
    NSMenuItem *item = [menu addItemWithTitle:@"Save" action:(SEL)0 keyEquivalent:@""];
    [item setTitleWithMnemonic:@"S&ave && Close&"];
    if (![[item title] isEqualToString:@"Save & Close"]) return 4;
    return 0;
}
