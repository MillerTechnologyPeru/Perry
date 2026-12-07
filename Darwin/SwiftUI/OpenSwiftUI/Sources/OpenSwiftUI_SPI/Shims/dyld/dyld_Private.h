//
//  dyld_Private.h
//  OpenSwiftUI_SPI
//
//  dyld's calls for the platform a program runs on and the SDK and minimum
//  OS it was linked for, which Semantics uses to keep older apps' behavior:
//  only their declarations and the numbers they take. A version is
//  0xMMMMmmpp: major, minor and patch.

#ifndef dyld_Private_h
#define dyld_Private_h

#include "OpenSwiftUIBase.h"

#if OPENSWIFTUI_TARGET_OS_DARWIN
#include <mach-o/dyld.h>
#else
// A Mach-O image's header, as mach-o/loader.h lays it out.
struct mach_header {
    uint32_t magic;
    int32_t cputype;
    int32_t cpusubtype;
    uint32_t filetype;
    uint32_t ncmds;
    uint32_t sizeofcmds;
    uint32_t flags;
};
#endif

typedef uint32_t dyld_platform_t;

/// A platform and a version on it.
typedef struct {
    dyld_platform_t platform;
    uint32_t version;
} dyld_build_version_t;

/// The platform numbers of Mach-O's LC_BUILD_VERSION.
typedef OPENSWIFTUI_ENUM(dyld_platform_t, DYLD_PLATFORM) {
    DYLD_PLATFORM_UNKNOWN = 0,
    DYLD_PLATFORM_MACOS = 1,
    DYLD_PLATFORM_IOS = 2,
    DYLD_PLATFORM_TVOS = 3,
    DYLD_PLATFORM_WATCHOS = 4,
    DYLD_PLATFORM_BRIDGEOS = 5,
    DYLD_PLATFORM_MACCATALYST = 6,
    DYLD_PLATFORM_IOSSIMULATOR = 7,
    DYLD_PLATFORM_TVOSSIMULATOR = 8,
    DYLD_PLATFORM_WATCHOSSIMULATOR = 9,
    DYLD_PLATFORM_DRIVERKIT = 10,
    DYLD_PLATFORM_XROS = 11,
    DYLD_PLATFORM_XROS_SIMULATOR = 12
};

/// macOS versions the code and its tests compare against.
typedef OPENSWIFTUI_ENUM(uint32_t, DYLD_MACOSX_VERSION) {
    DYLD_MACOSX_VERSION_14_0 = 0x000E0000,
    DYLD_MACOSX_VERSION_15_0 = 0x000F0000,
    DYLD_MACOSX_VERSION_26_0 = 0x001A0000,
    DYLD_MACOSX_VERSION_26_4 = 0x001A0400,
    DYLD_MACOSX_VERSION_26_5 = 0x001A0500,
};

/// iOS versions the code and its tests compare against.
typedef OPENSWIFTUI_ENUM(uint32_t, DYLD_IOS_VERSION) {
    DYLD_IOS_VERSION_13_0 = 0x000D0000,
    DYLD_IOS_VERSION_14_0 = 0x000E0000,
    DYLD_IOS_VERSION_15_0 = 0x000F0000,
    DYLD_IOS_VERSION_26_0 = 0x001A0000,
    DYLD_IOS_VERSION_26_4 = 0x001A0400,
    DYLD_IOS_VERSION_26_5 = 0x001A0500,
};

/// The platform this process runs as.
OPENSWIFTUI_EXPORT dyld_platform_t dyld_get_active_platform(void);

/// The platform a simulator platform simulates; any other, itself.
OPENSWIFTUI_EXPORT dyld_platform_t dyld_get_base_platform(dyld_platform_t platform);

OPENSWIFTUI_EXPORT bool dyld_is_simulator_platform(dyld_platform_t platform);

/// Whether the image was linked with at least this SDK, or for at least
/// this minimum OS.
OPENSWIFTUI_EXPORT bool dyld_sdk_at_least(const struct mach_header *mh, dyld_build_version_t version);
OPENSWIFTUI_EXPORT bool dyld_minos_at_least(const struct mach_header *mh, dyld_build_version_t version);

/// The same for the main program.
OPENSWIFTUI_EXPORT bool dyld_program_sdk_at_least(dyld_build_version_t version);
OPENSWIFTUI_EXPORT bool dyld_program_minos_at_least(dyld_build_version_t version);

/// The main program's SDK and minimum OS as tokens, their platform, and
/// whether a token is at least a version.
OPENSWIFTUI_EXPORT uint64_t dyld_get_program_sdk_version_token(void);
OPENSWIFTUI_EXPORT uint64_t dyld_get_program_minos_version_token(void);
OPENSWIFTUI_EXPORT dyld_platform_t dyld_version_token_get_platform(uint64_t token);
OPENSWIFTUI_EXPORT bool dyld_version_token_at_least(uint64_t token, dyld_build_version_t version);

#endif /* dyld_Private_h */
