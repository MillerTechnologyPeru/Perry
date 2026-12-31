// Intel macOS, link AppKit and PreferencePanes.
#import <PreferencePanes/PreferencePanes.h>

static int replies;

@interface PaneObserver : NSObject
@end

@implementation PaneObserver
- (void)accepted:(NSNotification *)note { replies |= 1; }
- (void)cancelled:(NSNotification *)note { replies |= 2; }
@end

int main(void) {
    [NSApplication sharedApplication];
    NSBundle *bundle = [NSBundle mainBundle];
    NSPreferencePane *pane = [[NSPreferencePane alloc] initWithBundle:bundle];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)];
    NSView *first = [NSView new], *last = [NSView new];
    [pane setMainView:view];
    [pane setFirstKeyView:first];
    [pane setLastKeyView:last];
    [pane setInitialKeyView:last];
    [pane mainViewDidLoad];
    if (!bundle || [pane bundle] != bundle || [pane mainView] != view) return 1;
    if ([pane firstKeyView] != first || [pane lastKeyView] != last || [pane initialKeyView] != last) return 2;
    if ([pane isSelected] || ![pane autoSaveTextFields]) return 3;
    [pane willSelect];
    [pane didSelect];
    if (![pane isSelected] || [pane shouldUnselect] != NSUnselectNow) return 4;

    PaneObserver *observer = [PaneObserver new];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:observer selector:@selector(accepted:) name:NSPreferencePaneDoUnselectNotification object:pane];
    [center addObserver:observer selector:@selector(cancelled:) name:NSPreferencePaneCancelUnselectNotification object:pane];
    [pane replyToShouldUnselect:NO];
    if (replies != 2 || ![pane isSelected]) return 5;
    [pane replyToShouldUnselect:YES];
    if (replies != 3) return 6;
    [center removeObserver:observer];
    [pane willUnselect];
    [pane didUnselect];
    if ([pane isSelected] || [pane mainView] != view) return 7;
    return 0;
}
