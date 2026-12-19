// WKWebView over the system's web engine, in a window: a page loaded from an HTML string whose script posts
// to a message handler, calls alert(), confirm() and prompt() and fetches from a URL scheme the app serves;
// a user script; evaluateJavaScript's values and its exception; the navigation delegate's calls in order;
// KVO on title, URL, loading and estimatedProgress; a link the delegate decides on; and, with the network,
// a page by URL (navigated to by a script), with back and forward. Each step prints a line starting "spyglass:". The window stays open
// (the page is there to look at) when SPYGLASS_STAY is set, otherwise the app quits after the last step.

#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#include <stdio.h>
#include <stdlib.h>

static void say(NSString *line) {
    printf("spyglass: %s\n", line.UTF8String);
    fflush(stdout);
}

static NSString *const page =
    @"<!DOCTYPE html><html><head><title>Spyglass page</title>"
    @"<style>body{font:20px sans-serif;margin:24px}#box{background:#c33;color:#fff;padding:16px;border-radius:8px}"
    @"a{display:block;margin-top:24px;font-size:28px}</style></head><body>"
    @"<div id=box>Hello from WebKit</div>"
    @"<a id=next href='https://example.com/'>A link to example.com</a>"
    @"<script>"
    @"window.webkit.messageHandlers.spyglass.postMessage({kind:'hello', n:42, list:[1,'two',null], flag:true});"
    @"alert('an alert');"
    @"var sure = confirm('are you sure?');"
    @"var name = prompt('your name?', 'nobody');"
    @"window.webkit.messageHandlers.spyglass.postMessage('dialogs: ' + sure + ' ' + name);"
    @"</script><script src='spyglass-scheme://host/data.js'></script></body></html>";

@interface Spyglass : NSObject <NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKURLSchemeHandler>
@property (strong) NSWindow *window;
@property (strong) WKWebView *web;
@property (nonatomic) int step;
@property (strong) NSArray *scripts;
@property (nonatomic) NSUInteger index;
@end

@implementation Spyglass

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    [config.userContentController addScriptMessageHandler:self name:@"spyglass"];
    WKUserScript *script = [[WKUserScript alloc]
        initWithSource:@"document.documentElement.setAttribute('data-user-script', 'ran');"
         injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES];
    [config.userContentController addUserScript:script];
    [config setURLSchemeHandler:self forURLScheme:@"spyglass-scheme"];
    NSRect frame = NSMakeRect(0, 0, 640, 480);
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered defer:NO];
    self.web = [[WKWebView alloc] initWithFrame:frame configuration:config];
    self.web.navigationDelegate = self;
    self.web.UIDelegate = self;
    self.web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [self.window.contentView addSubview:self.web];
    for (NSString *key in @[@"title", @"URL", @"loading", @"estimatedProgress"])
        [self.web addObserver:self forKeyPath:key options:NSKeyValueObservingOptionNew context:NULL];
    [self.window makeKeyAndOrderFront:nil];
    say(@"loading an HTML string");
    [self.web loadHTMLString:page baseURL:[NSURL URLWithString:@"https://spyglass.example/"]];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([path isEqualToString:@"estimatedProgress"]) return;
    id value = [path isEqualToString:@"title"] ? [object title] : [path isEqualToString:@"URL"] ? [[object URL] absoluteString]
        : [path isEqualToString:@"loading"] ? @([object isLoading]) : nil;
    say([NSString stringWithFormat:@"kvo %@ = %@", path, value]);
}

#pragma mark Navigation

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
                                                      decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    say([NSString stringWithFormat:@"decide %@ type %ld", action.request.URL.absoluteString, (long)action.navigationType]);
    handler(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation { say(@"didStart"); }
- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation { say(@"didCommit"); }

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    say([NSString stringWithFormat:@"didFailProvisional %@ %ld", error.domain, (long)error.code]);
    if (self.step == 2) { say(@"the network page didn't load"); [self finish]; }
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    say([NSString stringWithFormat:@"didFail %@ %ld", error.domain, (long)error.code]);
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    say([NSString stringWithFormat:@"didFinish %@ title '%@'", webView.URL.absoluteString, webView.title]);
    if (self.step == 0) {
        self.step = 1;
        // The page's own scripts, dialogs and fetch take a moment.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self evaluations]; });
    } else if (self.step == 2) {
        self.step = 3;
        [webView evaluateJavaScript:@"document.title" completionHandler:^(id value, NSError *error) {
            say([NSString stringWithFormat:@"network page title: %@", value]);
            say([NSString stringWithFormat:@"canGoBack %d", webView.canGoBack]);
            [webView goBack];
        }];
    } else if (self.step == 3) {
        self.step = 4;
        say([NSString stringWithFormat:@"after goBack: canGoForward %d", webView.canGoForward]);
        [self finish];
    }
}

- (void)evaluations {
    self.scripts = @[@"1 + 1", @"document.getElementById('box').textContent", @"document.documentElement.getAttribute('data-user-script')",
                     @"({a: 1, b: [true, null, 'x']})", @"undefined", @"null", @"JSON.stringify(screen.width > 0)",
                     @"throw new Error('boom')", @"window.innerWidth > 100"];
    self.index = 0;
    [self runNext];
}

- (void)runNext {
    if (self.index == self.scripts.count) return [self network];
    NSString *script = self.scripts[self.index++];
    [self.web evaluateJavaScript:script completionHandler:^(id value, NSError *error) {
        say([NSString stringWithFormat:@"evaluate '%@' -> %@ (%@) error %@", script, value, [value class],
             error ? [NSString stringWithFormat:@"%@ %ld", error.domain, (long)error.code] : @"none"]);
        [self runNext];
    }];
}

- (void)network {
    say(@"loading https://example.com/");
    self.step = 2;
    // A navigation from the page, as NSURLRequest isn't there on every platform.
    [self.web evaluateJavaScript:@"location.href = 'https://example.com/'" completionHandler:nil];
}

- (void)finish {
    say(@"done");
    if (!getenv("SPYGLASS_STAY")) [NSApp terminate:nil];
}

#pragma mark Scripts, dialogs and the scheme

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    say([NSString stringWithFormat:@"message %@: %@ (%@)", message.name, message.body, [message.body class]]);
}

- (void)webView:(WKWebView *)webView runJavaScriptAlertPanelWithMessage:(NSString *)message
                                                       initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))handler {
    say([NSString stringWithFormat:@"alert: %@", message]);
    handler();
}

- (void)webView:(WKWebView *)webView runJavaScriptConfirmPanelWithMessage:(NSString *)message
                                                         initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(BOOL))handler {
    say([NSString stringWithFormat:@"confirm: %@", message]);
    handler(YES);
}

- (void)webView:(WKWebView *)webView runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt defaultText:(NSString *)text
                                                          initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSString *))handler {
    say([NSString stringWithFormat:@"prompt: %@ (%@)", prompt, text]);
    handler(@"Spyglass");
}

- (void)webView:(WKWebView *)webView startURLSchemeTask:(id<WKURLSchemeTask>)task {
    say([NSString stringWithFormat:@"scheme task %@ %@", task.request.HTTPMethod, task.request.URL.absoluteString]);
    NSData *data = [@"window.webkit.messageHandlers.spyglass.postMessage('scheme script ran');"
                    dataUsingEncoding:NSUTF8StringEncoding];
    // Foundation without URL loading classes (Perry on Android) has no NSURLResponse: the data alone is sent.
    Class responseClass = NSClassFromString(@"NSURLResponse");
    if (responseClass) {
        NSURLResponse *response = [[responseClass alloc] initWithURL:task.request.URL MIMEType:@"text/javascript"
                                               expectedContentLength:(NSInteger)data.length textEncodingName:@"utf-8"];
        [task didReceiveResponse:response];
    }
    [task didReceiveData:data];
    [task didFinish];
}

- (void)webView:(WKWebView *)webView stopURLSchemeTask:(id<WKURLSchemeTask>)task {}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        Spyglass *spyglass = [[Spyglass alloc] init];
        app.delegate = spyglass;
        [app activateIgnoringOtherApps:YES];
        [app run];
    }
    return 0;
}
