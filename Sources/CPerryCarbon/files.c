// What is left of Carbon's File Manager in C: FNNotify. The rest, FSSpecs,
// files opened by reference number, folders' items and the parameter-block
// calls of the original File Manager, is PerryCarbon's Files*.swift.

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

OSStatus carbon_FNNotify(const FSRef *ref, uint32_t message, uint32_t flags) CARBON_SYMBOL(FNNotify);
OSStatus carbon_FNNotify(const FSRef *ref, uint32_t message, uint32_t flags) {
    if (!ref || message != 1 || flags) return paramErr;
    int32_t (*make_path)(const FSRef *, char *, uint32_t) = carbon_function(CORESERVICES, "_FSRefMakePath");
    char path[PATH_MAX];
    if (!make_path) return unimpErr;
    // Linux file monitors receive the underlying directory changes.
    return make_path(ref, path, sizeof path);
}
