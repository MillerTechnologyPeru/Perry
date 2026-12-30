// Intel macOS, link QuartzCore.
#import <QuartzCore/QuartzCore.h>

int main(void) {
    CALayer *child = [CALayer layer];
    child.frame = CGRectMake(60, 70, 30, 30);
    if (child.visibleRect.size.width != 30 || child.visibleRect.size.height != 30) return 1;
    CAScrollLayer *host = [CAScrollLayer layer];
    host.bounds = CGRectMake(70, 0, 100, 80);
    [host addSublayer:child];
    CGRect shown = child.visibleRect;
    if (shown.origin.x != 10 || shown.origin.y != 0 || shown.size.width != 20 || shown.size.height != 10) return 2;
    CAScrollLayer *outer = [CAScrollLayer layer];
    outer.bounds = CGRectMake(500, 500, 20, 20);
    [outer addSublayer:host];
    if (child.visibleRect.size.width != 20 || host.visibleRect.size.width != 100) return 3;
    host.bounds = CGRectMake(500, 500, 10, 10);
    shown = child.visibleRect;
    if (!__builtin_isinf(shown.origin.x) || !__builtin_isinf(shown.origin.y)) return 4;
    return 0;
}
