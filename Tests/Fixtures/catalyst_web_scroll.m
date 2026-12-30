// Intel Mac Catalyst. Exercise the web view settings MAUI applies on launch.
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

int main(void) {
    @autoreleasepool {
        WKWebView *view = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 400, 200)
                                             configuration:[WKWebViewConfiguration new]];
        UIScrollView *scroll = view.scrollView;
        if (!scroll || scroll != view.scrollView) return 1;
        scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        scroll.scrollEnabled = NO;
        if (view.scrollView.contentInsetAdjustmentBehavior != UIScrollViewContentInsetAdjustmentNever ||
            view.scrollView.scrollEnabled) return 2;
        if (scroll.bounds.size.width != 400) return 3;
        view.frame = CGRectMake(0, 0, 600, 300);
        if (view.scrollView != scroll || view.scrollView.bounds.size.width != 600) return 4;
        WKWebView *other = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 100, 100)
                                              configuration:[WKWebViewConfiguration new]];
        if (other.scrollView == scroll || !other.scrollView.scrollEnabled) return 5;
    }
    return 0;
}
