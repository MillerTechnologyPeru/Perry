// Link only into libperry-c++. A Darwin app can put its allocator first
// in the zone list and delete a string's buffer in its own inline code.
// The out-of-line libc++ operations must then use the same heap.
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

extern "C" {
void *__real__Znwm(size_t);
void __real__ZdlPv(void *);
void __real__ZdlPvm(void *, size_t);

void *__wrap__Znwm(size_t size) {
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
    if (!releaseFromZone(block)) __real__ZdlPv(block);
}

void __wrap__ZdlPvm(void *block, size_t size) {
    if (!releaseFromZone(block)) __real__ZdlPvm(block, size);
}
}
