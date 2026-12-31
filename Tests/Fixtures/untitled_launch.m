// Intel macOS, link AppKit without declaring document types. Run with
// no environment overrides, with DECLINE=1, and with PERRY_APPKIT_OPEN
// naming a single file. Only the first case should open an untitled file.
#import <AppKit/AppKit.h>
extern char *getenv(const char *);

static int asked, opened, files;
@interface LaunchDelegate : NSObject
@end

@implementation LaunchDelegate
- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)application {
    asked++;
    return !getenv("DECLINE");
}
- (BOOL)applicationOpenUntitledFile:(NSApplication *)application {
    opened++;
    return YES;
}
- (BOOL)application:(NSApplication *)application openFile:(NSString *)path {
    files++;
    return YES;
}
@end

int main(void) {
    NSApplication *app = [NSApplication sharedApplication];
    LaunchDelegate *delegate = [LaunchDelegate new];
    [app setDelegate:delegate];
    [app finishLaunching];
    if (getenv("PERRY_APPKIT_OPEN")) return files != 1 || opened || asked;
    if (files || asked != 1) return 2;
    return opened != (getenv("DECLINE") == 0);
}
