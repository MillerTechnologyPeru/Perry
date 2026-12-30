// Intel macOS, link WebKit and AppKit. No web process or network required.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

@interface WebView (HandlerLookup)
+ (BOOL)_viewClass:(Class *)view andRepresentationClass:(Class *)representation
       forMIMEType:(NSString *)type allowingPlugins:(BOOL)plugins;
@end

@interface TestHistory : WebHistory
@end
@implementation TestHistory
@end

@interface TestEntry : NSObject
@end
@implementation TestEntry
- (NSString *)URLString { return @"https://example.invalid/"; }
@end

int main(void) {
    [NSApplication sharedApplication];
    NSString *type = @"application/x-perry-test";
    if ([WebView canShowMIMEType:type]) return 1;
    [WebView registerViewClass:[NSView class] representationClass:[TestEntry class]
                  forMIMEType:@"Application/X-Perry-Test"];
    if (![WebView canShowMIMEType:type] || [WebView canShowMIMETypeAsHTML:type]) return 2;
    Class view = 0, representation = 0;
    if (![WebView _viewClass:&view andRepresentationClass:&representation forMIMEType:type allowingPlugins:NO]
        || view != [NSView class] || representation != [TestEntry class]) return 3;

    TestHistory *history = [TestHistory new];
    if (!history || [WebHistory optionalSharedHistory]) return 4;
    [WebHistory setOptionalSharedHistory:history];
    if ([WebHistory optionalSharedHistory] != history) return 5;
    TestEntry *entry = [TestEntry new];
    NSURL *url = [NSURL URLWithString:[entry URLString]];
    NSArray *entries = [NSArray arrayWithObject:entry];
    [history addItems:entries];
    if ((id)[history itemForURL:url] != entry) return 6;
    [history removeItems:entries];
    if ([history itemForURL:url]) return 7;
    [history addItems:entries];
    [history removeAllItems];
    [WebHistory setOptionalSharedHistory:nil];
    if ([history itemForURL:url] || [WebHistory optionalSharedHistory]) return 8;
    return 0;
}
