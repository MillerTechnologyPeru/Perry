// Intel macOS. Font style tables resolve these four strings at import time.
#import <AppKit/AppKit.h>

int main(void) {
    [NSApplication sharedApplication];
    if (![NSFontDescriptorSystemDesignDefault isEqualToString:@"NSCTFontUIFontDesignDefault"]) return 1;
    if (![NSFontDescriptorSystemDesignRounded isEqualToString:@"NSCTFontUIFontDesignRounded"]) return 2;
    if (![NSFontDescriptorSystemDesignSerif isEqualToString:@"NSCTFontUIFontDesignSerif"]) return 3;
    if (![NSFontDescriptorSystemDesignMonospaced isEqualToString:@"NSCTFontUIFontDesignMonospaced"]) return 4;
    return 0;
}
