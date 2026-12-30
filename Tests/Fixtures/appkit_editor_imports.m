// Intel macOS, link AppKit and Foundation without ARC.
#import <AppKit/AppKit.h>
#import <xpc/xpc.h>

int main(void) {
    @autoreleasepool {
        if (![NSFilterPredicateBinding isEqualToString:@"filterPredicate"] ||
            ![NSPredicateFormatBindingOption isEqualToString:@"NSPredicateFormat"] ||
            ![NSImageHintInterpolation isEqualToString:@"NSImageHintInterpolation"] ||
            ![NSImageNameTouchBarGoBackTemplate isEqualToString:@"NSTouchBarGoBackTemplate"] ||
            ![NSImageNameTouchBarGoForwardTemplate isEqualToString:@"NSTouchBarGoForwardTemplate"]) return 1;

        xpc_object_t dict = xpc_dictionary_create(NULL, NULL, 0);
        unsigned char bytes[] = { 0x41, 0, 0xff };
        xpc_dictionary_set_data(dict, "payload", bytes, sizeof(bytes));
        bytes[0] = 0;
        size_t length = 0;
        const unsigned char *copy = xpc_dictionary_get_data(dict, "payload", &length);
        if (!copy || length != 3 || copy[0] != 0x41 || copy[1] != 0 || copy[2] != 0xff) return 2;
        xpc_dictionary_set_data(dict, "payload", bytes, 1);
        copy = xpc_dictionary_get_data(dict, "payload", &length);
        if (!copy || length != 1 || *copy != 0) return 3;
        xpc_dictionary_set_data(dict, "empty", bytes, 0);
        xpc_dictionary_get_data(dict, "empty", &length);
        if (length != 0 || xpc_dictionary_get_count(dict) != 2) return 4;
        xpc_dictionary_set_string(dict, "payload", "text");
        if (xpc_dictionary_get_data(dict, "payload", &length) ||
            xpc_dictionary_get_data(dict, "absent", &length)) return 5;
        xpc_release(dict);
    }
    return 0;
}
