#include "PerryAudioToolbox.h"
#include "perry_interface.h"
#include <assert.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

// A capture source with eight frames per sample exercises partial reads
// and PCM conversion without requiring a physical audio device.
static float captured[8] = { .25f, .25f, .25f, .25f, .25f, .25f, .25f, .25f };
static void *fake_pipeline(const char *description, void **error) {
    assert(strstr(description, "autoaudiosrc"));
    return captured;
}
static void *fake_sink(void *pipeline, const char *name) { return pipeline; }
static int fake_state(void *pipeline, int state) { return 1; }
static void *fake_sample(void *sink, uint64_t timeout) { return captured; }
static void *fake_buffer(void *sample) { return sample; }
static int fake_map(void *buffer, void *map, int flags) {
    size_t length = sizeof captured;
    memcpy((char *)map + PERRY_GST_MAP_INFO_DATA, &buffer, sizeof buffer);
    memcpy((char *)map + PERRY_GST_MAP_INFO_LENGTH, &length, sizeof length);
    return 1;
}
static void fake_unmap(void *buffer, void *map) {}
static void fake_unref(void *object) {}
const perry_gst *perry_gst_get(void) {
    static const perry_gst gst = {
        .parse_launch = fake_pipeline, .bin_get_by_name = fake_sink, .set_state = fake_state,
        .app_sink_try_pull_sample = fake_sample, .sample_get_buffer = fake_buffer,
        .buffer_map = fake_map, .buffer_unmap = fake_unmap,
        .mini_object_unref = fake_unref, .object_unref = fake_unref
    };
    return &gst;
}

typedef void (*work_proc)(void *);
typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t ready;
    work_proc work;
    void *context;
} TestLoop;
static TestLoop loop = { PTHREAD_MUTEX_INITIALIZER, PTHREAD_COND_INITIALIZER, NULL, NULL };
static _Thread_local int prepared;
static void prepare_worker(void) { prepared = 1; }
static uint8_t schedule(void *run_loop, work_proc work, void *context) {
    assert(prepared);
    TestLoop *state = run_loop;
    pthread_mutex_lock(&state->lock);
    assert(!state->work);
    state->work = work;
    state->context = context;
    pthread_cond_signal(&state->ready);
    pthread_mutex_unlock(&state->lock);
    return 1;
}
static int retained;
static void *copy_block(void *block) { retained++; return block; }
static void release(void *object) { retained--; }
static void retain(void *object) { retained++; }
static void submit(void *target, void *context, work_proc work) { schedule(target,work,context); }
static void *lookup(const char *library, const char *symbol) {
    if (!strcmp(symbol, "perry_pthread_prepare_current")) return prepare_worker;
    if (!strcmp(symbol,"__Block_copy")) return copy_block;
    if (!strcmp(symbol,"__Block_release") || !strcmp(symbol,"_dispatch_release")) return release;
    if (!strcmp(symbol,"_dispatch_retain")) return retain;
    if (!strcmp(symbol,"_dispatch_async_f")) return submit;
    return !strcmp(symbol, "_perry_CFRunLoopPerformFunction") ? (void *)schedule : NULL;
}
static void take(work_proc *work, void **context) {
    struct timespec until;
    clock_gettime(CLOCK_REALTIME, &until);
    until.tv_sec += 5;
    pthread_mutex_lock(&loop.lock);
    while (!loop.work) assert(!pthread_cond_timedwait(&loop.ready, &loop.lock, &until));
    *work = loop.work; *context = loop.context;
    loop.work = NULL; loop.context = NULL;
    pthread_mutex_unlock(&loop.lock);
}
typedef struct {
    const uint32_t capacity;
    void *const data;
    uint32_t size;
    void *user;
    const uint32_t packet_capacity;
    void *const descriptions;
    uint32_t packet_count;
} Buffer;
typedef OSStatus (*Dispose)(void *, uint8_t);
static Dispose dispose;
static pthread_t main_thread;
static int callbacks;
static void input(void *user, void *queue, Buffer *buffer, const AudioTimeStamp *time, uint32_t packets, const void *descriptions) {
    assert(user == &callbacks && pthread_equal(pthread_self(), main_thread));
    assert(buffer->size == 32 && packets == 16 && time && (time->mFlags & kAudioTimeStampSampleTimeValid));
    assert(((int16_t *)buffer->data)[0] > 7000 && ((int16_t *)buffer->data)[15] > 7000);
    callbacks++;
    // Disposal from the named run loop must not join the waiting queue thread.
    assert(dispose(queue, 1) == 0);
}
typedef void (*TapProc)(void *,void *,uint32_t,AudioTimeStamp *,uint32_t *,uint32_t *,AudioBufferList *);
static int (*sourceAudio)(void *,uint32_t,AudioTimeStamp *,uint32_t *,uint32_t *,AudioBufferList *);
static int (*queueTime)(void *,double *,uint32_t *);
static int tapped;
static void tapProc(void *user,void *tap,uint32_t frames,AudioTimeStamp *time,uint32_t *flags,uint32_t *count,AudioBufferList *list) {
    assert(user == &tapped);
    assert(!sourceAudio(tap,frames,time,flags,count,list));
    double position;
    uint32_t available;
    assert(!queueTime(tap,&position,&available) && available == *count);
    tapped += *count;
}
static void output(void *user,void *queue,Buffer *buffer) {}

static int delivered;
static void dispatch_input(void *block,void *queue,Buffer *buffer,const AudioTimeStamp *time,uint32_t packets,const void *desc) {
    assert(time && packets && buffer->size);
    delivered++;
}

int main(int argc, char **argv) {
    assert(argc == 2);
    void *lib = dlopen(argv[1], RTLD_NOW);
    if (!lib) { puts(dlerror()); return 1; }
#define LOAD(name,ret,...) typedef ret (*name##_fn)(__VA_ARGS__); name##_fn name=(name##_fn)dlsym(lib,"_" #name); assert(name)
    typedef void (*Input)(void *,void *,Buffer *,const AudioTimeStamp *,uint32_t,const void *);
    LOAD(AudioQueueNewInput,int,const AudioStreamBasicDescription *,Input,void *,void *,void *,uint32_t,void **);
    LOAD(AudioQueueAllocateBuffer,int,void *,uint32_t,Buffer **);
    LOAD(AudioQueueEnqueueBuffer,int,void *,Buffer *,uint32_t,const void *);
    LOAD(AudioQueueStart,int,void *,const void *);
    LOAD(AudioQueueDispose,int,void *,uint8_t);
    LOAD(AudioQueueDeviceGetCurrentTime,int,void *,AudioTimeStamp *);
    LOAD(AudioQueueDeviceTranslateTime,int,void *,const AudioTimeStamp *,AudioTimeStamp *);
    LOAD(AudioQueueDeviceGetNearestStartTime,int,void *,AudioTimeStamp *,uint32_t);
    dispose = AudioQueueDispose;
    perry_provider_startup_fn startup = (perry_provider_startup_fn)dlsym(lib, "perry_provider_startup");
    assert(startup);
    perry_startup_info info = { .version = 2, .lookup_symbol = lookup };
    startup(&info);
    main_thread = pthread_self();
    AudioStreamBasicDescription format = { .mSampleRate=48000, .mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kAudioFormatFlagIsSignedInteger|kAudioFormatFlagIsPacked, .mBytesPerPacket=2,
        .mFramesPerPacket=1, .mBytesPerFrame=2, .mChannelsPerFrame=1, .mBitsPerChannel=16 };
    for (int pass = 0; pass < 2; pass++) {
        void *queue = NULL; Buffer *buffer = NULL;
        assert(!AudioQueueNewInput(&format, input, &callbacks, &loop, NULL, 0, &queue));
        assert(!AudioQueueAllocateBuffer(queue, 32, &buffer));
        assert(!AudioQueueEnqueueBuffer(queue, buffer, 0, NULL));
        AudioTimeStamp now = {0}, request = {.mFlags = 1, .mSampleTime = 48000}, host = {.mFlags = 2};
        assert(AudioQueueDeviceGetCurrentTime(queue, &now) == FOURCC('s','t','o','p'));
        assert(!AudioQueueStart(queue, NULL));
        assert(!AudioQueueDeviceGetCurrentTime(queue, &now) && now.mFlags == 7);
        assert(!AudioQueueDeviceTranslateTime(queue, &request, &host) && host.mHostTime == 1000000000);
        assert(!AudioQueueDeviceGetNearestStartTime(queue, &request, 0) && request.mSampleTime >= now.mSampleTime + 1024);
        work_proc work; void *context;
        take(&work, &context);
        if (pass) assert(!AudioQueueDispose(queue, 1)); // Cancel pending delivery.
        work(context);
        assert(callbacks == 1);
    }
    LOAD(AudioQueueNewInputWithDispatchQueue,int,void **,const AudioStreamBasicDescription *,uint32_t,void *,void *);
    LOAD(AudioQueueNewOutputWithDispatchQueue,int,void **,const AudioStreamBasicDescription *,uint32_t,void *,void *);
    struct { void *isa; uint32_t flags, reserved; void *invoke; } block = {.invoke=dispatch_input};
    void *target = NULL;
    Buffer *recorded;
    assert(!AudioQueueNewInputWithDispatchQueue(&target,&format,0,&loop,&block));
    assert(!AudioQueueAllocateBuffer(target,32,&recorded));
    assert(!AudioQueueEnqueueBuffer(target,recorded,0,NULL));
    assert(!AudioQueueStart(target,NULL));
    work_proc invoke; void *argument;
    take(&invoke,&argument);
    invoke(argument);
    assert(delivered==1 && retained==2);
    assert(!AudioQueueDispose(target,1) && !retained);
    block.invoke = output;
    assert(!AudioQueueNewOutputWithDispatchQueue(&target,&format,0,&loop,&block));
    assert(!AudioQueueDispose(target,1) && !retained);
    LOAD(AudioQueueNewOutput,int,const AudioStreamBasicDescription *,void (*)(void *,void *,Buffer *),void *,void *,void *,uint32_t,void **);
    LOAD(AudioQueueProcessingTapNew,int,void *,TapProc,void *,uint32_t,uint32_t *,AudioStreamBasicDescription *,void **);
    LOAD(AudioQueueProcessingTapDispose,int,void *);
    LOAD(AudioQueueProcessingTapGetQueueTime,int,void *,double *,uint32_t *);
    LOAD(AudioQueueProcessingTapGetSourceAudio,int,void *,uint32_t,AudioTimeStamp *,uint32_t *,uint32_t *,AudioBufferList *);
    LOAD(AudioQueueSetOfflineRenderFormat,int,void *,const AudioStreamBasicDescription *,void *);
    LOAD(AudioQueueOfflineRender,int,void *,const AudioTimeStamp *,Buffer *,uint32_t);
    sourceAudio = AudioQueueProcessingTapGetSourceAudio;
    queueTime = AudioQueueProcessingTapGetQueueTime;
    void *playback = NULL, *tap = NULL;
    uint32_t maximum;
    AudioStreamBasicDescription processing;
    assert(!AudioQueueNewOutput(&format,output,NULL,NULL,NULL,0,&playback));
    assert(!AudioQueueProcessingTapNew(playback,tapProc,&tapped,1,&maximum,&processing,&tap));
    assert(tap && maximum && processing.mBitsPerChannel==32);
    assert(!AudioQueueSetOfflineRenderFormat(playback,&format,NULL));
    Buffer *source, *result;
    assert(!AudioQueueAllocateBuffer(playback,2000,&source));
    assert(!AudioQueueAllocateBuffer(playback,2000,&result));
    memset(source->data,1,2000);
    source->size = 2000;
    assert(!AudioQueueEnqueueBuffer(playback,source,0,NULL));
    assert(!AudioQueueStart(playback,NULL));
    AudioTimeStamp stamp = {.mFlags=1};
    assert(!AudioQueueOfflineRender(playback,&stamp,result,0));
    assert(!AudioQueueOfflineRender(playback,&stamp,result,400) && tapped >= 400);
    assert(!AudioQueueProcessingTapDispose(tap));
    assert(!AudioQueueDispose(playback,1));
    puts("AudioQueue run-loop delivery and cancellation passed");
}
