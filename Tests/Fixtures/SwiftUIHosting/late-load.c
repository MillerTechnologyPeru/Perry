#include <TargetConditionals.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <string.h>

int main(void) {
#if TARGET_OS_MACCATALYST
    const char *platform = "/platforms/maccatalyst/";
    const char *install_name = "/System/iOSSupport/System/Library/Frameworks/SwiftUI.framework/Versions/A/SwiftUI";
#elif TARGET_OS_OSX
    const char *platform = "/platforms/macos/";
    const char *install_name = "/System/Library/Frameworks/SwiftUI.framework/Versions/A/SwiftUI";
#else
    const char *platform = "/platforms/ios/";
    const char *install_name = "/System/Library/Frameworks/SwiftUI.framework/SwiftUI";
#endif
    uint32_t count = _dyld_image_count();
    void *swiftui = dlopen(install_name, RTLD_NOW);
    if (!swiftui || !dlsym(swiftui, "$s7SwiftUI4TextVMa")) {
        fprintf(stderr, "Could not dynamically load SwiftUI from %s\n", install_name);
        return 1;
    }

    for (uint32_t i = count; i < _dyld_image_count(); i++) {
        const char *path = _dyld_get_image_name(i);
        if (path && strstr(path, platform) && strstr(path, "/SwiftUI.framework/SwiftUI")) {
            printf("Loaded SwiftUI dynamically from %s\n", path);
            return 0;
        }
    }
    fprintf(stderr, "SwiftUI did not load dynamically from %s\n", platform);
    return 1;
}
