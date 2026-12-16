#include "PerryAudioToolbox.h"
#include "perry_interface.h"
#include <assert.h>
#include <dlfcn.h>
#include <semaphore.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static int bytes(void *converter, uint32_t *size, void **data, void *context) {
    assert(*size == 4);
    *data = context;
    return 0;
}
static int packets(void *converter, uint32_t *count, AudioBufferList *list, void *descriptions, void *context) {
    assert(*count == 2 && list->mNumberBuffers == 1);
    list->mBuffers[0] = (AudioBuffer){1,4,context};
    return 0;
}

static sem_t completed;
static int copied, called;
static void *retainBlock(void *block) { copied++; return block; }
static void finish(void *block, int status) { assert(status == 0 && copied == 1); called++; }
static void releaseBlock(void *block) { assert(called == 1); sem_post(&completed); }
static void *lookup(const char *library, const char *name) {
    if (!strcmp(name,"__Block_copy")) return retainBlock;
    if (!strcmp(name,"__Block_release")) return releaseBlock;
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
    LOAD(AudioConverterNewSpecific,void *,void *,uint32_t,void *,void **);
    LOAD(AudioConverterNewWithOptions,void *,void *,uint32_t,void **);
    LOAD(AudioConverterFillBuffer,void *,typeof(&bytes),void *,uint32_t *,void *);
    LOAD(AudioConverterFillComplexBufferRealtimeSafe,void *,typeof(&packets),void *,uint32_t *,void *,void *);
    LOAD(AudioConverterFillComplexBufferWithPacketDependencies,void *,typeof(&packets),void *,uint32_t *,void *,void *,void *);
    LOAD(AudioConverterDispose,void *);
    void (*prepare)(uint32_t,void *,void *) = dlsym(lib,"_AudioConverterPrepare");
    assert(prepare);
    struct { void *isa; uint32_t flags, reserved; void (*invoke)(void *,int); } block = {NULL,0,0,finish};
    assert(!sem_init(&completed,0,0));
    prepare(0,NULL,NULL);
    prepare(0,NULL,&block);
    struct timespec deadline = {time(NULL)+5,0};
    assert(!sem_timedwait(&completed,&deadline));
    sem_destroy(&completed);

    AudioStreamBasicDescription input = {44100,kAudioFormatLinearPCM,
        kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,2,1,2,1,16,0};
    AudioStreamBasicDescription output = input;
    void *converter = NULL;
    output.mSampleRate = 48000;
    assert(AudioConverterNewWithOptions(&input,&output,65536,&converter) && !converter);
    output.mSampleRate = 44100;
    assert(!AudioConverterNewWithOptions(&input,&output,65536,&converter));
    int16_t data[] = {1234,-2345}, result[2] = {0};
    uint32_t size = sizeof result;
    assert(AudioConverterFillBuffer(converter,bytes,data,&size,result) && !size);
    assert(!AudioConverterDispose(converter));
    uint32_t codec[3] = {0};
    assert(!AudioConverterNewSpecific(&input,&output,1,codec,&converter));
    size = sizeof result;
    assert(!AudioConverterFillBuffer(converter,bytes,data,&size,result));
    assert(size == sizeof result && !memcmp(data,result,size));
    for (int i = 0; i < 2; i++) {
        memset(result,0,sizeof result);
        uint32_t count = 2, deps[8] = {0};
        AudioBufferList list = {1,{{1,sizeof result,result}}};
        int status = i ? AudioConverterFillComplexBufferWithPacketDependencies(converter,packets,data,&count,&list,NULL,deps)
                       : AudioConverterFillComplexBufferRealtimeSafe(converter,packets,data,&count,&list,NULL);
        assert(!status && count == 2 && !memcmp(data,result,sizeof result));
    }
    assert(!AudioConverterDispose(converter));
    puts("AudioConverter options, byte and packet fills and preparation passed");
}
