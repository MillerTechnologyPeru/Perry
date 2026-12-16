#include "PerryAudioToolbox.h"
#include "perry_interface.h"
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint32_t type, subtype, maker, flags, mask; } Description;
typedef struct { uint32_t scope, element, parameter, type, offset; float value; uint32_t padding[2]; } Event;
static void *opened;
static int closed;
static float gain;

static intptr_t length(void *s) { return strlen(s); }
static bool copy(void *s, char *out, intptr_t capacity, uint32_t encoding) {
    return snprintf(out, capacity, "%s", (char *)s) < capacity;
}
static void *copyBlock(void *block) { return block; }
static void releaseBlock(void *block) { closed++; }
static void *global(intptr_t priority, uintptr_t flags) { return &closed; }
static void (*pending)(void *);
static void *request;
static void submit(void *queue, void *context, void (*work)(void *)) {
    assert(queue == &closed);
    pending = work;
    request = context;
}
static void complete(void *block, void *instance, int status) {
    assert(status == 0 && opened == instance);
}
static void *lookup(const char *library, const char *symbol) {
    if (!strcmp(symbol, "__Block_copy")) return copyBlock;
    if (!strcmp(symbol, "__Block_release")) return releaseBlock;
    if (!strcmp(symbol, "_dispatch_get_global_queue")) return global;
    if (!strcmp(symbol, "_dispatch_async_f")) return submit;
    if (!strcmp(symbol, "_CFStringGetLength")) return length;
    if (!strcmp(symbol, "_CFStringGetCString")) return copy;
    return NULL;
}

static void *table[4];
static int open_unit(void *self, void *unit) {
    assert(self == table);
    opened = unit;
    return 0;
}
static int close_unit(void *self) { assert(self == table); closed++; return 0; }
static int schedule(void *self, const Event *events, uint32_t count) {
    assert(self == table && count == 2 && events[1].offset == 3 && events[1].type == 1);
    gain = events[1].value;
    return 0;
}
static int process(void *self, uint32_t *flags, const AudioTimeStamp *time, uint32_t frames, AudioBufferList *io) {
    assert(self == table && time->mSampleTime == 42);
    if (!frames) return -123;
    if (flags) *flags |= 16;
    for (uint32_t i = 0; i < frames; i++) ((float *)io->mBuffers[0].mData)[i] *= gain;
    return 0;
}
static int multiple(void *self, uint32_t *flags, const AudioTimeStamp *time, uint32_t frames,
                    uint32_t ni, const AudioBufferList **inputs, uint32_t no, AudioBufferList **outputs) {
    assert(self == table && !flags && ni == 2 && no == 1);
    for (uint32_t i = 0; i < frames; i++)
        ((float *)outputs[0]->mBuffers[0].mData)[i] =
            ((float *)inputs[0]->mBuffers[0].mData)[i] + ((float *)inputs[1]->mBuffers[0].mData)[i];
    return 0;
}
static int codecReset(void *self) { assert(self == table); return 42; }
static int midi(void *self, uint32_t status, uint32_t key, uint32_t velocity, uint32_t offset) {
    assert(self == table && status == 0x90 && key == 64 && velocity == 80 && offset == 12);
    return 43;
}
static void *method(int16_t selector) {
    switch (selector) {
    case 8: return codecReset;
    case 257: return midi;
    case 17: return schedule;
    case 20: return process;
    case 21: return multiple;
    default: return NULL;
    }
}
static void *factory(const Description *desc) {
    table[0] = open_unit;
    table[1] = close_unit;
    table[2] = method;
    return table;
}

int main(int argc, char **argv) {
    assert(argc == 2);
    void *lib = dlopen(argv[1], RTLD_NOW);
    assert(lib);
    perry_provider_startup_fn startup = (perry_provider_startup_fn)dlsym(lib, "perry_provider_startup");
    perry_startup_info info = { .version = 2, .lookup_symbol = lookup };
    assert(startup);
    startup(&info);
#define LOAD(name,ret,...) ret (*name)(__VA_ARGS__) = dlsym(lib, "_" #name); assert(name)
    LOAD(AudioComponentRegister,void *,const Description *,void *,uint32_t,void *(*)(const Description *));
    LOAD(AudioComponentFindNext,void *,void *,const Description *);
    LOAD(AudioComponentCount,uint32_t,const Description *);
    LOAD(AudioComponentInstanceNew,int,void *,void **);
    LOAD(AudioComponentInstanceCanDo,uint8_t,void *,int16_t);
    LOAD(AudioComponentInstantiate,void,void *,uint32_t,void *);
    LOAD(AudioComponentInstanceDispose,int,void *);
    LOAD(AudioCodecReset,int,void *);
    LOAD(MusicDeviceMIDIEvent,int,void *,uint32_t,uint32_t,uint32_t,uint32_t);
    LOAD(AudioUnitProcess,int,void *,uint32_t *,const AudioTimeStamp *,uint32_t,AudioBufferList *);
    LOAD(AudioUnitProcessMultiple,int,void *,uint32_t *,const AudioTimeStamp *,uint32_t,uint32_t,
         const AudioBufferList **,uint32_t,AudioBufferList **);
    LOAD(AudioUnitScheduleParameters,int,void *,const Event *,uint32_t);
    Description desc = {FOURCC('a','u','f','x'), 123, 456};
    void *component = AudioComponentRegister(&desc, "Example: Gain", 1, factory), *unit = NULL;
    assert(component && AudioComponentFindNext(NULL, &desc) == component && AudioComponentCount(&desc) == 1);
    assert(AudioComponentInstanceNew(component, &unit) == 0 && unit && opened == unit);
    assert(AudioComponentInstanceCanDo(unit,20) && !AudioComponentInstanceCanDo(unit,14));
    assert(AudioCodecReset(unit) == 42);
    assert(MusicDeviceMIDIEvent(unit,0x90,64,80,12) == 43);
    Event events[2] = {{.type=1}, {.type=1,.offset=3,.value=0.5f}};
    assert(AudioUnitScheduleParameters(unit, events, 2) == 0);
    events[1].type = 7;
    assert(AudioUnitScheduleParameters(unit, events, 2) == kAudioUnitErr_InvalidParameter);
    AudioTimeStamp time = {.mSampleTime=42};
    float a[] = {1,2}, b[] = {3,4}, c[2] = {0};
    AudioBufferList x = {1,{{1,sizeof a,a}}}, y = {1,{{1,sizeof b,b}}}, z = {1,{{1,sizeof c,c}}};
    uint32_t flags = 1;
    assert(AudioUnitProcess(unit, &flags, &time, 2, &x) == 0 && flags == 17 && a[0] == 0.5f && a[1] == 1);
    assert(AudioUnitProcess(unit, NULL, &time, 0, &x) == -123);
    const AudioBufferList *inputs[] = {&x,&y};
    AudioBufferList *outputs[] = {&z};
    assert(AudioUnitProcessMultiple(unit, NULL, &time, 2, 2, inputs, 1, outputs) == 0 && c[0] == 3.5f && c[1] == 5);
    assert(AudioComponentInstanceDispose(unit) == 0 && closed == 1);
    struct { void *isa; uint32_t flags, reserved; void *invoke; } block = {.invoke=complete};
    opened = NULL;
    AudioComponentInstantiate(component,0,&block);
    assert(!opened && pending);
    pending(request);
    assert(opened && closed == 2);
    assert(!AudioComponentInstanceDispose(opened) && closed == 3);
    puts("Registered AudioUnit processing passed");
}
