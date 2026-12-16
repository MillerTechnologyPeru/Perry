// Darwin AudioUnitUtilities callbacks and blocks use the public Perry handle.
#include "PerryAudioToolbox.h"
#include <stdlib.h>

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
typedef struct { void *unit; uint32_t id, scope, element; } parameter;
typedef struct { uint32_t type; parameter argument; } event;
typedef void (DARWIN_FLOAT_ABI *parameter_proc)(void *, void *, const parameter *, float);
typedef void (DARWIN_FLOAT_ABI *event_proc)(void *, void *, const event *, uint64_t, float);
typedef struct {
    void *isa;
    uint32_t flags, reserved;
    union { parameter_proc parameter; event_proc event; } invoke;
} listener_block;

typedef void (*work)(void *);
typedef struct {
    void *target, *user;
    parameter_proc parameter;
    event_proc event;
    listener_block *block;
    void (*release_block)(void *);
    void (*release_queue)(void *);
    void (*dispatch)(void *, void *, work);
    uint8_t (*perform)(void *, work, void *);
    void (*detach)(void *);
    bool events;
} destination;

extern void *perry_unit_native(void *);
extern OSStatus perry_media_listener_create(void *, float, float, void (*)(void *, work, void *),
    void (*)(void *, void *, uint32_t, uintptr_t, uint32_t, uint32_t, uint32_t, uint64_t, float),
    void (*)(void *), void **);
extern OSStatus perry_media_listener_event(uint32_t, void *, void *, uint32_t, void *, uint32_t, uint32_t, uint32_t, float, uint32_t);
extern float perry_media_parameter_value(void *, uint32_t, uint32_t, uint32_t, float, uint8_t);
extern void perry_media_parameter_format(void *, uint32_t, uint32_t, uint32_t, double, char *, uint32_t);

static void submit(void *context, work run, void *data) {
    destination *d = context;
    if (d->dispatch) d->dispatch(d->target, data, run);
    else if (!d->perform(d->target, run, data)) run(data);
}

static void invoke(void *context, void *object, uint32_t type, uintptr_t unit, uint32_t id, uint32_t scope,
                   uint32_t element, uint64_t time, float value) {
    destination *d = context;
    event e = {type, {(void *)unit, id, scope, element}};
    if (d->events) {
        event_proc proc = d->block ? d->block->invoke.event : d->event;
        proc(d->block ? (void *)d->block : d->user, object, &e, time, value);
    } else {
        parameter_proc proc = d->block ? d->block->invoke.parameter : d->parameter;
        proc(d->block ? (void *)d->block : d->user, object, &e.argument, value);
    }
}

static void destroy(void *context) {
    destination *d = context;
    if (d->block) d->release_block(d->block);
    if (d->release_queue) d->release_queue(d->target);
    if (d->detach) d->detach(d->target);
    free(d);
}

static OSStatus create(void **out, float interval, float granularity, bool events, void *target,
                       parameter_proc param, event_proc event_callback, void *user, listener_block *block) {
    if (!out) return kAudio_ParamError;
    *out = NULL;
    if (!block && !param && !event_callback) return kAudio_ParamError;
    destination *d = calloc(1, sizeof *d);
    if (!d) return kAudio_MemFullError;
    d->events = events;
    d->user = user;
    d->parameter = param;
    d->event = event_callback;
    if (block) {
        const char *system = "/usr/lib/libSystem.B.dylib";
        const char *dispatch = "/usr/lib/system/libdispatch.dylib";
        void *(*copy)(void *) = perry_audio_lookup(system, "__Block_copy");
        d->release_block = perry_audio_lookup(system, "__Block_release");
        void (*retain)(void *) = perry_audio_lookup(dispatch, "_dispatch_retain");
        d->release_queue = perry_audio_lookup(dispatch, "_dispatch_release");
        d->dispatch = perry_audio_lookup(dispatch, "_dispatch_async_f");
        if (!target || !copy || !d->release_block || !retain || !d->release_queue || !d->dispatch) {
            free(d);
            return kAudio_ParamError;
        }
        d->block = copy(block);
        if (!d->block) { free(d); return kAudio_MemFullError; }
        retain(target);
    } else {
        const char *cf = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation";
        if (!target) {
            void *(*current)(void) = perry_audio_lookup(cf, "_CFRunLoopGetCurrent");
            if (current) target = current();
        }
        d->perform = perry_audio_lookup(cf, "_perry_CFRunLoopPerformFunction");
        if (!target || !d->perform) { free(d); return kAudio_ParamError; }
        void (*attach)(void *) = perry_audio_lookup(cf, "_perry_CFRunLoopAddInputSource");
        d->detach = perry_audio_lookup(cf, "_perry_CFRunLoopRemoveInputSource");
        if (attach && d->detach) attach(target);
        else d->detach = NULL;
    }
    d->target = target;
    return perry_media_listener_create(d, interval, granularity, submit, invoke, destroy, out);
}

DARWIN_FLOAT_ABI OSStatus darwin_AUListenerCreate(parameter_proc, void *, void *, void *, float, void **) DARWIN_SYMBOL(AUListenerCreate);
DARWIN_FLOAT_ABI OSStatus darwin_AUListenerCreate(parameter_proc proc, void *user, void *loop, void *mode, float interval, void **out) {
    return create(out, interval, 0, false, loop, proc, NULL, user, NULL);
}
DARWIN_FLOAT_ABI OSStatus darwin_AUEventListenerCreate(event_proc, void *, void *, void *, float, float, void **) DARWIN_SYMBOL(AUEventListenerCreate);
DARWIN_FLOAT_ABI OSStatus darwin_AUEventListenerCreate(event_proc proc, void *user, void *loop, void *mode, float interval, float granularity, void **out) {
    return create(out, interval, granularity, true, loop, NULL, proc, user, NULL);
}
DARWIN_FLOAT_ABI OSStatus darwin_AUListenerCreateWithDispatchQueue(void **, float, void *, listener_block *) DARWIN_SYMBOL(AUListenerCreateWithDispatchQueue);
DARWIN_FLOAT_ABI OSStatus darwin_AUListenerCreateWithDispatchQueue(void **out, float interval, void *queue, listener_block *block) {
    return create(out, interval, 0, false, queue, NULL, NULL, NULL, block);
}
DARWIN_FLOAT_ABI OSStatus darwin_AUEventListenerCreateWithDispatchQueue(void **, float, float, void *, listener_block *) DARWIN_SYMBOL(AUEventListenerCreateWithDispatchQueue);
DARWIN_FLOAT_ABI OSStatus darwin_AUEventListenerCreateWithDispatchQueue(void **out, float interval, float granularity, void *queue, listener_block *block) {
    return create(out, interval, granularity, true, queue, NULL, NULL, NULL, block);
}

enum { ADD, REMOVE, NOTIFY, SET };
static OSStatus change(uint32_t op, void *listener, void *object, uint32_t type, const parameter *p, float value, uint32_t offset) {
    if (!p || !p->unit || type > 3) return kAudio_ParamError;
    void *native = perry_unit_native(p->unit);
    if (!native) return -4;
    return perry_media_listener_event(op, listener, object, type, native, p->id, p->scope, p->element, value, offset);
}

OSStatus darwin_AUListenerAddParameter(void *, void *, const parameter *) DARWIN_SYMBOL(AUListenerAddParameter);
OSStatus darwin_AUListenerAddParameter(void *listener, void *object, const parameter *p) {
    return change(ADD, listener, object, 0, p, 0, 0);
}

OSStatus darwin_AUListenerRemoveParameter(void *, void *, const parameter *) DARWIN_SYMBOL(AUListenerRemoveParameter);
OSStatus darwin_AUListenerRemoveParameter(void *listener, void *object, const parameter *p) {
    return change(REMOVE, listener, object, 0, p, 0, 0);
}

OSStatus darwin_AUParameterListenerNotify(void *, void *, const parameter *) DARWIN_SYMBOL(AUParameterListenerNotify);
OSStatus darwin_AUParameterListenerNotify(void *listener, void *object, const parameter *p) {
    return change(NOTIFY, listener, object, 0, p, 0, 0);
}

OSStatus darwin_AUEventListenerAddEventType(void *, void *, const event *) DARWIN_SYMBOL(AUEventListenerAddEventType);
OSStatus darwin_AUEventListenerAddEventType(void *listener, void *object, const event *p) {
    if (!p) return kAudio_ParamError;
    return change(ADD, listener, object, p->type, &p->argument, 0, 0);
}

OSStatus darwin_AUEventListenerRemoveEventType(void *, void *, const event *) DARWIN_SYMBOL(AUEventListenerRemoveEventType);
OSStatus darwin_AUEventListenerRemoveEventType(void *listener, void *object, const event *p) {
    if (!p) return kAudio_ParamError;
    return change(REMOVE, listener, object, p->type, &p->argument, 0, 0);
}

OSStatus darwin_AUEventListenerNotify(void *, void *, const event *) DARWIN_SYMBOL(AUEventListenerNotify);
OSStatus darwin_AUEventListenerNotify(void *listener, void *object, const event *p) {
    if (!p) return kAudio_ParamError;
    return change(NOTIFY, listener, object, p->type, &p->argument, 0, 0);
}

DARWIN_FLOAT_ABI OSStatus darwin_AUParameterSet(void *, void *, const parameter *, float, uint32_t) DARWIN_SYMBOL(AUParameterSet);
DARWIN_FLOAT_ABI OSStatus darwin_AUParameterSet(void *listener, void *object, const parameter *p, float value, uint32_t offset) {
    return change(SET, listener, object, 0, p, value, offset);
}

DARWIN_FLOAT_ABI float darwin_AUParameterValueFromLinear(float, const parameter *) DARWIN_SYMBOL(AUParameterValueFromLinear);
DARWIN_FLOAT_ABI float darwin_AUParameterValueFromLinear(float value, const parameter *p) {
    void *native = p ? perry_unit_native(p->unit) : NULL;
    return native ? perry_media_parameter_value(native, p->id, p->scope, p->element, value, 0) : 0;
}

DARWIN_FLOAT_ABI float darwin_AUParameterValueToLinear(float, const parameter *) DARWIN_SYMBOL(AUParameterValueToLinear);
DARWIN_FLOAT_ABI float darwin_AUParameterValueToLinear(float value, const parameter *p) {
    void *native = p ? perry_unit_native(p->unit) : NULL;
    return native ? perry_media_parameter_value(native, p->id, p->scope, p->element, value, 1) : 0;
}

DARWIN_FLOAT_ABI char *darwin_AUParameterFormatValue(double, const parameter *, char *, uint32_t) DARWIN_SYMBOL(AUParameterFormatValue);
DARWIN_FLOAT_ABI char *darwin_AUParameterFormatValue(double value, const parameter *p, char *text, uint32_t digits) {
    if (!text) return NULL;
    *text = 0;
    void *native = p ? perry_unit_native(p->unit) : NULL;
    if (native) perry_media_parameter_format(native, p->id, p->scope, p->element, value, text, digits);
    return text;
}
#endif
