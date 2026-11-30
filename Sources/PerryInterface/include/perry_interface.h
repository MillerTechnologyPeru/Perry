#ifndef PERRY_INTERFACE_H
#define PERRY_INTERFACE_H

// Interface between the Perry loader and the Linux provider libraries that
// stand in for Darwin libraries (libPerrySystem.so and friends).

#include <stdbool.h>
#include <stdint.h>

#define PERRY_STARTUP_INFO_VERSION 4

typedef struct perry_startup_info {
    uint32_t version;
    int argc;
    char **argv;
    char **envp;
    const char *progname;
    const char *executable_path;
    const char *bundle_path;        // NULL when not launched from a bundle
    const void *main_header;        // mach header of the main executable

    // Version 2.
    // Looks up a symbol by its Mach-O name ("__Block_copy") in the provider
    // standing in for `install_name`, loading it if needed, or in the Mach-O
    // image with that install name. A NULL install name searches as
    // dlsym(RTLD_DEFAULT) does: the program's images in load order, then the
    // providers loaded. NULL if missing.
    void *(*lookup_symbol)(const char *install_name, const char *name);

    // Version 3.
    // Loads a Mach-O library the program opens while it runs (dlopen,
    // -[NSBundle load]): maps it and what it links that isn't loaded yet,
    // binds them and runs their initializers, as for the program's own
    // libraries at startup. True if the library is loaded, now or already;
    // false if `path` isn't a Mach-O library.
    bool (*load_library)(const char *path);

    // Looks a symbol up as dlsym(RTLD_NEXT) does for code at `caller`: in
    // the Mach-O images loaded after the one `caller` is in, then in the
    // providers. NULL if missing.
    void *(*lookup_symbol_after)(const void *caller, const char *name);

    // Version 4.
    // The main executable's platform (PLATFORM_MACOS 1, PLATFORM_IOS 2,
    // PLATFORM_MACCATALYST 6…), from its LC_BUILD_VERSION, else its
    // LC_VERSION_MIN_MACOSX or LC_VERSION_MIN_IPHONEOS; 0 when it names
    // none. Then the least system it runs on and the SDK it was built with,
    // xxxx.yy.zz in nibbles, as the load command has them (an old linker's
    // SDK is 0).
    uint32_t main_platform;
    uint32_t main_minos;
    uint32_t main_sdk;
} perry_startup_info;

// Providers may export this function. The loader calls it after mapping and
// binding every image, before any Mach-O initializer runs.
typedef void (*perry_provider_startup_fn)(const perry_startup_info *info);
#define PERRY_PROVIDER_STARTUP_SYMBOL "perry_provider_startup"

typedef struct perry_image_info {
    const void *header;             // mach_header_64 in memory
    intptr_t slide;                 // added to the image's unslid vmaddrs
    const char *path;
} perry_image_info;

// Providers may export this function. The loader calls it for each Mach-O
// image after its dependencies are initialized and just before its own
// initializers run: where dyld notifies the Objective-C runtime, which
// registers the image's classes and calls +load here.
typedef void (*perry_provider_image_fn)(const perry_image_info *image);
#define PERRY_PROVIDER_IMAGE_INIT_SYMBOL "perry_provider_image_init"

// Providers may export this function. The loader calls it for every Mach-O
// image as soon as the images of a load are mapped and bound, before any
// image's initializers run or any provider's image_init hook is called:
// where dyld has its list of images complete, which code running as a
// class loads (+load) reads with _dyld_image_count. A provider that starts
// later is called for the images already announced.
#define PERRY_PROVIDER_IMAGE_MAP_SYMBOL "perry_provider_image_map"

// Providers may export this function. The loader calls it, while binding,
// for a symbol (by Mach-O name, "_NSCocoaErrorDomain") the provider does not
// define as an ELF symbol; it returns the symbol's address, or NULL. Lets a
// provider define data symbols, such as exported constants, at run time.
// Called before perry_provider_startup.
typedef void *(*perry_provider_symbol_fn)(const char *name);
#define PERRY_PROVIDER_SYMBOL_SYMBOL "perry_provider_symbol"

// Prints `title`, then the calling thread's frames by their frame
// pointers, each as the file it is mapped from and the offset in it (for
// atos -l 0 on a Mach-O dylib, -l 0x100000000 on an app), on standard
// error. For tracing who calls a function.
void perry_print_frames(const char *title);

#endif
