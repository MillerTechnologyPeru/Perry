#include "perry_interface.h"
#include <assert.h>
#include <dlfcn.h>
#include <semaphore.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

typedef void (*ReadProc)(const void *, void *, void *);
typedef struct { uint8_t channel, note, velocity, release; float duration; } Note;
static void *midi;
static int input, destination, connection, received, sent;
static sem_t played;
typedef struct SysexRequest {
    uint32_t destination;
    const uint8_t *data;
    uint32_t remaining;
    uint8_t complete;
    uint8_t reserved[3];
    void (*completion)(struct SysexRequest *);
    void *context;
} SysexRequest;

static const uint8_t sysex_bytes[] = {0xf0, 0x7d, 42, 0xf7};
static int sysex_received;
static void receive_sysex(const void *list, void *context, void *connection) {
    const uint8_t *bytes = list;
    uint16_t length;
    memcpy(&length, bytes + 12, sizeof length);
    assert(length == sizeof sysex_bytes && !memcmp(bytes + 14, sysex_bytes, length));
    sysex_received++;
}

static void complete_sysex(SysexRequest *request) {
    assert(request->complete && !request->remaining);
    assert(request->data == sysex_bytes + sizeof sysex_bytes && sysex_received == 1);
    sem_post(request->context);
}

static void *lookup(const char *library, const char *symbol) {
    return !strcmp(symbol, "_perry_MIDISendBytes") ? dlsym(midi, symbol) : NULL;
}

static void receive(const void *list, void *context, void *source) {
    const uint8_t *bytes = list;
    uint32_t count;
    uint64_t time;
    uint16_t length;
    memcpy(&count, bytes, 4);
    memcpy(&time, bytes + 4, 8);
    memcpy(&length, bytes + 12, 2);
    assert(count == 1 && length == 3);
    if (context == &input) {
        assert(source == &connection && time == 123);
        assert(!memcmp(bytes + 14, "\x90\x40\x7f", 3));
        received++;
    } else {
        assert(context == &destination && !source);
        if (sent == 0) {
            assert(time == 123 && !memcmp(bytes + 14, "\x90\x40\x7f", 3));
        } else {
            assert(bytes[14] == (sent == 1 ? 0x91 : 0x81) && bytes[15] == 60);
            assert(bytes[16] == (sent == 1 ? 100 : 12));
        }
        if (++sent == 3) sem_post(&played);
    }
}

int main(int argc, char **argv) {
    assert(argc == 3);
    void *audio = dlopen(argv[1], RTLD_NOW);
    midi = dlopen(argv[2], RTLD_NOW);
    assert(audio && midi);
    perry_provider_startup_fn startup = dlsym(audio, "perry_provider_startup");
    perry_startup_info info = { .version=2, .lookup_symbol=lookup };
    assert(startup);
    startup(&info);
#define LOAD(lib,type,name,...) type (*name)(__VA_ARGS__) = dlsym(lib, "_" #name); assert(name)
#define MIDI(name,...) LOAD(midi,int,name,__VA_ARGS__)
#define AUDIO(name,...) LOAD(audio,int,name,__VA_ARGS__)
    MIDI(MIDIClientCreate,void *,void *,void *,uint32_t *);
    MIDI(MIDIDestinationCreate,uint32_t,void *,ReadProc,void *,uint32_t *);
    MIDI(MIDISourceCreate,uint32_t,void *,uint32_t *);
    MIDI(MIDIOutputPortCreate,uint32_t,void *,uint32_t *);
    MIDI(MIDIInputPortCreate,uint32_t,void *,ReadProc,void *,uint32_t *);
    MIDI(MIDIPortConnectSource,uint32_t,uint32_t,void *);
    MIDI(MIDIPortDisconnectSource,uint32_t,uint32_t);
    MIDI(MIDIReceived,uint32_t,void *);
    MIDI(MIDISend,uint32_t,uint32_t,void *);
    MIDI(MIDIEndpointDispose,uint32_t);
    MIDI(MIDIClientDispose,uint32_t);
    LOAD(midi,void *,MIDIPacketListInit,void *);
    LOAD(midi,void *,MIDIPacketListAdd,void *,uintptr_t,void *,uint64_t,uintptr_t,const void *);
    LOAD(midi,void *,MIDIEventListInit,void *,int32_t);
    LOAD(midi,void *,MIDIEventListAdd,void *,uintptr_t,void *,uint64_t,uintptr_t,const uint32_t *);
    uint32_t events[64], words[] = {0x40903c00, 0xffff0000};
    void *event = MIDIEventListInit(events,2);
    assert(event == events + 2);
    assert(!MIDIEventListAdd(events,27,event,123,2,words));
    assert(MIDIEventListAdd(events,sizeof events,event,123,2,words) == event);
    assert(events[0] == 2 && events[1] == 1 && events[4] == 2);
    assert(!memcmp(events + 5,words,sizeof words));

    LOAD(midi,uintptr_t,MIDIGetNumberOfDevices,void);
    LOAD(midi,uint32_t,MIDIGetDevice,uintptr_t);
    LOAD(midi,uintptr_t,MIDIDeviceGetNumberOfEntities,uint32_t);
    LOAD(midi,uint32_t,MIDIDeviceGetEntity,uint32_t,uintptr_t);
    MIDI(MIDIEntityGetDevice,uint32_t,uint32_t *);
    MIDI(MIDIEndpointGetEntity,uint32_t,uint32_t *);
    MIDI(MIDIObjectFindByUniqueID,int32_t,uint32_t *,int32_t *);
    MIDI(MIDISendSysex,SysexRequest *);
    MIDI(MIDIFlushOutput,uint32_t);
    MIDI(MIDIRestart,void);
    MIDI(MIDISourceCreateWithProtocol,uint32_t,void *,int32_t,uint32_t *);
    MIDI(MIDIReceivedEventList,uint32_t,void *);
    MIDI(MIDISendEventList,uint32_t,uint32_t,void *);
    assert(!MIDIRestart());
    if (MIDIGetNumberOfDevices() != 0) {
        uint32_t device = MIDIGetDevice(0), parent = 0;
        assert(device && MIDIDeviceGetNumberOfEntities(device) > 0);
        uint32_t entity = MIDIDeviceGetEntity(device,0);
        assert(entity && !MIDIEntityGetDevice(entity,&parent) && parent == device);
    }

    uint32_t client, dest, src, in, out;
    assert(!MIDIClientCreate(NULL,NULL,NULL,&client));
    assert(!MIDIDestinationCreate(client,NULL,receive,&destination,&dest));
    assert(!MIDISourceCreate(client,NULL,&src));
    assert(!MIDIInputPortCreate(client,NULL,receive,&input,&in));
    assert(!MIDIOutputPortCreate(client,NULL,&out));

    uint32_t ump_source = 0;
    assert(MIDISourceCreateWithProtocol(client,NULL,0,&ump_source) != 0);
    assert(!MIDISourceCreateWithProtocol(client,NULL,2,&ump_source));
    assert(!MIDIReceivedEventList(ump_source,events));
    assert(MIDIReceivedEventList(src,events) != 0);
    assert(MIDISendEventList(out,dest,events) != 0);
    events[0] = 1;
    assert(MIDIReceivedEventList(ump_source,events) != 0);
    events[0] = 2;
    assert(!MIDIEndpointDispose(ump_source));
    assert(MIDIReceivedEventList(ump_source,events) != 0);
    assert(!MIDIPortConnectSource(in,src,&connection));
    uint32_t list[64];
    void *packet = MIDIPacketListInit(list);
    assert(packet && !MIDIPacketListAdd(list,16,packet,123,3,"\x90\x40\x7f"));
    assert(MIDIPacketListAdd(list,sizeof list,packet,123,3,"\x90\x40\x7f"));
    assert(!MIDISend(out,dest,list) && sent == 1);
    assert(!MIDIReceived(src,list) && received == 1);
    assert(!MIDIPortDisconnectSource(in,src));
    assert(!MIDIReceived(src,list) && received == 1);

    AUDIO(NewMusicSequence,void **);
    AUDIO(MusicSequenceGetAUGraph,void *,void **);
    AUDIO(MusicSequenceSetAUGraph,void *,void *);
    AUDIO(NewAUGraph,void **);
    AUDIO(DisposeAUGraph,void *);
    AUDIO(MusicSequenceSetMIDIEndpoint,void *,uint32_t);
    AUDIO(MusicSequenceNewTrack,void *,void **);
    AUDIO(MusicTrackNewMIDINoteEvent,void *,double,const Note *);
    AUDIO(NewMusicPlayer,void **);
    AUDIO(MusicPlayerSetSequence,void *,void *);
    AUDIO(MusicPlayerStart,void *);
    AUDIO(MusicPlayerStop,void *);
    AUDIO(DisposeMusicPlayer,void *);
    AUDIO(DisposeMusicSequence,void *);
    void *sequence, *track, *player, *graph, *other;
    assert(!NewMusicSequence(&sequence));
    assert(!MusicSequenceGetAUGraph(sequence,&graph) && graph);
    assert(!MusicSequenceGetAUGraph(sequence,&other) && other == graph);
    assert(!NewAUGraph(&other));
    assert(!MusicSequenceSetAUGraph(sequence,other));
    assert(!MusicSequenceGetAUGraph(sequence,&graph) && graph == other);
    assert(!MusicSequenceSetMIDIEndpoint(sequence,dest));
    assert(!MusicSequenceNewTrack(sequence,&track));
    Note note = {1,60,100,12,0.05f};
    assert(!MusicTrackNewMIDINoteEvent(track,0,&note));
    assert(!NewMusicPlayer(&player));
    assert(!MusicPlayerSetSequence(player,sequence));
    assert(!sem_init(&played,0,0));
    assert(!MusicPlayerStart(player));
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME,&deadline);
    deadline.tv_sec += 3;
    assert(!sem_timedwait(&played,&deadline));
    assert(!MusicPlayerStop(player));
    assert(!DisposeMusicPlayer(player));
    assert(!DisposeMusicSequence(sequence));
    assert(!DisposeAUGraph(other));
    assert(!MIDIEndpointDispose(dest));
    MIDISend(out,dest,list);
    assert(sent == 3);
    assert(!MIDIEndpointDispose(src));
    uint32_t sysex_dest, found = 0, entity = UINT32_MAX;
    int32_t kind = -1;
    assert(!MIDIDestinationCreate(client,NULL,receive_sysex,NULL,&sysex_dest));
    assert(!MIDIObjectFindByUniqueID((int32_t)sysex_dest,&found,&kind));
    assert(found == sysex_dest && kind == 3);
    assert(!MIDIEndpointGetEntity(sysex_dest,&entity) && entity == 0);
    assert(!MIDIFlushOutput(sysex_dest));

    sem_t sysex_done;
    assert(!sem_init(&sysex_done,0,0));
    SysexRequest request = {sysex_dest,sysex_bytes,sizeof sysex_bytes,0,{0},complete_sysex,&sysex_done};
    assert(!MIDISendSysex(&request));
    clock_gettime(CLOCK_REALTIME,&deadline);
    deadline.tv_sec += 3;
    assert(!sem_timedwait(&sysex_done,&deadline));
    sem_destroy(&sysex_done);
    assert(!MIDIClientDispose(client));
    sem_destroy(&played);
    puts("CoreMIDI routing and MusicPlayer passed");
}
