// Intel macOS, link AppKit. Supply an empty temporary directory as argv[1].
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <sys/stat.h>

static int writeFile(const char *path, const char *text) {
    FILE *file = fopen(path, "w");
    if (!file) return 0;
    int ok = fputs(text, file) >= 0;
    return fclose(file) == 0 && ok;
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    [NSApplication sharedApplication];
    NSTextView *view = [NSTextView new];
    [view setString:@"initial"];
    [view setEditable:NO];
    [view setSelectedRange:NSMakeRange(1, 2)];

    char flat[1024], package[1024], body[1024];
    if (snprintf(flat, sizeof(flat), "%s/sample.rtf", argv[1]) >= sizeof(flat) ||
        snprintf(package, sizeof(package), "%s/sample.rtfd", argv[1]) >= sizeof(package) ||
        snprintf(body, sizeof(body), "%s/TXT.rtf", package) >= sizeof(body)) return 2;
    NSString *path = [NSString stringWithUTF8String:flat];
    if ([view readRTFDFromFile:path] || ![[view string] isEqualToString:@"initial"]) return 3;
    if (!writeFile(flat, "not rich text") || [view readRTFDFromFile:path]) return 4;
    if ([view selectedRange].location != 1 || [view selectedRange].length != 2) return 5;
    if (!writeFile(flat, "{\\rtf1\\ansi Plain \\ul linked}") || ![view readRTFDFromFile:path]) return 6;
    if (![[view string] isEqualToString:@"Plain linked"]) return 7;
    if (![[view textStorage] attribute:@"NSUnderline" atIndex:6 effectiveRange:NULL]) return 8;
    if ([view selectedRange].location || [view selectedRange].length) return 9;

    path = [NSString stringWithUTF8String:package];
    if (mkdir(package, 0700) || [view readRTFDFromFile:path]) return 10;
    if (![[view string] isEqualToString:@"Plain linked"]) return 11;
    if (!writeFile(body, "{\\rtf1\\ansi Package}") || ![view readRTFDFromFile:path]) return 12;
    if (![[view string] isEqualToString:@"Package"]) return 13;
    if (snprintf(flat, sizeof(flat), "%s/flat.rtfd", argv[1]) >= sizeof(flat)) return 14;
    if (!writeFile(flat, "{\\rtf1\\ansi Flat}") ||
        ![view readRTFDFromFile:[NSString stringWithUTF8String:flat]]) return 15;
    if (![[view string] isEqualToString:@"Flat"]) return 16;
    return 0;
}
