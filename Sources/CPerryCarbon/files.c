// The rest of Carbon's File Manager, over CoreServices' FSRefs (which name
// paths): FSSpecs, which name an item by its volume, its folder's ID and its
// name; files opened by reference number and read and written through it,
// as forks or the original way; folders' items, one by one or in bulk; and
// the parameter-block calls of the original File Manager. Aliases and
// catalog information are CoreServices'. There is one
// volume, "Macintosh HD" (-100), the root of the file system, and folder
// IDs are folders' inodes, as CoreServices' catalog information gives them
// (the root's is 2, as HFS's is). There are no resource forks: a resource
// fork opens empty.

#include "PerryCarbon.h"

#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <time.h>
#include <unistd.h>

#pragma pack(push, 2)
typedef struct {
    void *queue_link;
    int16_t queue_type, trap;
    void *command, *completion;
    volatile OSErr result;
    const uint8_t *name_ptr;
    int16_t volume, reserved1;
    uint8_t reserved2, reserved3;
    const FSRef *ref;
    uint32_t which_info;
    void *catalog_info;
    unsigned long name_length;
    const uint16_t *name;
    int32_t directory;
    FSSpec *spec;
    FSRef *parent_ref, *new_ref;
    uint32_t encoding_hint;
    HFSUniStr255 *out_name;
} CarbonFSRefParam;
#pragma pack(pop)

OSErr carbon_PBGetCatalogInfoSync(CarbonFSRefParam *block) CARBON_SYMBOL(PBGetCatalogInfoSync);
OSErr carbon_PBGetCatalogInfoSync(CarbonFSRefParam *block) {
    if (!block) return paramErr;
    OSErr (*get_catalog)(const FSRef *, uint32_t, void *, HFSUniStr255 *, FSSpec *, FSRef *) =
        carbon_function(CORESERVICES, "_FSGetCatalogInfo");
    block->completion = NULL;
    block->result = get_catalog ? get_catalog(block->ref, block->which_info, block->catalog_info, block->out_name,
                                             block->spec, block->parent_ref) : unimpErr;
    return block->result;
}

OSErr carbon_PBMakeFSRefSync(CarbonFSRefParam *block) CARBON_SYMBOL(PBMakeFSRefSync);
OSErr carbon_PBMakeFSRefSync(CarbonFSRefParam *block) {
    if (!block) return paramErr;
    OSErr (*make_spec)(int16_t, int32_t, const uint8_t *, FSSpec *) = carbon_function(CORESERVICES, "_FSMakeFSSpec");
    OSErr (*make_ref)(const FSSpec *, FSRef *) = carbon_function(CORESERVICES, "_FSpMakeFSRef");
    block->completion = NULL;
    FSSpec spec;
    OSErr status = make_spec && make_ref
        ? make_spec(block->volume, block->directory, block->name_ptr, &spec) : unimpErr;
    if (status == noErr) status = make_ref(&spec, block->new_ref);
    return block->result = status;
}

OSStatus carbon_FNNotify(const FSRef *ref, uint32_t message, uint32_t flags) CARBON_SYMBOL(FNNotify);
OSStatus carbon_FNNotify(const FSRef *ref, uint32_t message, uint32_t flags) {
    if (!ref || message != 1 || flags) return paramErr;
    int32_t (*make_path)(const FSRef *, char *, uint32_t) = carbon_function(CORESERVICES, "_FSRefMakePath");
    char path[PATH_MAX];
    if (!make_path) return unimpErr;
    // Linux file monitors receive the underlying directory changes.
    return make_path(ref, path, sizeof path);
}
