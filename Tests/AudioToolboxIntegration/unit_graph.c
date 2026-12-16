#include "PerryAudioToolbox.h"
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
typedef struct { uint32_t type, subtype, maker, flags, mask; } Desc;
typedef OSStatus (*RenderProc)(void *, uint32_t *, const AudioTimeStamp *, uint32_t, uint32_t, AudioBufferList *);
typedef struct { RenderProc proc; void *user; } Callback;
typedef struct { int32_t sourceNode; uint32_t sourceOutputNumber; int32_t destNode; uint32_t destInputNumber; } NodeConnection;
typedef struct { int32_t destNode; uint32_t destInputNumber; Callback callback; } NodeRenderCallback;
typedef struct { uint32_t type; union { NodeConnection connection; NodeRenderCallback inputCallback; } value; } NodeInteraction;
static int calls, notifications;
static OSStatus fill(void *user,uint32_t *flags,const AudioTimeStamp *time,uint32_t bus,uint32_t frames,AudioBufferList *data) {
    assert(user == &calls && time && data); calls++;
    for (uint32_t b=0;b<data->mNumberBuffers;b++) {
        float *p=data->mBuffers[b].mData;
        for (uint32_t i=0;i<frames;i++) p[i]=0.25f;
    }
    return 0;
}
static OSStatus notify(void *user,uint32_t *flags,const AudioTimeStamp *time,uint32_t bus,uint32_t frames,AudioBufferList *data) {
    assert(user == &notifications); notifications++; return 0;
}
int main(int argc, char **argv) {
    assert(argc == 2);
    void *lib=dlopen(argv[1],RTLD_NOW);
    if (!lib) { puts(dlerror()); return 1; }
#define LOAD(name,ret,...) typedef ret (*name##_fn)(__VA_ARGS__); name##_fn name=(name##_fn)dlsym(lib,"_" #name); assert(name)
    LOAD(AudioComponentFindNext,void *,void *,const Desc *);
    LOAD(AudioComponentInstanceNew,int,void *,void **);
    LOAD(AudioComponentInstanceDispose,int,void *);
    LOAD(AudioUnitSetProperty,int,void *,uint32_t,uint32_t,uint32_t,const void *,uint32_t);
    LOAD(AudioUnitInitialize,int,void *);
    LOAD(AudioUnitRender,int,void *,uint32_t *,const AudioTimeStamp *,uint32_t,uint32_t,AudioBufferList *);
    LOAD(AudioUnitAddRenderNotify,int,void *,RenderProc,void *);
    LOAD(AudioUnitRemoveRenderNotify,int,void *,RenderProc,void *);
    LOAD(NewAUGraph,int,void **);
    LOAD(AUGraphAddNode,int,void *,const Desc *,int32_t *);
    LOAD(AUGraphNodeInfo,int,void *,int32_t,Desc *,void **);
    LOAD(AUGraphConnectNodeInput,int,void *,int32_t,uint32_t,int32_t,uint32_t);
    LOAD(AUGraphSetNodeInputCallback,int,void *,int32_t,uint32_t,const Callback *);
    LOAD(AUGraphGetNumberOfInteractions,int,void *,uint32_t *);
    LOAD(AUGraphGetInteractionInfo,int,void *,uint32_t,NodeInteraction *);
    LOAD(AUGraphCountNodeInteractions,int,void *,int32_t,uint32_t *);
    LOAD(AUGraphGetNodeInteractions,int,void *,int32_t,uint32_t *,NodeInteraction *);
    LOAD(AUGraphGetNumberOfConnections,int,void *,uint32_t *);
    LOAD(AUGraphGetConnectionInfo,int,void *,uint32_t,int32_t *,uint32_t *,int32_t *,uint32_t *);
    LOAD(AUGraphCountNodeConnections,int,void *,int32_t,uint32_t *);
    LOAD(AUGraphGetNodeConnections,int,void *,int32_t,NodeConnection *,uint32_t *);
    LOAD(AUGraphInitialize,int,void *);
    LOAD(AUGraphClearConnections,int,void *);
    LOAD(AUGraphRemoveNode,int,void *,int32_t);
    LOAD(DisposeAUGraph,int,void *);
    Desc generic={0x61756f75,0x67656e72,0x6170706c,0,0};
    Desc converter={0x61756663,0x636f6e76,0x6170706c,0,0};
    Desc mixer={0x61756d78,0x6d636d78,0x6170706c,0,0};
    AudioStreamBasicDescription f={.mSampleRate=48000,.mFormatID=kAudioFormatLinearPCM,
      .mFormatFlags=kAudioFormatFlagIsFloat|kAudioFormatFlagIsPacked,.mBytesPerPacket=4,.mFramesPerPacket=1,
      .mBytesPerFrame=4,.mChannelsPerFrame=1,.mBitsPerChannel=32};
    AudioTimeStamp time={0}; uint32_t flags=0; float samples[8]={0};
    AudioBufferList data={.mNumberBuffers=1,.mBuffers={{.mNumberChannels=1,.mDataByteSize=sizeof samples,.mData=samples}}};
    void *component=AudioComponentFindNext(NULL,&generic), *unit=NULL;
    assert(component && AudioComponentInstanceNew(component,&unit)==0);
    assert(AudioUnitSetProperty(unit,8,1,0,&f,sizeof f)==0);
    assert(AudioUnitSetProperty(unit,8,2,0,&f,sizeof f)==0);
    Callback callback={fill,&calls};
    assert(AudioUnitSetProperty(unit,23,1,0,&callback,sizeof callback)==0);
    assert(AudioUnitAddRenderNotify(unit,notify,&notifications)==0);
    assert(AudioUnitInitialize(unit)==0);
    assert(AudioUnitRender(unit,&flags,&time,0,8,&data)==0);
    assert(calls==1 && notifications==2 && samples[0]==0.25f);
    assert(AudioUnitRemoveRenderNotify(unit,notify,&notifications)==0);
    assert(AudioComponentInstanceDispose(unit)==0);
    void *graph=NULL,*out=NULL; int32_t source,destination;
    assert(NewAUGraph(&graph)==0);
    assert(AUGraphAddNode(graph,&mixer,&source)==0);
    assert(AUGraphAddNode(graph,&generic,&destination)==0);
    assert(AUGraphNodeInfo(graph,destination,NULL,&out)==0);
    assert(AudioUnitSetProperty(out,8,1,0,&f,sizeof f)==0);
    assert(AudioUnitSetProperty(out,8,2,0,&f,sizeof f)==0);
    assert(AUGraphSetNodeInputCallback(graph,source,0,&callback)==0);
    assert(AUGraphConnectNodeInput(graph,source,0,destination,0)==0);
    uint32_t count=0;
    assert(AUGraphGetNumberOfInteractions(graph,&count)==0 && count==2);
    NodeInteraction interaction;
    assert(AUGraphGetInteractionInfo(graph,0,&interaction)==0 && interaction.type==2);
    assert(interaction.value.inputCallback.destNode==source && interaction.value.inputCallback.destInputNumber==0);
    assert(AUGraphGetInteractionInfo(graph,1,&interaction)==0 && interaction.type==1);
    assert(interaction.value.connection.sourceNode==source && interaction.value.connection.destNode==destination);
    assert(AUGraphCountNodeInteractions(graph,source,&count)==0 && count==2);
    NodeInteraction interactions[2]; count=1;
    assert(AUGraphGetNodeInteractions(graph,source,&count,interactions)==0 && count==1);
    count=2;
    assert(AUGraphGetNodeInteractions(graph,source,&count,interactions)==0 && count==2);
    assert(interactions[0].type==2 && interactions[1].type==1);
    assert(AUGraphGetNumberOfConnections(graph,&count)==0 && count==1);
    int32_t querySource, queryDestination; uint32_t queryOutput, queryInput;
    assert(AUGraphGetConnectionInfo(graph,0,&querySource,&queryOutput,&queryDestination,&queryInput)==0);
    assert(querySource==source && queryOutput==0 && queryDestination==destination && queryInput==0);
    assert(AUGraphCountNodeConnections(graph,source,&count)==0 && count==1);
    NodeConnection connection; count=1;
    assert(AUGraphGetNodeConnections(graph,source,&connection,&count)==0 && count==1);
    assert(connection.sourceNode==source && connection.destNode==destination);
    assert(AUGraphInitialize(graph)==0);
    memset(samples,0,sizeof samples);
    assert(AudioUnitRender(out,&flags,&time,0,8,&data)==0);
    assert(calls>=2 && samples[7]!=0);
    assert(AUGraphClearConnections(graph)==0);
    assert(AUGraphRemoveNode(graph,source)==0);
    assert(DisposeAUGraph(graph)==0);
    puts("AudioUnit and mixed-backend graph C ABI smoke passed");
}
