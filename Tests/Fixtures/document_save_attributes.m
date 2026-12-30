#import <AppKit/AppKit.h>
#import <objc/runtime.h>

int main(void) {
    [NSApplication sharedApplication];
    Method method = class_getInstanceMethod([NSFileManager class], @selector(attributesOfItemAtPath:error:));
    if (!method) return 1;
    // PyObjC returns the dictionary and error as a pair for an out argument.
    char type[16] = {0};
    method_getArgumentType(method, 3, type, sizeof(type));
    if (type[0] != 'o' || type[1] != '^' || type[2] != '@') return 2;

    NSError *error = nil;
    NSFileManager *manager = [NSFileManager defaultManager];
    NSDictionary *attrs = [manager attributesOfItemAtPath:@"/" error:&error];
    NSDate *date = [attrs fileModificationDate];
    if (!date || error) return 3;
    NSDocument *doc = [[NSDocument alloc] init];
    [doc setFileModificationDate:date];
    if (![[doc fileModificationDate] isEqual:date]) return 4;
    [doc setFileModificationDate:nil];
    if ([doc fileModificationDate]) return 5;
    if ([manager attributesOfItemAtPath:@"/no-such-directory/missing.ufo" error:&error] || !error) return 6;
    return 0;
}
