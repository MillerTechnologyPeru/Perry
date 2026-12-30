// Intel macOS. PyObjC unpacks the success flag, application and file type.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static int objectOutput(Method method, unsigned index) {
    char type[16] = {0};
    method_getArgumentType(method, index, type, sizeof(type));
    return type[0] == 'o' && type[1] == '^' && type[2] == '@';
}

int main(int argc, char **argv) {
    [NSApplication sharedApplication];
    Method method = class_getInstanceMethod([NSWorkspace class], @selector(getInfoForFile:application:type:));
    if (!method || !objectOutput(method, 3) || !objectOutput(method, 4)) return 1;
    char input[16] = {0};
    method_getArgumentType(method, 2, input, sizeof(input));
    if (input[0] != '@') return 2;

    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    NSString *application = @"sentinel";
    NSString *type = nil;
    if ([workspace getInfoForFile:@"/no-such-directory/missing.ufo" application:&application type:&type]) return 3;
    if (application || ![type isEqualToString:@"ufo"]) return 4;
    if (![workspace getInfoForFile:@"/" application:&application type:&type]) return 5;
    if (application || ![type isEqualToString:@""]) return 6;
    if (![workspace getInfoForFile:@"/" application:NULL type:NULL]) return 7;

    // For the bundled run, declare a .ufo package as an Editor document.
    // Pass the bundle, a package, a regular .ufo file and an unrelated file.
    if (argc == 5) {
        NSString *bundle = [NSString stringWithUTF8String:argv[1]];
        for (int i = 2; i <= 4; ++i) {
            NSString *path = [NSString stringWithUTF8String:argv[i]];
            if (![workspace getInfoForFile:path application:&application type:&type]) return 8;
            if (i == 2 && ![application isEqualToString:bundle]) return 9;
            if (i != 2 && application) return 10;
        }
    }
    return 0;
}
