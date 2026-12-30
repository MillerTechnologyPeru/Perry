// Intel macOS. Mac Catalyst's .NET runtime reads the compatibility version
// as a UTF-8 string before starting its application delegate.
#import <Foundation/Foundation.h>

int main(void) {
    @autoreleasepool {
        NSDictionary *info = [[NSDictionary alloc] initWithContentsOfFile:
            @"/System/Library/CoreServices/SystemVersion.plist"];
        if (!info) return 1;
        NSString *product = [info objectForKey:@"ProductVersion"];
        NSString *support = [info objectForKey:@"iOSSupportVersion"];
        if (![product UTF8String] || !*[product UTF8String]) return 2;
        if (![support UTF8String] || !*[support UTF8String]) return 3;
        if ([info objectForKey:@"MissingVersionKey"]) return 4;
    }
    return 0;
}
