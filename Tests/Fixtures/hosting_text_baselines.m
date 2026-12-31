// Intel macOS SwiftUI hosting path. Link Perry's UIKit provider.
typedef struct { double width, height; } Size;
typedef struct { double firstTextBaseline, lastTextBaseline; } BaselineOffset;

@interface UIView
+ (id)alloc;
- (id)init;
@end
@interface UITextField : UIView
@end
@interface _UIConstraintBasedLayoutHostingView : UIView
- (id)initWithHostedView:(UIView *)view;
- (void)setHostedView:(UIView *)view;
- (BaselineOffset)_baselineOffsetsAtSize:(Size)size;
@end

int main(void) {
    @autoreleasepool {
        UITextField *field = [[UITextField alloc] init];
        _UIConstraintBasedLayoutHostingView *host =
            [[_UIConstraintBasedLayoutHostingView alloc] initWithHostedView:field];
        BaselineOffset a = [host _baselineOffsetsAtSize:(Size){200, 40}];
        if (!(a.firstTextBaseline > 20 && a.firstTextBaseline < 40)) return 1;
        if (a.firstTextBaseline + a.lastTextBaseline != 40) return 2;
        BaselineOffset b = [host _baselineOffsetsAtSize:(Size){200, 60}];
        if (__builtin_fabs(b.firstTextBaseline - a.firstTextBaseline - 10) > 0.01) return 3;
        [host setHostedView:[[UIView alloc] init]];
        BaselineOffset c = [host _baselineOffsetsAtSize:(Size){200, 40}];
        if (!__builtin_isnan(c.firstTextBaseline) || !__builtin_isnan(c.lastTextBaseline)) return 4;
    }
    return 0;
}
