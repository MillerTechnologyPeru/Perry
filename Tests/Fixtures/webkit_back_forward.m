// Intel macOS, link WebKit and AppKit. The pages are local data URLs.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

static BOOL waitForTitle(WKWebView *web, NSString *title) {
    for (int i = 0; i < 300; ++i) {
        if (![web isLoading] && [[web title] isEqualToString:title]) return YES;
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    return NO;
}

static BOOL visit(WKWebView *web, NSString *title) {
    NSString *data = [NSString stringWithFormat:@"data:text/html,%%3Ctitle%%3E%@%%3C/title%%3E", title];
    NSURLRequest *request = [NSURLRequest requestWithURL:[NSURL URLWithString:data]];
    return [web loadRequest:request] && waitForTitle(web, title);
}

int main(void) {
    [NSApplication sharedApplication];
    NSRect frame = NSMakeRect(0, 0, 480, 280);
    WKWebView *web = [[WKWebView alloc] initWithFrame:frame configuration:[WKWebViewConfiguration new]];
    WKBackForwardList *list = [web backForwardList];
    if (!list || list != [web backForwardList] || [list currentItem] ||
        [[list backList] count] || [[list forwardList] count]) return 1;
    if (!visit(web, @"First")) return 2;
    WKBackForwardListItem *first = [list currentItem];
    if (!first || ![[first title] isEqualToString:@"First"] ||
        ![[first URL] isEqual:[web URL]] || ![[first initialURL] isEqual:[first URL]]) return 3;
    if (!visit(web, @"Second") || !visit(web, @"Third")) return 4;
    WKBackForwardListItem *second = [list backItem];
    WKBackForwardListItem *third = [list currentItem];
    NSArray *back = [list backList];
    if ([back count] != 2 || [back objectAtIndex:0] != first || [back objectAtIndex:1] != second ||
        [list itemAtIndex:-2] != first || [list itemAtIndex:-3] || [list forwardItem]) return 5;
    if (![web goToBackForwardListItem:first] || !waitForTitle(web, @"First")) return 6;
    NSArray *forward = [list forwardList];
    if ([list currentItem] != first || [list forwardItem] != second || [list backItem] ||
        [forward count] != 2 || [forward objectAtIndex:0] != second ||
        [forward objectAtIndex:1] != third || [list itemAtIndex:3]) return 7;
    if (![web goForward] || !waitForTitle(web, @"Second") || [list currentItem] != second) return 8;
    if (!visit(web, @"Replacement")) return 9;
    if ([list forwardItem] || [web goToBackForwardListItem:third] ||
        ![[third title] isEqualToString:@"Third"]) return 10;
    WKWebView *other = [[WKWebView alloc] initWithFrame:frame configuration:[WKWebViewConfiguration new]];
    if (!visit(other, @"First")) return 11;
    WKBackForwardListItem *foreign = [[other backForwardList] currentItem];
    if (!foreign || foreign == first || [web goToBackForwardListItem:foreign]) return 12;
    if ([list itemAtIndex:-2] != first || ![[[list currentItem] title] isEqualToString:@"Replacement"]) return 13;
    return 0;
}
