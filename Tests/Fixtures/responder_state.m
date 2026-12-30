// Intel macOS, link AppKit. Run on a private display.
#import <AppKit/AppKit.h>

static int encodes;
static NSCoder *received;

@interface StateResponder : NSResponder
@end
@implementation StateResponder
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder {
    [super encodeRestorableStateWithCoder:coder];
    received = coder;
    encodes++;
}
@end

int main(void) {
    [NSApplication sharedApplication];
    if (![NSResponder restorableStateKeyPaths] || [NSResponder restorableStateKeyPaths].count) return 1;
    NSArray *allowed = [NSResponder allowedClassesForRestorableStateKeyPath:@"title"];
    if (!allowed || allowed.count) return 2;
    StateResponder *responder = [StateResponder new];
    NSKeyedArchiver *coder = [[NSKeyedArchiver alloc] initRequiringSecureCoding:YES];
    [responder encodeRestorableStateWithCoder:coder backgroundQueue:[NSOperationQueue new]];
    if (encodes != 1 || received != coder) return 3;
    [coder finishEncoding];
    NSKeyedUnarchiver *reader = [[NSKeyedUnarchiver alloc] initForReadingFromData:coder.encodedData error:NULL];
    if (!reader) return 4;
    [responder restoreStateWithCoder:reader];
    [reader finishDecoding];
    return encodes == 1 ? 0 : 5;
}
