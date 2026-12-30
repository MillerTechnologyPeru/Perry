// Intel AppKit clients can register their own NSRulerView subclass.
@interface NSObject { Class isa; }
+ (Class)class;
+ (id)new;
- (Class)class;
@end
@interface NSRulerView : NSObject
- (unsigned long)orientation;
- (id)scrollView;
@end
@interface DocumentRuler : NSRulerView
@end
@implementation DocumentRuler
@end
@interface NSScrollView : NSObject
+ (Class)rulerViewClass;
+ (void)setRulerViewClass:(Class)ruler;
- (void)setHasHorizontalRuler:(char)flag;
- (void)setHasVerticalRuler:(char)flag;
- (NSRulerView *)horizontalRulerView;
- (NSRulerView *)verticalRulerView;
@end
@interface NSImageView : NSObject
- (long)preferredImageDynamicRange;
- (void)setPreferredImageDynamicRange:(long)range;
@end

int main(void) {
    Class original = [NSScrollView rulerViewClass];
    [NSScrollView setRulerViewClass:[DocumentRuler class]];
    NSScrollView *scroll = [NSScrollView new];
    [scroll setHasHorizontalRuler:1];
    [scroll setHasVerticalRuler:1];
    [NSScrollView setRulerViewClass:original];
    NSRulerView *h = [scroll horizontalRulerView], *v = [scroll verticalRulerView];
    if ([h class] != [DocumentRuler class] || [v class] != [DocumentRuler class]) return 1;
    if ([h orientation] != 0 || [v orientation] != 1) return 2;
    if ([h scrollView] != scroll || [v scrollView] != scroll) return 3;
    [scroll setHasVerticalRuler:0];
    [scroll setHasVerticalRuler:1];
    if ([scroll verticalRulerView] != v) return 4;
    NSImageView *image = [NSImageView new];
    [image setPreferredImageDynamicRange:2];
    if ([image preferredImageDynamicRange] != 2) return 5;
    [image setPreferredImageDynamicRange:0];
    return [image preferredImageDynamicRange] == 0 ? 0 : 6;
}
