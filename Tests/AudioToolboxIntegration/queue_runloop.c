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
static uint8_t schedule(void *run_loop, work_proc work, void *context) {
    TestLoop *state = run_loop;
    pthread_mutex_lock(&state->lock);
    assert(!state->work);
    state->work = work;
    state->context = context;
    pthread_cond_signal(&state->ready);
    pthread_mutex_unlock(&state->lock);
    return 1;
}
static void *lookup(const char *library, const char *symbol) {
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
        assert(!AudioQueueStart(queue, NULL));
        work_proc work; void *context;
        take(&work, &context);
        if (pass) assert(!AudioQueueDispose(queue, 1)); // Cancel pending delivery.
        work(context);
        assert(callbacks == 1);
    }
    puts("AudioQueue run-loop delivery and cancellation passed");
}
