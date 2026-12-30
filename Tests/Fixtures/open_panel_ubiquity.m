// Intel macOS, link AppKit. Run on a private display.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    NSOpenPanel *first = [NSOpenPanel openPanel];
    if (!first.canDownloadUbiquitousContents || !first.canResolveUbiquitousConflicts) return 1;

    first.canDownloadUbiquitousContents = NO;
    if (first.canDownloadUbiquitousContents || !first.canResolveUbiquitousConflicts) return 2;
    first.canResolveUbiquitousConflicts = NO;
    if (first.canDownloadUbiquitousContents || first.canResolveUbiquitousConflicts) return 3;

    NSOpenPanel *second = [NSOpenPanel openPanel];
    if (!second.canDownloadUbiquitousContents || !second.canResolveUbiquitousConflicts) return 4;
    first.canDownloadUbiquitousContents = YES;
    if (!first.canDownloadUbiquitousContents || first.canResolveUbiquitousConflicts) return 5;
    first.canResolveUbiquitousConflicts = YES;
    if (!first.canResolveUbiquitousConflicts) return 6;
    return 0;
}
