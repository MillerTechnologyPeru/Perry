// Build with the macOS 15 SDK or newer. Run with the AppKit provider.
#import <AppKit/AppKit.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextView *view = [NSTextView new];
        if (view.baseWritingDirection != NSWritingDirectionNatural) return 1;
        view.baseWritingDirection = NSWritingDirectionRightToLeft;
        if (view.baseWritingDirection != NSWritingDirectionRightToLeft) return 2;
        view.baseWritingDirection = NSWritingDirectionLeftToRight;
        if (view.baseWritingDirection != NSWritingDirectionLeftToRight) return 3;
        if (view.writingToolsBehavior != NSWritingToolsBehaviorDefault ||
            view.allowedWritingToolsResultOptions != NSWritingToolsResultDefault) return 4;
        view.writingToolsBehavior = NSWritingToolsBehaviorNone;
        view.allowedWritingToolsResultOptions = NSWritingToolsResultPlainText | NSWritingToolsResultList;
        if (view.writingToolsBehavior != NSWritingToolsBehaviorNone ||
            view.allowedWritingToolsResultOptions != (NSWritingToolsResultPlainText | NSWritingToolsResultList)) return 5;
        if (view.isWritingToolsActive) return 6;
    }
    return 0;
}
