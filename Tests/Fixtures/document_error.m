// This exercises the AppKit provider. Set PERRY_NATIVE_FRAMEWORKS=0 when using a Swift runtime.
// Run in a fresh process so the test subclasses become the shared instances.
#import <AppKit/AppKit.h>

static NSError *original, *edited, *finalError;
static int stage;
static BOOL recover;

@interface ErrorDocument : NSDocument
@end
@implementation ErrorDocument
- (NSError *)willPresentError:(NSError *)error {
    if (stage == 0 && error == original) stage = 1;
    return edited;
}
@end

@interface ErrorController : NSDocumentController
@end
@implementation ErrorController
- (NSError *)willPresentError:(NSError *)error {
    if (stage == 1 && error == edited) stage = 2;
    return finalError;
}
@end

@interface ErrorApplication : NSApplication
@end
@implementation ErrorApplication
- (BOOL)presentError:(NSError *)error {
    if (stage == 2 && error == finalError) stage = 3;
    return recover;
}
@end

@interface ErrorViewController : NSViewController
@end
@implementation ErrorViewController
- (NSError *)willPresentError:(NSError *)error {
    if (stage == 0 && error == original) stage = 1;
    return edited;
}
@end

@interface ErrorHandler : NSResponder
@end
@implementation ErrorHandler
- (BOOL)presentError:(NSError *)error {
    if (stage == 1 && error == edited) stage = 2;
    return recover;
}
@end

int main(void) {
    [ErrorApplication sharedApplication];
    [ErrorController sharedDocumentController];
    ErrorDocument *document = [ErrorDocument new];
    original = [NSError errorWithDomain:@"test" code:1 userInfo:nil];
    edited = [NSError errorWithDomain:@"test" code:2 userInfo:nil];
    finalError = [NSError errorWithDomain:@"test" code:3 userInfo:nil];
    if (!original || !edited || !finalError) return 1;
    if ([document presentError:original] || stage != 3) return 2;
    stage = 0;
    recover = YES;
    if (![document presentError:original] || stage != 3) return 3;
    ErrorViewController *view = [ErrorViewController new];
    NSResponder *middle = [NSResponder new];
    ErrorHandler *handler = [ErrorHandler new];
    [view setNextResponder:middle];
    [middle setNextResponder:handler];
    stage = 0;
    if (![view presentError:original] || stage != 2) return 4;
    recover = 0;
    stage = 0;
    if ([view presentError:original] || stage != 2) return 5;
    [middle setNextResponder:nil];
    stage = 2;
    if ([middle presentError:finalError] || stage != 3) return 6;
    return 0;
}
