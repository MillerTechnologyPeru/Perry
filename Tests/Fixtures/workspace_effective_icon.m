// clang -framework AppKit -framework Foundation workspace_effective_icon.m
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSURL *file = [NSURL fileURLWithPath:@"/etc/hosts"];
    NSError *error = nil;
    NSDictionary *values = [file resourceValuesForKeys:@[NSURLEffectiveIconKey] error:&error];
    if (error || ![[values objectForKey:NSURLEffectiveIconKey] isKindOfClass:[NSImage class]]) return 1;
    if ([values objectForKey:NSURLIsDirectoryKey]) return 2;
    return 0;
}
