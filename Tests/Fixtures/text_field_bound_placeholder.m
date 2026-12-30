// Intel macOS. Link AppKit and run with a private display.
#import <AppKit/AppKit.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 180, 24)];
        NSMutableDictionary *model = [NSMutableDictionary dictionary];
        [field bind:NSValueBinding toObject:model withKeyPath:@"name"
            options:@{NSNullPlaceholderBindingOption: @"Untitled"}];
        if (![field.stringValue isEqualToString:@""]) return 1;
        if (![field.placeholderString isEqualToString:@"Untitled"]) return 2;

        // Transmit reuses the previous attributed hint as a new binding option.
        [field unbind:NSValueBinding];
        NSAttributedString *hint = field.placeholderAttributedString;
        if (![hint.string isEqualToString:@"Untitled"]) return 3;
        [model setObject:@"Local" forKey:@"name"];
        [field bind:NSValueBinding toObject:model withKeyPath:@"name"
            options:@{NSNullPlaceholderBindingOption: hint}];
        if (![field.stringValue isEqualToString:@"Local"]) return 4;
        if (![field.placeholderAttributedString.string isEqualToString:@"Untitled"]) return 5;
        [field unbind:NSValueBinding];
    }
    return 0;
}
