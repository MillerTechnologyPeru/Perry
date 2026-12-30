// Run with the AppKit provider. No Apple event is sent.
#import <AppKit/AppKit.h>

static NSString *title;
@interface NamedDocument : NSDocument
@end
@implementation NamedDocument
- (NSString *)displayName { return title; }
@end

int main(void) {
    @autoreleasepool {
        NamedDocument *document = [NamedDocument new];
        title = @"Release notes";
        NSNameSpecifier *first = (NSNameSpecifier *)[document objectSpecifier];
        if (![first isKindOfClass:[NSNameSpecifier class]]) return 1;
        if (![first.key isEqualToString:@"orderedDocuments"] || first.containerSpecifier) return 2;
        if (![first.name isEqualToString:title]) return 3;
        title = @"Revised notes";
        NSNameSpecifier *second = (NSNameSpecifier *)[document objectSpecifier];
        if (![second.name isEqualToString:title]) return 4;
        if (![first.name isEqualToString:@"Release notes"]) return 5;
    }
    return 0;
}
