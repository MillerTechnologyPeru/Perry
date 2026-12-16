// Audio processing graphs, over the audio units here: a node is a unit,
// made when it is added; connecting nodes and setting input callbacks set
// the units' connection and callback properties at once; starting the
// graph starts its output units.

#include "PerryAudioToolbox.h"

#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

typedef struct AudioComponentDescription {
    uint32_t componentType, componentSubType, componentManufacturer, componentFlags, componentFlagsMask;
} AudioComponentDescription;

typedef struct AURenderCallbackStruct {
    void *inputProc;
    void *inputProcRefCon;
} AURenderCallbackStruct;

typedef struct AudioUnitConnection {
    void *sourceAudioUnit;
    uint32_t sourceOutputNumber;
    uint32_t destInputNumber;
} AudioUnitConnection;
typedef struct AudioUnitNodeConnection {
    int32_t sourceNode;
    uint32_t sourceOutputNumber;
    int32_t destNode;
    uint32_t destInputNumber;
} AudioUnitNodeConnection;
typedef struct AudioUnitNodeRenderCallback {
    int32_t destNode;
    uint32_t destInputNumber;
    AURenderCallbackStruct callback;
} AudioUnitNodeRenderCallback;
typedef struct AudioUnitNodeInteraction {
    uint32_t type;
    union { AudioUnitNodeConnection connection; AudioUnitNodeRenderCallback inputCallback; } value;
} AudioUnitNodeInteraction;

void *darwin_AudioComponentFindNext(const void *after, const AudioComponentDescription *description) DARWIN_SYMBOL(AudioComponentFindNext);
OSStatus darwin_AudioComponentInstanceNew(const void *component, void **out) DARWIN_SYMBOL(AudioComponentInstanceNew);
OSStatus darwin_AudioComponentInstanceDispose(void *unit) DARWIN_SYMBOL(AudioComponentInstanceDispose);
OSStatus darwin_AudioUnitInitialize(void *unit) DARWIN_SYMBOL(AudioUnitInitialize);
OSStatus darwin_AudioUnitUninitialize(void *unit) DARWIN_SYMBOL(AudioUnitUninitialize);
OSStatus darwin_AudioUnitSetProperty(void *unit, uint32_t id, uint32_t scope, uint32_t element, const void *value, uint32_t size) DARWIN_SYMBOL(AudioUnitSetProperty);
OSStatus darwin_AudioUnitGetProperty(void *unit, uint32_t id, uint32_t scope, uint32_t element, void *value, uint32_t *size) DARWIN_SYMBOL(AudioUnitGetProperty);
OSStatus darwin_AudioComponentGetDescription(const void *component, AudioComponentDescription *description) DARWIN_SYMBOL(AudioComponentGetDescription);
OSStatus darwin_AudioOutputUnitStart(void *unit) DARWIN_SYMBOL(AudioOutputUnitStart);
OSStatus darwin_AudioOutputUnitStop(void *unit) DARWIN_SYMBOL(AudioOutputUnitStop);
OSStatus darwin_AudioUnitAddRenderNotify(void *unit, void *proc, void *refcon) DARWIN_SYMBOL(AudioUnitAddRenderNotify);
OSStatus darwin_AudioUnitRemoveRenderNotify(void *unit, void *proc, void *refcon) DARWIN_SYMBOL(AudioUnitRemoveRenderNotify);

#define kAUGraphErr_NodeNotFound (-10860)
#define kAUGraphErr_InvalidConnection (-10861)
#define kAUGraphErr_OutputNodeErr (-10862)
#define kAUGraphErr_CannotDoInCurrentContext (-10863)
#define kAUGraphErr_InvalidAudioUnit (-10864)
#define kAudioUnitProperty_MakeConnection 1
#define kAudioUnitProperty_SetRenderCallback 23
#define kAudioUnitProperty_ElementCount 11
#define kAudioUnitScope_Input 1
#define kAudioUnitType_Output FOURCC('a', 'u', 'o', 'u')

typedef struct meter {
    struct graph *owner;
    void *unit;
    _Atomic uint64_t start;
} meter;

typedef struct node {
    int32_t id;
    AudioComponentDescription description;
    void *unit;
    struct graph *child;
    meter *timing;
} node;

typedef struct graph {
    uint32_t magic;
    pthread_mutex_t lock;
    node *nodes;
    uint32_t count, capacity;
    int32_t next_id;
    bool open, initialized, running;
    struct graph *parent;
    float average, maximum;
} graph;

#define GRAPH_MAGIC FOURCC('p', 'a', 'g', 'r')

static graph *valid(void *handle) {
    graph *g = handle;
    return g && g->magic == GRAPH_MAGIC ? g : NULL;
}

static node *find(graph *g, int32_t id) {
    for (uint32_t i = 0; i < g->count; i++) if (g->nodes[i].id == id) return &g->nodes[i];
    return NULL;
}

OSStatus darwin_NewAUGraph(void **out) DARWIN_SYMBOL(NewAUGraph);
OSStatus darwin_NewAUGraph(void **out) {
    if (!out) return kAudio_ParamError;
    graph *g = calloc(1, sizeof *g);
    if (!g) return kAudio_MemFullError;
    g->magic = GRAPH_MAGIC;
    g->next_id = 1;
    pthread_mutex_init(&g->lock, NULL);
    *out = g;
    perry_audio_trace("AUGraph %p: new", (void *)g);
    return 0;
}

static OSStatus append_node(graph *g, node item, int32_t *out) {
    pthread_mutex_lock(&g->lock);
    if (g->count == g->capacity) {
        uint32_t capacity = g->capacity ? g->capacity * 2 : 8;
        node *grown = realloc(g->nodes, capacity * sizeof *grown);
        if (!grown) { pthread_mutex_unlock(&g->lock); return kAudio_MemFullError; }
        g->nodes = grown;
        g->capacity = capacity;
    }
    node *n = &g->nodes[g->count++];
    *n = item;
    n->id = g->next_id++;
    *out = n->id;
    pthread_mutex_unlock(&g->lock);
    return 0;
}

static void *node_unit(node *n) {
    if (!n) return NULL;
    if (!n->child) return n->unit;
    for (uint32_t i = 0; i < n->child->count; i++) {
        node *output = &n->child->nodes[i];
        if (output->description.componentType == kAudioUnitType_Output) return output->unit;
    }
    return NULL;
}

static void destroy_graph(graph *g);

OSStatus darwin_AUGraphNewNodeSubGraph(void *, int32_t *) DARWIN_SYMBOL(AUGraphNewNodeSubGraph);
OSStatus darwin_AUGraphNewNodeSubGraph(void *handle, int32_t *out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    void *raw = NULL;
    OSStatus status = darwin_NewAUGraph(&raw);
    if (status) return status;
    graph *child = raw;
    child->parent = g;
    child->open = g->open;
    status = append_node(g, (node){ .child = child }, out);
    if (status) destroy_graph(child);
    return status;
}

OSStatus darwin_AUGraphGetNodeInfoSubGraph(void *, int32_t, void **) DARWIN_SYMBOL(AUGraphGetNodeInfoSubGraph);
OSStatus darwin_AUGraphGetNodeInfoSubGraph(void *handle, int32_t id, void **out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    node *n = find(g, id);
    *out = n ? n->child : NULL;
    if (!n) return kAUGraphErr_NodeNotFound;
    return *out ? 0 : kAudio_ParamError;
}

OSStatus darwin_AUGraphIsNodeSubGraph(void *, int32_t, uint8_t *) DARWIN_SYMBOL(AUGraphIsNodeSubGraph);
OSStatus darwin_AUGraphIsNodeSubGraph(void *handle, int32_t id, uint8_t *out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    node *n = find(g, id);
    if (!n) return kAUGraphErr_NodeNotFound;
    *out = n->child != NULL;
    return 0;
}

uint64_t darwin_AudioGetCurrentHostTime(void) DARWIN_SYMBOL(AudioGetCurrentHostTime);

static OSStatus measure(void *context, uint32_t *flags, const AudioTimeStamp *time, uint32_t bus,
                        uint32_t frames, AudioBufferList *data) {
    meter *m = context;
    if (*flags & (1u << 2)) {
        atomic_store(&m->start, darwin_AudioGetCurrentHostTime());
    } else if ((*flags & (1u << 3)) && frames) {
        uint64_t start = atomic_exchange(&m->start, 0);
        if (!start) return 0;
        uint64_t elapsed = darwin_AudioGetCurrentHostTime() - start;
        double rate = 0;
        uint32_t size = sizeof rate;
        if (darwin_AudioUnitGetProperty(m->unit, 2, 2, 0, &rate, &size) || !(rate > 0)) return 0;
        float load = (float)((double)elapsed / 1e9 * rate / frames);
        graph *g = m->owner;
        pthread_mutex_lock(&g->lock);
        if (g->running) {
            g->average = g->average * 0.9f + load * 0.1f;
            if (load > g->maximum) g->maximum = load;
        }
        pthread_mutex_unlock(&g->lock);
    }
    return 0;
}

OSStatus darwin_AUGraphAddNode(void *handle, const AudioComponentDescription *description, int32_t *out) DARWIN_SYMBOL(AUGraphAddNode);
OSStatus darwin_AUGraphAddNode(void *handle, const AudioComponentDescription *description, int32_t *out) {
    graph *g = valid(handle);
    if (!g || !description || !out) return kAudio_ParamError;
    const void *component = darwin_AudioComponentFindNext(NULL, description);
    if (!component) {
        perry_audio_trace("AUGraph %p: no unit for '%.4s'/'%.4s'", handle, (const char *)&description->componentType,
                          (const char *)&description->componentSubType);
        return kAUGraphErr_InvalidAudioUnit;
    }
    void *unit = NULL;
    OSStatus status = darwin_AudioComponentInstanceNew(component, &unit);
    if (status) return status;
    AudioComponentDescription actual = *description;
    darwin_AudioComponentGetDescription(component, &actual);
    meter *timing = NULL;
    if (actual.componentType == kAudioUnitType_Output) {
        timing = malloc(sizeof *timing);
        if (!timing) { darwin_AudioComponentInstanceDispose(unit); return kAudio_MemFullError; }
        *timing = (meter){ .owner = g, .unit = unit };
        if (darwin_AudioUnitAddRenderNotify(unit, measure, timing)) {
            free(timing);
            timing = NULL;
        }
    }
    status = append_node(g, (node){ .description = actual, .unit = unit, .timing = timing }, out);
    if (status) {
        darwin_AudioComponentInstanceDispose(unit);
        free(timing);
    }
    return status;
}

// Disconnect references before disposing a node's unit. A unit can be
// connected to several input elements of several other nodes.
static uint32_t input_count(void *unit) {
    uint32_t count = 0, size = sizeof count;
    if (darwin_AudioUnitGetProperty(unit, kAudioUnitProperty_ElementCount, kAudioUnitScope_Input, 0, &count, &size)) return 0;
    return count > 128 ? 128 : count;
}

static void disconnect_from(graph *g, void *source) {
    for (uint32_t i = 0; i < g->count; i++) {
        void *unit = g->nodes[i].unit;
        if (unit == source) continue;
        uint32_t count = input_count(unit);
        for (uint32_t input = 0; input < count; input++) {
            AudioUnitConnection connection = { 0 };
            uint32_t size = sizeof connection;
            if (!darwin_AudioUnitGetProperty(unit, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input,
                                            input, &connection, &size) && connection.sourceAudioUnit == source)
                darwin_AudioUnitSetProperty(unit, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, input, NULL, 0);
        }
    }
}

OSStatus darwin_AUGraphRemoveNode(void *handle, int32_t id) DARWIN_SYMBOL(AUGraphRemoveNode);
OSStatus darwin_AUGraphRemoveNode(void *handle, int32_t id) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    pthread_mutex_lock(&g->lock);
    node *n = find(g, id);
    if (!n) { pthread_mutex_unlock(&g->lock); return kAUGraphErr_NodeNotFound; }
    void *unit = node_unit(n);
    graph *child = n->child;
    pthread_mutex_unlock(&g->lock);
    if (unit) {
        disconnect_from(g, unit);
        if (g->parent) disconnect_from(g->parent, unit);
    }
    pthread_mutex_lock(&g->lock);
    n = find(g, id);
    if (!n) { pthread_mutex_unlock(&g->lock); return kAUGraphErr_NodeNotFound; }
    meter *timing = n->timing;
    *n = g->nodes[--g->count];
    pthread_mutex_unlock(&g->lock);
    if (child) { destroy_graph(child); return 0; }
    darwin_AudioOutputUnitStop(unit);
    darwin_AudioComponentInstanceDispose(unit);
    free(timing);
    return 0;
}

OSStatus darwin_AUGraphGetNodeCount(void *handle, uint32_t *count) DARWIN_SYMBOL(AUGraphGetNodeCount);
OSStatus darwin_AUGraphGetNodeCount(void *handle, uint32_t *count) {
    graph *g = valid(handle);
    if (!g || !count) return kAudio_ParamError;
    *count = g->count;
    return 0;
}

OSStatus darwin_AUGraphGetIndNode(void *handle, uint32_t index, int32_t *out) DARWIN_SYMBOL(AUGraphGetIndNode);
OSStatus darwin_AUGraphGetIndNode(void *handle, uint32_t index, int32_t *out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    if (index >= g->count) return kAUGraphErr_NodeNotFound;
    *out = g->nodes[index].id;
    return 0;
}

OSStatus darwin_AUGraphNodeInfo(void *handle, int32_t id, AudioComponentDescription *description, void **unit)
    DARWIN_SYMBOL(AUGraphNodeInfo);
OSStatus darwin_AUGraphNodeInfo(void *handle, int32_t id, AudioComponentDescription *description, void **unit) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    pthread_mutex_lock(&g->lock);
    node *n = find(g, id);
    if (n) {
        if (description) *description = n->description;
        if (unit) *unit = node_unit(n);
    }
    pthread_mutex_unlock(&g->lock);
    if (!n) perry_audio_trace("AUGraph %p: no node %d", handle, id);
    return n ? 0 : kAUGraphErr_NodeNotFound;
}

// The graph's calls from before Mac OS X 10.5, with class data (a
// unit's saved state) that isn't kept.
OSStatus darwin_AUGraphNewNode(void *handle, const AudioComponentDescription *description, uint32_t classDataSize,
                               const void *classData, int32_t *out) DARWIN_SYMBOL(AUGraphNewNode);
OSStatus darwin_AUGraphNewNode(void *handle, const AudioComponentDescription *description, uint32_t classDataSize,
                               const void *classData, int32_t *out) {
    (void)classDataSize, (void)classData;
    return darwin_AUGraphAddNode(handle, description, out);
}

OSStatus darwin_AUGraphGetNodeInfo(void *handle, int32_t id, AudioComponentDescription *description, uint32_t *classDataSize,
                                   void **classData, void **unit) DARWIN_SYMBOL(AUGraphGetNodeInfo);
OSStatus darwin_AUGraphGetNodeInfo(void *handle, int32_t id, AudioComponentDescription *description, uint32_t *classDataSize,
                                   void **classData, void **unit) {
    if (classDataSize) *classDataSize = 0;
    if (classData) *classData = NULL;
    return darwin_AUGraphNodeInfo(handle, id, description, unit);
}

static void *unit_of(graph *g, int32_t id) {
    pthread_mutex_lock(&g->lock);
    node *n = find(g, id);
    void *unit = node_unit(n);
    pthread_mutex_unlock(&g->lock);
    return unit;
}

// Interactions are reconstructed from each unit's public connection and
// render-callback properties. This also sees units Media backs natively.
#define NODE_INTERACTION_CONNECTION 1
#define NODE_INTERACTION_CALLBACK 2

static int32_t node_for_unit(graph *g, void *unit) {
    for (uint32_t i = 0; i < g->count; i++) if (node_unit(&g->nodes[i]) == unit) return g->nodes[i].id;
    return 0;
}

static uint32_t enumerate_interactions(graph *g, int32_t only_node, bool connections_only,
                                       AudioUnitNodeInteraction *out, uint32_t capacity) {
    uint32_t count = 0;
    for (uint32_t i = 0; i < g->count; i++) {
        node *destination = &g->nodes[i];
        uint32_t inputs = input_count(destination->unit);
        for (uint32_t input = 0; input < inputs; input++) {
            AudioUnitConnection connection = { 0 };
            uint32_t size = sizeof connection;
            if (!darwin_AudioUnitGetProperty(destination->unit, kAudioUnitProperty_MakeConnection,
                    kAudioUnitScope_Input, input, &connection, &size) && connection.sourceAudioUnit) {
                int32_t source = node_for_unit(g, connection.sourceAudioUnit);
                if (source && (only_node == 0 || only_node == source || only_node == destination->id)) {
                    if (out && count < capacity) out[count] = (AudioUnitNodeInteraction){
                        NODE_INTERACTION_CONNECTION, { .connection = {
                            source, connection.sourceOutputNumber, destination->id, input
                        } }
                    };
                    count++;
                }
            }
            if (connections_only) continue;
            AURenderCallbackStruct callback = { 0 };
            size = sizeof callback;
            if (!darwin_AudioUnitGetProperty(destination->unit, kAudioUnitProperty_SetRenderCallback,
                    kAudioUnitScope_Input, input, &callback, &size) && callback.inputProc
                && (only_node == 0 || only_node == destination->id)) {
                if (out && count < capacity) out[count] = (AudioUnitNodeInteraction){
                    NODE_INTERACTION_CALLBACK, { .inputCallback = { destination->id, input, callback } }
                };
                count++;
            }
        }
    }
    return count;
}

OSStatus darwin_AUGraphGetNumberOfInteractions(void *handle, uint32_t *out) DARWIN_SYMBOL(AUGraphGetNumberOfInteractions);
OSStatus darwin_AUGraphGetNumberOfInteractions(void *handle, uint32_t *out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    *out = enumerate_interactions(g, 0, false, NULL, 0);
    return 0;
}
OSStatus darwin_AUGraphGetInteractionInfo(void *handle, uint32_t index, AudioUnitNodeInteraction *out)
    DARWIN_SYMBOL(AUGraphGetInteractionInfo);
OSStatus darwin_AUGraphGetInteractionInfo(void *handle, uint32_t index, AudioUnitNodeInteraction *out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    uint32_t count = enumerate_interactions(g, 0, false, NULL, 0);
    if (index >= count) return kAUGraphErr_NodeNotFound;
    AudioUnitNodeInteraction *items = calloc(count, sizeof *items);
    if (!items) return kAudio_MemFullError;
    enumerate_interactions(g, 0, false, items, count);
    *out = items[index];
    free(items);
    return 0;
}
OSStatus darwin_AUGraphCountNodeInteractions(void *handle, int32_t id, uint32_t *out)
    DARWIN_SYMBOL(AUGraphCountNodeInteractions);
OSStatus darwin_AUGraphCountNodeInteractions(void *handle, int32_t id, uint32_t *out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    if (!find(g, id)) return kAUGraphErr_NodeNotFound;
    *out = enumerate_interactions(g, id, false, NULL, 0);
    return 0;
}
OSStatus darwin_AUGraphGetNodeInteractions(void *handle, int32_t id, uint32_t *ioCount, AudioUnitNodeInteraction *out)
    DARWIN_SYMBOL(AUGraphGetNodeInteractions);
OSStatus darwin_AUGraphGetNodeInteractions(void *handle, int32_t id, uint32_t *ioCount, AudioUnitNodeInteraction *out) {
    graph *g = valid(handle);
    if (!g || !ioCount) return kAudio_ParamError;
    if (!find(g, id)) return kAUGraphErr_NodeNotFound;
    uint32_t capacity = *ioCount, total = enumerate_interactions(g, id, false, NULL, 0);
    if (out) enumerate_interactions(g, id, false, out, capacity);
    *ioCount = out && capacity < total ? capacity : total;
    return 0;
}

// The older macOS-only connection queries report only unit-to-unit links.
OSStatus darwin_AUGraphGetNumberOfConnections(void *handle, uint32_t *out) DARWIN_SYMBOL(AUGraphGetNumberOfConnections);
OSStatus darwin_AUGraphGetNumberOfConnections(void *handle, uint32_t *out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    *out = enumerate_interactions(g, 0, true, NULL, 0);
    return 0;
}
OSStatus darwin_AUGraphGetConnectionInfo(void *handle, uint32_t index, int32_t *source,
    uint32_t *sourceOutput, int32_t *destination, uint32_t *destinationInput) DARWIN_SYMBOL(AUGraphGetConnectionInfo);
OSStatus darwin_AUGraphGetConnectionInfo(void *handle, uint32_t index, int32_t *source,
    uint32_t *sourceOutput, int32_t *destination, uint32_t *destinationInput) {
    graph *g = valid(handle);
    if (!g || !source || !sourceOutput || !destination || !destinationInput) return kAudio_ParamError;
    uint32_t count = enumerate_interactions(g, 0, true, NULL, 0);
    if (index >= count) return kAUGraphErr_NodeNotFound;
    AudioUnitNodeInteraction *items = calloc(count, sizeof *items);
    if (!items) return kAudio_MemFullError;
    enumerate_interactions(g, 0, true, items, count);
    AudioUnitNodeConnection c = items[index].value.connection;
    free(items);
    *source = c.sourceNode; *sourceOutput = c.sourceOutputNumber;
    *destination = c.destNode; *destinationInput = c.destInputNumber;
    return 0;
}
OSStatus darwin_AUGraphCountNodeConnections(void *handle, int32_t id, uint32_t *out) DARWIN_SYMBOL(AUGraphCountNodeConnections);
OSStatus darwin_AUGraphCountNodeConnections(void *handle, int32_t id, uint32_t *out) {
    graph *g = valid(handle);
    if (!g || !out) return kAudio_ParamError;
    if (!find(g, id)) return kAUGraphErr_NodeNotFound;
    *out = enumerate_interactions(g, id, true, NULL, 0);
    return 0;
}
OSStatus darwin_AUGraphGetNodeConnections(void *handle, int32_t id, AudioUnitNodeConnection *out, uint32_t *ioCount)
    DARWIN_SYMBOL(AUGraphGetNodeConnections);
OSStatus darwin_AUGraphGetNodeConnections(void *handle, int32_t id, AudioUnitNodeConnection *out, uint32_t *ioCount) {
    graph *g = valid(handle);
    if (!g || !ioCount) return kAudio_ParamError;
    if (!find(g, id)) return kAUGraphErr_NodeNotFound;
    uint32_t capacity = *ioCount, total = enumerate_interactions(g, id, true, NULL, 0);
    uint32_t written = out && capacity < total ? capacity : total;
    if (out && written) {
        AudioUnitNodeInteraction *items = calloc(total, sizeof *items);
        if (!items) return kAudio_MemFullError;
        enumerate_interactions(g, id, true, items, total);
        for (uint32_t i = 0; i < written; i++) out[i] = items[i].value.connection;
        free(items);
    }
    *ioCount = written;
    return 0;
}

OSStatus darwin_AUGraphConnectNodeInput(void *handle, int32_t source, uint32_t output, int32_t destination, uint32_t input)
    DARWIN_SYMBOL(AUGraphConnectNodeInput);
OSStatus darwin_AUGraphConnectNodeInput(void *handle, int32_t source, uint32_t output, int32_t destination, uint32_t input) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    void *from = unit_of(g, source), *to = unit_of(g, destination);
    if (!from || !to) return kAUGraphErr_NodeNotFound;
    if (from == to) return kAUGraphErr_InvalidConnection;
    AudioUnitConnection connection = { from, output, input };
    OSStatus status = darwin_AudioUnitSetProperty(to, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, input,
                                                  &connection, sizeof connection);
    return status ? kAUGraphErr_InvalidConnection : 0;
}

OSStatus darwin_AUGraphDisconnectNodeInput(void *handle, int32_t destination, uint32_t input) DARWIN_SYMBOL(AUGraphDisconnectNodeInput);
OSStatus darwin_AUGraphDisconnectNodeInput(void *handle, int32_t destination, uint32_t input) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    void *to = unit_of(g, destination);
    if (!to) return kAUGraphErr_NodeNotFound;
    return darwin_AudioUnitSetProperty(to, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, input, NULL, 0);
}

OSStatus darwin_AUGraphSetNodeInputCallback(void *handle, int32_t id, uint32_t input, const AURenderCallbackStruct *callback)
    DARWIN_SYMBOL(AUGraphSetNodeInputCallback);
OSStatus darwin_AUGraphSetNodeInputCallback(void *handle, int32_t id, uint32_t input, const AURenderCallbackStruct *callback) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    void *unit = unit_of(g, id);
    if (!unit) return kAUGraphErr_NodeNotFound;
    return darwin_AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, input,
                                       callback, callback ? sizeof *callback : 0);
}

OSStatus darwin_AUGraphClearConnections(void *handle) DARWIN_SYMBOL(AUGraphClearConnections);
OSStatus darwin_AUGraphClearConnections(void *handle) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    OSStatus first_error = 0;
    for (uint32_t i = 0; i < g->count; i++) {
        void *unit = g->nodes[i].unit;
        uint32_t count = input_count(unit);
        for (uint32_t input = 0; input < count; input++) {
            OSStatus status = darwin_AudioUnitSetProperty(unit, kAudioUnitProperty_MakeConnection,
                                                          kAudioUnitScope_Input, input, NULL, 0);
            if (!status) status = darwin_AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback,
                                                               kAudioUnitScope_Input, input, NULL, 0);
            if (status && !first_error) first_error = status;
        }
    }
    return first_error;
}

OSStatus darwin_AUGraphOpen(void *handle) DARWIN_SYMBOL(AUGraphOpen);
OSStatus darwin_AUGraphOpen(void *handle) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    for (uint32_t i = 0; i < g->count; i++)
        if (g->nodes[i].child) darwin_AUGraphOpen(g->nodes[i].child);
    g->open = true;
    return 0;
}

OSStatus darwin_AUGraphClose(void *handle) DARWIN_SYMBOL(AUGraphClose);
OSStatus darwin_AUGraphClose(void *handle) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    for (uint32_t i = 0; i < g->count; i++)
        if (g->nodes[i].child) darwin_AUGraphClose(g->nodes[i].child);
    g->open = false;
    return 0;
}

OSStatus darwin_AUGraphUninitialize(void *handle) DARWIN_SYMBOL(AUGraphUninitialize);
static void uninitialize_node(node *n) {
    if (n->child) darwin_AUGraphUninitialize(n->child);
    else darwin_AudioUnitUninitialize(n->unit);
}

OSStatus darwin_AUGraphInitialize(void *handle) DARWIN_SYMBOL(AUGraphInitialize);
OSStatus darwin_AUGraphInitialize(void *handle) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    for (uint32_t i = 0; i < g->count; i++) {
        node *n = &g->nodes[i];
        OSStatus status = n->child ? darwin_AUGraphInitialize(n->child) : darwin_AudioUnitInitialize(n->unit);
        if (status) {
            while (i) uninitialize_node(&g->nodes[--i]);
            return status;
        }
    }
    g->initialized = true;
    return 0;
}

OSStatus darwin_AUGraphUninitialize(void *handle) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    for (uint32_t i = 0; i < g->count; i++) uninitialize_node(&g->nodes[i]);
    g->initialized = false;
    return 0;
}

/// Starting starts the output units, which pull the rest.
OSStatus darwin_AUGraphStart(void *handle) DARWIN_SYMBOL(AUGraphStart);
OSStatus darwin_AUGraphStart(void *handle) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    bool output = false;
    for (uint32_t i = 0; i < g->count; i++) {
        if (g->nodes[i].description.componentType == kAudioUnitType_Output) {
            OSStatus status = darwin_AudioOutputUnitStart(g->nodes[i].unit);
            if (status) {
                while (i) {
                    --i;
                    if (g->nodes[i].description.componentType == kAudioUnitType_Output)
                        darwin_AudioOutputUnitStop(g->nodes[i].unit);
                }
                return status;
            }
            output = true;
        }
    }
    if (!output) return kAUGraphErr_OutputNodeErr;
    pthread_mutex_lock(&g->lock);
    g->running = true;
    pthread_mutex_unlock(&g->lock);
    return 0;
}

OSStatus darwin_AUGraphStop(void *handle) DARWIN_SYMBOL(AUGraphStop);
OSStatus darwin_AUGraphStop(void *handle) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    for (uint32_t i = 0; i < g->count; i++) {
        if (g->nodes[i].description.componentType == kAudioUnitType_Output) darwin_AudioOutputUnitStop(g->nodes[i].unit);
    }
    pthread_mutex_lock(&g->lock);
    g->running = false;
    g->average = 0;
    pthread_mutex_unlock(&g->lock);
    return 0;
}

OSStatus darwin_AUGraphIsRunning(void *handle, uint8_t *running) DARWIN_SYMBOL(AUGraphIsRunning);
OSStatus darwin_AUGraphIsRunning(void *handle, uint8_t *running) {
    graph *g = valid(handle);
    if (!g || !running) return kAudio_ParamError;
    *running = g->running;
    return 0;
}

OSStatus darwin_AUGraphIsInitialized(void *handle, uint8_t *initialized) DARWIN_SYMBOL(AUGraphIsInitialized);
OSStatus darwin_AUGraphIsInitialized(void *handle, uint8_t *initialized) {
    graph *g = valid(handle);
    if (!g || !initialized) return kAudio_ParamError;
    *initialized = g->initialized;
    return 0;
}

OSStatus darwin_AUGraphIsOpen(void *handle, uint8_t *open) DARWIN_SYMBOL(AUGraphIsOpen);
OSStatus darwin_AUGraphIsOpen(void *handle, uint8_t *open) {
    graph *g = valid(handle);
    if (!g || !open) return kAudio_ParamError;
    *open = g->open;
    return 0;
}

/// Changes take effect when made, so there is nothing to apply.
OSStatus darwin_AUGraphUpdate(void *handle, uint8_t *updated) DARWIN_SYMBOL(AUGraphUpdate);
OSStatus darwin_AUGraphUpdate(void *handle, uint8_t *updated) {
    if (!valid(handle)) return kAudio_ParamError;
    if (updated) *updated = 1;
    return 0;
}

OSStatus darwin_AUGraphGetCPULoad(void *handle, float *load) DARWIN_SYMBOL(AUGraphGetCPULoad);
OSStatus darwin_AUGraphGetCPULoad(void *handle, float *load) {
    graph *g = valid(handle);
    if (!g || !load) return kAudio_ParamError;
    pthread_mutex_lock(&g->lock);
    *load = g->average;
    pthread_mutex_unlock(&g->lock);
    return 0;
}

OSStatus darwin_AUGraphGetMaxCPULoad(void *, float *) DARWIN_SYMBOL(AUGraphGetMaxCPULoad);
OSStatus darwin_AUGraphGetMaxCPULoad(void *handle, float *load) {
    graph *g = valid(handle);
    if (!g || !load) return kAudio_ParamError;
    pthread_mutex_lock(&g->lock);
    *load = g->maximum;
    g->maximum = 0;
    pthread_mutex_unlock(&g->lock);
    return 0;
}

/// The graph's render notifications are its output units'.
OSStatus darwin_AUGraphAddRenderNotify(void *handle, void *proc, void *refcon) DARWIN_SYMBOL(AUGraphAddRenderNotify);
OSStatus darwin_AUGraphAddRenderNotify(void *handle, void *proc, void *refcon) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    for (uint32_t i = 0; i < g->count; i++) {
        if (g->nodes[i].description.componentType == kAudioUnitType_Output) darwin_AudioUnitAddRenderNotify(g->nodes[i].unit, proc, refcon);
    }
    return 0;
}

OSStatus darwin_AUGraphRemoveRenderNotify(void *handle, void *proc, void *refcon) DARWIN_SYMBOL(AUGraphRemoveRenderNotify);
OSStatus darwin_AUGraphRemoveRenderNotify(void *handle, void *proc, void *refcon) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    for (uint32_t i = 0; i < g->count; i++) {
        if (g->nodes[i].description.componentType == kAudioUnitType_Output) darwin_AudioUnitRemoveRenderNotify(g->nodes[i].unit, proc, refcon);
    }
    return 0;
}

OSStatus darwin_DisposeAUGraph(void *handle) DARWIN_SYMBOL(DisposeAUGraph);
OSStatus darwin_DisposeAUGraph(void *handle) {
    graph *g = valid(handle);
    if (!g) return kAudio_ParamError;
    if (g->parent) return kAUGraphErr_CannotDoInCurrentContext;
    destroy_graph(g);
    return 0;
}

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
static void forget_graph(graph *g);
#endif
static void destroy_graph(graph *g) {
#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
    forget_graph(g);
#endif
    darwin_AUGraphStop(g);
    darwin_AUGraphClearConnections(g);
    for (uint32_t i = 0; i < g->count; i++) {
        if (g->nodes[i].child) destroy_graph(g->nodes[i].child);
        else darwin_AudioComponentInstanceDispose(g->nodes[i].unit);
        free(g->nodes[i].timing);
    }
    g->magic = 0;
    free(g->nodes);
    pthread_mutex_destroy(&g->lock);
    free(g);
}

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
// A sequence borrows graphs explicitly set by the caller. Its lazily
// created default graph belongs to the sequence.
typedef struct sequence_graph {
    void *sequence;
    graph *value;
    bool owned;
    struct sequence_graph *next;
} sequence_graph;
static pthread_mutex_t sequences_lock = PTHREAD_MUTEX_INITIALIZER;
static sequence_graph *sequences;

static sequence_graph *association(void *sequence) {
    for (sequence_graph *entry = sequences; entry; entry = entry->next)
        if (entry->sequence == sequence) return entry;
    return NULL;
}

static void forget_graph(graph *g) {
    pthread_mutex_lock(&sequences_lock);
    for (sequence_graph *entry = sequences; entry; entry = entry->next) {
        if (entry->value == g) {
            entry->value = NULL;
            entry->owned = false;
        }
    }
    pthread_mutex_unlock(&sequences_lock);
}

extern OSStatus darwin_MusicDeviceMIDIEvent(void *, uint32_t, uint32_t, uint32_t, uint32_t) DARWIN_SYMBOL(MusicDeviceMIDIEvent);
extern OSStatus darwin_MusicDeviceSysEx(void *, void *, uint32_t) DARWIN_SYMBOL(MusicDeviceSysEx);
static void sequence_output(uintptr_t sequence, uint32_t endpoint, int32_t node_id, const uint8_t *data, uint32_t count) {
    if (!count) return;
    if (endpoint) {
        OSStatus (*send)(uint32_t, const uint8_t *, uint32_t) = perry_audio_lookup(
            "/System/Library/Frameworks/CoreMIDI.framework/CoreMIDI", "_perry_MIDISendBytes");
        if (!send) return;
        while (count) {
            uint32_t length = count > UINT16_MAX ? UINT16_MAX : count;
            if (send(endpoint, data, length)) return;
            data += length;
            count -= length;
        }
        return;
    }
    pthread_mutex_lock(&sequences_lock);
    sequence_graph *entry = association((void *)sequence);
    graph *g = entry ? entry->value : NULL;
    void *unit = NULL;
    if (g) {
        pthread_mutex_lock(&g->lock);
        for (uint32_t i = 0; i < g->count; i++) {
            node *n = &g->nodes[i];
            if (node_id != -1 && n->id != node_id) continue;
            if (n->description.componentType != FOURCC('a','u','m','u') &&
                n->description.componentType != FOURCC('a','u','m','f')) continue;
            unit = n->unit;
            break;
        }
        pthread_mutex_unlock(&g->lock);
    }
    pthread_mutex_unlock(&sequences_lock);
    if (!unit) return;
    if (data[0] == 0xf0 || count > 3) darwin_MusicDeviceSysEx(unit, (void *)data, count);
    else darwin_MusicDeviceMIDIEvent(unit, data[0], count > 1 ? data[1] : 0, count > 2 ? data[2] : 0, 0);
}

extern OSStatus perry_media_new_sequence(void **, void (*)(uintptr_t, uint32_t, int32_t, const uint8_t *, uint32_t));
extern OSStatus perry_media_dispose_sequence(void *);
OSStatus darwin_NewMusicSequence(void **) DARWIN_SYMBOL(NewMusicSequence);
OSStatus darwin_NewMusicSequence(void **result) {
    if (!result) return kAudio_ParamError;
    *result = NULL;
    sequence_graph *entry = calloc(1, sizeof *entry);
    if (!entry) return kAudio_MemFullError;
    OSStatus status = perry_media_new_sequence(result, sequence_output);
    if (status) { free(entry); return status; }
    entry->sequence = *result;
    pthread_mutex_lock(&sequences_lock);
    entry->next = sequences;
    sequences = entry;
    pthread_mutex_unlock(&sequences_lock);
    return 0;
}

OSStatus darwin_DisposeMusicSequence(void *) DARWIN_SYMBOL(DisposeMusicSequence);
OSStatus darwin_DisposeMusicSequence(void *sequence) {
    if (!sequence) return kAudio_ParamError;
    OSStatus status = perry_media_dispose_sequence(sequence);
    if (status) return status;
    pthread_mutex_lock(&sequences_lock);
    sequence_graph **cursor = &sequences;
    while (*cursor && (*cursor)->sequence != sequence) cursor = &(*cursor)->next;
    sequence_graph *entry = *cursor;
    if (entry) *cursor = entry->next;
    pthread_mutex_unlock(&sequences_lock);
    if (entry && entry->owned) darwin_DisposeAUGraph(entry->value);
    free(entry);
    return 0;
}

OSStatus darwin_MusicSequenceSetAUGraph(void *, void *) DARWIN_SYMBOL(MusicSequenceSetAUGraph);
OSStatus darwin_MusicSequenceSetAUGraph(void *sequence, void *handle) {
    if (handle && !valid(handle)) return kAudio_ParamError;
    graph *released = NULL;
    pthread_mutex_lock(&sequences_lock);
    sequence_graph *entry = association(sequence);
    if (entry && entry->value != handle) {
        if (entry->owned) released = entry->value;
        entry->value = handle;
        entry->owned = false;
    }
    pthread_mutex_unlock(&sequences_lock);
    if (released) darwin_DisposeAUGraph(released);
    return entry ? 0 : kAudio_ParamError;
}

OSStatus darwin_MusicSequenceGetAUGraph(void *, void **) DARWIN_SYMBOL(MusicSequenceGetAUGraph);
OSStatus darwin_MusicSequenceGetAUGraph(void *sequence, void **result) {
    if (!result) return kAudio_ParamError;
    pthread_mutex_lock(&sequences_lock);
    sequence_graph *entry = association(sequence);
    *result = entry ? entry->value : NULL;
    pthread_mutex_unlock(&sequences_lock);
    if (!entry) return kAudio_ParamError;
    if (*result) return 0;
    void *made = NULL;
    OSStatus status = darwin_NewAUGraph(&made);
    if (status) return status;
    AudioComponentDescription output = {kAudioUnitType_Output, FOURCC('g','e','n','r'), FOURCC('a','p','p','l'), 0, 0};
    int32_t id;
    status = darwin_AUGraphAddNode(made, &output, &id);
    if (status) { darwin_DisposeAUGraph(made); return status; }
    pthread_mutex_lock(&sequences_lock);
    entry = association(sequence);
    if (entry && !entry->value) {
        entry->value = made;
        entry->owned = true;
        made = NULL;
    }
    *result = entry ? entry->value : NULL;
    pthread_mutex_unlock(&sequences_lock);
    if (made) darwin_DisposeAUGraph(made);
    return *result ? 0 : kAudio_ParamError;
}
#endif
