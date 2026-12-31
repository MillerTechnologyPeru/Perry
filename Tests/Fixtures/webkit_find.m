// Intel macOS, link WebKit and AppKit with blocks enabled.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

static int completed, failed;

static void search(WKWebView *web, NSString *text, WKFindConfiguration *options, BOOL expected, int index) {
    [web findString:text withConfiguration:options completionHandler:^(WKFindResult *result) {
        if (++completed != index || !result || [result matchFound] != expected) {
            if (!failed) failed = index;
        }
    }];
}

int main(void) {
    [NSApplication sharedApplication];
    WKFindConfiguration *options = [WKFindConfiguration new];
    if ([options backwards] || [options caseSensitive] || ![options wraps]) return 1;
    [options setCaseSensitive:YES];
    [options setWraps:NO];
    WKFindConfiguration *exact = [options copy];
    [options setCaseSensitive:NO];
    [options setWraps:YES];
    [options setBackwards:YES];
    if (![exact caseSensitive] || [exact wraps] || [exact backwards]) return 2;

    WKWebView *web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 480, 280)
                                        configuration:[WKWebViewConfiguration new]];
    NSURL *url = [NSURL URLWithString:@"data:text/html,%3Ctitle%3EFind%3C/title%3E%3Cp%3ECedar%20Birch%3C/p%3E"];
    if (![web loadRequest:[NSURLRequest requestWithURL:url]]) return 3;
    for (int i = 0; i < 300 && ([web isLoading] || ![[web title] isEqualToString:@"Find"]); ++i)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    if ([web isLoading] || ![[web title] isEqualToString:@"Find"]) return 4;

    // Issue all requests before spinning the loop. Later mutations must
    // not affect requests already submitted with these options.
    search(web, @"cedar", exact, NO, 1);
    search(web, @"Cedar", exact, YES, 2);
    search(web, @"Cedar", exact, NO, 3);
    search(web, @"birch", nil, YES, 4);
    [options setWraps:NO];
    search(web, @"cedar", options, YES, 5);
    [options setWraps:YES];
    search(web, @"cedar", options, YES, 6);
    search(web, @"", options, NO, 7);
    search(web, @"pine", nil, NO, 8);
    [options setCaseSensitive:YES];
    [options setWraps:NO];
    if (completed) return 5;
    for (int i = 0; i < 300 && completed < 8; ++i)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    if (completed != 8) return 6;
    return failed ? 10 + failed : 0;
}
