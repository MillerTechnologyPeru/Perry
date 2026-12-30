// Intel macOS, link CoreText and CoreFoundation.
#include <CoreText/CoreText.h>

int main(void) {
    // Like libass, pass a dictionary with pointer equality and no ownership callbacks.
    CFMutableDictionaryRef attributes = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    CFStringRef family = CFStringCreateWithCString(NULL, "Helvetica", kCFStringEncodingUTF8);
    CFDictionarySetValue(attributes, kCTFontFamilyNameAttribute, family);
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(attributes);
    CFStringRef before = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute);
    if (!before || !CFEqual(before, family)) return 1;
    CFRelease(before);

    CFDictionaryRemoveAllValues(attributes);
    CFRelease(attributes);
    CFRelease(family);
    CFStringRef after = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute);
    CFStringRef expected = CFStringCreateWithCString(NULL, "Helvetica", kCFStringEncodingUTF8);
    if (!after || !CFEqual(after, expected)) return 2;
    CFRelease(expected);
    CFRelease(after);
    CFRelease(descriptor);
    return 0;
}
