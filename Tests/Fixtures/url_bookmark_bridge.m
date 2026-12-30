#import <Foundation/Foundation.h>
#import <objc/runtime.h>

int main(void) {
    Method method = class_getClassMethod([NSURL class], @selector(bookmarkDataWithContentsOfURL:error:));
    if (!method) return 1;
    char type[16] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != '@') return 2;
    method_getArgumentType(method, 3, type, sizeof(type));
    if (type[0] != 'o' || type[1] != '^' || type[2] != '@') return 3;
    NSError *error = nil;
    NSURL *url = [NSURL fileURLWithPath:@"/no-such-directory/missing.alias"];
    if ([NSURL bookmarkDataWithContentsOfURL:url error:&error]) return 4;
    return [error code] == 260 ? 0 : 5;
}
