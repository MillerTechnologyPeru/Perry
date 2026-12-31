// Intel macOS, link AppKit and ApplicationServices. Run on a private display.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

static int calls;
static OSStatus supply(PasteboardRef board, PasteboardItemID item, CFStringRef type, void *context) {
    ++*(int *)context;
    NSData *text = [@"Sample 東京" dataUsingEncoding:NSUTF8StringEncoding];
    return PasteboardPutItemFlavor(board, item, type, (CFDataRef)text, 0);
}

static void drain(void) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}

int main(void) {
    [NSApplication sharedApplication];
    PasteboardRef writer, other;
    CFStringRef type = CFSTR("public.utf8-plain-text");
    PasteboardItemID item = (PasteboardItemID)1;
    if (PasteboardCreate(kPasteboardClipboard, &writer) ||
        PasteboardCreate(kPasteboardClipboard, &other)) return 1;
    if (PasteboardSetPromiseKeeper(writer, supply, &calls)) return 2;
    if (PasteboardClear(writer) || PasteboardPutItemFlavor(writer, item, type, NULL, 0)) return 3;
    drain();
    NSPasteboard *general = [NSPasteboard generalPasteboard];
    if (calls != 1 || ![[general stringForType:@"public.utf8-plain-text"] isEqualToString:@"Sample 東京"]) return 4;

    // A second client must not inherit the writer's callback.
    if (PasteboardClear(other) || !PasteboardPutItemFlavor(other, item, type, NULL, 0)) return 5;
    if (PasteboardClear(writer) || PasteboardPutItemFlavor(writer, item, type, NULL, 0)) return 6;
    if (PasteboardClear(other)) return 7;
    drain();
    if (calls != 1) return 8;

    // A newer desktop value must survive a pending promise.
    if (PasteboardClear(writer) || PasteboardPutItemFlavor(writer, item, type, NULL, 0)) return 9;
    [general setString:@"newer" forType:@"public.utf8-plain-text"];
    drain();
    if (calls != 1 || ![[general stringForType:@"public.utf8-plain-text"] isEqualToString:@"newer"]) return 10;
    CFStringRef name = NULL;
    if (PasteboardCopyName(writer, &name) || ![(NSString *)name isEqualToString:(NSString *)kPasteboardClipboard]) return 11;
    CFRelease(name);
    return 0;
}
