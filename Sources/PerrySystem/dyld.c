// dyld's image list: the Mach-O images the loader has mapped, recorded as
// each initializes, which is how the loader tells providers about them.
// Callbacks registered for added images hear of those already loaded at
// once, then of each new one. Also what dyld finds in images for the Swift
// runtime: sections, the image holding an address, and the SDK the program
// was built with.

#define _GNU_SOURCE
#include "PerrySystem.h"
#include "MachO.h"
#include "perry_interface.h"

#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void (*image_callback)(const void *header, intptr_t slide);

static struct { const void *header; intptr_t slide; char *path; } *images;
static uint32_t image_count;
static image_callback *added, *removed;
static uint32_t added_count, removed_count;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

// Mac OS X 10.5's image-state handlers (dyld_register_image_state_change_handler),
// which its libobjc registers to hear of images: the states an image goes
// through, and what a handler is told.
enum {
    state_mapped = 10,
    state_dependents_mapped = 20,
    state_rebased = 30,
    state_bound = 40,
    state_dependents_initialized = 45,
    state_initialized = 50,
    state_terminated = 60,
};
typedef struct { const void *header; const char *path; uintptr_t mod_date; } state_image_info;
typedef const char *(*state_handler)(int state, uint32_t count, const state_image_info *info);
static struct { int state; bool batch; state_handler handler; } *state_handlers;
static uint32_t state_handler_count;

// Tells the handlers registered for `state` of these images: a batch handler
// in one call, the others an image a call. Called without the lock.
static void notify_state(int state, uint32_t count, const state_image_info *info) {
    pthread_mutex_lock(&lock);
    uint32_t n = 0;
    state_handler *handlers = malloc(sizeof(*handlers) * (state_handler_count ? state_handler_count : 1));
    bool *batch = malloc(sizeof(*batch) * (state_handler_count ? state_handler_count : 1));
    for (uint32_t i = 0; i < state_handler_count; i++)
        if (state_handlers[i].state == state) {
            handlers[n] = state_handlers[i].handler;
            batch[n++] = state_handlers[i].batch;
        }
    pthread_mutex_unlock(&lock);
    for (uint32_t i = 0; i < n; i++) {
        if (batch[i])
            handlers[i](state, count, info);
        else
            for (uint32_t j = 0; j < count; j++)
                handlers[i](state, 1, &info[j]);
    }
    free(handlers);
    free(batch);
}

__attribute__((visibility("default")))
void perry_provider_image_map(const perry_image_info *image) {
    pthread_mutex_lock(&lock);
    images = realloc(images, sizeof(*images) * (image_count + 1));
    // The program is image 0, as dyld has it, though the libraries it
    // loads initialize before it: MH_EXECUTE is the header's file type.
    uint32_t index = image_count;
    if (image->header && ((const uint32_t *)image->header)[3] == 2) {
        memmove(images + 1, images, sizeof(*images) * image_count);
        index = 0;
    }
    images[index].header = image->header;
    images[index].slide = image->slide;
    images[index].path = strdup(image->path ? image->path : "");
    image_count++;
    uint32_t count = added_count;
    image_callback *callbacks = malloc(sizeof(*callbacks) * (count ? count : 1));
    memcpy(callbacks, added, sizeof(*callbacks) * count);
    pthread_mutex_unlock(&lock);
    for (uint32_t i = 0; i < count; i++)
        callbacks[i](image->header, image->slide);
    free(callbacks);
    // The loader maps, rebases and binds an image whole before it tells of
    // it: every state up to bound is passed at once.
    state_image_info info = { image->header, image->path, 0 };
    for (int state = state_mapped; state <= state_bound; state += 10)
        notify_state(state, 1, &info);
}

// Told as an image's initializers are about to run, its dependencies'
// having run: dyld's dependents-initialized state.
__attribute__((visibility("default")))
void perry_provider_image_init(const perry_image_info *image) {
    state_image_info info = { image->header, image->path, 0 };
    notify_state(state_dependents_initialized, 1, &info);
}

/// Mac OS X 10.5's way to hear of images, which its libobjc uses. A handler
/// for a state up to bound hears at once of every image already mapped (all
/// of them bound), a batch handler in one call; then of each image mapped
/// later. Handlers for later states hear of images that reach them after
/// they register: dependents-initialized as an image's initializers are
/// about to run. Initialized and terminated are never reached here (images
/// are never unloaded), and a handler's refusal of an image is ignored.
void darwin_dyld_register_image_state_change_handler(int state, bool batch, state_handler handler)
    DARWIN_SYMBOL(dyld_register_image_state_change_handler);
void darwin_dyld_register_image_state_change_handler(int state, bool batch, state_handler handler) {
    pthread_mutex_lock(&lock);
    state_handlers = realloc(state_handlers, sizeof(*state_handlers) * (state_handler_count + 1));
    state_handlers[state_handler_count].state = state;
    state_handlers[state_handler_count].batch = batch;
    state_handlers[state_handler_count].handler = handler;
    state_handler_count++;
    uint32_t count = state <= state_bound ? image_count : 0;
    state_image_info *info = malloc(sizeof(*info) * (count ? count : 1));
    for (uint32_t i = 0; i < count; i++)
        info[i] = (state_image_info){ images[i].header, images[i].path, 0 };
    pthread_mutex_unlock(&lock);
    if (count) {
        if (batch)
            handler(state, count, info);
        else
            for (uint32_t i = 0; i < count; i++)
                handler(state, 1, &info[i]);
    }
    free(info);
}

// The table is read under its lock: another thread mapping an image moves
// it (realloc) and shifts its entries.
uint32_t darwin_dyld_image_count(void) DARWIN_SYMBOL(_dyld_image_count);
uint32_t darwin_dyld_image_count(void) {
    pthread_mutex_lock(&lock);
    uint32_t count = image_count;
    pthread_mutex_unlock(&lock);
    return count;
}

const void *darwin_dyld_get_image_header(uint32_t index) DARWIN_SYMBOL(_dyld_get_image_header);
const void *darwin_dyld_get_image_header(uint32_t index) {
    pthread_mutex_lock(&lock);
    const void *header = index < image_count ? images[index].header : NULL;
    pthread_mutex_unlock(&lock);
    return header;
}

intptr_t darwin_dyld_get_image_vmaddr_slide(uint32_t index) DARWIN_SYMBOL(_dyld_get_image_vmaddr_slide);
intptr_t darwin_dyld_get_image_vmaddr_slide(uint32_t index) {
    pthread_mutex_lock(&lock);
    intptr_t slide = index < image_count ? images[index].slide : 0;
    pthread_mutex_unlock(&lock);
    return slide;
}

// Paths are never freed, so the one returned stays valid.
const char *darwin_dyld_get_image_name(uint32_t index) DARWIN_SYMBOL(_dyld_get_image_name);
const char *darwin_dyld_get_image_name(uint32_t index) {
    pthread_mutex_lock(&lock);
    const char *path = index < image_count ? images[index].path : NULL;
    pthread_mutex_unlock(&lock);
    return path;
}

/// Every symbol of the image holding `address`, bound now: images are bound
/// whole when they are mapped. Unity's player calls it at startup.
bool darwin_dyld_bind_fully_image_containing_address(const void *address) DARWIN_SYMBOL(_dyld_bind_fully_image_containing_address);
bool darwin_dyld_bind_fully_image_containing_address(const void *address) {
    (void)address;
    return true;
}

void darwin_dyld_register_func_for_add_image(image_callback callback) DARWIN_SYMBOL(_dyld_register_func_for_add_image);
void darwin_dyld_register_func_for_add_image(image_callback callback) {
    pthread_mutex_lock(&lock);
    added = realloc(added, sizeof(*added) * (added_count + 1));
    added[added_count++] = callback;
    uint32_t count = image_count;
    const void **headers = malloc(sizeof(*headers) * (count ? count : 1));
    intptr_t *slides = malloc(sizeof(*slides) * (count ? count : 1));
    for (uint32_t i = 0; i < count; i++) {
        headers[i] = images[i].header;
        slides[i] = images[i].slide;
    }
    pthread_mutex_unlock(&lock);
    for (uint32_t i = 0; i < count; i++)
        callback(headers[i], slides[i]);
    free(headers);
    free(slides);
}

/// Of a fat file's architectures (fields in this machine's byte order),
/// the one this CPU type runs best: its exact subtype, else the type's
/// generic one (subtype 0, or 3 for i386's CPU_SUBTYPE_I386_ALL), else
/// any of the type. Mac OS X 10.5's CoreFoundation picks a bundle's
/// executable with it.
typedef struct { int32_t cputype, cpusubtype; uint32_t offset, size, align; } darwin_fat_arch;
const darwin_fat_arch *darwin_NXFindBestFatArch(int32_t cputype, int32_t cpusubtype, const darwin_fat_arch *archs,
                                                uint32_t count) DARWIN_SYMBOL(NXFindBestFatArch);
const darwin_fat_arch *darwin_NXFindBestFatArch(int32_t cputype, int32_t cpusubtype, const darwin_fat_arch *archs,
                                                uint32_t count) {
    const darwin_fat_arch *generic = NULL, *any = NULL;
    for (uint32_t i = 0; i < count; i++) {
        if (archs[i].cputype != cputype)
            continue;
        int32_t subtype = archs[i].cpusubtype & 0x00ffffff;
        if (subtype == (cpusubtype & 0x00ffffff))
            return &archs[i];
        if (!generic && (subtype == 0 || (cputype == 7 && subtype == 3)))
            generic = &archs[i];
        if (!any)
            any = &archs[i];
    }
    return generic ? generic : any;
}

/// Whether dyld is there: it always is.
bool darwin_dyld_present(void) DARWIN_SYMBOL(_dyld_present);
bool darwin_dyld_present(void) { return true; }

// Images are never unloaded, so these callbacks are never called.
void darwin_dyld_register_func_for_remove_image(image_callback callback) DARWIN_SYMBOL(_dyld_register_func_for_remove_image);
void darwin_dyld_register_func_for_remove_image(image_callback callback) {
    pthread_mutex_lock(&lock);
    removed = realloc(removed, sizeof(*removed) * (removed_count + 1));
    removed[removed_count++] = callback;
    pthread_mutex_unlock(&lock);
}

// The executable's header: the image whose file type is MH_EXECUTE.
const void *darwin_NSGetMachExecuteHeader(void) DARWIN_SYMBOL(_NSGetMachExecuteHeader);
const void *darwin_NSGetMachExecuteHeader(void) {
    pthread_mutex_lock(&lock);
    const void *found = image_count ? images[0].header : NULL;
    for (uint32_t i = 0; i < image_count; i++) {
        const uint32_t *header = images[i].header;
        if (header && header[3] == 2) {
            found = header;
            break;
        }
    }
    pthread_mutex_unlock(&lock);
    return found;
}

// MARK: - Sections

// How far an image moved from where it was linked: its header's address
// less its __TEXT segment's.
static intptr_t image_slide(const void *header) {
    const uint8_t *command = perry_macho_commands(header);
    for (uint32_t i = 0; i < perry_macho_command_count(header); i++, command = perry_macho_next(command)) {
        perry_macho_segment segment;
        if (perry_macho_segment_at(command, &segment) && strncmp(segment.name, "__TEXT", 16) == 0)
            return (intptr_t)header - (intptr_t)segment.vmaddr;
    }
    return 0;
}

// A section's contents in a mapped image, and their size.
uint8_t *darwin_getsectiondata(const void *header, const char *segment, const char *section, unsigned long *size)
    DARWIN_SYMBOL(getsectiondata);
uint8_t *darwin_getsectiondata(const void *header, const char *segment, const char *section, unsigned long *size) {
    *size = 0;
    if (!header)
        return NULL;
    const uint8_t *command = perry_macho_commands(header);
    for (uint32_t i = 0; i < perry_macho_command_count(header); i++, command = perry_macho_next(command)) {
        perry_macho_segment found;
        if (!perry_macho_segment_at(command, &found) || strncmp(found.name, segment, 16) != 0)
            continue;
        for (uint32_t j = 0; j < found.section_count; j++) {
            uint64_t addr, length;
            const uint8_t *entry = perry_macho_section(&found, j, &addr, &length);
            if (strncmp((const char *)entry, section, 16) == 0) {
                *size = (unsigned long)length;
                return (uint8_t *)(uintptr_t)(addr + (uint64_t)image_slide(header));
            }
        }
    }
    return NULL;
}

// libmacho's older lookups, in the executable or a given header: a segment's
// load command, and a section's address as linked (not slid, as Darwin's
// own return it) and size. The _64 forms are a 64-bit image's.
static const uint8_t *segment_command(const void *header, const char *segment, perry_macho_segment *found) {
    if (!header)
        return NULL;
    const uint8_t *command = perry_macho_commands(header);
    for (uint32_t i = 0; i < perry_macho_command_count(header); i++, command = perry_macho_next(command))
        if (perry_macho_segment_at(command, found) && strncmp(found->name, segment, 16) == 0)
            return command;
    return NULL;
}

static char *section_data(const void *header, const char *segment, const char *section, unsigned long *size) {
    perry_macho_segment found;
    *size = 0;
    if (!segment_command(header, segment, &found))
        return NULL;
    for (uint32_t j = 0; j < found.section_count; j++) {
        uint64_t addr, length;
        const uint8_t *entry = perry_macho_section(&found, j, &addr, &length);
        if (strncmp((const char *)entry, section, 16) == 0) {
            *size = (unsigned long)length;
            return (char *)(uintptr_t)addr;
        }
    }
    return NULL;
}

// A section's entry in an image's load commands (struct section, or
// section_64 in a 64-bit image), as getsectbyname returns the executable's
// (mach.c has getsectbynamefromheader and its _64 form).
static const void *section_entry(const void *header, const char *segment, const char *section) {
    perry_macho_segment found;
    if (!segment_command(header, segment, &found))
        return NULL;
    for (uint32_t j = 0; j < found.section_count; j++) {
        uint64_t addr, length;
        const uint8_t *entry = perry_macho_section(&found, j, &addr, &length);
        if (strncmp((const char *)entry, section, 16) == 0)
            return entry;
    }
    return NULL;
}

const void *darwin_getsectbyname(const char *segment, const char *section) DARWIN_SYMBOL(getsectbyname);
const void *darwin_getsectbyname(const char *segment, const char *section) {
    return section_entry(darwin_NSGetMachExecuteHeader(), segment, section);
}

const void *darwin_getsegbyname(const char *segment) DARWIN_SYMBOL(getsegbyname);
const void *darwin_getsegbyname(const char *segment) {
    perry_macho_segment found;
    return segment_command(darwin_NSGetMachExecuteHeader(), segment, &found);
}

char *darwin_getsectdata(const char *segment, const char *section, unsigned long *size) DARWIN_SYMBOL(getsectdata);
char *darwin_getsectdata(const char *segment, const char *section, unsigned long *size) {
    return section_data(darwin_NSGetMachExecuteHeader(), segment, section, size);
}

char *darwin_getsectdatafromheader(const void *header, const char *segment, const char *section, uint32_t *size)
    DARWIN_SYMBOL(getsectdatafromheader);
char *darwin_getsectdatafromheader(const void *header, const char *segment, const char *section, uint32_t *size) {
    unsigned long length;
    char *data = header && !perry_macho_is64(header) ? section_data(header, segment, section, &length) : NULL;
    *size = data ? (uint32_t)length : 0;
    return data;
}

char *darwin_getsectdatafromheader_64(const void *header, const char *segment, const char *section, uint64_t *size)
    DARWIN_SYMBOL(getsectdatafromheader_64);
char *darwin_getsectdatafromheader_64(const void *header, const char *segment, const char *section, uint64_t *size) {
    unsigned long length;
    char *data = header && perry_macho_is64(header) ? section_data(header, segment, section, &length) : NULL;
    *size = data ? length : 0;
    return data;
}

// The Swift runtime's sections, which dyld finds for it by kind.
struct section_info { const void *buffer; size_t size; };

struct section_info darwin_dyld_lookup_section_info(const void *header, void *location, int kind)
    DARWIN_SYMBOL(_dyld_lookup_section_info);
struct section_info darwin_dyld_lookup_section_info(const void *header, void *location, int kind) {
    (void)location;
    static const char *const names[] = {
        "__swift5_protos", "__swift5_proto", "__swift5_types", "__swift5_replace", "__swift5_replac2",
        "__swift5_acfuncs",
    };
    struct section_info info = { NULL, 0 };
    if (kind >= 0 && (size_t)kind < sizeof(names) / sizeof(names[0])) {
        unsigned long size;
        info.buffer = darwin_getsectiondata(header, "__TEXT", names[kind], &size);
        info.size = size;
    }
    return info;
}

// MARK: - Addresses

// The loaded image whose segments hold `address`, or -1.
static int image_containing(const void *address) {
    uintptr_t target = (uintptr_t)address;
    for (uint32_t i = 0; i < image_count; i++) {
        const void *header = images[i].header;
        const uint8_t *command = perry_macho_commands(header);
        for (uint32_t c = 0; c < perry_macho_command_count(header); c++, command = perry_macho_next(command)) {
            perry_macho_segment segment;
            if (perry_macho_segment_at(command, &segment) && segment.filesize) {
                uintptr_t start = (uintptr_t)(segment.vmaddr + (uint64_t)images[i].slide);
                if (target >= start && target - start < segment.vmsize)
                    return (int)i;
            }
        }
    }
    return -1;
}

const char *darwin_dyld_image_path_containing_address(const void *address) DARWIN_SYMBOL(dyld_image_path_containing_address);
const char *darwin_dyld_image_path_containing_address(const void *address) {
    pthread_mutex_lock(&lock);
    int index = image_containing(address);
    const char *path = index < 0 ? NULL : images[index].path;
    pthread_mutex_unlock(&lock);
    return path;
}

const void *darwin_dyld_image_header_containing_address(const void *address) DARWIN_SYMBOL(dyld_image_header_containing_address);
const void *darwin_dyld_image_header_containing_address(const void *address) {
    pthread_mutex_lock(&lock);
    int index = image_containing(address);
    const void *header = index < 0 ? NULL : images[index].header;
    pthread_mutex_unlock(&lock);
    return header;
}

// The defined symbol nearest at or below an address in a Mach-O image, as
// dyld's dladdr finds it: from the image's symbol table (LC_SYMTAB), whose
// file offsets are in __LINKEDIT. External and private symbols both count;
// stabs and undefined ones don't. Names keep their leading underscore off,
// as Darwin gives them ("_mh_execute_header" for __mh_execute_header).
static void nearest_symbol(const void *header, intptr_t slide, const void *address, const char **name, void **symbol) {
    const uint32_t *mach = header;
    bool wide = mach[0] == 0xfeedfacf;
    const uint8_t *command = (const uint8_t *)header + (wide ? 32 : 28);
    const uint32_t *symtab = NULL;
    uint64_t linkedit_address = 0, linkedit_offset = 0;
    bool linkedit = false;
    for (uint32_t i = 0; i < mach[4]; i++) {
        const uint32_t *words = (const uint32_t *)command;
        if (words[0] == 0x2 /* LC_SYMTAB */)
            symtab = words;
        if (words[0] == 0x19 /* LC_SEGMENT_64 */ && strncmp((const char *)command + 8, "__LINKEDIT", 16) == 0) {
            memcpy(&linkedit_address, command + 24, 8);
            memcpy(&linkedit_offset, command + 40, 8);
            linkedit = true;
        }
        if (words[0] == 0x1 /* LC_SEGMENT */ && strncmp((const char *)command + 8, "__LINKEDIT", 16) == 0) {
            linkedit_address = words[6];
            linkedit_offset = words[8];
            linkedit = true;
        }
        command += words[1];
    }
    if (!symtab || !linkedit)
        return;
    const uint8_t *base = (const uint8_t *)(uintptr_t)(linkedit_address - linkedit_offset + (uint64_t)slide);
    const uint8_t *entries = base + symtab[2];
    const char *strings = (const char *)(base + symtab[4]);
    size_t entry_size = wide ? 16 : 12;
    uintptr_t target = (uintptr_t)address, best = 0;
    const char *best_name = NULL;
    for (uint32_t i = 0; i < symtab[3]; i++) {
        const uint8_t *entry = entries + (size_t)i * entry_size;
        uint32_t string;
        memcpy(&string, entry, 4);
        uint8_t type = entry[4];
        if ((type & 0xe0) /* N_STAB */ || (type & 0x0e) != 0x0e /* N_SECT */)
            continue;
        uint64_t value = 0;
        if (wide)
            memcpy(&value, entry + 8, 8);
        else {
            uint32_t narrow;
            memcpy(&narrow, entry + 8, 4);
            value = narrow;
        }
        uintptr_t location = (uintptr_t)(value + (uint64_t)slide);
        if (location <= target && location >= best && string < symtab[5]) {
            best = location;
            best_name = strings + string;
        }
    }
    if (!best_name)
        return;
    *name = best_name[0] == '_' ? best_name + 1 : best_name;
    *symbol = (void *)best;
}

// Dl_info has the same layout on both. A Mach-O image is named by its path,
// with the nearest symbol from its symbol table; anything else is glibc's to
// describe.
// The name a framework of the system gives itself (LC_ID_DYLIB), for one
// loaded as a Mach-O from the Swift runtime's NativeFrameworks in place of
// the system's: a program asking where AppKit's code is hears the system's
// path, /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit, as
// on a Mac, not the file standing for it. NULL for any other image.
static const char *system_install_name(const char *path, const void *header) {
    if (!path || !strstr(path, "/NativeFrameworks/"))
        return NULL;
    const uint32_t *mach = header;
    const uint8_t *command = (const uint8_t *)header + (mach[0] == 0xfeedfacf ? 32 : 28);
    for (uint32_t i = 0; i < mach[4]; i++) {
        const uint32_t *words = (const uint32_t *)command;
        if (words[0] == 0xd /* LC_ID_DYLIB */) {
            const char *name = (const char *)command + words[2];
            return strncmp(name, "/System/Library/", 16) == 0 ? name : NULL;
        }
        command += words[1];
    }
    return NULL;
}

int darwin_dladdr(const void *address, Dl_info *info) DARWIN_SYMBOL(dladdr);
int darwin_dladdr(const void *address, Dl_info *info) {
    pthread_mutex_lock(&lock);
    int index = image_containing(address);
    if (index >= 0) {
        const char *system = system_install_name(images[index].path, images[index].header);
        info->dli_fname = system ? system : images[index].path;
        info->dli_fbase = (void *)images[index].header;
        info->dli_sname = NULL;
        info->dli_saddr = NULL;
        nearest_symbol(images[index].header, images[index].slide, address, &info->dli_sname, &info->dli_saddr);
    }
    pthread_mutex_unlock(&lock);
    return index >= 0 ? 1 : dladdr(address, info);
}

// MARK: - Versions

// The executable's first load command: after a 64-bit header's 32 bytes,
// or a 32-bit one's 28.
static const uint8_t *first_load_command(const uint32_t *mach) {
    return (const uint8_t *)mach + (mach[0] == 0xfeedfacf ? 32 : 28);
}

// The executable's SDK, as dyld_get_program_sdk_version gives it: from
// LC_BUILD_VERSION, or the older LC_VERSION_MIN_IPHONEOS and
// LC_VERSION_MIN_MACOSX; 0 for programs linked before those (Mac OS X 10.6
// and earlier).
static uint32_t program_sdk(void) {
    const uint32_t *mach = darwin_NSGetMachExecuteHeader();
    if (!mach)
        return 0;
    const uint8_t *command = first_load_command(mach);
    for (uint32_t i = 0; i < mach[4]; i++) {
        const uint32_t *words = (const uint32_t *)command;
        if (words[0] == 0x32 /* LC_BUILD_VERSION */)
            return words[4];
        if (words[0] == 0x25 /* LC_VERSION_MIN_IPHONEOS */ || words[0] == 0x24 /* LC_VERSION_MIN_MACOSX */)
            return words[3];
        command += words[1];
    }
    return 0;
}

uint32_t darwin_dyld_get_program_sdk_version(void) DARWIN_SYMBOL(dyld_get_program_sdk_version);
uint32_t darwin_dyld_get_program_sdk_version(void) { return program_sdk(); }

/// The system's version, as libSystem gives it to the Swift runtime for
/// availability checks: the SDK the program was built with (as
/// NSProcessInfo's is), or iOS 18 without one.
typedef struct { unsigned major, minor, patch; } darwin_os_system_version;

int darwin_os_system_version_get_current_version(darwin_os_system_version *version)
    DARWIN_SYMBOL(os_system_version_get_current_version);
int darwin_os_system_version_get_current_version(darwin_os_system_version *version) {
    if (!version) return 22;
    uint32_t sdk = program_sdk();
    if (!sdk) sdk = 18u << 16;
    *version = (darwin_os_system_version){ sdk >> 16, (sdk >> 8) & 0xff, sdk & 0xff };
    return 0;
}

// Whether the program was built with an SDK at least `version`: a
// platform's own version, or a yearly set of them (platform 0xffffffff,
// version year << 16 | month << 8 | day), whose iOS version is the year
// less 2006.
typedef struct { uint32_t platform; uint32_t version; } build_version;

// The executable's minimum OS version, from the same load commands.
static uint32_t program_minos(void) {
    const uint32_t *mach = darwin_NSGetMachExecuteHeader();
    if (!mach)
        return 0;
    const uint8_t *command = first_load_command(mach);
    for (uint32_t i = 0; i < mach[4]; i++) {
        const uint32_t *words = (const uint32_t *)command;
        if (words[0] == 0x32 /* LC_BUILD_VERSION */)
            return words[3];
        if (words[0] == 0x25 /* LC_VERSION_MIN_IPHONEOS */ || words[0] == 0x24 /* LC_VERSION_MIN_MACOSX */)
            return words[2];
        command += words[1];
    }
    return 0;
}

bool darwin_dyld_program_sdk_at_least(build_version version) DARWIN_SYMBOL(dyld_program_sdk_at_least);
bool darwin_dyld_program_sdk_at_least(build_version version) {
    uint32_t wanted = version.version;
    if (version.platform == 0xffffffff)
        wanted = ((version.version >> 16) - 2006) << 16;
    return program_sdk() >= wanted;
}

bool darwin_dyld_program_minos_at_least(build_version version) DARWIN_SYMBOL(dyld_program_minos_at_least);
bool darwin_dyld_program_minos_at_least(build_version version) {
    uint32_t wanted = version.version;
    if (version.platform == 0xffffffff)
        wanted = ((version.version >> 16) - 2006) << 16;
    return program_minos() >= wanted;
}

// The OS is as new as anything a program checks for with @available,
// unless PERRY_OS_VERSION names the iOS version to be ("13.7"): for a
// program whose code for newer systems needs what isn't here, when it
// also runs on older ones.
bool darwin_availability_version_check(uint32_t count, const build_version *versions) DARWIN_SYMBOL(_availability_version_check);
bool darwin_availability_version_check(uint32_t count, const build_version *versions) {
    static uint32_t limit;
    static bool read;
    if (!read) {
        const char *setting = getenv("PERRY_OS_VERSION");
        unsigned major = 0, minor = 0, patch = 0;
        if (setting && sscanf(setting, "%u.%u.%u", &major, &minor, &patch) >= 1)
            limit = major << 16 | (minor & 0xff) << 8 | (patch & 0xff);
        read = true;
    }
    if (!limit)
        return true;
    for (uint32_t i = 0; i < count; i++)
        if (versions[i].version > limit)
            return false;
    return true;
}

// MARK: - Shared cache

// There is no shared cache, and nothing is prebuilt in it: no Objective-C
// or Swift optimizations, no prespecialized Swift metadata.
const void *darwin_dyld_get_shared_cache_range(size_t *length) DARWIN_SYMBOL(_dyld_get_shared_cache_range);
const void *darwin_dyld_get_shared_cache_range(size_t *length) {
    *length = 0;
    return NULL;
}

// Whether a system library is there though no file is: here, one dlopen
// answers for. Programs (Python's ctypes, for one) ask before they open it,
// and call this weakly without checking that it exists.
void *darwin_dlopen(const char *path, int mode) DARWIN_SYMBOL(dlopen);
bool darwin_dyld_shared_cache_contains_path(const char *path) DARWIN_SYMBOL(_dyld_shared_cache_contains_path);
bool darwin_dyld_shared_cache_contains_path(const char *path) {
    if (!path || (strncmp(path, "/usr/lib/", 9) != 0 && strncmp(path, "/System/", 8) != 0))
        return false;
    return darwin_dlopen(path, 1 /* RTLD_LAZY */) != NULL;
}

bool darwin_dyld_shared_cache_some_image_overridden(void) DARWIN_SYMBOL(dyld_shared_cache_some_image_overridden);
bool darwin_dyld_shared_cache_some_image_overridden(void) { return false; }

bool darwin_dyld_is_preoptimized_objc_image_loaded(const void *header) DARWIN_SYMBOL(_dyld_is_preoptimized_objc_image_loaded);
bool darwin_dyld_is_preoptimized_objc_image_loaded(const void *header) {
    (void)header;
    return false;
}

const void *darwin_dyld_get_swift_prespecialized_data(void) DARWIN_SYMBOL(_dyld_get_swift_prespecialized_data);
const void *darwin_dyld_get_swift_prespecialized_data(void) { return NULL; }

const void *darwin_dyld_find_pointer_hash_table_entry(const void *table, const void *key, size_t count, const void **keys)
    DARWIN_SYMBOL(_dyld_find_pointer_hash_table_entry);
const void *darwin_dyld_find_pointer_hash_table_entry(const void *table, const void *key, size_t count, const void **keys) {
    (void)table, (void)key, (void)count, (void)keys;
    return NULL;
}

// A handle's image, for libraries opened as Mach-O: none are, as dlopen
// finds symbols through the loader.
const void *darwin_dyld_get_dlopen_image_header(void *handle) DARWIN_SYMBOL(_dyld_get_dlopen_image_header);
const void *darwin_dyld_get_dlopen_image_header(void *handle) {
    (void)handle;
    return NULL;
}

// MARK: - <mach-o/utils.h>

// The architecture's name for a CPU type and subtype, as lipo and arch
// spell them; NULL for one unknown.
const char *darwin_macho_arch_name_for_cpu_type(int32_t type, int32_t subtype) DARWIN_SYMBOL(macho_arch_name_for_cpu_type);
const char *darwin_macho_arch_name_for_cpu_type(int32_t type, int32_t subtype) {
    subtype &= 0x00ffffff;
    switch ((uint32_t)type) {
        case 0x0100000c: return subtype == 2 ? "arm64e" : "arm64";
        case 0x0200000c: return "arm64_32";
        case 0x01000007: return subtype == 8 ? "x86_64h" : "x86_64";
        case 7: return "i386";
        case 12:
            switch (subtype) {
                case 6: return "armv6";
                case 9: return "armv7";
                case 11: return "armv7s";
                case 12: return "armv7k";
                default: return "arm";
            }
        default: return NULL;
    }
}

// The architecture's name for an image, from the CPU type and subtype its
// header begins with after the magic number; the program's own for NULL.
const char *darwin_macho_arch_name_for_mach_header(const void *header) DARWIN_SYMBOL(macho_arch_name_for_mach_header);
const char *darwin_macho_arch_name_for_mach_header(const void *header) {
    if (header == NULL) header = darwin_NSGetMachExecuteHeader();
    if (header == NULL) return NULL;
    const int32_t *words = header;
    return darwin_macho_arch_name_for_cpu_type(words[1], words[2]);
}

// The legacy module API, for clients that open a Mach-O library by path and
// use its header as the handle for subsequent symbol lookup.
static const void *image_at_path(const char *path) {
    const void *header = NULL;
    pthread_mutex_lock(&lock);
    for (uint32_t i = 0; i < image_count; i++) {
        if (strcmp(path, images[i].path) == 0) {
            header = images[i].header;
            break;
        }
    }
    pthread_mutex_unlock(&lock);
    return header;
}

// An ELF compatibility provider has no Mach-O image to expose. The
// deprecated API only needs its Mach-O header as an opaque symbol handle.
struct provider_image {
    struct provider_image *next;
    char *path;
    uint32_t header[8];
};

static struct provider_image *provider_images;

static const void *provider_image_handle(const char *path, bool create) {
    const uint32_t *main_header = create ? darwin_NSGetMachExecuteHeader() : NULL;
    pthread_mutex_lock(&lock);
    struct provider_image *entry = provider_images;
    while (entry && strcmp(entry->path, path) != 0)
        entry = entry->next;
    if (!entry && main_header) {
        entry = calloc(1, sizeof(*entry));
        if (entry) {
            entry->path = strdup(path);
            if (!entry->path) {
                free(entry);
                entry = NULL;
            } else {
                memcpy(entry->header, main_header, 3 * sizeof(uint32_t));
                entry->header[3] = 6;    // MH_DYLIB
                entry->next = provider_images;
                provider_images = entry;
            }
        }
    }
    pthread_mutex_unlock(&lock);
    return entry ? entry->header : NULL;
}

static const void *add_image_at_path(const char *path, bool only_if_loaded) {
    const void *header = image_at_path(path);
    bool provider = false;
    if (!header) header = provider_image_handle(path, false);
    if (!header) {
        char *resolved = realpath(path, NULL);
        if (resolved) header = image_at_path(resolved);
        if (!header && !only_if_loaded && perry_system_load_library) {
            const char *candidate = resolved ? resolved : path;
            if (perry_system_load_library(candidate)) {
                header = image_at_path(candidate);
                provider = !header;
            }
        }
        free(resolved);
    }
    // The app runs with its container in HOME. Absolute Darwin paths
    // absent from the host can name libraries inside that container.
    const char *root = getenv("HOME");
    if (!header && root && *root && path[0] == '/') {
        char candidate[PATH_MAX];
        int length = snprintf(candidate, sizeof(candidate), "%s%s", root, path);
        if (length > 0 && (size_t)length < sizeof(candidate)) {
            char *resolved = realpath(candidate, NULL);
            if (resolved) {
                header = image_at_path(resolved);
                if (!header && !only_if_loaded && perry_system_load_library &&
                    perry_system_load_library(resolved))
                    header = image_at_path(resolved);
                free(resolved);
            }
        }
    }
    if (header) return header;
    if (provider) return provider_image_handle(path, true);
    return NULL;
}

const void *darwin_NSAddImage(const char *path, uint32_t options) DARWIN_SYMBOL(NSAddImage);
const void *darwin_NSAddImage(const char *path, uint32_t options) {
    const uint32_t return_on_error = 1, with_searching = 2, only_if_loaded = 4;
    if (path && *path) {
        const void *header = add_image_at_path(path, options & only_if_loaded);
        if (header) return header;
        // An old framework client can pass a name such as
        // QuartzCore.framework/QuartzCore and ask dyld to search for it.
        if ((options & with_searching) && path[0] != '/' && strstr(path, ".framework/")) {
            char candidate[PATH_MAX];
            int length = snprintf(candidate, sizeof(candidate), "/System/Library/Frameworks/%s", path);
            if (length > 0 && (size_t)length < sizeof(candidate))
                header = add_image_at_path(candidate, options & only_if_loaded);
            if (header) return header;
        }
    }
    if (!(options & (return_on_error | only_if_loaded))) {
        fprintf(stderr, "perry: NSAddImage: cannot load %s\n", path ? path : "(null)");
        abort();
    }
    return NULL;
}

void *darwin_dlsym(void *handle, const char *symbol) DARWIN_SYMBOL(dlsym);

void *darwin_NSLookupSymbolInImage(const void *header, const char *name, uint32_t options)
    DARWIN_SYMBOL(NSLookupSymbolInImage);
void *darwin_NSLookupSymbolInImage(const void *header, const char *name, uint32_t options) {
    const char *path = NULL;
    if (header && name && perry_system_lookup) {
        pthread_mutex_lock(&lock);
        for (uint32_t i = 0; i < image_count; i++) {
            if (images[i].header == header) {
                path = images[i].path;
                break;
            }
        }
        for (struct provider_image *entry = provider_images; !path && entry; entry = entry->next)
            if (entry->header == header) path = entry->path;
        pthread_mutex_unlock(&lock);
    }
    void *symbol = path ? perry_system_lookup(path, name) : NULL;
    if (!symbol && !(options & 4)) {
        fprintf(stderr, "perry: NSLookupSymbolInImage: cannot find %s\n", name ? name : "(null)");
        abort();
    }
    return symbol;
}

void *darwin_NSAddressOfSymbol(void *symbol) DARWIN_SYMBOL(NSAddressOfSymbol);
void *darwin_NSAddressOfSymbol(void *symbol) { return symbol; }

bool darwin_NSIsSymbolNameDefinedInImage(const void *header, const char *name) DARWIN_SYMBOL(NSIsSymbolNameDefinedInImage);
bool darwin_NSIsSymbolNameDefinedInImage(const void *header, const char *name) {
    return darwin_NSLookupSymbolInImage(header, name, 4 /* RETURN_ON_ERROR */) != NULL;
}

// The older calls, which name a symbol as the linker does, with its
// underscore, in any loaded image. An address stands for the symbol, as
// NSAddressOfSymbol has it.
static void *symbol_in_any_image(const char *name) {
    if (!name) return NULL;
    return darwin_dlsym((void *)-2 /* RTLD_DEFAULT */, name[0] == '_' ? name + 1 : name);
}

bool darwin_NSIsSymbolNameDefined(const char *name) DARWIN_SYMBOL(NSIsSymbolNameDefined);
bool darwin_NSIsSymbolNameDefined(const char *name) { return symbol_in_any_image(name) != NULL; }

void *darwin_NSLookupAndBindSymbol(const char *name) DARWIN_SYMBOL(NSLookupAndBindSymbol);
void *darwin_NSLookupAndBindSymbol(const char *name) { return symbol_in_any_image(name); }

// The object file calls, the older way to load a bundle: the file is read
// for its type, and linking it loads it as NSAddImage does, the module being
// its header.
enum { object_file_failure = 0, object_file_success = 1, object_file_inappropriate = 2 };

// A universal file's header is big-endian whatever the host.
static uint32_t big_endian_word(uint32_t word) {
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
    return word;
#else
    return __builtin_bswap32(word);
#endif
}

// The Mach-O file type of the program's slice, 0 for a file without one.
static uint32_t macho_file_type(const char *path) {
    FILE *file = fopen(path, "rb");
    if (!file) return 0;
    uint32_t words[4] = {0}, type = 0;
    if (fread(words, 4, 4, file) == 4) {
        if (words[0] == 0xfeedface || words[0] == 0xfeedfacf) {
            type = words[3];
        } else if (big_endian_word(words[0]) == 0xcafebabe) {
            // A universal file: slices of CPU type, subtype, offset,
            // size and alignment.
            const uint32_t *main_header = darwin_NSGetMachExecuteHeader();
            uint32_t count = big_endian_word(words[1]);
            for (uint32_t i = 0; main_header && i < count && i < 16; i++) {
                uint32_t slice[3], header[4];
                if (fseek(file, 8 + 20 * (long)i, SEEK_SET) != 0 || fread(slice, 4, 3, file) != 3) break;
                if (big_endian_word(slice[0]) != main_header[1]) continue;
                if (fseek(file, (long)big_endian_word(slice[2]), SEEK_SET) == 0 && fread(header, 4, 4, file) == 4)
                    type = header[3];
                break;
            }
        }
    }
    fclose(file);
    return type;
}

// The path the last failed link was of, for NSLinkEditError.
static __thread char link_error_path[PATH_MAX];

int darwin_NSCreateObjectFileImageFromFile(const char *path, void **image)
    DARWIN_SYMBOL(NSCreateObjectFileImageFromFile);
int darwin_NSCreateObjectFileImageFromFile(const char *path, void **image) {
    if (!path || !image) return object_file_failure;
    uint32_t type = macho_file_type(path);
    if (type == 0) return object_file_failure;
    if (type != 8 /* MH_BUNDLE */) return object_file_inappropriate;
    *image = strdup(path);
    return *image ? object_file_success : object_file_failure;
}

bool darwin_NSDestroyObjectFileImage(void *image) DARWIN_SYMBOL(NSDestroyObjectFileImage);
bool darwin_NSDestroyObjectFileImage(void *image) {
    free(image);
    return true;
}

void *darwin_NSLinkModule(void *image, const char *name, uint32_t options) DARWIN_SYMBOL(NSLinkModule);
void *darwin_NSLinkModule(void *image, const char *name, uint32_t options) {
    const void *header = image ? add_image_at_path(image, false) : NULL;
    if (!header) {
        snprintf(link_error_path, sizeof(link_error_path), "%s", image ? (const char *)image : "");
        if (!(options & 4 /* RETURN_ON_ERROR */)) {
            fprintf(stderr, "perry: NSLinkModule: cannot load %s\n", name ? name : "(null)");
            abort();
        }
    }
    return (void *)header;
}

// A loaded image stays loaded.
bool darwin_NSUnLinkModule(void *module, uint32_t options) DARWIN_SYMBOL(NSUnLinkModule);
bool darwin_NSUnLinkModule(void *module, uint32_t options) { return module != NULL; }

void *darwin_NSLookupSymbolInModule(void *module, const char *name) DARWIN_SYMBOL(NSLookupSymbolInModule);
void *darwin_NSLookupSymbolInModule(void *module, const char *name) {
    return module ? darwin_NSLookupSymbolInImage(module, name, 4 /* RETURN_ON_ERROR */) : NULL;
}

// NSLinkEditOtherError, of the file the last failed link was of.
void darwin_NSLinkEditError(int *kind, int *number, const char **file, const char **message)
    DARWIN_SYMBOL(NSLinkEditError);
void darwin_NSLinkEditError(int *kind, int *number, const char **file, const char **message) {
    if (kind) *kind = 4;
    if (number) *number = 0;
    if (file) *file = link_error_path;
    if (message) *message = link_error_path[0] ? "the image cannot be loaded" : "";
}

const char *darwin_NSLibraryNameForModule(void *module) DARWIN_SYMBOL(NSLibraryNameForModule);
const char *darwin_NSLibraryNameForModule(void *module) {
    Dl_info info;
    return module && darwin_dladdr(module, &info) ? info.dli_fname : NULL;
}

// The module a symbol's address is in; the address stands for it too.
void *darwin_NSModuleForSymbol(void *symbol) DARWIN_SYMBOL(NSModuleForSymbol);
void *darwin_NSModuleForSymbol(void *symbol) { return symbol; }
