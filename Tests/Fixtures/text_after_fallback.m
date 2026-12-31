// Intel macOS, link AppKit. Use the default text renderer with Noto Color Emoji installed.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    double emoji = [@"👻" sizeWithAttributes:nil].width;
    double label = [@"Ghostty" sizeWithAttributes:nil].width;
    double title = [@"👻Ghostty" sizeWithAttributes:nil].width;
    if (emoji <= 0 || label <= 0) return 1;
    if (__builtin_fabs(title - emoji - label) > 1) return 2;
    double repeated = [@"👻Ghostty👻Ghostty" sizeWithAttributes:nil].width;
    if (__builtin_fabs(repeated - 2 * title) > 1) return 3;
    return 0;
}
