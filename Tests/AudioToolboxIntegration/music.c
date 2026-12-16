#include "PerryAudioToolbox.h"
#include "perry_interface.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <semaphore.h>
#include <time.h>
#include <dlfcn.h>
#include <stdio.h>

typedef struct { uint8_t channel, note, velocity, release; float duration; } Note;

static struct { intptr_t count; void *bytes; } file;
static void *create(const void *allocator, const void *data, intptr_t size) {
    file.count = size;
    file.bytes = malloc(size);
    memcpy(file.bytes,data,size);
    return &file;
}
static const void *bytes(void *data) { assert(data == &file); return file.bytes; }
static intptr_t length(void *data) { assert(data == &file); return file.count; }

static sem_t done;
static int called;
static void completed(void *context) { called++; }
static void *copyBlock(void *context) { return context; }
static void releaseBlock(void *context) { sem_post(&done); }
static void *lookup(const char *library, const char *symbol) {
    if (!strcmp(symbol, "_CFDataCreate")) return create;
    if (!strcmp(symbol, "_CFDataGetLength")) return length;
    if (!strcmp(symbol, "_CFDataGetBytePtr")) return bytes;
    if (!strcmp(symbol, "__Block_copy")) return copyBlock;
    if (!strcmp(symbol, "__Block_release")) return releaseBlock;
    return NULL;
}

int main(int argc, char **argv) {
    assert(argc == 2);
    void *lib = dlopen(argv[1], RTLD_NOW);
    assert(lib);
    perry_provider_startup_fn startup = (perry_provider_startup_fn)dlsym(lib,"perry_provider_startup");
    perry_startup_info info = { .version=2, .lookup_symbol=lookup };
    assert(startup);
    startup(&info);
#define LOAD(name,...) int (*name)(__VA_ARGS__) = dlsym(lib, "_" #name); assert(name)
    LOAD(NewMusicSequence,void **);
    LOAD(MusicSequenceFileCreateData,void *,uint32_t,uint32_t,int16_t,void **);
    LOAD(MusicSequenceFileLoadData,void *,void *,uint32_t,uint32_t);
    LOAD(MusicSequenceGetTrackCount,void *,uint32_t *);
    LOAD(DisposeMusicSequence,void *);
    LOAD(MusicSequenceNewTrack,void *,void **);
    LOAD(MusicSequenceGetTempoTrack,void *,void **);
    LOAD(MusicTrackNewExtendedTempoEvent,void *,double,double);
    LOAD(MusicSequenceGetSecondsForBeats,void *,double,double *);
    LOAD(MusicTrackNewMIDINoteEvent,void *,double,const Note *);
    LOAD(NewMusicEventIterator,void *,void **);
    LOAD(MusicEventIteratorGetEventInfo,void *,double *,uint32_t *,const void **,uint32_t *);
    LOAD(DisposeMusicEventIterator,void *);
    LOAD(NewMusicPlayer,void **);
    LOAD(MusicPlayerSetSequence,void *,void *);
    LOAD(MusicPlayerSetTime,void *,double);
    LOAD(MusicPlayerGetTime,void *,double *);
    LOAD(DisposeMusicPlayer,void *);
    void *sequence, *track, *tempo, *iterator, *player;
    assert(!NewMusicSequence(&sequence));
    assert(!MusicSequenceGetTempoTrack(sequence,&tempo));
    assert(!MusicTrackNewExtendedTempoEvent(tempo,0,60));
    double seconds;
    assert(!MusicSequenceGetSecondsForBeats(sequence,4,&seconds) && seconds == 4);
    assert(!MusicSequenceNewTrack(sequence,&track));
    Note note = {0,64,80,0,0.5f};
    assert(!MusicTrackNewMIDINoteEvent(track,2,&note));
    assert(!NewMusicEventIterator(track,&iterator));
    double beat;
    uint32_t kind, size;
    const void *data;
    assert(!MusicEventIteratorGetEventInfo(iterator,&beat,&kind,&data,&size));
    assert(beat == 2 && kind == 6 && size == sizeof note && ((const Note *)data)->note == 64);
    assert(!DisposeMusicEventIterator(iterator));
    assert(!NewMusicPlayer(&player));
    assert(!MusicPlayerSetSequence(player,sequence));
    assert(!MusicPlayerSetTime(player,1.25));
    assert(!MusicPlayerGetTime(player,&beat) && beat == 1.25);
    assert(!DisposeMusicPlayer(player));
    void *midi = NULL, *reloaded = NULL;
    uint32_t type = FOURCC('m','i','d','i'), tracks = 0;
    assert(!MusicSequenceFileCreateData(sequence,type,0,480,&midi));
    assert(midi == &file && file.count > 14 && !memcmp(file.bytes,"MThd",4));
    assert(!NewMusicSequence(&reloaded));
    assert(!MusicSequenceFileLoadData(reloaded,midi,type,0));
    free(file.bytes);
    assert(!MusicSequenceGetTrackCount(reloaded,&tracks) && tracks >= 1);
    assert(!DisposeMusicSequence(reloaded));
    assert(!DisposeMusicSequence(sequence));
    void (*play)(uint32_t,void *) = dlsym(lib,"_AudioServicesPlaySystemSoundWithCompletion");
    struct { void *isa; uint32_t flags, reserved; void *invoke; } block = {.invoke=completed};
    assert(play && !sem_init(&done,0,0));
    play(0,&block);
    struct timespec until;
    clock_gettime(CLOCK_REALTIME,&until);
    until.tv_sec += 5;
    assert(!sem_timedwait(&done,&until) && called == 1);
    sem_destroy(&done);
    puts("Music sequence, tempo, note and player passed");
}
