#import <AppKit/AppKit.h>

static int invalidations;
@interface RestorationController : NSWindowController
@end
@implementation RestorationController
- (void)invalidateRestorableState {
    ++invalidations;
}
@end

int main(void) {
    NSDocument *document = [NSDocument new];
    RestorationController *first = [RestorationController new];
    RestorationController *second = [RestorationController new];
    [document addWindowController:first];
    [document addWindowController:second];
    invalidations = 0;
    [document invalidateRestorableState];
    if (invalidations != 2 || [document isDocumentEdited]) return 1;
    [document removeWindowController:first];
    invalidations = 0;
    [document invalidateRestorableState];
    if (invalidations != 1 || [second isWindowLoaded]) return 2;
    return 0;
}
