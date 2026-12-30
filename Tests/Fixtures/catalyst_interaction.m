// Craft reads a view's interactions as a Swift array of UIInteraction.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

int main(void) {
    Protocol *protocol = objc_getProtocol("UIInteraction");
    if (!protocol) return 1;
    if (![UIContextMenuInteraction conformsToProtocol:protocol]) return 2;
    if (![UILargeContentViewerInteraction conformsToProtocol:protocol]) return 3;
    if ([UIView conformsToProtocol:protocol]) return 4;
    UIView *view = [UIView new];
    UILargeContentViewerInteraction *interaction = [UILargeContentViewerInteraction new];
    [view addInteraction:interaction];
    if ([interaction view] != view) return 5;
    if (![[[view interactions] firstObject] conformsToProtocol:protocol]) return 6;
    return 0;
}
