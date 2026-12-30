// PyObjC uses the out qualifiers to unpack the result of the resource query.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static int isObjectOutput(Method method, unsigned index) {
    char type[16] = {0};
    method_getArgumentType(method, index, type, sizeof(type));
    return type[0] == 'o' && type[1] == '^' && type[2] == '@';
}

int main(void) {
    Method method = class_getInstanceMethod([NSURL class], @selector(getResourceValue:forKey:error:));
    if (!method || !isObjectOutput(method, 2) || !isObjectOutput(method, 4)) return 1;
    char type[16] = {0};
    method_getArgumentType(method, 3, type, sizeof(type));
    if (type[0] != '@') return 2;

    NSURL *url = [NSURL fileURLWithPath:@"/"];
    id value = nil;
    NSError *error = nil;
    if (![url getResourceValue:&value forKey:NSURLIsDirectoryKey error:&error]) return 3;
    return [value boolValue] && !error ? 0 : 4;
}
