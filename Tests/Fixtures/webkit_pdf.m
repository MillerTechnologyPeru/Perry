// Intel macOS. Link WebKit and AppKit with blocks enabled. Run in a
// disposable working directory and inspect viewport.pdf and crop.pdf.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

static int completed, failed;

static void exportPage(WKWebView *web, WKPDFConfiguration *options, NSString *path) {
    [web createPDFWithConfiguration:options completionHandler:^(NSData *data, NSError *error) {
        if (path) {
            if (!data || error || ![data writeToFile:path atomically:NO]) failed = 1;
        } else if (data || !error) {
            failed = 2;
        }
        ++completed;
    }];
}

int main(void) {
    [NSApplication sharedApplication];
    WKPDFConfiguration *options = [WKPDFConfiguration new];
    if (options.allowTransparentBackground || !__builtin_isinf(options.rect.origin.x)) return 1;
    options.rect = NSMakeRect(100, 20, 120, 60);
    options.allowTransparentBackground = YES;
    WKPDFConfiguration *copy = [options copy];
    options.allowTransparentBackground = NO;
    options.rect = NSMakeRect(0, 0, 0, 0);
    if (!copy.allowTransparentBackground || copy.rect.origin.x != 100 || copy.rect.size.height != 60) return 2;

    WKWebView *web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 480, 280)
                                        configuration:[WKWebViewConfiguration new]];
    // Blue page with a red rectangle at the requested crop.
    NSURL *url = [NSURL URLWithString:@"data:text/html,%3Ctitle%3EPDF%3C/title%3E%3Cbody%20style='background:blue'%3E%3Cdiv%20style='position:absolute;left:100px;top:20px;width:120px;height:60px;background:red'%3E"];
    if (![web loadRequest:[NSURLRequest requestWithURL:url]]) return 3;
    for (int i = 0; i < 300 && ([web isLoading] || ![[web title] isEqualToString:@"PDF"]); ++i)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    if ([web isLoading] || ![[web title] isEqualToString:@"PDF"]) return 4;
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];

    exportPage(web, nil, @"viewport.pdf");
    exportPage(web, copy, @"crop.pdf");
    exportPage(web, options, nil);
    options.rect = NSMakeRect(400, 0, 120, 60);
    exportPage(web, options, nil);
    if (completed) return 5;
    for (int i = 0; i < 100 && completed < 4; ++i)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    return completed == 4 ? failed : 6;
}
