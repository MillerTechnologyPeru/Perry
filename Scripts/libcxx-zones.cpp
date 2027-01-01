// Link only into libperry-c++. What a Darwin app's inline code allocates,
// out-of-line libc++ operations free, and the other way about, so the two
// must use the same heap. An app chooses it in one of two ways: it defines
// operator new and delete, which on Darwin replace libc++'s for every
// library (Unity's player does), or it puts its allocator first in the zone
// list.
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <new>

namespace {
using Zone = void *;
int (*zones)(unsigned, void *, uintptr_t **, unsigned *);
Zone (*defaultZone)();
Zone (*owner)(const void *);
void *(*allocate)(Zone, size_t);
void (*release)(Zone, void *);

__attribute__((constructor)) void loadZones() {
    const char *enabled = std::getenv("PERRY_CXX_MALLOC_ZONES");
    if (!enabled || std::strcmp(enabled, "1") != 0) return;
    // The System provider owns the registry. Never create a second one.
    void *system = dlopen("libPerrySystem.so", RTLD_NOLOAD | RTLD_NOW);
    if (!system) return;
    defaultZone = reinterpret_cast<decltype(defaultZone)>(dlsym(system, "_malloc_default_zone"));
    owner = reinterpret_cast<decltype(owner)>(dlsym(system, "_malloc_zone_from_ptr"));
    allocate = reinterpret_cast<decltype(allocate)>(dlsym(system, "_malloc_zone_malloc"));
    release = reinterpret_cast<decltype(release)>(dlsym(system, "_malloc_zone_free"));
    if (defaultZone && owner && allocate && release)
        zones = reinterpret_cast<decltype(zones)>(dlsym(system, "_malloc_get_all_zones"));
}
}

/// The operators the app defines, those it doesn't null: libPerryCXX gives
/// them before the app's code runs (program_operators in its provider.c).
struct Operators {
    void *(*allocate)(size_t);
    void (*release)(void *);
    void (*releaseSized)(void *, size_t);
    void *(*allocateArray)(size_t);
    void (*releaseArray)(void *);
    void *(*allocateAligned)(size_t, std::align_val_t);
    void (*releaseAligned)(void *, std::align_val_t);
    void (*releaseAlignedSized)(void *, size_t, std::align_val_t);
    void *(*allocateAlignedArray)(size_t, std::align_val_t);
    void (*releaseAlignedArray)(void *, std::align_val_t);
};
static Operators program;

extern "C" {
__attribute__((visibility("default"))) void perry_cxx_use_operators(const Operators *operators) { program = *operators; }

void *__real__Znwm(size_t);
void __real__ZdlPv(void *);
void __real__ZdlPvm(void *, size_t);
void *__real__Znam(size_t);
void __real__ZdaPv(void *);
void *__real__ZnwmSt11align_val_t(size_t, std::align_val_t);
void __real__ZdlPvSt11align_val_t(void *, std::align_val_t);
void __real__ZdlPvmSt11align_val_t(void *, size_t, std::align_val_t);
void *__real__ZnamSt11align_val_t(size_t, std::align_val_t);
void __real__ZdaPvSt11align_val_t(void *, std::align_val_t);

void *__wrap__Znwm(size_t size) {
    if (program.allocate) return program.allocate(size);
    uintptr_t *list;
    unsigned count;
    if (zones && !zones(0, nullptr, &list, &count) && count && reinterpret_cast<Zone>(list[0]) != defaultZone()) {
        if (void *block = allocate(reinterpret_cast<Zone>(list[0]), size ? size : 1)) return block;
        throw std::bad_alloc();
    }
    return __real__Znwm(size);
}

// Preexisting allocations still belong to the original heap.
static bool releaseFromZone(void *block) {
    if (!zones || !block) return false;
    Zone zone = owner(block);
    if (!zone || zone == defaultZone()) return false;
    release(zone, block);
    return true;
}

void __wrap__ZdlPv(void *block) {
    if (program.release) return program.release(block);
    if (!releaseFromZone(block)) __real__ZdlPv(block);
}

// The sized forms call the plain ones unless the app defines them too.
void __wrap__ZdlPvm(void *block, size_t size) {
    if (program.releaseSized) return program.releaseSized(block, size);
    if (program.release) return program.release(block);
    if (!releaseFromZone(block)) __real__ZdlPvm(block, size);
}

void *__wrap__Znam(size_t size) { return program.allocateArray ? program.allocateArray(size) : __real__Znam(size); }
void __wrap__ZdaPv(void *block) { program.releaseArray ? program.releaseArray(block) : __real__ZdaPv(block); }

void *__wrap__ZnwmSt11align_val_t(size_t size, std::align_val_t alignment) {
    return program.allocateAligned ? program.allocateAligned(size, alignment) : __real__ZnwmSt11align_val_t(size, alignment);
}
void __wrap__ZdlPvSt11align_val_t(void *block, std::align_val_t alignment) {
    program.releaseAligned ? program.releaseAligned(block, alignment) : __real__ZdlPvSt11align_val_t(block, alignment);
}
void __wrap__ZdlPvmSt11align_val_t(void *block, size_t size, std::align_val_t alignment) {
    if (program.releaseAlignedSized) return program.releaseAlignedSized(block, size, alignment);
    if (program.releaseAligned) return program.releaseAligned(block, alignment);
    __real__ZdlPvmSt11align_val_t(block, size, alignment);
}
void *__wrap__ZnamSt11align_val_t(size_t size, std::align_val_t alignment) {
    return program.allocateAlignedArray ? program.allocateAlignedArray(size, alignment) : __real__ZnamSt11align_val_t(size, alignment);
}
void __wrap__ZdaPvSt11align_val_t(void *block, std::align_val_t alignment) {
    program.releaseAlignedArray ? program.releaseAlignedArray(block, alignment) : __real__ZdaPvSt11align_val_t(block, alignment);
}
}
