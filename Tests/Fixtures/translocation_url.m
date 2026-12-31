// Intel macOS, link Foundation and Security. Perry opens local apps in place.
#import <Foundation/Foundation.h>
#include <stdbool.h>

extern bool SecTranslocateIsTranslocatedURL(CFURLRef url, bool *translocated, CFErrorRef *error);

int main(void) {
    CFURLRef local = (CFURLRef)[NSURL fileURLWithPath:@"/Applications/Sample App.app"];
    CFURLRef web = (CFURLRef)[NSURL URLWithString:@"https://example.invalid/app"];
    CFErrorRef error = 0;
    bool moved = true;
    if (!SecTranslocateIsTranslocatedURL(local, &moved, &error) || moved || error) return 1;
    moved = true;
    if (!SecTranslocateIsTranslocatedURL(local, &moved, 0) || moved) return 2;
    if (SecTranslocateIsTranslocatedURL(local, 0, 0)) return 3;
    if (SecTranslocateIsTranslocatedURL(0, &moved, 0)) return 4;
    if (!web || SecTranslocateIsTranslocatedURL(web, &moved, 0)) return 5;
    return 0;
}
