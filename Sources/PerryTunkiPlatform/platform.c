// TunkiPlatform for the native frameworks (AppKit), which open
// libTunkiPlatform.dylib and look TKPGetInterface up in it: this is the
// library they get, and that function under its Mach-O name. The table it
// returns is plain C, called the same way by Darwin's code and Linux's.

#include <stdint.h>

extern const void *TKPGetInterface(uint32_t version);

__attribute__((visibility("default")))
const void *perry_TKPGetInterface(uint32_t version) __asm__("_TKPGetInterface");

const void *perry_TKPGetInterface(uint32_t version) {
    return TKPGetInterface(version);
}
