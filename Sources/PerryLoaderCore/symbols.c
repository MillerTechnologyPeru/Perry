// Symbol resolution across Mach-O images and Linux providers.

#define _GNU_SOURCE
#include "image.h"
#include "perry_cache.h"
#include "leb128.h"
#include "log.h"
#include "perry_interface.h"

#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <link.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

// MARK: - Hash table

typedef struct hash_entry {
    struct hash_entry *next;
    const void *key_ptr;        // for pointer keys
    char *key;                  // for string keys
    void *value;
} hash_entry;

#define HASH_BUCKETS 4096

typedef struct hash_table {
    hash_entry *buckets[HASH_BUCKETS];
} hash_table;

static uint32_t hash_string(const char *s) {
    uint32_t h = 2166136261u;
    while (*s)
        h = (h ^ (uint8_t)*s++) * 16777619u;
    return h;
}

static void **hash_lookup_string(hash_table *table, const char *key, bool insert) {
    uint32_t bucket = hash_string(key) % HASH_BUCKETS;
    for (hash_entry *e = table->buckets[bucket]; e; e = e->next)
        if (strcmp(e->key, key) == 0)
            return &e->value;
    if (!insert)
        return NULL;
    hash_entry *e = calloc(1, sizeof(*e));
    e->key = strdup(key);
    e->next = table->buckets[bucket];
    table->buckets[bucket] = e;
    return &e->value;
}

static void **hash_lookup_pointer(hash_table *table, const void *key, bool insert) {
    uint32_t bucket = (uint32_t)(((uintptr_t)key >> 3) * 2654435761u) % HASH_BUCKETS;
    for (hash_entry *e = table->buckets[bucket]; e; e = e->next)
        if (e->key_ptr == key)
            return &e->value;
    if (!insert)
        return NULL;
    hash_entry *e = calloc(1, sizeof(*e));
    e->key_ptr = key;
    e->next = table->buckets[bucket];
    table->buckets[bucket] = e;
    return &e->value;
}

// MARK: - Export trie

// Returns the terminal info for `name`, or NULL if it is not exported.
static const uint8_t *trie_find(const uint8_t *start, uint32_t size, const char *name, const uint8_t **terminal_end) {
    const uint8_t *end = start + size;
    const uint8_t *p = start;
    for (int depth = 0; p < end && depth < 512; depth++) {
        uint64_t terminal_size = perry_read_uleb(&p, end);
        // A name that ends where a longer one goes on can have its terminal
        // a node further, behind an empty edge, as newer linkers write
        // ("_XalGetSandbox" beside "_XalGetSandboxSize"): with no terminal
        // here, the children are searched for one.
        if (*name == 0 && terminal_size != 0) {
            *terminal_end = p + terminal_size;
            return p;
        }
        const uint8_t *children = p + terminal_size;
        if (children >= end)
            return NULL;
        uint8_t child_count = *children++;
        const uint8_t *next = NULL;
        for (uint8_t i = 0; i < child_count && children < end; i++) {
            const char *edge = (const char *)children;
            size_t len = strnlen(edge, (size_t)(end - children));
            children += len + 1;
            uint64_t offset = perry_read_uleb(&children, end);
            if (strncmp(name, edge, len) == 0) {
                name += len;
                next = start + offset;
                break;
            }
        }
        if (!next)
            return NULL;
        p = next;
    }
    return NULL;
}

static bool provider_lookup(perry_loader *loader, perry_provider *provider, const char *name, perry_symbol *out);

#ifdef __ANDROID__
struct provider_find {
    const char *path;
    void *base;
};

// The loaded library whose name is the path given to dlopen, or ends in that path's file name.
static int find_provider_base(struct dl_phdr_info *info, size_t size, void *opaque) {
    struct provider_find *find = opaque;
    (void)size;
    if (!info->dlpi_name || !*info->dlpi_name)
        return 0;
    const char *file = strrchr(find->path, '/');
    file = file ? file + 1 : find->path;
    size_t length = strlen(info->dlpi_name), file_length = strlen(file);
    if (strcmp(info->dlpi_name, find->path) != 0 &&
        !(length > file_length && info->dlpi_name[length - file_length - 1] == '/' &&
          strcmp(info->dlpi_name + length - file_length, file) == 0))
        return 0;
    find->base = (void *)info->dlpi_addr;
    return 1;
}
#endif
bool perry_address_is_unresolved_stub(const void *address);

// swift_getWitnessTable for a conformance to a protocol of a framework Perry
// lacks, whose descriptor an import left bound to a stub: libswiftCore reads
// the descriptor and fails. There is no witness table for it, so the callers
// (AppIntents' shortcut providers, whose methods are stubs too) get none.
static void *(*real_get_witness_table)(const void *, const void *, const void *);

static void *perry_get_witness_table(const void *conformance, const void *type, const void *arguments) {
    // The first field is the protocol's relative pointer, indirect when its
    // low bit is set.
    uintptr_t target = (uintptr_t)conformance + (intptr_t)*(const int32_t *)conformance;
    const void *protocol = (target & 1) ? *(const void *const *)(target & ~(uintptr_t)1) : (const void *)target;
    if (!protocol || perry_address_is_unresolved_stub(protocol))
        return NULL;
    return real_get_witness_table(conformance, type, arguments);
}

// swift_getTypeByMangledNameInContext; with PERRY_SWIFT_TYPE_TRACE set, a name
// that does not resolve is written out, with its bytes and its context, to find
// what a Swift library asks for that is not there.
static const void *(*real_get_type_by_mangled_name)(const char *, size_t, const void *, const void *const *);

static const void *perry_get_type_by_mangled_name(const char *name, size_t length, const void *context, const void *const *arguments) {
    const void *type = real_get_type_by_mangled_name(name, length, context, arguments);
    // A closure of Swift 6's @isolated(any) async () -> () is named by a compiler in the
    // implementation function form the runtime cannot make a type of ("IeAgH_"), though
    // it has metadata, under the name it has as a function type.
    if (!type && length == 6 && memcmp(name, "IeAgH_", 6) == 0)
        type = real_get_type_by_mangled_name("yyYaYAc", 7, context, arguments);
    if (!type && getenv("PERRY_SWIFT_TYPE_TRACE")) {
        char line[1024];
        int used = snprintf(line, sizeof(line), "perry: swift type not found: length %zu context %p args %p bytes", length, context, (const void *)arguments);
        for (size_t i = 0; i < length && i < 48 && used < (int)sizeof(line) - 6; i++)
            used += snprintf(line + used, sizeof(line) - used, " %02x", (unsigned char)name[i]);
        snprintf(line + used, sizeof(line) - used, "\n");
        fputs(line, stderr);
    }
    return type;
}

static bool lookup_in_dependency(perry_loader *loader, perry_dependency *dep, const char *name,
                                 perry_symbol *out, int depth) {
    if (dep->image) {
        if (strcmp(name, "_swift_getTypeByMangledNameInContext") == 0 && dep->image->install_name && strstr(dep->image->install_name, "libswiftCore.dylib")) {
            if (!perry_exports_lookup(loader, dep->image, name, out, depth + 1))
                return false;
            if (!real_get_type_by_mangled_name)
                real_get_type_by_mangled_name = out->address;
            out->address = (void *)perry_get_type_by_mangled_name;
            return true;
        }
        if (strcmp(name, "_swift_getWitnessTable") == 0 && dep->image->install_name &&
            strstr(dep->image->install_name, "libswiftCore.dylib")) {
            if (!perry_exports_lookup(loader, dep->image, name, out, depth + 1))
                return false;
            if (!real_get_witness_table)
                real_get_witness_table = out->address;
            out->address = (void *)perry_get_witness_table;
            return true;
        }
        // CGFloat has been in CoreFoundation since iOS 18. The CoreGraphics
        // overlay here is Xcode's back-deployment copy, which defines a type
        // of its own, one Foundation's bridging conformance (for
        // CoreFoundation's) does not fit: a cast of an NSNumber to the
        // CGFloat of a library built for iOS before 16 fails. Such a library
        // gets CoreFoundation's, as it would on a system that has moved it.
        static const char cgfloat[] = "_$s12CoreGraphics7CGFloatV";
        if (strncmp(name, cgfloat, sizeof(cgfloat) - 1) == 0 && dep->image->install_name &&
            strstr(dep->image->install_name, "libswiftCoreGraphics.dylib")) {
            for (perry_image *each = loader->images; each; each = each->next) {
                if (each != dep->image && each->install_name && strstr(each->install_name, "libswiftCoreFoundation.dylib") &&
                    perry_exports_lookup(loader, each, name, out, depth + 1))
                    return true;
            }
        }
        if (perry_exports_lookup(loader, dep->image, name, out, depth + 1))
            return true;
        // A Swift overlay's API newer than the overlay, which Perry adds.
        if (dep->swift_additions && strncmp(name, "_$s", 3) == 0 &&
            perry_exports_lookup(loader, dep->swift_additions, name, out, depth + 1))
            return true;
        // The other way round: a runtime whose CoreFoundation overlay
        // predates the move (Swift 5.0's, an x86_64 Mac app's) has CGFloat
        // in its CoreGraphics overlay alone, where a program built since
        // does not look.
        if (strncmp(name, cgfloat, sizeof(cgfloat) - 1) == 0 && dep->image->install_name &&
            strstr(dep->image->install_name, "libswiftCoreFoundation.dylib")) {
            for (perry_image *each = loader->images; each; each = each->next) {
                if (each != dep->image && each->install_name && strstr(each->install_name, "libswiftCoreGraphics.dylib") &&
                    perry_exports_lookup(loader, each, name, out, depth + 1))
                    return true;
            }
        }
        // A framework with Swift code (StoreKit's) may have a provider too,
        // for its Objective-C classes and constants (SKErrorDomain).
        return dep->provider && provider_lookup(loader, dep->provider, name, out);
    }
    if (dep->provider && provider_lookup(loader, dep->provider, name, out))
        return true;
    // Swift symbols of a framework whose Swift code the provider lacks.
    if (strncmp(name, "_$s", 3) == 0) {
        if (dep->swift_overlay && perry_exports_lookup(loader, dep->swift_overlay, name, out, depth + 1))
            return true;
        if (dep->swift_additions && perry_exports_lookup(loader, dep->swift_additions, name, out, depth + 1))
            return true;
    }
    return false;
}

// Images linked before export tries list their exports in the symbol table,
// sorted by name by Apple's linker; others' (RAD's Bink) are in any order,
// and are looked through.
static bool symbol_table_found(perry_image *image, const nlist_t *symbol, perry_symbol *out) {
    out->found = true;
    out->weak_def = symbol->n_desc & N_WEAK_DEF;
    out->address = (symbol->n_type & N_TYPE) == N_ABS
        ? (void *)(uintptr_t)symbol->n_value
        : perry_image_vmaddr(image, symbol->n_value);
    return true;
}

static bool symbol_table_lookup(perry_image *image, const char *name, perry_symbol *out) {
    const struct symtab_command *st = image->symtab;
    const struct dysymtab_command *dst = image->dysymtab;
    const nlist_t *symbols = perry_image_fileoff(image, st->symoff);
    const char *strings = perry_image_fileoff(image, st->stroff);
    if (dst->iextdefsym + dst->nextdefsym > st->nsyms)
        return false;
    const nlist_t *low = symbols + dst->iextdefsym;
    size_t count = dst->nextdefsym;
    if (image->exports_sorted == 0) {
        image->exports_sorted = 1;
        for (size_t i = 1; i < count; i++)
            if (strcmp(strings + low[i - 1].n_strx, strings + low[i].n_strx) > 0) {
                image->exports_sorted = -1;
                break;
            }
    }
    if (image->exports_sorted < 0) {
        for (size_t i = 0; i < count; i++)
            if (strcmp(name, strings + low[i].n_strx) == 0)
                return symbol_table_found(image, &low[i], out);
        return false;
    }
    while (count) {
        const nlist_t *middle = low + count / 2;
        int order = strcmp(name, strings + middle->n_strx);
        if (order == 0)
            return symbol_table_found(image, middle, out);
        if (order > 0) {
            low = middle + 1;
            count -= count / 2 + 1;
        } else {
            count /= 2;
        }
    }
    return false;
}

bool perry_exports_lookup(perry_loader *loader, perry_image *image, const char *name, perry_symbol *out, int depth) {
    if (depth > 32)
        return false;
    if (image->exports_trie) {
        const uint8_t *end;
        const uint8_t *p = trie_find(image->exports_trie, image->exports_trie_size, name, &end);
        if (p) {
            uint64_t flags = perry_read_uleb(&p, end);
            if (flags & EXPORT_SYMBOL_FLAGS_REEXPORT) {
                uint64_t ordinal = perry_read_uleb(&p, end);
                const char *imported = (const char *)p;
                if (!*imported)
                    imported = name;
                if (ordinal == 0 || ordinal > image->dep_count)
                    return false;
                return lookup_in_dependency(loader, &image->deps[ordinal - 1], imported, out, depth);
            }
            uint64_t address = perry_read_uleb(&p, end);
            out->found = true;
            out->weak_def = flags & EXPORT_SYMBOL_FLAGS_WEAK_DEFINITION;
            switch (flags & EXPORT_SYMBOL_FLAGS_KIND_MASK) {
            case EXPORT_SYMBOL_FLAGS_KIND_ABSOLUTE:
                out->address = (void *)(uintptr_t)address;
                break;
            default:
                out->address = image->base + address;
                break;
            }
            if (flags & EXPORT_SYMBOL_FLAGS_STUB_AND_RESOLVER) {
                uint64_t resolver = perry_read_uleb(&p, end);
                void *(*fn)(void) = (void *(*)(void))(void *)(image->base + resolver);
                out->address = fn();
            }
            return true;
        }
    }
#if defined(__LP64__)
    // x86_64 images from before Mac OS X 10.6, which have no dyld info.
    bool listed = !image->dyld_info && !image->chained_fixups;
#else
    bool listed = true;
#endif
    if (listed && !image->exports_trie && image->symtab && image->dysymtab && symbol_table_lookup(image, name, out))
        return true;
    // Symbols of re-exported libraries are visible through this image.
    for (uint32_t i = 0; i < image->dep_count; i++)
        if (image->deps[i].reexport && lookup_in_dependency(loader, &image->deps[i], name, out, depth))
            return true;
    return false;
}

// MARK: - Providers

#define LIBDISPATCH "/usr/lib/system/libdispatch.dylib"
#define LIBOBJC "/usr/lib/libobjc.A.dylib"
#define LIBM "/usr/lib/libm.dylib"
#define CFNETWORK "/System/Library/Frameworks/CFNetwork.framework/CFNetwork"
#define SYSTEMCONFIGURATION "/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration"
#define QUARTZCORE "/System/Library/Frameworks/QuartzCore.framework/QuartzCore"
#define MAPKIT "/System/Library/Frameworks/MapKit.framework/MapKit"
#define COREFOUNDATION "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
#define FOUNDATION "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"
#define APPKIT "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit"
#define CORESERVICES "/System/Library/Frameworks/CoreServices.framework/CoreServices"
#define APPLICATIONSERVICES "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
#define CARBON "/System/Library/Frameworks/Carbon.framework/Versions/A/Carbon"
// Carbon's own provider, for 64-bit programs, where Carbon's install name is
// AppKit's.
#define CARBON_PROVIDER "libPerryCarbon.so"
#define QUICKTIME "/System/Library/Frameworks/QuickTime.framework/Versions/A/QuickTime"
#define METALKIT "/System/Library/Frameworks/MetalKit.framework/MetalKit"

// Libraries a provider needs loaded with it, as Darwin's link: libdispatch's
// objects are Objective-C objects, Foundation's run loop drains the main
// queue, CoreGraphics' objects are CoreFoundation's (Foundation's provider),
// and UIKit's views are backed by QuartzCore's layers. Loading them while
// binding gives them their startup too.
static const struct {
    const char *short_name;
    const char *install_name;
} provider_links[] = {
    {"dispatch", LIBOBJC},
    {"Foundation", LIBDISPATCH},
    {"CoreGraphics", COREFOUNDATION},
    {"UIKit", QUARTZCORE},
    {"MapKitAppKit", MAPKIT},
    {"Quartz", APPKIT},
};

// Re-exports a provider has for the install name it was found under, where
// it shares its library with others. ApplicationServices is CoreGraphics'
// here, and Core Text, one of its subframeworks, AppKit's: Mac apps bind
// CTFont and CTLine to ApplicationServices. Carbon re-exports AppKit's
// provider (its Carbon events and text input sources for Cocoa apps),
// CoreServices and ApplicationServices, as Darwin's umbrella does the last
// two: a Carbon app binds CoreFoundation's and the File Manager's functions
// to Carbon, and programs linked against older SDKs QuickTime's image
// compression. The other way round, the File Manager's parameter-block
// calls (CarbonCore's) and QuickDraw's are the Carbon provider's here, which
// older programs bind to CoreServices and ApplicationServices. A 64-bit
// program has CarbonCore's too, the Resource Manager and the File Manager's
// forks, though Carbon's install name is AppKit's provider for it. Cocoa, which
// is AppKit's provider, re-exports Foundation's, as Darwin's umbrella does:
// a framework that links only Cocoa, as Sparkle does, binds NSLog and
// CoreFoundation's functions and constant strings' class to Cocoa. A Mac
// app's MetalKit is AppKit's for its view, an NSView, and re-exports iOS
// apps' MetalKit, UIKit's, for its texture loader, meshes and constants.
static void reexport_for_install_name(perry_provider *provider, const char *install_name) {
    // Mac apps' umbrellas, on every Mac architecture: Apple silicon's too.
#if defined(__i386__) || defined(__x86_64__) || defined(__powerpc__) || defined(__aarch64__)
    bool application_services = strstr(install_name, "/ApplicationServices.framework/") != NULL;
    bool core_services = strstr(install_name, "/CoreServices.framework/") != NULL;
    bool carbon = strstr(install_name, "/Carbon.framework/") != NULL;
    bool cocoa = strstr(install_name, "/Cocoa.framework/") != NULL;
    bool appkit = strstr(install_name, "/AppKit.framework/") != NULL;
    bool metalkit = strstr(install_name, "/MetalKit.framework/Versions/") != NULL;
    size_t count = sizeof(provider->reexports) / sizeof(provider->reexports[0]);
    // Another install name of the library, which copied this one's, has
    // only the library's own.
    for (size_t i = 0; i < count; i++)
        if (provider->reexports[i] && (strcmp(provider->reexports[i], APPKIT) == 0 ||
                                       strcmp(provider->reexports[i], CORESERVICES) == 0 ||
                                       strcmp(provider->reexports[i], APPLICATIONSERVICES) == 0 ||
                                       strcmp(provider->reexports[i], CARBON) == 0 ||
                                       strcmp(provider->reexports[i], CARBON_PROVIDER) == 0 ||
                                       strcmp(provider->reexports[i], QUICKTIME) == 0 ||
                                       strcmp(provider->reexports[i], FOUNDATION) == 0 ||
                                       strcmp(provider->reexports[i], METALKIT) == 0))
            provider->reexports[i] = NULL;
    const char *added[4] = {NULL, NULL, NULL, NULL};
    if (application_services) {
        added[0] = APPKIT;
        added[1] = CARBON;
    }
    if (core_services) {
        added[0] = CARBON;
#if defined(__LP64__)
        added[1] = CARBON_PROVIDER;
#endif
    }
    // Tiger-era AppKit clients also bind File Manager symbols here, and
    // Jaguar-era ones Carbon's (InitCursor, BlockMoveData,
    // GetProcessInformation), as Tony Hawk's Pro Skater 4 does.
    if (appkit) {
        added[0] = CORESERVICES;
        added[1] = CARBON;
    }
    if (cocoa) {
        added[0] = FOUNDATION;
        added[1] = APPLICATIONSERVICES;
    }
    if (carbon) {
        added[0] = APPKIT;
        added[1] = CORESERVICES;
        added[2] = APPLICATIONSERVICES;
        added[3] = QUICKTIME;
    }
    if (metalkit) added[0] = METALKIT;
    for (size_t a = 0; a < 4; a++)
        for (size_t i = 0; added[a] && i < count; i++)
            if (!provider->reexports[i]) {
                provider->reexports[i] = added[a];
                break;
            }
#else
    (void)provider;
    (void)install_name;
#endif
}

// Sets up a provider just found under `short_name`: its re-exports and the
// libraries it needs.
static void link_provider(perry_loader *loader, perry_provider *provider, const char *short_name) {
    // libSystem re-exports libdispatch, and Foundation CFNetwork's URL
    // loading classes, each found the first time the library lacks a
    // symbol, so programs that never use them never load them. Programs
    // linked against older SDKs bind NSObject to CoreFoundation, which
    // re-exported libobjc's root classes.
    // Not in native mode: 10.5 has no libdispatch, and Perry's would bring
    // Perry's libobjc into a process that has Apple's.
    if (strcmp(short_name, "System") == 0 && !loader->native)
        provider->reexports[0] = LIBDISPATCH;
    if (strcmp(short_name, "Foundation") == 0) {
        provider->reexports[0] = CFNETWORK;
        provider->reexports[1] = LIBOBJC;
    }
    // CoreServices re-exports CFNetwork, which is one of its subframeworks:
    // programs linked against older SDKs bind CFHTTPMessage, CFReadStream
    // for HTTP and CFNetService to CoreServices. CFNetwork's socket streams'
    // SSL settings keys are Foundation's here, with its streams.
    if (strcmp(short_name, "UniformTypeIdentifiers") == 0) {
        provider->reexports[0] = CFNETWORK;
        provider->reexports[1] = COREFOUNDATION;
        // Its File Manager and Launch Services code binds log2, modff and
        // nan to CoreServices, which re-exports the math library.
        provider->reexports[2] = LIBM;
    }
    // IOKit re-exports SystemConfiguration's dynamic store, which its power
    // source notifications are made with.
    if (strcmp(short_name, "IOKit") == 0)
        provider->reexports[0] = SYSTEMCONFIGURATION;
    // A Mac app's MapKit has its views from AppKit's MapKit provider and the
    // rest from iOS apps' MapKit provider.
    if (strcmp(short_name, "MapKitAppKit") == 0)
        provider->reexports[0] = MAPKIT;
    for (size_t i = 0; i < sizeof(provider_links) / sizeof(provider_links[0]); i++)
        if (strcmp(provider_links[i].short_name, short_name) == 0)
            perry_find_provider(loader, provider_links[i].install_name);
}

// Maps an install name to the provider's short name, following the
// libPerry<Name>.so convention:
//   /usr/lib/libSystem.B.dylib                           -> System
//   /usr/lib/system/libsystem_c.dylib                    -> System
//   /usr/lib/libbsm.0.dylib                              -> System
//   /usr/lib/libc++.1.dylib, /usr/lib/libc++abi.dylib     -> CXX
//   /usr/lib/libstdc++.6.dylib                           -> StdCXX
//   /System/Library/Frameworks/UIKit.framework/UIKit     -> UIKit
//   …/CoreFoundation.framework/CoreFoundation             -> Foundation
//   /usr/lib/system/libdispatch.dylib                    -> dispatch
//   …/MobileCoreServices.framework/MobileCoreServices     -> UniformTypeIdentifiers
//   …/DiskArbitration.framework/DiskArbitration         -> UniformTypeIdentifiers
//   …/ForceFeedback.framework/ForceFeedback             -> IOKit
//   /System/Library/Frameworks/ImageIO.framework/ImageIO  -> CoreGraphics
//   …/QuartzCore.framework/QuartzCore                     -> QuartzCore
//   …/CoreImage.framework/CoreImage                       -> QuartzCore
//   …/QuickLookUI.framework/QuickLookUI                   -> Quartz
//   …/Metal.framework/Metal                               -> Metal, else QuartzCore
//   …/Network.framework/Network, /usr/lib/libnetwork.dylib -> Network
//   …/OpenGLES.framework/OpenGLES, …/GLKit.framework/GLKit -> UIKit
//   …/MetalKit.framework/MetalKit                       -> UIKit
//   …/SceneKit.framework, …/SpriteKit.framework, …/GameplayKit.framework -> SceneKit
//   /usr/lib/libAccessibility.dylib, …/Accessibility.framework/Accessibility -> UIKit
//   …/Social.framework, …/SafariServices.framework, …/CoreText.framework  -> UIKit
//   …/AVKit.framework                                    -> UIKit
//   …/AppTrackingTransparency.framework, …/AdSupport.framework -> UIKit
//   …/Carbon.framework, …/HIToolbox.framework             -> Carbon (32-bit), AppKit (64-bit)
//   libPerryCarbon.so, which CoreServices re-exports     -> Carbon
//   …/Cocoa.framework                                     -> AppKit (not on armv7)
//   …/WebKit.framework/Versions/A/WebKit (a Mac app's)     -> AppKit (not on armv7)
//   …/AVKit.framework/Versions/A/AVKit (a Mac app's)       -> AppKit (not on armv7)
//   …/MetalKit.framework/Versions/A/MetalKit (a Mac app's) -> AppKit, re-exporting UIKit's (not on armv7)
static bool provider_short_name(const char *install_name, char *out, size_t out_size) {
    if (strcmp(install_name, LIBDISPATCH) == 0) {
        snprintf(out, out_size, "dispatch");
        return true;
    }
    if (strcmp(install_name, CARBON_PROVIDER) == 0) {
        snprintf(out, out_size, "Carbon");
        return true;
    }
    if (strncmp(install_name, "/usr/lib/system/", 16) == 0) {
        snprintf(out, out_size, "System");
        return true;
    }
    if (strstr(install_name, "/UIKitMacHelper.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    if (strstr(install_name, "/CrashReporterSupport.framework/") ||
        strstr(install_name, "/SoftLinking.framework/") ||
        strcmp(install_name, "/usr/lib/libMobileGestalt.dylib") == 0) {
        snprintf(out, out_size, "System");
        return true;
    }
    // Darwin splits classes such as NSArray between CoreFoundation and
    // Foundation; one provider keeps a single copy of each.
    if (strstr(install_name, "/CoreFoundation.framework/")) {
        snprintf(out, out_size, "Foundation");
        return true;
    }
    if (strstr(install_name, "/ApplePushService.framework/")) {
        snprintf(out, out_size, "PushKit");
        return true;
    }
    // The compiler's runtime, whose arithmetic helpers armv6 code calls, is
    // libSystem's provider's. So is the math library, which programs built
    // for Mac OS X 10.3 and earlier link as libmx, apart from libSystem.
    if (strncmp(install_name, "/usr/lib/libgcc_s.", 18) == 0 || strncmp(install_name, "/usr/lib/libmx.", 15) == 0 ||
        strncmp(install_name, "/usr/lib/libm.", 14) == 0) {
        snprintf(out, out_size, "System");
        return true;
    }
// A Mac app's ApplicationServices, on every Mac architecture.
#if defined(__i386__) || defined(__x86_64__) || defined(__powerpc__) || defined(__aarch64__)
    if (strstr(install_name, "/ApplicationServices.framework/")) {
        snprintf(out, out_size, "CoreGraphics");
        return true;
    }
#endif
    // CoreAudio has the types AudioToolbox's functions take.
    if (strstr(install_name, "/CoreAudio.framework/") || strstr(install_name, "/AudioUnit.framework/")) {
        snprintf(out, out_size, "AudioToolbox");
        return true;
    }
    // libbsm's audit token functions, which read the credentials XPC messages
    // carry, are with XPC in libSystem's provider.
    if (strcmp(install_name, "/usr/lib/libbsm.0.dylib") == 0) {
        snprintf(out, out_size, "System");
        return true;
    }
    // libauto, the garbage collector of Mac OS X 10.5 to 10.7, has no
    // collector here: libobjc's provider answers its functions.
    if (strcmp(install_name, "/usr/lib/libauto.dylib") == 0) {
        snprintf(out, out_size, "objc");
        return true;
    }
    // libc++ and libc++abi are one provider.
    if (strncmp(install_name, "/usr/lib/libc++", 15) == 0) {
        snprintf(out, out_size, "CXX");
        return true;
    }
    // GNU's libstdc++, which apps built before libc++ link.
    if (strncmp(install_name, "/usr/lib/libstdc++", 18) == 0) {
        snprintf(out, out_size, "StdCXX");
        return true;
    }
    // MobileCoreServices' (and macOS CoreServices') UTType functions live
    // with UTType.
    if (strstr(install_name, "/MobileCoreServices.framework/") || strstr(install_name, "/CoreServices.framework/")) {
        snprintf(out, out_size, "UniformTypeIdentifiers");
        return true;
    }
    // ForceFeedback's devices are IOKit's HID services, and none here has
    // force feedback: its functions are IOKit's provider's.
    if (strstr(install_name, "/ForceFeedback.framework/")) {
        snprintf(out, out_size, "IOKit");
        return true;
    }
    // ServiceManagement's launchd jobs run beside Launch Services' other
    // things in CoreServices' provider.
    if (strstr(install_name, "/ServiceManagement.framework/")) {
        snprintf(out, out_size, "UniformTypeIdentifiers");
        return true;
    }
    // PackageKit, the installer's private framework, which Mac apps read
    // packages and receipts with, is beside them.
    if (strstr(install_name, "/PackageKit.framework/")) {
        snprintf(out, out_size, "UniformTypeIdentifiers");
        return true;
    }
    // DiskArbitration's disks are the volumes CoreServices' File Manager
    // describes (FSGetVolumeInfo), so it is beside it.
    if (strstr(install_name, "/DiskArbitration.framework/")) {
        snprintf(out, out_size, "UniformTypeIdentifiers");
        return true;
    }
    // Accelerate also provides the standalone vecLib from older macOS.
    if (strstr(install_name, "/Accelerate.framework/") || strstr(install_name, "/vecLib.framework/")) {
        snprintf(out, out_size, "Accelerate");
        return true;
    }
#if !defined(__arm__)
    // A Mac app's WebKit (a versioned framework) is AppKit's: its web views
    // are NSViews. So is its Core Text, whose fonts are NSFonts, its
    // MetalKit, whose view is an NSView (AppKit's provider re-exports
    // UIKit's for the rest of MetalKit: reexport_for_install_name), and its
    // AVKit, whose route picker is an NSView. A Mac Catalyst image's are
    // iOS apps' frameworks. The armv7 loader runs only iOS apps and has no
    // AppKit.
    if (strstr(install_name, "/WebKit.framework/Versions/") || strstr(install_name, "/CoreText.framework/Versions/") ||
        strstr(install_name, "/MetalKit.framework/Versions/") || strstr(install_name, "/AVKit.framework/Versions/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    if (strstr(install_name, "/IconServices.framework/") || strstr(install_name, "/IconFoundation.framework/") ||
        strstr(install_name, "/IntlPreferences.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    // SecurityInterface's certificate panels are AppKit panels.
    if (strstr(install_name, "/SecurityInterface.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    // A Mac app's MapKit (a versioned framework) has map views that are
    // NSViews; its provider re-exports iOS apps' for the rest.
    if (strstr(install_name, "/MapKit.framework/Versions/")) {
        snprintf(out, out_size, "MapKitAppKit");
        return true;
    }
    // A Mac app's AuthenticationServices has no provider: it's UIKit's,
    // whose classes AppKit's would collide with (NSTextContainer), so a Mac
    // app finds it missing, as one that links it weakly can. TurboTax links
    // it for web sign-in.
    if (strstr(install_name, "/AuthenticationServices.framework/Versions/"))
        return false;
#endif
    // Quick Look's panel moved from Quartz to QuickLookUI, whose
    // classes are the same provider's.
    if (strstr(install_name, "/QuickLookUI.framework/") || strstr(install_name, "/PDFKit.framework/")) {
        snprintf(out, out_size, "Quartz");
        return true;
    }
    // The private vmutils' process list is Foundation's; OSAKit's and
    // AppleScriptKit's classes are AppKit's. Xcode 2.5 and its plug-ins
    // link all three.
    if (strstr(install_name, "/vmutils.framework/")) {
        snprintf(out, out_size, "Foundation");
        return true;
    }
    if (strstr(install_name, "/OSAKit.framework/") || strstr(install_name, "/AppleScriptKit.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    // Core Image is QuartzCore's, for Mac and iOS apps alike: Mac OS X kept
    // its classes in QuartzCore until 10.11.
    if (strstr(install_name, "/CoreImage.framework/")) {
        snprintf(out, out_size, "QuartzCore");
        return true;
    }
    // SceneKit, SpriteKit and GameplayKit are one provider, an iOS app's
    // and a Mac app's alike: SceneKit draws SpriteKit's scenes, and
    // GameplayKit's components hold their nodes.
    if (strstr(install_name, "/SceneKit.framework/") || strstr(install_name, "/SpriteKit.framework/") ||
        strstr(install_name, "/GameplayKit.framework/")) {
        snprintf(out, out_size, "SceneKit");
        return true;
    }
    // UIKit keeps OpenGL ES's contexts and GLKit's views built on them,
    // MetalKit's views over QuartzCore's Metal layers,
    // answers libAccessibility's and Accessibility's questions about
    // accessibility settings, and stands in for Social's and Safari's view
    // controllers, AuthenticationServices' web sign-in sessions, CoreText's
    // text attributes, AVKit's player view controller and MessageUI's
    // compose view controllers.
    if (strstr(install_name, "/OpenGLES.framework/") || strstr(install_name, "/GLKit.framework/") ||
        strstr(install_name, "/MetalKit.framework/") || strstr(install_name, "/WebKit.framework/") || strcmp(install_name, "/usr/lib/libAccessibility.dylib") == 0 ||
        strstr(install_name, "/Accessibility.framework/") || strstr(install_name, "/Social.framework/") ||
        strstr(install_name, "/SafariServices.framework/") || strstr(install_name, "/AuthenticationServices.framework/") ||
        strstr(install_name, "/CoreText.framework/") ||
        strstr(install_name, "/AVKit.framework/") || strstr(install_name, "/AppTrackingTransparency.framework/") ||
        strstr(install_name, "/AdSupport.framework/") ||
        strstr(install_name, "/AppSupport.framework/") ||
        strstr(install_name, "/AppSupportUI.framework/") ||
        strstr(install_name, "/ToneLibrary.framework/") ||
        strstr(install_name, "/ToneKit.framework/") ||
        strstr(install_name, "/NetAppsUtilities.framework/") ||
        strstr(install_name, "/MobileTimerSupport.framework/") || strstr(install_name, "/GeoServices.framework/") ||
        strstr(install_name, "/MobileTimer.framework/") || strstr(install_name, "/MobileTimerUI.framework/") ||
        strstr(install_name, "/MessageUI.framework/")) {
        snprintf(out, out_size, "UIKit");
        return true;
    }
#if !defined(__arm__)
    // AGL's contexts are OpenGL's provider's, beside CGL's: both are
    // NSOpenGLContexts.
    if (strstr(install_name, "/AGL.framework/")) {
        snprintf(out, out_size, "OpenGL");
        return true;
    }
    // Carbon (HIToolbox, QuickDraw) is Carbon's provider, over AppKit's
    // windows and events; it re-exports AppKit's, whose text input sources
    // are the keyboard layouts AppKit's key events are typed with.
    // That provider is built for the 32-bit loaders, whose programs are
    // Carbon's own; a 64-bit program has only the little of Carbon that
    // outlived them, which AppKit's provider has.
    if (strstr(install_name, "/Carbon.framework/") || strstr(install_name, "/HIToolbox.framework/")) {
#if defined(__LP64__)
        snprintf(out, out_size, "AppKit");
#else
        snprintf(out, out_size, "Carbon");
#endif
        return true;
    }
    // Cocoa is an umbrella over AppKit and Foundation, with nothing of its
    // own.
    if (strstr(install_name, "/Cocoa.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
#endif
    // AVFAudio's classes are AVFoundation's, which re-exports them; and
    // AVFoundation's provider has the times of CoreMedia, the pixel buffers
    // of CoreVideo and the audio taps of MediaToolbox that its players and
    // video outputs hand out. The private AVFoundationCF entry points
    // share the same players and assets.
    if (strstr(install_name, "/AVFAudio.framework/") || strstr(install_name, "/CoreMedia.framework/") ||
        strstr(install_name, "/CoreVideo.framework/") || strstr(install_name, "/MediaToolbox.framework/") ||
        strstr(install_name, "/AVFoundationCF.framework/")) {
        snprintf(out, out_size, "AVFoundation");
        return true;
    }
    if (strstr(install_name, "/MediaRemote.framework/")) {
        snprintf(out, out_size, "MediaPlayer");
        return true;
    }
    // CoreMotion's attitude here is a gamepad's stick, which
    // GameController's provider reads.
    if (strstr(install_name, "/CoreMotion.framework/")) {
        snprintf(out, out_size, "GameController");
        return true;
    }
    // Network's C API is libnetwork's, which Network's Swift overlay binds
    // to directly: both are libPerryNetwork.
    if (strstr(install_name, "/Network.framework/") || strcmp(install_name, "/usr/lib/libnetwork.dylib") == 0) {
        snprintf(out, out_size, "Network");
        return true;
    }
    // OpenGL's sublibraries (libGL.dylib, libGLU.dylib, libGLImage.dylib) are
    // the framework's: a program that opens libGL.dylib to look its
    // functions up finds them there, not in the first library that has a
    // function of the same name (ANGLE's own glGetString).
    if (strstr(install_name, "/OpenGL.framework/")) {
        snprintf(out, out_size, "OpenGL");
        return true;
    }
    // ImageIO images and ColorSync ICC profiles share the graphics provider.
    if (strstr(install_name, "/ImageIO.framework/") || strstr(install_name, "/ColorSync.framework/")) {
        snprintf(out, out_size, "CoreGraphics");
        return true;
    }
    const char *base = strrchr(install_name, '/');
    base = base ? base + 1 : install_name;
    size_t len = strlen(base);
    if (len > 6 && strcmp(base + len - 6, ".dylib") == 0) {
        if (strncmp(base, "lib", 3) == 0)
            base += 3;
        const char *dot = strchr(base, '.');
        len = (size_t)(dot - base);
    }
    if (len == 0 || len + 1 > out_size)
        return false;
    memcpy(out, base, len);
    out[len] = 0;
    return true;
}

/// Loads the Swift corelibs' Foundation before any provider, so that its
/// own calls bind to its own functions. Its CoreFoundation has SPI named
/// like Darwin's functions as exported, with an underscore
/// (_CFCharacterSetCreateMutableCopy, _CFArrayReplaceValues…), which
/// providers define as Darwin's; loaded first as a provider's dependency,
/// it would bind those to the provider's, which return Objective-C objects.
/// The Swift runtime's directory is the one libswiftCore is in, which the
/// Objective-C runtime's provider loads without Foundation.
static void load_corelibs_foundation(perry_loader *loader) {
    static bool loaded;
    if (loaded)
        return;
    loaded = true;
    if (dlopen("libFoundation.so", RTLD_NOW | RTLD_GLOBAL))
        return;
    for (uint32_t i = 0; i < loader->library_dir_count; i++) {
        char path[PATH_MAX];
        snprintf(path, sizeof(path), "%s/libPerryobjc.so", loader->library_dirs[i]);
        void *objc = access(path, R_OK) == 0 ? dlopen(path, RTLD_NOW | RTLD_LOCAL) : NULL;
        void *retain = objc ? dlsym(objc, "swift_retain") : NULL;
        Dl_info info;
        if (!retain || !dladdr(retain, &info) || !info.dli_fname)
            continue;
        const char *slash = strrchr(info.dli_fname, '/');
        if (!slash)
            continue;
        snprintf(path, sizeof(path), "%.*s/libFoundation.so", (int)(slash - info.dli_fname), info.dli_fname);
        if (dlopen(path, RTLD_NOW | RTLD_GLOBAL))
            return;
    }
    perry_trace(PERRY_TRACE_BIND, "corelibs Foundation not loaded first: %s", dlerror());
}

perry_provider *perry_find_provider(perry_loader *loader, const char *install_name) {
    for (uint32_t i = 0; i < loader->provider_count; i++)
        if (strcmp(loader->providers[i]->install_name, install_name) == 0)
            return loader->providers[i]->handle ? loader->providers[i] : NULL;

    perry_provider *provider = calloc(1, sizeof(*provider));
    provider->install_name = strdup(install_name);
    loader->providers = realloc(loader->providers, sizeof(perry_provider *) * (loader->provider_count + 1));
    loader->providers[loader->provider_count++] = provider;

    char short_name[256];
    if (!provider_short_name(install_name, short_name, sizeof(short_name)))
        return NULL;
    // WebKit's web views make URL requests of their own, as CFNetwork's
    // classes, which must start with the program.
    if (strstr(install_name, "/WebKit.framework/"))
        perry_find_provider(loader, CFNETWORK);

    // Several install names may map to one provider (libSystem's sublibraries).
    for (uint32_t i = 0; i + 1 < loader->provider_count; i++) {
        perry_provider *other = loader->providers[i];
        char other_name[256];
        if (other->handle && provider_short_name(other->install_name, other_name, sizeof(other_name)) &&
            strcmp(other_name, short_name) == 0) {
            provider->path = other->path;
            provider->handle = other->handle;
            provider->base = other->base;
            provider->symbol = other->symbol;
            memcpy(provider->reexports, other->reexports, sizeof(provider->reexports));
            reexport_for_install_name(provider, install_name);
            return provider;
        }
    }

    // Metal is libPerryMetal's, on Vulkan; without it, QuartzCore, which
    // has the layers, answers that there is no device, so apps that can
    // draw with OpenGL ES do. PERRY_METAL=0 has it so with libPerryMetal
    // there too.
    bool metal = strcmp(short_name, "Metal") == 0;
    const char *metal_setting = getenv("PERRY_METAL");
    if (metal && metal_setting && (strcmp(metal_setting, "0") == 0 || strcmp(metal_setting, "off") == 0)) {
        perry_trace(PERRY_TRACE_LOAD, "Metal turned off by PERRY_METAL; QuartzCore answers for it");
        metal = false;
        snprintf(short_name, sizeof(short_name), "QuartzCore");
    }
retry:
    for (uint32_t i = 0; i < loader->library_dir_count; i++) {
        char path[PATH_MAX];
        snprintf(path, sizeof(path), "%s/libPerry%s.so", loader->library_dirs[i], short_name);
        if (access(path, R_OK) != 0)
            continue;
        // A provider loaded for another name already (QuartzCore, standing
        // in for Metal) is the same one.
        for (uint32_t j = 0; j + 1 < loader->provider_count; j++) {
            perry_provider *other = loader->providers[j];
            if (other->handle && other->path && strcmp(other->path, path) == 0) {
                provider->path = other->path;
                provider->handle = other->handle;
                provider->base = other->base;
                provider->symbol = other->symbol;
                memcpy(provider->reexports, other->reexports, sizeof(provider->reexports));
                reexport_for_install_name(provider, install_name);
                return provider;
            }
        }
        load_corelibs_foundation(loader);
        void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            // A provider over a library the host lacks (JavaScriptCore's,
            // on a system without WebKitGTK) is as if there were none: a
            // program that links the framework and never needs it runs.
            const char *error = dlerror();
            if (error && strstr(error, "cannot open shared object file")) {
                perry_warn("provider %s is not available: %s", path, error);
                return NULL;
            }
            perry_fatal("cannot load provider %s: %s", path, error ? error : "unknown error");
        }
        void *hook = dlsym(handle, PERRY_PROVIDER_SYMBOL_SYMBOL);
        Dl_info hook_info;
        provider->path = strdup(path);
        provider->handle = handle;
#ifdef __ANDROID__
        // Bionic has no dlinfo: the base is the load address dl_iterate_phdr gives for the library.
        struct provider_find find = { path, NULL };
        dl_iterate_phdr(find_provider_base, &find);
        provider->base = find.base;
#else
        struct link_map *map = NULL;
        dlinfo(handle, RTLD_DI_LINKMAP, &map);
        provider->base = map ? (void *)map->l_addr : NULL;
#endif
        if (hook && dladdr(hook, &hook_info) && hook_info.dli_fbase == provider->base)
            provider->symbol = (void *(*)(const char *))hook;
        perry_trace(PERRY_TRACE_LOAD, "provider %s for %s", path, install_name);
        link_provider(loader, provider, short_name);
        reexport_for_install_name(provider, install_name);
        // One loaded while the program runs (dlsym on a library's handle)
        // starts as those loaded before it did.
        perry_start_late_providers(loader);
        return provider;
    }
    if (metal) {
        metal = false;
        snprintf(short_name, sizeof(short_name), "QuartzCore");
        goto retry;
    }
    return NULL;
}

void *perry_provider_symbol(perry_loader *loader, const char *install_name, const char *name) {
    perry_provider *provider = perry_find_provider(loader, install_name);
    perry_symbol sym = {0};
    return provider && provider_lookup(loader, provider, name, &sym) ? sym.address : NULL;
}

static bool provider_lookup(perry_loader *loader, perry_provider *provider, const char *name, perry_symbol *out) {
    void *sym = dlsym(provider->handle, name);
    // dlsym also searches the provider's own dependencies (glibc). Only symbols
    // defined in the provider itself count, so that a Darwin name such as
    // "__exit" never binds to an unrelated glibc symbol.
    Dl_info info;
    if (sym && (!dladdr(sym, &info) || info.dli_fbase != provider->base))
        sym = NULL;
    // Symbols the provider defines at run time, such as Swift constants.
    if (!sym && provider->symbol)
        sym = provider->symbol(name);
#if defined(__powerpc__) && !defined(__powerpc64__)
    // A @DarwinC function whose arguments go past the registers, where
    // Darwin's and Linux's stack areas differ, is exported as
    // perry_ppc_moved_<name>, with its type encoding from
    // perry_ppc_types_<name>: Darwin code calls it through the loader's moves
    // (DarwinCMacro, ppc_abi.c).
    if (!sym && name[0] == '_') {
        char moved[512], described[512];
        snprintf(moved, sizeof(moved), "perry_ppc_moved_%s", name + 1);
        snprintf(described, sizeof(described), "perry_ppc_types_%s", name + 1);
        void *function = dlsym(provider->handle, moved);
        const char *(*types)(void) = (const char *(*)(void))dlsym(provider->handle, described);
        if (function && types && dladdr(function, &info) && info.dli_fbase == provider->base)
            sym = perry_ppc_darwin_entry(function, types());
    }
#endif
    // Re-exports can go round (Carbon's CoreServices re-exports Carbon):
    // a provider being searched already is not searched again.
    provider->searching = true;
    for (size_t i = 0; !sym && i < sizeof(provider->reexports) / sizeof(provider->reexports[0]); i++) {
        if (!provider->reexports[i]) continue;
        perry_provider *reexported = perry_find_provider(loader, provider->reexports[i]);
        if (reexported && !reexported->searching && provider_lookup(loader, reexported, name, out)) {
            provider->searching = false;
            return true;
        }
    }
    provider->searching = false;
#if defined(__i386__) || defined(__powerpc__)
    // size_t is unsigned long on i386 and ppc Darwin and unsigned int on
    // Linux, which C++ mangles differently: an 'm' parameter here is a 'j'
    // in libstdc++.
    if (!sym && strncmp(name, "__Z", 3) == 0 && strchr(name, 'm')) {
        char linux_name[1024];
        snprintf(linux_name, sizeof(linux_name), "%s", name);
        char *parameters = strrchr(linux_name, 'E');
        if (!parameters && (strncmp(name, "__Zna", 5) == 0 || strncmp(name, "__Znw", 5) == 0))
            parameters = linux_name + 5;
        bool changed = false;
        for (char *c = parameters; c && *c; c++)
            if (*c == 'm') { *c = 'j'; changed = true; }
        if (changed)
            return provider_lookup(loader, provider, linux_name, out);
    }
#endif
    // Darwin's libc names variants of functions after their ABI ($INODE64,
    // $DARWIN_EXTSN, $UNIX2003, $1050) on x86 and ppc, and the cancellation-free
    // ones ($NOCANCEL) everywhere. Providers have the current ABI, under the
    // plain name.
    const char *variant = sym ? NULL : strchr(name, '$');
    if (variant) {
        static const char *const suffixes[] = {
#if defined(__x86_64__) || defined(__i386__)
            "$INODE64", "$DARWIN_EXTSN", "$UNIX2003", "$1050",
#elif defined(__powerpc__)
            // $LDBL128: the 128-bit long double of Mac OS X 10.4's GCC 4,
            // which libSystem's formatting functions take.
            "$DARWIN_EXTSN", "$UNIX2003", "$1050", "$LDBL128",
#endif
            "$NOCANCEL"
        };
        for (size_t i = 0; i < sizeof(suffixes) / sizeof(suffixes[0]); i++) {
            if (strncmp(variant, suffixes[i], strlen(suffixes[i])) != 0)
                continue;
            char plain[256];
            snprintf(plain, sizeof(plain), "%.*s", (int)(variant - name), name);
            return provider_lookup(loader, provider, plain, out);
        }
    }
    if (!sym)
        return false;
    out->address = sym;
    out->found = true;
    out->weak_def = false;
    return true;
}

// MARK: - Unresolved stubs

// Calling an unresolved import lands in a stub that reports which symbol was
// missing instead of jumping to address zero. With
// PERRY_UNIMPLEMENTED=continue, for finding what a program needs, each is
// reported the first time and returns zero.
static uintptr_t perry_unimplemented(const char *description) {
    static int continues = -1;
    if (continues < 0) {
        const char *mode = getenv("PERRY_UNIMPLEMENTED");
        continues = mode && strcmp(mode, "continue") == 0;
    }
    fflush(stdout);
    if (!continues) {
        fprintf(stderr, "perry: unimplemented: %s\n", description);
        abort();
    }
    static hash_table reported;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    void **slot = hash_lookup_string(&reported, description, true);
    bool first = !*slot;
    *slot = (void *)1;
    pthread_mutex_unlock(&lock);
    if (first)
        fprintf(stderr, "perry: unimplemented: %s, returning 0\n", description);
    return 0;
}

typedef struct stub_page {
    uint8_t *base;
    size_t used;
    size_t size;
    bool writable_exec;         // false when the host refuses RWX and pages flip RW <-> RX
} stub_page;

static hash_table stub_table;
static stub_page current_page;
static struct { uint8_t *base; size_t size; } stub_ranges[64];
static int stub_range_count;

// Whether an address is in a page of unresolved-import stubs.
bool perry_address_is_unresolved_stub(const void *address) {
    for (int i = 0; i < stub_range_count; i++) {
        if ((const uint8_t *)address >= stub_ranges[i].base && (const uint8_t *)address < stub_ranges[i].base + stub_ranges[i].size)
            return true;
    }
    return false;
}

void *perry_unresolved_stub(const char *library, const char *name) {
    char description[1024];
    snprintf(description, sizeof(description), "%s (%s)", name, library ? library : "?");
    void **slot = hash_lookup_string(&stub_table, description, true);
    if (*slot)
        return *slot;

#if defined(__powerpc__)
    enum { STUB_SIZE = 64 };    // with the instructions that set r2
#else
    enum { STUB_SIZE = 32 };
#endif
    if (!current_page.base || current_page.used + STUB_SIZE > current_page.size) {
        current_page.size = 0x4000;
        current_page.base = mmap(NULL, current_page.size, PROT_READ | PROT_WRITE | PROT_EXEC,
                                 MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        current_page.writable_exec = current_page.base != MAP_FAILED;
        if (!current_page.writable_exec) {
            current_page.base = mmap(NULL, current_page.size, PROT_READ | PROT_WRITE,
                                     MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (current_page.base == MAP_FAILED)
                perry_fatal("cannot allocate stub page");
        }
        current_page.used = 0;
        if (stub_range_count < 64) {
            stub_ranges[stub_range_count].base = current_page.base;
            stub_ranges[stub_range_count].size = current_page.size;
            stub_range_count++;
        }
    } else if (!current_page.writable_exec) {
        mprotect(current_page.base, current_page.size, PROT_READ | PROT_WRITE);
    }
    uint32_t *code = (uint32_t *)(current_page.base + current_page.used);
    current_page.used += STUB_SIZE;

#if defined(__i386__)
    // The handler is cdecl: its description goes on the stack, and the return
    // address stays where the handler finds it.
    uint8_t *bytes = (uint8_t *)code;
    bytes[0] = 0x68;                                    // push description
    *(uint32_t *)(bytes + 1) = (uint32_t)(uintptr_t)strdup(description);
    bytes[5] = 0xb8;                                    // mov eax, handler
    *(uint32_t *)(bytes + 6) = (uint32_t)(uintptr_t)&perry_unimplemented;
    bytes[10] = 0xff; bytes[11] = 0xd0;                 // call eax
    bytes[12] = 0x83; bytes[13] = 0xc4; bytes[14] = 0x04;   // add esp, 4
    bytes[15] = 0xc3;                                   // ret
#elif defined(__powerpc__)
    // r2 is set for the handler, which is Linux code. The description goes
    // in r3, the first argument; lr still holds the caller's return address.
    uint32_t text = (uint32_t)(uintptr_t)strdup(description);
    uint32_t handler = (uint32_t)(uintptr_t)&perry_unimplemented;
    int n = perry_ppc_emit_thread_pointer(code);
    code[n++] = 0x3c600000u | (text >> 16);         // lis r3, description@h
    code[n++] = 0x60630000u | (text & 0xffff);      // ori r3, r3, description@l
    code[n++] = 0x3d800000u | (handler >> 16);      // lis r12, handler@h
    code[n++] = 0x618c0000u | (handler & 0xffff);   // ori r12, r12, handler@l
    code[n++] = 0x7d8903a6u;                        // mtctr r12
    code[n++] = 0x4e800420u;                        // bctr
#elif defined(__x86_64__)
    code[0] = 0x093d8b48;   // mov rdi, [rip + 9]    (description)
    code[1] = 0xff000000;   // jmp [rip + 11]        (handler)
    code[2] = 0x00000b25;
    code[3] = 0xcccccc00;   // int3 (padding)
    *(uint64_t *)&code[4] = (uint64_t)(uintptr_t)strdup(description);
    *(uint64_t *)&code[6] = (uint64_t)(uintptr_t)&perry_unimplemented;
#elif defined(__LP64__)
    code[0] = 0x58000080;   // ldr x0, #16    (description)
    code[1] = 0x580000b0;   // ldr x16, #20   (handler)
    code[2] = 0xd61f0200;   // br x16
    code[3] = 0xd503201f;   // nop
    *(uint64_t *)&code[4] = (uint64_t)(uintptr_t)strdup(description);
    *(uint64_t *)&code[6] = (uint64_t)(uintptr_t)&perry_unimplemented;
#else
    // ARM state, so the stub's address has no Thumb bit; callers reach it by
    // blx or bx, which switch to ARM state by that bit.
    code[0] = 0xe59f0008;   // ldr r0, [pc, #8]   (description, at +16)
    code[1] = 0xe59ff008;   // ldr pc, [pc, #8]   (handler, at +20)
    code[2] = 0xe320f000;   // nop
    code[3] = 0xe320f000;   // nop
    code[4] = (uint32_t)(uintptr_t)strdup(description);
    code[5] = (uint32_t)(uintptr_t)&perry_unimplemented;
#endif
    perry_clear_cache(code, (char *)code + STUB_SIZE);
    if (!current_page.writable_exec)
        mprotect(current_page.base, current_page.size, PROT_READ | PROT_EXEC);

    *slot = code;
    return code;
}

// MARK: - Aligned entries

#if defined(__arm__)
void perry_align_call(void);

// Functions that keep or use their caller's frame, which a call through
// perry_align_call would put a frame of its own under: setjmp returns a
// second time, after that frame is gone.
static bool keeps_callers_frame(const char *name) {
    static const char *const names[] = {
        "_setjmp", "__setjmp", "_sigsetjmp", "_vfork", "_getcontext", "_swapcontext", "_alloca",
        "__Unwind_SjLj_Register", "__Unwind_SjLj_Unregister",
    };
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++)
        if (strcmp(names[i], name) == 0)
            return true;
    return false;
}

// What an image's lazy pointer to `function` holds: an entry that calls it
// through perry_align_call, which aligns the stack 32-bit Darwin code calls
// with. One entry a function, so its address compares as one.
void *perry_aligned_entry(void *function, const char *name) {
    static hash_table entries;
    static uint32_t *page;
    static size_t used;
    enum { ENTRY_WORDS = 4, PAGE_SIZE = 0x10000 };
    if (!function || keeps_callers_frame(name))
        return function;
    char key[24];
    snprintf(key, sizeof(key), "%p", function);
    void **slot = hash_lookup_string(&entries, key, true);
    if (*slot)
        return *slot;
    if (!page || used + ENTRY_WORDS * 4 > PAGE_SIZE) {
        page = mmap(NULL, PAGE_SIZE, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (page == MAP_FAILED) {
            // A host that refuses writable code: the function itself.
            page = NULL;
            return function;
        }
        used = 0;
    }
    uint32_t *code = (uint32_t *)((uint8_t *)page + used);
    used += ENTRY_WORDS * 4;
    code[0] = 0xe59fc000;   // ldr r12, [pc]      (the function, at +8)
    code[1] = 0xe59ff000;   // ldr pc, [pc]       (perry_align_call, at +12)
    code[2] = (uint32_t)(uintptr_t)function;
    code[3] = (uint32_t)(uintptr_t)&perry_align_call;
    perry_clear_cache(code, (char *)code + ENTRY_WORDS * 4);
    *slot = code;
    return code;
}
#endif

// MARK: - Import records

static perry_import_record *records;
static size_t record_count, record_capacity;
static hash_table record_table;
static hash_table bind_locations;

void perry_record_import(const perry_image *image, const char *library, const char *name, perry_import_status status) {
    char key[2048];
    snprintf(key, sizeof(key), "%p|%s|%s", (const void *)image, library, name);
    void **slot = hash_lookup_string(&record_table, key, true);
    if (*slot)
        return;
    if (record_count == record_capacity) {
        record_capacity = record_capacity ? record_capacity * 2 : 256;
        records = realloc(records, sizeof(*records) * record_capacity);
    }
    records[record_count] = (perry_import_record){ image, library, name, status };
    *slot = (void *)(uintptr_t)(++record_count);
}

const perry_import_record *perry_import_records(size_t *count) {
    *count = record_count;
    return records;
}

void perry_record_bind_location(void *location, const char *name) {
    *hash_lookup_pointer(&bind_locations, location, true) = (void *)name;
}

const char *perry_bind_name_at(const void *location) {
    void **slot = hash_lookup_pointer(&bind_locations, location, false);
    return slot ? *slot : NULL;
}

// MARK: - Resolution

static bool ends_with(const char *name, const char *suffix) {
    size_t n = strlen(name), m = strlen(suffix);
    return n >= m && strcmp(name + n - m, suffix) == 0;
}

/// For an instance variable's offset no image exports
/// (_OBJC_IVAR_$_NSWindowTemplate.windowRect, which Interface Builder's
/// plug-in reads AppKit's objects with), a word holding the offset the
/// runtime gives that class's instance variable of that name, where a
/// provider's class declares it; NULL otherwise.
typedef enum { IVAR_FOUND, IVAR_NO_CLASS, IVAR_MISSING } ivar_lookup;

/// The runtime's offset of `name`'s instance variable (an
/// _OBJC_IVAR_$_Class.ivar symbol), into `offset`.
static ivar_lookup runtime_ivar_offset(perry_loader *loader, const char *name, intptr_t *offset) {
    static const char prefix[] = "_OBJC_IVAR_$_";
    const char *rest = name + sizeof prefix - 1;
    const char *dot = strchr(rest, '.');
    char class_name[256];
    if (!dot || (size_t)(dot - rest) >= sizeof class_name) return IVAR_MISSING;
    memcpy(class_name, rest, (size_t)(dot - rest));
    class_name[dot - rest] = 0;
    perry_provider *objc = perry_find_provider(loader, LIBOBJC);
    perry_symbol get_class = { 0 }, get_ivar = { 0 }, get_offset = { 0 };
    if (!objc || !provider_lookup(loader, objc, "_objc_getClass", &get_class) ||
        !provider_lookup(loader, objc, "_class_getInstanceVariable", &get_ivar) ||
        !provider_lookup(loader, objc, "_ivar_getOffset", &get_offset))
        return IVAR_MISSING;
    void *cls = ((void *(*)(const char *))get_class.address)(class_name);
    if (!cls) return IVAR_NO_CLASS;
    void *ivar = ((void *(*)(void *, const char *))get_ivar.address)(cls, dot + 1);
    if (!ivar) return IVAR_MISSING;
    *offset = ((intptr_t (*)(void *))get_offset.address)(ivar);
    return IVAR_FOUND;
}

/// Cells for offsets of instance variables whose classes a provider hadn't
/// defined yet when an image importing them was bound.
typedef struct pending_ivar {
    intptr_t *cell;
    char *name;
    struct pending_ivar *next;
} pending_ivar;
static pending_ivar *pending_ivars;

/// For an import of an instance variable's offset no image exports (a
/// provider's class, whose instance variables an app reads itself), a cell
/// holding the runtime's offset for it. A provider's classes may be defined
/// only when it starts, after the images are bound: the cell then holds 0
/// until perry_resolve_pending_ivar_offsets fills it in.
static void *ivar_offset_cell(perry_loader *loader, const char *name) {
    static const char prefix[] = "_OBJC_IVAR_$_";
    if (strncmp(name, prefix, sizeof prefix - 1) != 0) return NULL;
    intptr_t offset = 0;
    ivar_lookup found = runtime_ivar_offset(loader, name, &offset);
    if (found == IVAR_MISSING) return NULL;
    intptr_t *cell = malloc(sizeof *cell);
    if (!cell) return NULL;
    *cell = offset;
    if (found == IVAR_NO_CLASS) {
        pending_ivar *pending = malloc(sizeof *pending);
        if (!pending) return cell;
        *pending = (pending_ivar){ .cell = cell, .name = strdup(name), .next = pending_ivars };
        pending_ivars = pending;
        perry_trace(PERRY_TRACE_BIND, "%s: its class isn't defined yet", name);
        return cell;
    }
    perry_trace(PERRY_TRACE_BIND, "%s = %ld, the runtime's", name, (long)offset);
    return cell;
}

void perry_resolve_pending_ivar_offsets(perry_loader *loader) {
    pending_ivar *pending = pending_ivars;
    pending_ivars = NULL;
    while (pending) {
        pending_ivar *next = pending->next;
        intptr_t offset = 0;
        if (runtime_ivar_offset(loader, pending->name, &offset) == IVAR_FOUND) {
            *pending->cell = offset;
            perry_trace(PERRY_TRACE_BIND, "%s = %ld, the runtime's", pending->name, (long)offset);
        } else {
            perry_warn("instance variable %s isn't available", pending->name + 13);
        }
        free(pending->name);
        free(pending);
        pending = next;
    }
}

/// For an unresolved string constant's import, a pointer to a constant
/// CFString of its name ("_UIFooNotification" is @"UIFooNotification"),
/// made once; NULL for other symbols, or before Foundation is loaded. A
/// constant is known by its name's ending (notification names, keys, error
/// domains, pasteboard types, accessibility roles and actions, bindings and
/// their options, exception names, run loop modes) or by the families of
/// string constants Apple names alike: user activity types, capture device
/// types and session presets, authorization scopes, options and operations
/// (Microsoft Office reads ASAuthorizationOperationLogin while loading),
/// SceneKit's lighting models and light types, pasteboard types and image
/// names.
/// The C frameworks' names without a k are functions, whatever they end
/// with (CFLocaleCreateComponentsFromLocaleIdentifier, LSCopyItemAttribute):
/// their constants are kCF…, kCG…, kLS… and the like, which any name
/// starting with k and a capital is.
static void *string_constant(perry_loader *loader, const char *name) {
    if (name[0] != '_' || strncmp(name, "_OBJC_", 6) == 0) return NULL;
    // A private name has a C underscore of its own (_LSModifyNotification is
    // the function __LSModifyNotification, as _kLSFoo would be a constant):
    // the prefixes and the k are looked for after it.
    const char *public_name = name[1] == '_' ? name + 1 : name;
    // LaunchServices, Accessibility, the File Manager, Apple Events and
    // Search Kit name their constants kLS…, kAX…, kAE… too
    // (LSCopyItemAttribute is a function). Search Kit's functions are named
    // by family (SKIndexCreate, SKSearchFindMatches): StoreKit's names start
    // with SK as well, and those are string constants
    // (SKStoreProductParameterITunesItemIdentifier, SKErrorDomain).
    static const char *const function_prefixes[] = { "_CF", "_CG", "_CT", "_CV", "_CM", "_CC", "_Sec",
                                                     "_LS", "_AX", "_FS", "_AE", "_SKIndex", "_SKDocument",
                                                     "_SKSearch", "_SKSummary", "_SKLoad" };
    for (size_t i = 0; i < sizeof(function_prefixes) / sizeof(function_prefixes[0]); i++) {
        size_t length = strlen(function_prefixes[i]);
        if (strncmp(public_name, function_prefixes[i], length) == 0 && public_name[length] >= 'A' && public_name[length] <= 'Z')
            return NULL;
    }
    static const char *const families[] = { "_NSUserActivityType", "_AVCaptureDeviceType", "_AVCaptureSessionPreset",
                                            "_ASAuthorizationScope", "_ASAuthorizationPublicKeyCredential",
                                            "_ASAuthorizationOperation",
                                            "_SCNLightingModel", "_SCNLightType", "_SCNPhysicsTest", "_SCNPhysicsShape",
                                            "_SCNHitTest", "_SCNShaderModifierEntryPoint", "_SCNSceneSource",
                                            "_AVMediaCharacteristic", "_AVMediaType", "_AVMetadata", "_AVPlayerWaiting",
                                            "_AVVideo", "_AVFileType", "_AVAudioSessionCategory", "_AVAudioSessionMode",
                                            "_AVAudioSessionPort", "_UIFontTextStyle", "_UIContentSizeCategory",
                                            "_UIActivityType" };
    bool family = false;
    for (size_t i = 0; i < sizeof(families) / sizeof(families[0]) && !family; i++)
        family = strncmp(name, families[i], strlen(families[i])) == 0;
    // The C frameworks name their constants with a k (kCMSampleAttachmentKey_…,
    // kCVPixelBuffer…, kCGImage…): always data, never a function.
    if (!family && public_name[1] == 'k' && public_name[2] >= 'A' && public_name[2] <= 'Z')
        family = true;
    static const char *const endings[] = { "Notification", "NotificationName", "Key", "Attribute", "AttributeName", "Identifier",
                                           "ErrorDomain", "PboardType", "Role", "Subrole", "Action", "Binding", "BindingOption",
                                           "Exception", "RunLoopMode" };
    for (size_t i = 0; i < sizeof(endings) / sizeof(endings[0]) && !family; i++)
        family = ends_with(name, endings[i]);
    if (!family && strncmp(name, "_NSPasteboardType", 17) != 0 && strncmp(name, "_NSImageName", 12) != 0)
        return NULL;
    perry_symbol isa = { 0 };
    for (uint32_t i = 0; i < loader->provider_count && !isa.found; i++)
        if (loader->providers[i]->handle)
            provider_lookup(loader, loader->providers[i], "___CFConstantStringClassReference", &isa);
    if (!isa.found) return NULL;
    // { isa, flags, bytes, length }, as clang emits for @"…", each a word
    // wide (the flags are 32 bits in a 64-bit program, padded to a word);
    // then the variable holding it, which the import names.
    struct { void *isa; uintptr_t flags; const char *bytes; uintptr_t length; } *string = calloc(1, sizeof *string);
    void **variable = calloc(1, sizeof *variable);
    if (!string || !variable) return NULL;
    char *bytes = strdup(name + 1);
    *string = (typeof(*string)){ isa.address, 0x7C8, bytes, strlen(bytes) };
    *variable = string;
    perry_trace(PERRY_TRACE_BIND, "string constant %s for unresolved import", name);
    return variable;
}

/// Witness tables apps take directly whose conformances the libraries have
/// only as resilient ones: each a table of this many words, filled in
/// once every image is bound.
#define WITNESS_TABLE_WORDS 256
typedef struct pending_witness_table {
    void **table;
    const int32_t *conformance;
    const char *name;
    struct pending_witness_table *next;
} pending_witness_table;
static pending_witness_table *pending_tables;

/// For an unresolved protocol witness table ("…WP"), room for the table of
/// the conformance the library has ("…Mc"), which the Swift runtime makes
/// before initializers run (perry_make_witness_tables). Apple's SwiftUI
/// declares its types and their protocols in one module, so apps take its
/// witness tables directly; Perry's declares some types in another module
/// than the protocol, which makes the conformance resilient, with no static
/// table. Only a conformance with no conditional requirements is made: its
/// table is the same for every use.
static void *resilient_witness_table(perry_loader *loader, perry_dependency *dep, const char *name) {
    if (!dep || strncmp(name, "_$s", 3) != 0 || !ends_with(name, "WP")) return NULL;
    static hash_table made;
    void **slot = hash_lookup_string(&made, name, false);
    if (slot) return *slot;
    size_t length = strlen(name);
    char *descriptor_name = strdup(name);
    if (!descriptor_name) return NULL;
    descriptor_name[length - 2] = 'M';
    descriptor_name[length - 1] = 'c';
    perry_symbol descriptor = { 0 };
    lookup_in_dependency(loader, dep, descriptor_name, &descriptor, 0);
    free(descriptor_name);
    if (!descriptor.found) return NULL;
    // A protocol conformance descriptor: protocol, type reference, witness
    // table pattern (relative), then flags, with the count of conditional
    // requirements in bits 8-15.
    const int32_t *conformance = descriptor.address;
    if (((uint32_t)conformance[3] >> 8) & 0xff) return NULL;
    pending_witness_table *pending = calloc(1, sizeof *pending);
    void **table = calloc(WITNESS_TABLE_WORDS, sizeof(void *));
    if (!pending || !table) return NULL;
    *pending = (pending_witness_table){ table, conformance, strdup(name), pending_tables };
    pending_tables = pending;
    *hash_lookup_string(&made, name, true) = table;
    return table;
}

static const void *relative_target(const int32_t *field) {
    return (const char *)field + *field;
}

/// A relative pointer whose low bit says it points at a pointer to the
/// target.
static const void *relative_indirectable_target(const int32_t *field) {
    const char *target = (const char *)field + (*field & ~1);
    return (*field & 1) ? *(const void *const *)target : target;
}

void perry_make_witness_tables(perry_loader *loader) {
    typedef const void *(*access_function)(size_t request);
    typedef const void *const *(*get_witness_table)(const void *conformance, const void *type, const void *const *arguments);
    get_witness_table get = NULL;
    for (pending_witness_table *pending = pending_tables; pending; pending = pending->next) {
        if (!get) {
            perry_symbol sym = { 0 };
            for (perry_image *img = loader->images; img && !sym.found; img = img->next)
                perry_exports_lookup(loader, img, "_swift_getWitnessTable", &sym, 0);
            if (!sym.found) return;
            get = (get_witness_table)sym.address;
        }
        const int32_t *conformance = pending->conformance;
        // The type reference's kind (bits 3-5 of the flags): a type
        // descriptor, directly or through a pointer.
        uint32_t flags = (uint32_t)conformance[3];
        const int32_t *type;
        switch ((flags >> 3) & 7) {
        case 0: type = relative_target(&conformance[1]); break;
        case 1: type = *(const int32_t *const *)relative_target(&conformance[1]); break;
        default: continue;
        }
        // A type context descriptor: flags (generic: bit 7), parent, name,
        // then its metadata access function, relative.
        if (!type || ((uint32_t)type[0] & 0x80)) continue;
        // A protocol descriptor: flags, parent, name, the counts of its
        // requirements in its signature and of its requirements.
        const int32_t *protocol = relative_indirectable_target(&conformance[0]);
        uint32_t words = 1 + (uint32_t)protocol[4];
        if (words > WITNESS_TABLE_WORDS) continue;
        const void *metadata = ((access_function)relative_target(&type[3]))(0);
        const void *const *table = metadata ? get(conformance, metadata, NULL) : NULL;
        if (!table) continue;
        memcpy(pending->table, table, words * sizeof(void *));
        perry_trace(PERRY_TRACE_BIND, "witness table %s made from its conformance", pending->name);
    }
}

perry_symbol perry_resolve(perry_loader *loader, perry_image *image, int ordinal, const char *name, bool weak_import) {
    perry_symbol sym = { 0 };
    const char *library;
    bool is_class = strncmp(name, "_OBJC_CLASS_$_", 14) == 0 || strncmp(name, "_OBJC_METACLASS_$_", 18) == 0;

    // A Mac Catalyst image's classes that both UIKit and AppKit define
    // (NSLayoutConstraint and its anchors, NSParagraphStyle), which newer
    // SDKs bind to Foundation, are UIKit's: its code is UIKit code, and
    // AppKit's, which a bridge framework it links brings in, would be found
    // first in the image's libraries. UIKit's provider answers only for
    // classes it defines.
    if (image->platform == PLATFORM_MACCATALYST && is_class) {
        perry_provider *uikit = perry_find_provider(loader, "/System/Library/Frameworks/UIKit.framework/UIKit");
        if (uikit && uikit->handle && provider_lookup(loader, uikit, name, &sym)) {
            perry_record_import(image, "UIKit", name, PERRY_IMPORT_RESOLVED);
            return sym;
        }
    }

    if (ordinal > 0) {
        if ((uint32_t)ordinal > image->dep_count)
            perry_fatal("%s: library ordinal %d out of range for %s", image->path, ordinal, name);
        perry_dependency *dep = &image->deps[ordinal - 1];
        library = dep->install_name;
        lookup_in_dependency(loader, dep, name, &sym, 0);
        // UIKit answers shared AppKit imports for Catalyst. AppKit still
        // owns functions and data that UIKit does not provide.
        if (!sym.found && !is_class && image->platform == PLATFORM_MACCATALYST &&
            strstr(library, "/AppKit.framework/")) {
            perry_provider *appkit = perry_find_provider(loader, library);
            if (appkit && appkit->handle)
                provider_lookup(loader, appkit, name, &sym);
        }
    } else if (ordinal == BIND_SPECIAL_DYLIB_SELF) {
        library = "<self>";
        perry_exports_lookup(loader, image, name, &sym, 0);
    } else if (ordinal == BIND_SPECIAL_DYLIB_MAIN_EXECUTABLE) {
        library = "<main>";
        perry_exports_lookup(loader, loader->main_image, name, &sym, 0);
    } else {
        // Flat and weak lookups search every image in load order, then providers.
        library = ordinal == BIND_SPECIAL_DYLIB_WEAK_LOOKUP ? "<weak>" : "<flat>";
        for (perry_image *img = loader->images; img && !sym.found; img = img->next)
            perry_exports_lookup(loader, img, name, &sym, 0);
        for (uint32_t i = 0; i < loader->provider_count && !sym.found; i++)
            if (loader->providers[i]->handle)
                provider_lookup(loader, loader->providers[i], name, &sym);
        if (!sym.found && ordinal == BIND_SPECIAL_DYLIB_WEAK_LOOKUP && weak_import)
            return sym;
    }

    // Objective-C classes are global, and move between frameworks from
    // one SDK to the next (NSLayoutConstraint, bound to Foundation by newer
    // SDKs, or AVAudioPlayer to AVFAudio): one another provider defines is
    // the same class.
    // The image's own libraries come first: where two providers define a
    // class of one name (AppKit's and UIKit's NSLayoutConstraint, in a Mac
    // Catalyst app with an AppKit bridge), it is the one the image links.
    for (uint32_t i = 0; is_class && !sym.found && i < image->dep_count; i++)
        lookup_in_dependency(loader, &image->deps[i], name, &sym, 0);
    for (uint32_t i = 0; is_class && !sym.found && i < loader->provider_count; i++)
        if (loader->providers[i]->handle)
            provider_lookup(loader, loader->providers[i], name, &sym);

    // libobjc's functions and data, which Mac OS X 10.6's linker bound to
    // whichever library it found them in first: Xcode 3's frameworks take
    // objc_msgSend, the write barriers and _objc_empty_cache from WebKit,
    // and 10.5's 64-bit ones the exception personality routine
    // (Sparkle 1.5's catch blocks).
    static const char *const objc_prefixes[] = {"_objc_", "__objc_", "___objc_", "_sel_", "_class_", "_object_", "_protocol_",
                                                "_method_", "_ivar_", "_property_", "_imp_"};
    for (size_t i = 0; !sym.found && i < sizeof(objc_prefixes) / sizeof(objc_prefixes[0]); i++) {
        if (strncmp(name, objc_prefixes[i], strlen(objc_prefixes[i])) != 0) continue;
        perry_provider *objc = perry_find_provider(loader, LIBOBJC);
        if (objc) provider_lookup(loader, objc, name, &sym);
        break;
    }

    // A Swift symbol's name holds its module, so one another image defines
    // is the same entity. Types move between libraries from one SDK to the
    // next and keep their names (CGFloat, "CoreGraphics.CGFloat" still, is
    // bound to libswiftCoreFoundation by newer SDKs and defined by
    // libswiftCoreGraphics in older runtimes); left unresolved, the two
    // sides of a conformance would name different type descriptors.
    bool is_swift = strncmp(name, "_$s", 3) == 0;
    for (perry_image *img = loader->images; is_swift && ordinal > 0 && !sym.found && img; img = img->next)
        perry_exports_lookup(loader, img, name, &sym, 0);

    if (!sym.found && ordinal > 0) {
        void *table = resilient_witness_table(loader, &image->deps[ordinal - 1], name);
        if (table) {
            sym.found = true;
            sym.address = table;
        }
    }

    if (sym.found) {
        perry_record_import(image, library, name, PERRY_IMPORT_RESOLVED);
        return sym;
    }
    if (weak_import) {
        perry_record_import(image, library, name, PERRY_IMPORT_WEAK_MISSING);
        perry_trace(PERRY_TRACE_BIND, "weak import %s from %s missing", name, library);
        // A weak string constant is there on any system the app runs on,
        // and read without a check: it gets the constant string of its
        // name, as a missing one that is not weak does. Other weak
        // imports stay NULL, for the app's own checks.
        void *constant = string_constant(loader, name);
        if (constant)
            sym.address = constant;
        return sym;
    }
    perry_record_import(image, library, name, PERRY_IMPORT_UNRESOLVED);
    if (loader->strict)
        perry_fatal("%s: unresolved symbol %s from %s", image->path, name, library);
    perry_trace(PERRY_TRACE_BIND, "unresolved %s from %s", name, library);
    // A class is data, which libobjc reads rather than calls: it gets an
    // empty class, with no class_ro_t, holding its name where the vtable
    // goes, so libobjc can name it if an app's class inherits from it.
    if (is_class) {
        const char *class_name = strchr(name, '$') + 2;
        void **placeholder = calloc(5, sizeof(void *));
        placeholder[3] = strdup(class_name);
        if (name[6] == 'C') {
            fprintf(stderr, "perry: warning: %s: class %s (%s) is not available\n", image->path, class_name, library);
        }
        sym.address = placeholder;
        return sym;
    }
    void *offset = ivar_offset_cell(loader, name);
    if (offset) {
        sym.address = offset;
        return sym;
    }
    // A string constant (a notification's name, a dictionary key) is data
    // the app reads, and Apple names each for its value: it gets a constant
    // string of its name, as the framework's would be.
    void *constant = string_constant(loader, name);
    if (constant) {
        sym.address = constant;
        return sym;
    }
    sym.address = perry_unresolved_stub(library, name);
    return sym;
}
