#include <CoreServices/CoreServices.h>

// Even with no registered applications, callers can enumerate the result.
int main(void) {
    CFURLRef url = CFURLCreateWithString(NULL, CFSTR("file:///tmp/Ring.ufo/"), NULL);
    if (!url) return 1;
    CFArrayRef handlers = LSCopyApplicationURLsForURL(url, kLSRolesAll);
    if (!handlers || CFArrayGetCount(handlers) != 0) return 2;
    CFRelease(handlers);
    handlers = LSCopyApplicationURLsForURL(url, kLSRolesEditor);
    if (!handlers || CFArrayGetCount(handlers) != 0) return 3;
    CFRelease(handlers);
    CFRelease(url);
    return 0;
}
