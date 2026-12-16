#include "PerryAudioToolbox.h"
#include "perry_interface.h"
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint32_t type, subtype, maker, flags, mask; } Description;
typedef struct { void *unit; uint32_t id, scope, element; } Parameter;
typedef struct { uint32_t type; Parameter argument; } Event;
typedef void (*Work)(void *);
static struct { Work work; void *data; } pending;
static int loop, queue, object, count, blocks, queues, sources;
static void *unit;
static float last;
static uint32_t lastType;

static void *current(void) { return &loop; }
static void attach(void *target) { assert(target == &loop); sources++; }
static void detach(void *target) { assert(target == &loop); sources--; }
static void retain(void *target) { assert(target == &queue); queues++; }
static void release(void *target) { assert(target == &queue); queues--; }
static void *copyBlock(void *block) { blocks++; return block; }
static void freeBlock(void *block) { blocks--; }
static uint8_t schedule(void *target, Work work, void *data) {
    assert(target == &loop && !pending.work);
    pending.work = work;
    pending.data = data;
    return 1;
}
static void dispatch(void *target, void *data, Work work) {
    assert(target == &queue && !pending.work);
    pending.work = work;
    pending.data = data;
}
static void drain(void) {
    Work work = pending.work;
    assert(work);
    pending.work = NULL;
    work(pending.data);
}
static void *lookup(const char *library, const char *symbol) {
    if (!strcmp(symbol,"_CFRunLoopGetCurrent")) return current;
    if (!strcmp(symbol,"_perry_CFRunLoopPerformFunction")) return schedule;
    if (!strcmp(symbol,"_perry_CFRunLoopAddInputSource")) return attach;
    if (!strcmp(symbol,"_perry_CFRunLoopRemoveInputSource")) return detach;
    if (!strcmp(symbol,"_dispatch_retain")) return retain;
    if (!strcmp(symbol,"_dispatch_release")) return release;
    if (!strcmp(symbol,"_dispatch_async_f")) return dispatch;
    if (!strcmp(symbol,"__Block_copy")) return copyBlock;
    if (!strcmp(symbol,"__Block_release")) return freeBlock;
    return NULL;
}

static void parameter(void *user, void *obj, const Parameter *p, float value) {
    assert(user == &count && obj == &object && p->unit == unit && p->id == 0 && p->scope == 1);
    last = value;
    count++;
}
static void event(void *user, void *obj, const Event *e, uint64_t time, float value) {
    assert(user && obj == &object && e->argument.unit == unit && time);
    lastType = e->type;
    count++;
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
    LOAD(void *,AudioComponentFindNext,void *,Description *);
    LOAD(int,AudioComponentInstanceNew,void *,void **);
    LOAD(int,AudioComponentInstanceDispose,void *);
    LOAD(int,AUListenerCreate,typeof(&parameter),void *,void *,void *,float,void **);
    LOAD(int,AUListenerAddParameter,void *,void *,Parameter *);
    LOAD(int,AUListenerRemoveParameter,void *,void *,Parameter *);
    LOAD(int,AUListenerDispose,void *);
    LOAD(int,AUParameterSet,void *,void *,Parameter *,float,uint32_t);
    LOAD(int,AUParameterListenerNotify,void *,void *,Parameter *);
    LOAD(int,AUEventListenerCreateWithDispatchQueue,void **,float,float,void *,void *);
    LOAD(int,AUEventListenerAddEventType,void *,void *,Event *);
    LOAD(int,AUEventListenerRemoveEventType,void *,void *,Event *);
    LOAD(int,AUEventListenerNotify,void *,void *,Event *);
    LOAD(float,AUParameterValueFromLinear,float,Parameter *);
    LOAD(float,AUParameterValueToLinear,float,Parameter *);
    LOAD(char *,AUParameterFormatValue,double,Parameter *,char *,uint32_t);

    Description desc = {0x61756d78,0x6d636d78,0x6170706c,0,0};
    void *component = AudioComponentFindNext(NULL,&desc), *listener = NULL;
    assert(component && !AudioComponentInstanceNew(component,&unit));
    Parameter volume = {unit,0,1,0}, pan = {unit,2,1,0};
    assert(AUParameterValueFromLinear(0.25f,&pan) == -0.5f);
    assert(AUParameterValueToLinear(-0.5f,&pan) == 0.25f);
    char text[33] = {0};
    text[32] = 'x';
    assert(AUParameterFormatValue(0.5,&volume,text,3) == text && !strcmp(text,"0.50"));
    AUParameterFormatValue(1e80,&volume,text,UINT32_MAX);
    assert(text[32] == 'x' && strlen(text) < 32);

    assert(!AUListenerCreate(parameter,&count,NULL,NULL,0,&listener) && sources == 1);
    assert(!AUListenerAddParameter(listener,&object,&volume));
    assert(!AUParameterSet(listener,&object,&volume,0.75f,0) && !pending.work);
    assert(!AUParameterSet(NULL,NULL,&volume,0.25f,0));
    assert(!AUParameterSet(NULL,NULL,&volume,0.5f,0) && count == 0);
    drain();
    assert(count == 1 && last == 0.5f);
    assert(!AUParameterListenerNotify(NULL,NULL,&volume));
    assert(!AUListenerRemoveParameter(listener,&object,&volume));
    drain();
    assert(count == 1 && !AUListenerDispose(listener) && !sources);

    struct { void *isa; uint32_t flags, reserved; typeof(&event) invoke; } block = {NULL,0,0,event};
    assert(!AUEventListenerCreateWithDispatchQueue(&listener,0,0,&queue,&block));
    assert(blocks == 1 && queues == 1);
    Event gesture = {1,volume};
    assert(!AUEventListenerAddEventType(listener,&object,&gesture));
    assert(!AUEventListenerNotify(NULL,NULL,&gesture));
    drain();
    assert(count == 2 && lastType == 1);
    assert(!AUEventListenerRemoveEventType(listener,&object,&gesture));
    assert(!AUEventListenerNotify(NULL,NULL,&gesture) && !pending.work);
    Event property = {3,{unit,14,0,0}};
    assert(!AUEventListenerAddEventType(listener,&object,&property));
    assert(!AUEventListenerNotify(NULL,NULL,&property));
    drain();
    assert(count == 3 && lastType == 3);
    assert(!AUEventListenerNotify(NULL,NULL,&property));
    assert(!AUListenerDispose(listener));
    drain();
    assert(count == 3 && !blocks && !queues);
    assert(!AudioComponentInstanceDispose(unit));
    puts("AudioUnit listeners, dispatch, cancellation and parameter display passed");
}
