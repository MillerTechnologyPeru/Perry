#include "PerryAudioToolbox.h"
#include "perry_interface.h"
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint32_t type, subtype, maker, flags, mask; } Description;
static void *table[4], *opened;
static int fileRef, client, closed;
static const int64_t offset = (INT64_C(1) << 35) + 42;

static uint8_t copyString(const char *s, char *buffer, intptr_t capacity, uint32_t encoding) {
    return snprintf(buffer, capacity, "%s", s) < capacity;
}
static void *lookup(const char *library, const char *name) {
    if (!strcmp(name, "_CFStringGetLength")) return strlen;
    if (!strcmp(name, "_CFStringGetCString")) return copyString;
    return NULL;
}
static int openComponent(void *self, void *instance) {
    assert(self == table);
    opened = instance;
    return 0;
}
static int closeComponent(void *self) {
    assert(self == table);
    closed++;
    return 0;
}
static int openFile(void *self, const void *ref, int8_t mode, int16_t number) {
    assert(self == table && ref == &fileRef && mode == -1 && number == -123);
    return 42;
}
static int64_t length(void *context) {
    assert(context == &client);
    return offset;
}
static int probe(void *self, void *context, void *read, void *write, typeof(&length) size, void *resize, uint32_t *result) {
    assert(self == table && context == &client && !read && !write && !resize && size == length);
    *result = size(context) == offset;
    return 0;
}
static int packets(void *self, uint8_t cache, uint32_t *bytes, AudioStreamPacketDescription *info,
                   int64_t start, uint32_t *count, void *data) {
    assert(self == table && cache == 1 && !info && start == offset && *bytes == 8 && *count == 2);
    *bytes = 4;
    *count = 1;
    memcpy(data,"test",4);
    return 0;
}
static int userSize(void *self, uint32_t id, uint32_t index, uint64_t *size) {
    assert(self == table && id == 2 && index == 1);
    *size = offset;
    return 0;
}
static int userData(void *self, uint32_t id, uint32_t index, int64_t position, uint32_t *size, void *data) {
    assert(self == table && id == 2 && index == 1 && position == offset && *size == 4);
    memcpy(data,"data",4);
    return 0;
}
static void *method(int16_t selector) {
    switch (selector) {
    case 2: return openFile;
    case 17: return probe;
    case 28: return packets;
    case 29: return userSize;
    case 30: return userData;
    default: return NULL;
    }
}
static void *factory(const Description *description) {
    table[0] = openComponent;
    table[1] = closeComponent;
    table[2] = method;
    return table;
}

int main(int argc, char **argv) {
    assert(argc == 2);
    void *lib = dlopen(argv[1], RTLD_NOW);
    assert(lib);
    perry_provider_startup_fn startup = dlsym(lib,"perry_provider_startup");
    perry_startup_info info = { .version=2, .lookup_symbol=lookup };
    assert(startup);
    startup(&info);
#define LOAD(type,name,...) type (*name)(__VA_ARGS__) = dlsym(lib,"_" #name); assert(name)
    LOAD(void *,AudioComponentRegister,const Description *,void *,uint32_t,typeof(&factory));
    LOAD(int,AudioComponentInstanceNew,void *,void **);
    LOAD(int,AudioComponentInstanceDispose,void *);
    LOAD(int,AudioFileComponentOptimize,void *);
#define FILE_API(name,implementation) typeof(&implementation) name = dlsym(lib,"_" #name); assert(name)
    FILE_API(AudioFileComponentOpenFile,openFile);
    FILE_API(AudioFileComponentDataIsThisFormat,probe);
    FILE_API(AudioFileComponentReadPacketData,packets);
    FILE_API(AudioFileComponentGetUserDataSize64,userSize);
    FILE_API(AudioFileComponentGetUserDataAtOffset,userData);
    Description desc = {FOURCC('t','e','s','t'), FOURCC('f','i','l','e'), FOURCC('d','e','m','o'), 0, 0};
    void *component = AudioComponentRegister(&desc,"Example: File",1,factory), *instance = NULL;
    assert(component && !AudioComponentInstanceNew(component,&instance) && instance && opened == instance);
    assert(AudioFileComponentOpenFile(instance,&fileRef,-1,-123) == 42);
    assert(AudioFileComponentOptimize(instance) == -4 && !closed);
    uint32_t result = 0, bytes = 8, count = 2;
    assert(!AudioFileComponentDataIsThisFormat(instance,&client,NULL,NULL,length,NULL,&result) && result == 1);
    char buffer[8];
    assert(!AudioFileComponentReadPacketData(instance,1,&bytes,NULL,offset,&count,buffer));
    assert(bytes == 4 && count == 1 && !memcmp(buffer,"test",4));
    uint64_t size = 0;
    assert(!AudioFileComponentGetUserDataSize64(instance,2,1,&size) && size == offset);
    assert(!AudioFileComponentGetUserDataAtOffset(instance,2,1,offset,&bytes,buffer) && !memcmp(buffer,"data",4));
    assert(!AudioComponentInstanceDispose(instance) && closed == 1);
    puts("Registered AudioFileComponent storage, callback and packet dispatch passed");
}
