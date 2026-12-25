#ifndef PERRY_NATIVE_FRAMEWORKS_H
#define PERRY_NATIVE_FRAMEWORKS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

#include "provider_names.h"

// AppKit and the frameworks under it as Darwin's own kind of library, Mach-O,
// built from the Darwin submodule into this directory of the macOS Swift
// runtime. A 64-bit Mac app uses them in place of the providers of the same
// frameworks; what they need of the machine they reach through the
// TunkiPlatform provider.
#define NATIVE_FRAMEWORKS_DIR "NativeFrameworks/"

// Not on Android, which has no TunkiPlatform provider.
#if defined(__LP64__) && !defined(__ANDROID__)
#define NATIVE_FRAMEWORKS_SUPPORTED 1
#else
#define NATIVE_FRAMEWORKS_SUPPORTED 0
#endif

// PERRY_NATIVE_FRAMEWORKS set to nothing, 0 or off keeps to the providers.
static inline bool native_frameworks_wanted(const char *setting) {
    return !setting || (*setting && strcmp(setting, "0") != 0 && strcmp(setting, "off") != 0);
}

// The framework a system install name is the library of, as the file it would
// be in the runtime: /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit
// is NativeFrameworks/AppKit.framework/AppKit. Cocoa, an umbrella with nothing
// of its own, is AppKit's.
static inline bool native_framework_file_name(const char *install_name, char *out, size_t out_size) {
    static const char system[] = "/System/Library/";
    const char *base = strrchr(install_name, '/');
    if (strncmp(install_name, system, sizeof(system) - 1) != 0 || !base || !base[1])
        return false;
    base++;
    char bundle[256];
    int length = snprintf(bundle, sizeof(bundle), "/%s.framework/", base);
    if (length < 0 || (size_t)length >= sizeof(bundle) || !strstr(install_name, bundle))
        return false;
    if (strcmp(base, "Cocoa") == 0)
        base = "AppKit";
    length = snprintf(out, out_size, NATIVE_FRAMEWORKS_DIR "%s.framework/%s", base, base);
    return length >= 0 && (size_t)length < out_size;
}

// Whether a provider defines classes that the native frameworks define too
// (AppKit's, QuartzCore's, and UIKit's, whose names overlap AppKit's), or is
// built on the provider that does. A process has one copy of a class, so it
// has either these providers or the native frameworks.
static inline bool replaced_by_native_frameworks(const char *short_name) {
    static const char *const names[] = {"AppKit", "UIKit", "QuartzCore", "MapKitAppKit", "MapKit", "Quartz", "SceneKit"};
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++)
        if (strcmp(short_name, names[i]) == 0)
            return true;
    return false;
}

#endif
