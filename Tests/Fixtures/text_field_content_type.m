// Intel macOS, link AppKit. Content hints must leave the text alone.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSTextField *name = [NSTextField new];
    NSSecureTextField *secret = [NSSecureTextField new];
    if (!name || !secret || [name contentType] || [secret contentType]) return 1;
    [name setStringValue:@"sample"];
    [name setContentType:NSTextContentTypeUsername];
    [secret setContentType:NSTextContentTypePassword];
    if (![[name contentType] isEqualToString:NSTextContentTypeUsername]) return 2;
    if (![[secret contentType] isEqualToString:NSTextContentTypePassword]) return 3;
    [name setContentType:nil];
    if ([name contentType] || ![secret contentType]) return 4;
    if (![[name stringValue] isEqualToString:@"sample"]) return 5;
    return 0;
}
