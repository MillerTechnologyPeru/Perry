// A mask supplies alpha through its layer without becoming a subview.
#import <UIKit/UIKit.h>

int main(void) {
    UIView *host = [UIView new], *first = [UIView new], *second = [UIView new];
    [host setMaskView:first];
    if ([host maskView] != first || [[host layer] mask] != [first layer]) return 1;
    if ([first superview] || [[first layer] superlayer] != [host layer]) return 2;
    [first setMaskView:host];
    if ([first maskView] || [[first layer] mask]) return 3;
    [host setMaskView:second];
    if ([[first layer] superlayer] || [host maskView] != second) return 4;
    if ([[host layer] mask] != [second layer]) return 5;
    [host setMaskView:nil];
    if ([host maskView] || [[host layer] mask] || [[second layer] superlayer]) return 6;
    [host addSubview:first];
    [host setMaskView:first];
    if ([host maskView] || [first superview] != host) return 7;
    return 0;
}
