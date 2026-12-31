// Intel macOS, link AppKit. Run with Scripts/test-workspace-reveal.py.
#import <AppKit/AppKit.h>

int main(int argc, char **argv) {
    if (argc != 3) return 1;
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    NSString *folder = [NSString stringWithUTF8String:argv[1]];
    NSString *file = [NSString stringWithUTF8String:argv[2]];
    if ([workspace selectFile:nil inFileViewerRootedAtPath:nil]) return 2;
    if ([workspace selectFile:@"relative" inFileViewerRootedAtPath:nil]) return 3;
    if (![workspace selectFile:file inFileViewerRootedAtPath:nil]) return 4;
    if (![workspace selectFile:nil inFileViewerRootedAtPath:folder]) return 5;
    [workspace activateFileViewerSelectingURLs:[NSArray array]];
    [workspace activateFileViewerSelectingURLs:@[
        [NSURL fileURLWithPath:file],
        [NSURL URLWithString:@"https://example.org/"],
        [NSURL fileURLWithPath:folder]
    ]];
    // The test service rejects the final request.
    if ([workspace selectFile:file inFileViewerRootedAtPath:nil]) return 6;
    return 0;
}
