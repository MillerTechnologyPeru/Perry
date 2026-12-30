// Intel macOS, link AppKit. Calendar notes can arrive as UTF-16 HTML.
#import <AppKit/AppKit.h>

int main(void) {
    @autoreleasepool {
        NSString *source = @"<html><head><title>Hidden</title></head><body>"
                            "<p>Café &amp; tea<br>Meet at &lt;noon&gt;</p>"
                            "<script>ignored()</script><p>Room <b>4</b></p></body></html>";
        NSStringEncoding encodings[] = { NSUTF8StringEncoding, NSUnicodeStringEncoding };
        for (int i = 0; i < 2; ++i) {
            NSData *data = [source dataUsingEncoding:encodings[i]];
            NSMutableAttributedString *notes = [[NSMutableAttributedString alloc]
                initWithHTML:data documentAttributes:NULL];
            if (![[notes string] isEqualToString:@"Café & tea\nMeet at <noon>\nRoom 4"]) return 1;
            [notes replaceCharactersInRange:NSMakeRange(0, 4) withString:@"Coffee"];
            if (![[notes string] isEqualToString:@"Coffee & tea\nMeet at <noon>\nRoom 4"]) return 2;
            [notes release];
        }
    }
    return 0;
}
