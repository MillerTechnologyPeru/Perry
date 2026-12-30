// PyObjC opens these provider-backed frameworks by bundle identifier.
#import <Foundation/Foundation.h>

static int check(NSString *identifier) {
    NSBundle *bundle = [NSBundle bundleWithIdentifier:identifier];
    return [[bundle bundleIdentifier] isEqualToString:identifier] && [bundle load] && [bundle isLoaded];
}

int main(void) {
    if (!check(@"com.apple.CoreFoundation")) return 1;
    if (!check(@"com.apple.Foundation")) return 2;
    if (!check(@"com.apple.AppKit")) return 3;
    return 0;
}
