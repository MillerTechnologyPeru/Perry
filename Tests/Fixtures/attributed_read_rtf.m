// Intel macOS, link AppKit. Pass a new temporary file path ending in .rtf.
#import <AppKit/AppKit.h>

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    [NSApplication sharedApplication];
    NSString *path = [NSString stringWithUTF8String:argv[1]];
    NSString *source = @"{\\rtf1\\ansi\\b North trail\\b0\\par Cedar grove}";
    if (![source writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]) return 2;
    NSURL *url = [NSURL fileURLWithPath:path];
    NSMutableAttributedString *text = [NSMutableAttributedString new];
    NSDictionary *attributes = nil;
    if (![text readFromURL:url options:nil documentAttributes:&attributes error:NULL]) return 3;
    if (![[text string] isEqualToString:@"North trail\nCedar grove"]) return 4;
    if (![[attributes objectForKey:@"DocumentType"] isEqualToString:@"NSRTF"]) return 5;
    NSDictionary *plain = [NSDictionary dictionaryWithObject:@"NSPlainText" forKey:@"DocumentType"];
    if (![text readFromURL:url options:plain documentAttributes:&attributes error:NULL]) return 6;
    if (![[text string] isEqualToString:source]) return 7;
    if (![[attributes objectForKey:@"DocumentType"] isEqualToString:@"NSPlainText"]) return 8;
    return 0;
}
