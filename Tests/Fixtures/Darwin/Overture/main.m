// An app that installs its own handler for the open application Apple event
// as it finishes launching: it's called in place of the delegate's
// -applicationOpenUntitledFile:, once, and before the launch is done. One
// installed before the app runs is replaced by AppKit's.
#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static OSErr opened(const AppleEvent *event, AppleEvent *reply, SRefCon context) {
    DescType type = 0, class = 0, identifier = 0;
    AEGetAttributePtr(event, keyEventClassAttr, typeType, &type, &class, sizeof class, NULL);
    AEGetAttributePtr(event, keyEventIDAttr, typeType, &type, &identifier, sizeof identifier, NULL);
    AEDescList files;
    BOOL hasFiles = AEGetParamDesc(event, keyDirectObject, typeAEList, &files) == noErr;
    if (hasFiles) AEDisposeDesc(&files);
    printf("handler %ld: %d %d, files %d\n", (long)context, class == kCoreEventClass, identifier == kAEOpenApplication, hasFiles);
    return noErr;
}

@interface Conductor : NSObject <NSApplicationDelegate>
@end

@implementation Conductor
- (void)applicationWillFinishLaunching:(NSNotification *)notification {
    printf("will finish\n");
    printf("installed %d\n", AEInstallEventHandler(kCoreEventClass, kAEOpenApplication, NewAEEventHandlerUPP(opened), (SRefCon)2, false));
}
- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)application { printf("should open untitled\n"); return YES; }
- (BOOL)applicationOpenUntitledFile:(NSApplication *)application { printf("open untitled\n"); return YES; }
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    printf("did finish\n");
    [self performSelector:@selector(end) withObject:nil afterDelay:0.5];
}
- (void)end {
    printf("end\n");
    fflush(stdout);
    _exit(0);
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        [application setActivationPolicy:NSApplicationActivationPolicyAccessory];
        AEInstallEventHandler(kCoreEventClass, kAEOpenApplication, NewAEEventHandlerUPP(opened), (SRefCon)1, false);
        Conductor *conductor = [Conductor new];
        application.delegate = conductor;
        [application run];
    }
    return 0;
}
#else
#include <stdio.h>
int main(void) { printf("no AppKit\n"); return 0; }
#endif
