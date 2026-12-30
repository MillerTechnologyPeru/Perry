#import <Foundation/Foundation.h>

// A bridge can keep the characters outside NSString's own storage.
static NSString *contents;

@interface ExternalIdentifier : NSString
@end
@implementation ExternalIdentifier
- (NSUInteger)length { return [contents length]; }
- (unichar)characterAtIndex:(NSUInteger)i {
    return [contents characterAtIndex:i];
}
- (void)getCharacters:(unichar *)buffer range:(NSRange)range {
    [contents getCharacters:buffer range:range];
}
@end

int main(void) {
    contents = @"café 😀";
    ExternalIdentifier *label = [[ExternalIdentifier alloc] init];
    const char *bytes = [label UTF8String];
    if (!bytes || __builtin_strcmp(bytes, "café 😀")) return 1;

    contents = @"com.apple.CoreFoundation";
    ExternalIdentifier *identifier = [[ExternalIdentifier alloc] init];
    const char *text = [identifier UTF8String];
    if (!text || __builtin_strcmp(text, "com.apple.CoreFoundation")) return 2;
    NSBundle *bundle = [NSBundle bundleWithIdentifier:identifier];
    return [bundle load] ? 0 : 3;
}
