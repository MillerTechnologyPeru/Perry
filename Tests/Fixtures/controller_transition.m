// Intel macOS, link AppKit. The views are siblings of a nested container.
#import <AppKit/AppKit.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSViewController *parent = [NSViewController new];
        NSViewController *first = [NSViewController new];
        NSViewController *second = [NSViewController new];
        [parent addChildViewController:first];
        [parent addChildViewController:second];
        parent.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 200, 160)];
        [parent.view addSubview:container];
        first.view = [[NSView alloc] initWithFrame:NSMakeRect(4, 5, 120, 60)];
        second.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        [container addSubview:first.view];

        __block int calls = 0;
        [parent transitionFromViewController:first toViewController:second options:0 completionHandler:^{
            calls += second.view.superview == container && !first.view.superview ? 1 : 10;
        }];
        if (calls != 1 || second.view.frame.origin.x != 4 || second.view.frame.size.height != 60) return 1;
        if (first.parentViewController != parent || second.parentViewController != parent) return 2;
        [parent transitionFromViewController:second toViewController:first options:0 completionHandler:nil];
        if (second.view.superview || first.view.superview != container) return 3;
    }
    return 0;
}
