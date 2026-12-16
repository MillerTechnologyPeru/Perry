#include "PerryAudioToolbox.h"
#include "perry_interface.h"
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint8_t bytes[32768]; int64_t size; } Storage;

static int readBytes(Storage *s, int64_t offset, uint32_t count, void *data, uint32_t *actual) {
    assert(offset >= 0);
    int64_t left = s->size - offset;
    *actual = left <= 0 ? 0 : left < count ? (uint32_t)left : count;
    if (*actual) memcpy(data, s->bytes + offset, *actual);
    return 0;
}
static int writeBytes(Storage *s, int64_t offset, uint32_t count, const void *data, uint32_t *actual) {
    assert(offset >= 0 && offset + count <= sizeof s->bytes);
    memcpy(s->bytes + offset, data, count);
    if (s->size < offset + count) s->size = offset + count;
    *actual = count;
    return 0;
}
static int64_t length(Storage *s) { return s->size; }
static int resize(Storage *s, int64_t size) {
    assert(size >= 0 && size <= sizeof s->bytes);
    s->size = size;
    return 0;
}

static uint8_t copyString(const char *s, char *buffer, intptr_t capacity, uint32_t encoding) {
    return snprintf(buffer, capacity, "%s", s) < capacity;
}
static char *makeString(void *allocator, const char *s, uint32_t encoding) { return strdup(s); }
static int callbacks;
static char **makeArray(void *allocator, char **values, intptr_t count, void *policy) {
    assert(policy == &callbacks && count == 1);
    char **result = malloc(sizeof *result);
    *result = strdup(values[0]);
    return result;
}
static void *lookup(const char *library, const char *name) {
    if (!strcmp(name, "_CFStringGetLength")) return strlen;
    if (!strcmp(name, "_CFStringGetCString")) return copyString;
    if (!strcmp(name, "_CFStringCreateWithCString")) return makeString;
    if (!strcmp(name, "_kCFTypeArrayCallBacks")) return &callbacks;
    if (!strcmp(name, "_CFArrayCreate")) return makeArray;
    if (!strcmp(name, "_CFRelease")) return free;
    return NULL;
}

int main(int argc, char **argv) {
    assert(argc == 2);
    void *lib = dlopen(argv[1], RTLD_NOW);
    assert(lib);
    perry_provider_startup_fn startup = dlsym(lib, "perry_provider_startup");
    perry_startup_info info = { .version=2, .lookup_symbol=lookup };
    assert(startup);
    startup(&info);
#define LOAD(name,...) int (*name)(__VA_ARGS__) = dlsym(lib, "_" #name); assert(name)
    LOAD(AudioFileGetGlobalInfoSize,uint32_t,uint32_t,void *,uint32_t *);
    LOAD(AudioFileGetGlobalInfo,uint32_t,uint32_t,void *,uint32_t *,void *);
    LOAD(AudioFileInitializeWithCallbacks,Storage *,typeof(&readBytes),typeof(&writeBytes),typeof(&length),
         typeof(&resize),uint32_t,AudioStreamBasicDescription *,uint32_t,void **);
    LOAD(AudioFileOpenWithCallbacks,Storage *,typeof(&readBytes),typeof(&writeBytes),typeof(&length),
         typeof(&resize),uint32_t,void **);
    LOAD(AudioFileClose,void *);
    LOAD(AudioFileOptimize,void *);
    LOAD(AudioFileCountUserData,void *,uint32_t,uint32_t *);
    LOAD(AudioFileSetUserData,void *,uint32_t,uint32_t,uint32_t,const void *);
    LOAD(AudioFileGetUserDataSize64,void *,uint32_t,uint32_t,uint64_t *);
    LOAD(AudioFileGetUserDataSize,void *,uint32_t,uint32_t,uint32_t *);
    LOAD(AudioFileGetUserDataAtOffset,void *,uint32_t,uint32_t,int64_t,uint32_t *,void *);
    LOAD(AudioFileGetUserData,void *,uint32_t,uint32_t,uint32_t *,void *);
    LOAD(AudioFileRemoveUserData,void *,uint32_t,uint32_t);
    LOAD(AudioFileWritePacketsWithDependencies,void *,uint8_t,uint32_t,void *,void *,int64_t,uint32_t *,const void *);
    LOAD(AudioFileReadBytes,void *,uint8_t,int64_t,uint32_t *,void *);

    uint32_t wave = FOURCC('W','A','V','E'), tag = FOURCC('t','e','s','t'), size = 0, type = 0;
    char *ext = "wav", *name = NULL, **extensions = NULL;
    assert(!AudioFileGetGlobalInfoSize(FOURCC('t','e','x','t'), sizeof ext, &ext, &size) && size == 4);
    assert(!AudioFileGetGlobalInfo(FOURCC('t','e','x','t'), sizeof ext, &ext, &size, &type) && type == wave);
    size = sizeof name;
    assert(!AudioFileGetGlobalInfo(FOURCC('f','t','n','m'), 4, &wave, &size, &name) && !strcmp(name, "WAVE"));
    free(name);
    assert(!AudioFileGetGlobalInfo(FOURCC('f','e','x','t'), 4, &wave, &size, &extensions) && !strcmp(*extensions, ext));
    free(*extensions);
    free(extensions);

    Storage storage = {0};
    AudioStreamBasicDescription format = {44100, kAudioFormatLinearPCM,
        kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 2, 1, 2, 1, 16, 0};
    void *file = NULL;
    assert(!AudioFileInitializeWithCallbacks(&storage,readBytes,writeBytes,length,resize,wave,&format,0,&file));
    int16_t samples[] = {123, -456}, decoded[2] = {0};
    uint32_t packets = 2, dependencies[8] = {0};
    assert(!AudioFileWritePacketsWithDependencies(file,0,sizeof samples,NULL,dependencies,0,&packets,samples));
    assert(!AudioFileSetUserData(file,tag,0,5,"hello"));
    assert(!AudioFileSetUserData(file,tag,1,3,"bye"));
    assert(!AudioFileRemoveUserData(file,tag,1));
    assert(!AudioFileOptimize(file));
    assert(!AudioFileClose(file));
    assert(!AudioFileOpenWithCallbacks(&storage,readBytes,NULL,length,NULL,wave,&file));
    uint64_t large = 0;
    char bytes[5] = {0};
    assert(!AudioFileCountUserData(file,tag,&size) && size == 1);
    assert(!AudioFileGetUserDataSize64(file,tag,0,&large) && large == 5);
    assert(!AudioFileGetUserDataSize(file,tag,0,&size) && size == 5);
    assert(!AudioFileGetUserData(file,tag,0,&size,bytes) && !memcmp(bytes,"hello",5));
    assert(!AudioFileGetUserDataAtOffset(file,tag,0,2,&size,bytes) && size == 3 && !memcmp(bytes,"llo",3));
    assert(AudioFileGetUserDataAtOffset(file,tag,0,-1,&size,bytes));
    assert(AudioFileRemoveUserData(file,tag,0));
    size = sizeof decoded;
    assert(!AudioFileReadBytes(file,0,0,&size,decoded) && !memcmp(decoded,samples,sizeof samples));
    assert(!AudioFileClose(file));
    puts("AudioFile callbacks, chunks, PCM and global info passed");
}
