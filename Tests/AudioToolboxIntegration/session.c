#include "PerryAudioToolbox.h"
#include "perry_interface.h"
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint32_t preference = FOURCC('h','w','s','r');
static int (*removeMatching)(uint32_t, void (*)(void *,uint32_t,uint32_t,const void *), void *);
static void changed(void *user, uint32_t id, uint32_t size, const void *data) {
    assert(id == preference && size == sizeof(double));
    memcpy(user, data, size);
    assert(!removeMatching(id, changed, user));
}
static char *create(void *allocator, const char *name, uint32_t encoding) { return strdup(name); }
static void *lookup(const char *library, const char *symbol) {
    if (!strcmp(symbol, "_CFStringCreateWithCString")) return create;
    return NULL;
}

int main(int argc, char **argv) {
    assert(argc == 2);
    void *lib = dlopen(argv[1], RTLD_NOW);
    assert(lib);
    perry_provider_startup_fn startup = dlsym(lib,"perry_provider_startup");
    perry_startup_info info = { .version=2, .lookup_symbol=lookup };
    assert(startup);
    startup(&info);
#define LOAD(name,...) int (*name)(__VA_ARGS__) = dlsym(lib, "_" #name); assert(name)
    LOAD(AudioSessionInitialize,void *,void *,void *,void *);
    LOAD(AudioSessionSetActive,uint8_t);
    LOAD(AudioSessionSetActiveWithFlags,uint8_t,uint32_t);
    LOAD(AudioSessionGetPropertySize,uint32_t,uint32_t *);
    LOAD(AudioSessionGetProperty,uint32_t,uint32_t *,void *);
    LOAD(AudioSessionSetProperty,uint32_t,uint32_t,const void *);
    LOAD(AudioSessionAddPropertyListener,uint32_t,typeof(&changed),void *);
    LOAD(AudioSessionRemovePropertyListener,uint32_t);
    removeMatching = dlsym(lib,"_AudioSessionRemovePropertyListenerWithUserData");
    assert(removeMatching);
    assert(!AudioSessionInitialize(NULL,NULL,NULL,NULL));
    assert(!AudioSessionSetActive(1));
    uint32_t size = 0;
    assert(!AudioSessionGetPropertySize(preference,&size) && size == sizeof(double));
    double rate = 48000, observed = 0, stored = 0;
    assert(!AudioSessionAddPropertyListener(preference,changed,&observed));
    assert(AudioSessionSetProperty(preference,4,&rate) && !observed);
    assert(!AudioSessionSetProperty(preference,size,&rate) && observed == rate);
    rate = 32000;
    assert(!AudioSessionSetProperty(preference,size,&rate) && observed == 48000);
    assert(!AudioSessionGetProperty(preference,&size,&stored) && stored == rate);
    assert(!AudioSessionAddPropertyListener(preference,changed,&observed));
    assert(!AudioSessionRemovePropertyListener(preference));
    rate = 24000;
    assert(!AudioSessionSetProperty(preference,size,&rate) && observed == 48000);
    char *route = NULL;
    assert(!AudioSessionGetPropertySize(FOURCC('r','o','u','t'),&size) && size == sizeof route);
    assert(!AudioSessionGetProperty(FOURCC('r','o','u','t'),&size,&route));
    assert(!strcmp(route,"Speaker"));
    free(route);
    assert(!AudioSessionSetActiveWithFlags(0,1));
    puts("AudioSession preferences, route, activation and reentrant removal passed");
}
