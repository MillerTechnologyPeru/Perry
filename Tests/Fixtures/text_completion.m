// FlutterTextInputPlugin configures completion for each text client.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSTextView *first = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 120, 60)];
    NSTextView *second = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 120, 60)];
    [first setAutomaticTextCompletionEnabled:YES];
    [second setAutomaticTextCompletionEnabled:NO];
    if (![first isAutomaticTextCompletionEnabled]) return 1;
    if ([second isAutomaticTextCompletionEnabled]) return 2;
    [first setAutomaticTextCompletionEnabled:NO];
    if ([first isAutomaticTextCompletionEnabled]) return 3;
    [first setContentType:@"emailAddress"];
    if (![[first contentType] isEqualToString:@"emailAddress"]) return 4;
    [first setContentType:nil];
    return [first contentType] ? 5 : 0;
}
