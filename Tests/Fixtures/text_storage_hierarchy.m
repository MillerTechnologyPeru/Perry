// Intel macOS. PyObjC inherits sequence behavior through the runtime class tree.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

int main(void) {
    [NSApplication sharedApplication];
    if (class_getSuperclass([NSTextStorage class]) != [NSMutableAttributedString class]) return 1;
    NSTextStorage *text = [[NSTextStorage alloc] initWithString:@"A😀B"];
    if ([text length] != 4) return 2;
    [text replaceCharactersInRange:NSMakeRange(1, 2) withString:@"x"];
    if ([text length] != 3 || ![[text string] isEqualToString:@"AxB"]) return 3;
    [text addAttribute:@"test" value:@"yes" range:NSMakeRange(1, 1)];
    NSAttributedString *part = [text attributedSubstringFromRange:NSMakeRange(1, 1)];
    if (![[part string] isEqualToString:@"x"]) return 4;
    return [[part attribute:@"test" atIndex:0 effectiveRange:NULL] isEqualToString:@"yes"] ? 0 : 5;
}
