// The Carbon Event Manager over AppKit's events. AppKit's NSEvents become
// Carbon events, sent to the window's event target and from there to the
// application's, through each target's handlers in the order Carbon calls
// them (the last installed first). Timers are the event loop's own, fired
// while it waits. RunApplicationEventLoop runs until
// QuitApplicationEventLoop; WaitNextEvent gives the original Event
// Manager's records. The keyboard's and mouse's state comes from the
// events seen.

#include "PerryCarbon.h"
#include "PerryCarbonViews.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

void carbon_SetOrigin(int16_t horizontal, int16_t vertical) CARBON_SYMBOL(SetOrigin);

// As wide as Core Graphics' numbers are, which on 64-bit is a double.
typedef carbon_hi_point HIPoint;
typedef carbon_hi_rect HIRect;

#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

enum {
    kEventClassMouse = FOUR('m', 'o', 'u', 's'),
    kEventClassKeyboard = FOUR('k', 'e', 'y', 'b'),
    kEventClassApplication = FOUR('a', 'p', 'p', 'l'),
    kEventClassWindow = FOUR('w', 'i', 'n', 'd'),
    kEventClassCommand = FOUR('c', 'm', 'd', 's'),
    kEventClassAppleEvent = FOUR('e', 'p', 'p', 'c'),
    kEventClassTextInput = FOUR('t', 'e', 'x', 't'),

    kEventParamDirectObject = FOUR('-', '-', '-', '-'),
    kEventParamWindowRef = FOUR('w', 'i', 'n', 'd'),
    kEventParamMouseLocation = FOUR('m', 'l', 'o', 'c'),
    kEventParamWindowMouseLocation = FOUR('w', 'm', 'o', 'u'),
    kEventParamMouseButton = FOUR('m', 'b', 't', 'n'),
    kEventParamClickCount = FOUR('c', 'c', 'n', 't'),
    kEventParamKeyModifiers = FOUR('k', 'm', 'o', 'd'),
    kEventParamMouseWheelAxis = FOUR('m', 'w', 'a', 'x'),
    kEventParamMouseWheelDelta = FOUR('m', 'w', 'd', 'l'),
    kEventParamMouseDelta = FOUR('m', 'd', 't', 'a'),
    kEventParamMouseChord = FOUR('c', 'h', 'o', 'r'),
    kEventParamKeyCode = FOUR('k', 'c', 'o', 'd'),
    kEventParamKeyMacCharCodes = FOUR('k', 'c', 'h', 'r'),
    kEventParamKeyUnicodes = FOUR('k', 'u', 'n', 'i'),
    kEventParamKeyboardType = FOUR('k', 'b', 'd', 't'),
    kEventParamHICommand = FOUR('h', 'c', 'm', 'd'),
    kEventParamTextInputSendText = FOUR('t', 's', 't', 'x'),
    kEventParamTextInputSendKeyboardEvent = FOUR('t', 's', 'k', 'e'),

    typeEventRef = FOUR('e', 'v', 'r', 'f'),
    typeWildCard = FOUR('*', '*', '*', '*'),
    typeWindowRef = FOUR('w', 'i', 'n', 'd'),
    typeHIPoint = FOUR('h', 'i', 'p', 't'),
    typeQDPoint = FOUR('Q', 'D', 'p', 't'),
    typeHIRect = FOUR('h', 'i', 'r', 'c'),
    typeQDRectangle = FOUR('q', 'd', 'r', 't'),
    typeMouseButton = FOUR('m', 'b', 't', 'n'),
    typeUInt32 = FOUR('m', 'a', 'g', 'n'),
    typeSInt32 = FOUR('l', 'o', 'n', 'g'),
    typeMouseWheelAxis = FOUR('m', 'w', 'a', 'x'),
    typeChar = FOUR('T', 'E', 'X', 'T'),
    typeUnicodeText = FOUR('u', 't', 'x', 't'),
    typeHICommand = FOUR('h', 'c', 'm', 'd'),

    kHICommandQuit = FOUR('q', 'u', 'i', 't'),
};

// MARK: - Events

typedef struct event_parameter {
    uint32_t name, type;
    size_t size;
    void *data;
    struct event_parameter *next;
} event_parameter;

typedef struct carbon_event {
    uint32_t magic;
    uint32_t eventClass, kind;
    double time;
    int retains;
    event_parameter *parameters;
    id nsevent;
} carbon_event, *EventRef;

#define CARBON_EVENT_MAGIC 0x45564e54u   // 'EVNT'

static EventRef event_from(void *pointer) {
    EventRef event = pointer;
    return event && event->magic == CARBON_EVENT_MAGIC ? event : NULL;
}

static EventRef event_new(uint32_t eventClass, uint32_t kind, double time) {
    EventRef event = calloc(1, sizeof *event);
    if (!event) return NULL;
    event->magic = CARBON_EVENT_MAGIC;
    event->eventClass = eventClass;
    event->kind = kind;
    event->time = time ? time : carbon_now();
    event->retains = 1;
    return event;
}

static void event_set(EventRef event, uint32_t name, uint32_t type, size_t size, const void *data) {
    event_parameter *parameter = event->parameters;
    while (parameter && parameter->name != name) parameter = parameter->next;
    if (!parameter) {
        parameter = calloc(1, sizeof *parameter);
        if (!parameter) return;
        parameter->name = name;
        parameter->next = event->parameters;
        event->parameters = parameter;
    }
    free(parameter->data);
    parameter->type = type;
    parameter->size = size;
    parameter->data = malloc(size ? size : 1);
    if (parameter->data && size) memcpy(parameter->data, data, size);
}

static void event_release(EventRef event) {
    if (!event || --event->retains > 0) return;
    for (event_parameter *parameter = event->parameters, *next; parameter; parameter = next) {
        next = parameter->next;
        free(parameter->data);
        free(parameter);
    }
    event->magic = 0;
    free(event);
}

OSStatus carbon_CreateEvent(void *allocator, uint32_t eventClass, uint32_t kind, double time, uint32_t attributes, EventRef *out)
    CARBON_SYMBOL(CreateEvent);
OSStatus carbon_CreateEvent(void *allocator, uint32_t eventClass, uint32_t kind, double time, uint32_t attributes, EventRef *out) {
    (void)allocator; (void)attributes;
    if (!out) return paramErr;
    *out = event_new(eventClass, kind, time);
    return *out ? noErr : memFullErr;
}

EventRef carbon_RetainEvent(EventRef event) CARBON_SYMBOL(RetainEvent);
EventRef carbon_RetainEvent(EventRef event) {
    if ((event = event_from(event))) event->retains++;
    return event;
}

void carbon_ReleaseEvent(EventRef event) CARBON_SYMBOL(ReleaseEvent);
void carbon_ReleaseEvent(EventRef event) { event_release(event_from(event)); }

EventRef carbon_CopyEvent(EventRef event) CARBON_SYMBOL(CopyEvent);
EventRef carbon_CopyEvent(EventRef event) {
    if (!(event = event_from(event))) return NULL;
    EventRef copy = event_new(event->eventClass, event->kind, event->time);
    for (event_parameter *parameter = event->parameters; copy && parameter; parameter = parameter->next)
        event_set(copy, parameter->name, parameter->type, parameter->size, parameter->data);
    return copy;
}

uint32_t carbon_GetEventClass(EventRef event) CARBON_SYMBOL(GetEventClass);
uint32_t carbon_GetEventClass(EventRef event) { return (event = event_from(event)) ? event->eventClass : 0; }

uint32_t carbon_GetEventKind(EventRef event) CARBON_SYMBOL(GetEventKind);
uint32_t carbon_GetEventKind(EventRef event) { return (event = event_from(event)) ? event->kind : 0; }

double carbon_GetEventTime(EventRef event) CARBON_SYMBOL(GetEventTime);
double carbon_GetEventTime(EventRef event) { return (event = event_from(event)) ? event->time : 0; }

OSStatus carbon_SetEventTime(EventRef event, double time) CARBON_SYMBOL(SetEventTime);
OSStatus carbon_SetEventTime(EventRef event, double time) {
    if (!(event = event_from(event))) return paramErr;
    event->time = time;
    return noErr;
}

double carbon_GetCurrentEventTime(void) CARBON_SYMBOL(GetCurrentEventTime);
double carbon_GetCurrentEventTime(void) { return carbon_now(); }

OSStatus carbon_SetEventParameter(EventRef event, uint32_t name, uint32_t type, size_t size, const void *data)
    CARBON_SYMBOL(SetEventParameter);
OSStatus carbon_SetEventParameter(EventRef event, uint32_t name, uint32_t type, size_t size, const void *data) {
    if (!(event = event_from(event)) || (size && !data)) return paramErr;
    event_set(event, name, type, size, data);
    return noErr;
}

/// A parameter as the type asked for: points convert between QuickDraw's
/// and HIToolbox's, integers between their sizes.
OSStatus carbon_GetEventParameter(EventRef event, uint32_t name, uint32_t desired, uint32_t *actual, size_t size,
                                  size_t *actualSize, void *data) CARBON_SYMBOL(GetEventParameter);
OSStatus carbon_GetEventParameter(EventRef event, uint32_t name, uint32_t desired, uint32_t *actual, size_t size,
                                  size_t *actualSize, void *data) {
    if (!(event = event_from(event))) return paramErr;
    event_parameter *parameter = event->parameters;
    while (parameter && parameter->name != name) parameter = parameter->next;
    if (!parameter) return eventParameterNotFoundErr;
    const void *value = parameter->data;
    size_t length = parameter->size;
    uint32_t type = parameter->type;
    Point qd;
    HIPoint hi;
    Rect rectangle;
    HIRect rect;
    if (desired == typeQDPoint && type == typeHIPoint) {
        const HIPoint *point = value;
        qd = (Point){(int16_t)lround(point->y), (int16_t)lround(point->x)};
        value = &qd, length = sizeof qd, type = typeQDPoint;
    } else if (desired == typeHIPoint && type == typeQDPoint) {
        const Point *point = value;
        hi = (HIPoint){point->h, point->v};
        value = &hi, length = sizeof hi, type = typeHIPoint;
    } else if (desired == typeQDRectangle && type == typeHIRect) {
        const HIRect *from = value;
        // Each edge down, as Mac OS X has it.
        rectangle = (Rect){(int16_t)lround(floor(from->origin.y)), (int16_t)lround(floor(from->origin.x)),
                           (int16_t)lround(floor(from->origin.y + from->size.height)), (int16_t)lround(floor(from->origin.x + from->size.width))};
        value = &rectangle, length = sizeof rectangle, type = typeQDRectangle;
    } else if (desired == typeHIRect && type == typeQDRectangle) {
        const Rect *from = value;
        rect = (HIRect){{from->left, from->top}, {from->right - from->left, from->bottom - from->top}};
        value = &rect, length = sizeof rect, type = typeHIRect;
    }
    if (actual) *actual = type;
    if (actualSize) *actualSize = length;
    if (data) memcpy(data, value, length < size ? length : size);
    return noErr;
}

// MARK: - Targets and handlers

typedef struct {
    uint32_t eventClass, kind;
} EventTypeSpec;

typedef OSStatus (*EventHandlerProc)(void *next, EventRef event, void *userData);

typedef struct carbon_handler {
    uint32_t magic;
    carbon_target *target;
    EventHandlerProc procedure;
    void *userData;
    EventTypeSpec *types;
    size_t count;
    struct carbon_handler *next;
    struct carbon_handler *removed;   // the next one removed while events are sent
} carbon_handler;

#define CARBON_HANDLER_MAGIC 0x484e444cu   // 'HNDL'

struct carbon_target {
    void *owner;
    carbon_handler *handlers;   // the last installed first
};

static carbon_target application_target, dispatcher_target;

carbon_target *carbon_application_target(void) { return &application_target; }

carbon_target *carbon_target_new(void *owner) {
    carbon_target *target = calloc(1, sizeof *target);
    if (target) target->owner = owner;
    return target;
}

void carbon_target_free(carbon_target *target) {
    if (!target) return;
    for (carbon_handler *handler = target->handlers, *next; handler; handler = next) {
        next = handler->next;
        handler->magic = 0;
        free(handler->types);
        free(handler);
    }
    free(target);
}

carbon_target *carbon_GetApplicationEventTarget(void) CARBON_SYMBOL(GetApplicationEventTarget);
carbon_target *carbon_GetApplicationEventTarget(void) { return &application_target; }

carbon_target *carbon_GetEventDispatcherTarget(void) CARBON_SYMBOL(GetEventDispatcherTarget);
carbon_target *carbon_GetEventDispatcherTarget(void) { return &dispatcher_target; }

carbon_target *carbon_GetWindowEventTarget(WindowRef window) CARBON_SYMBOL(GetWindowEventTarget);
carbon_target *carbon_GetWindowEventTarget(WindowRef window) {
    return (window = carbon_window_from(window)) ? window->target : NULL;
}

carbon_target *carbon_GetUserFocusEventTarget(void) CARBON_SYMBOL(GetUserFocusEventTarget);
carbon_target *carbon_GetUserFocusEventTarget(void) {
    WindowRef window = carbon_front_window();
    if (!window) return &application_target;
    // AppKit types into its own fields; a program's view is sent its keys.
    ControlRef focus = carbon_window_focus(window);
    return focus && carbon_control_is_custom(focus) ? focus->target : window->target;
}

static bool handles(const carbon_handler *handler, uint32_t eventClass, uint32_t kind) {
    for (size_t index = 0; index < handler->count; index++)
        if (handler->types[index].eventClass == eventClass && handler->types[index].kind == kind) return true;
    return false;
}

static OSStatus add_types(carbon_handler *handler, size_t count, const EventTypeSpec *types) {
    if (!count) return noErr;
    EventTypeSpec *grown = realloc(handler->types, (handler->count + count) * sizeof *grown);
    if (!grown) return memFullErr;
    memcpy(grown + handler->count, types, count * sizeof *grown);
    handler->types = grown;
    handler->count += count;
    return noErr;
}

OSStatus carbon_InstallEventHandler(carbon_target *target, EventHandlerProc procedure, size_t count, const EventTypeSpec *types,
                                    void *userData, carbon_handler **out) CARBON_SYMBOL(InstallEventHandler);
OSStatus carbon_InstallEventHandler(carbon_target *target, EventHandlerProc procedure, size_t count, const EventTypeSpec *types,
                                    void *userData, carbon_handler **out) {
    if (!target || !procedure) return paramErr;
    carbon_handler *handler = calloc(1, sizeof *handler);
    if (!handler) return memFullErr;
    handler->magic = CARBON_HANDLER_MAGIC;
    handler->target = target;
    handler->procedure = CARBON_DARWIN(procedure);
    handler->userData = userData;
    if (add_types(handler, count, types) != noErr) {
        free(handler);
        return memFullErr;
    }
    handler->next = target->handlers;
    target->handlers = handler;
    if (out) *out = handler;
    CARBON_TRACE("handler %p on target %p for %zu types", (void *)handler, (void *)target, count);
    return noErr;
}

// How many events are being sent, one from a handler of another. A handler
// removed meanwhile may be the one that is called, or the next: it is called
// no more, but is there to go on from until the last of them is done with.
static int sending;
static carbon_handler *removed_handlers;

static void free_removed_handlers(void) {
    while (removed_handlers) {
        carbon_handler *handler = removed_handlers;
        removed_handlers = handler->removed;
        free(handler);
    }
}

OSStatus carbon_RemoveEventHandler(carbon_handler *handler) CARBON_SYMBOL(RemoveEventHandler);
OSStatus carbon_RemoveEventHandler(carbon_handler *handler) {
    if (!handler || handler->magic != CARBON_HANDLER_MAGIC) return paramErr;
    for (carbon_handler **link = &handler->target->handlers; *link; link = &(*link)->next)
        if (*link == handler) {
            *link = handler->next;
            break;
        }
    handler->magic = 0;
    free(handler->types);
    handler->types = NULL;
    handler->count = 0;
    if (sending) {
        handler->removed = removed_handlers;
        removed_handlers = handler;
    } else free(handler);
    return noErr;
}

OSStatus carbon_AddEventTypesToHandler(carbon_handler *handler, size_t count, const EventTypeSpec *types)
    CARBON_SYMBOL(AddEventTypesToHandler);
OSStatus carbon_AddEventTypesToHandler(carbon_handler *handler, size_t count, const EventTypeSpec *types) {
    if (!handler || handler->magic != CARBON_HANDLER_MAGIC) return paramErr;
    return add_types(handler, count, types);
}

OSStatus carbon_RemoveEventTypesFromHandler(carbon_handler *handler, size_t count, const EventTypeSpec *types)
    CARBON_SYMBOL(RemoveEventTypesFromHandler);
OSStatus carbon_RemoveEventTypesFromHandler(carbon_handler *handler, size_t count, const EventTypeSpec *types) {
    if (!handler || handler->magic != CARBON_HANDLER_MAGIC) return paramErr;
    for (size_t removed = 0; removed < count; removed++)
        for (size_t index = 0; index < handler->count; index++)
            if (handler->types[index].eventClass == types[removed].eventClass && handler->types[index].kind == types[removed].kind) {
                handler->types[index] = handler->types[--handler->count];
                break;
            }
    return noErr;
}

// The handlers still to call for an event, in the targets it goes to in
// turn, the one it was sent to first.
typedef struct {
    carbon_target **chain;
    int count, target;
    carbon_handler *handler;
} handler_call;

static OSStatus default_handling(EventRef event, carbon_target *target);

static OSStatus call_handlers(handler_call *call, EventRef event) {
    for (; call->target < call->count; call->target++, call->handler = NULL) {
        carbon_handler *handler = call->handler ? call->handler->next : call->chain[call->target]->handlers;
        for (; handler; handler = handler->next) {
            if (!handles(handler, event->eventClass, event->kind)) continue;
            call->handler = handler;
            OSStatus status = handler->procedure(call, event, handler->userData);
            if (status != eventNotHandledErr) return status;
        }
    }
    return eventNotHandledErr;
}

static OSStatus call_from(handler_call *call, EventRef event, carbon_target *origin) {
    sending++;
    OSStatus status = call_handlers(call, event);
    if (!--sending) free_removed_handlers();
    return status != eventNotHandledErr ? status : default_handling(event, origin);
}

OSStatus carbon_CallNextEventHandler(handler_call *call, EventRef event) CARBON_SYMBOL(CallNextEventHandler);
OSStatus carbon_CallNextEventHandler(handler_call *call, EventRef event) {
    if (!call || !(event = event_from(event))) return paramErr;
    // The handler that calls this goes on from its own place in the chain.
    handler_call next = *call;
    return call_from(&next, event, call->count ? call->chain[0] : NULL);
}

carbon_target *carbon_call_target(void *pointer) {
    handler_call *call = pointer;
    return call && call->target < call->count ? call->chain[call->target] : NULL;
}

// GetCurrentEvent is scoped to dispatch, including nested handler calls.
// A previous AppKit mouse event must not appear current in idle timers.
static _Thread_local EventRef current_event;
EventRef carbon_GetCurrentEvent(void) CARBON_SYMBOL(GetCurrentEvent);
EventRef carbon_GetCurrentEvent(void) { return current_event; }

enum { kEventClassControl = FOUR('c', 'n', 't', 'l'), kEventClassHIObject = FOUR('h', 'i', 'o', 'b'), MAX_TARGETS = 96 };

/// Whether an event a view didn't handle goes on to those it is in, and then
/// to its window and the application. What tells a view of itself, or asks
/// it something, is for it alone; a click in it is not.
static bool goes_up(EventRef event) {
    if (event->eventClass == kEventClassHIObject) return false;
    if (event->eventClass != kEventClassControl) return true;
    return event->kind == 1 || event->kind == 11 || event->kind == 12 || event->kind == 13;   // hit, cursor, contextual menu, click
}

bool carbon_has_delegates;

/// An object's target, between those of the delegates before and after it.
static int add_target(carbon_target **chain, int count, carbon_target *target) {
    if (carbon_has_delegates && target->owner && count < MAX_TARGETS - 1)
        count += carbon_object_delegates(target->owner, 1, chain + count, MAX_TARGETS - 1 - count);
    if (count < MAX_TARGETS) chain[count++] = target;
    if (carbon_has_delegates && target->owner && count < MAX_TARGETS)
        count += carbon_object_delegates(target->owner, 2, chain + count, MAX_TARGETS - count);
    return count;
}

static OSStatus send_event(EventRef event, carbon_target *target) {
    carbon_target *chain[MAX_TARGETS];
    void *kept[MAX_TARGETS];
    int count = add_target(chain, 0, target);
    if (target != &application_target) {
        ControlRef control = target->owner ? carbon_control_from(target->owner) : NULL;
        // An HIObject's own events are for it alone, a view or not.
        if (event->eventClass != kEventClassHIObject && (!control || goes_up(event))) {
            WindowRef window = control ? carbon_window_from(control->window) : NULL;
            for (ControlRef up = control ? control->parent : NULL; up && count < MAX_TARGETS - 2; up = up->parent)
                count = add_target(chain, count, up->target);
            if (window) count = add_target(chain, count, window->target);
            if (count < MAX_TARGETS) count = add_target(chain, count, &application_target);
        }
    }
    // A handler may dispose of the view it is for, or one it is in, and they
    // are gone only once the event is done with.
    int keeping = 0;
    for (int index = 0; index < count; index++)
        if (chain[index]->owner && carbon_retain_control(chain[index]->owner) == noErr) kept[keeping++] = chain[index]->owner;
    handler_call call = {chain, count, 0, NULL};
    EventRef saved = current_event;
    current_event = event;
    OSStatus status = call_from(&call, event, target);
    current_event = saved;
    while (keeping) carbon_release_control(kept[--keeping]);
    return status;
}

// MARK: For Swift

void *carbon_event_make(uint32_t eventClass, uint32_t kind) { return event_new(eventClass, kind, carbon_now()); }

void carbon_event_put(void *event, uint32_t name, uint32_t type, size_t size, const void *data) {
    if (event_from(event)) event_set(event, name, type, size, data);
}

uint32_t carbon_event_take(void *event, uint32_t name, uint32_t desired, size_t size, void *data) {
    uint32_t type = 0;
    return carbon_GetEventParameter(event, name, desired, &type, size, NULL, data) == noErr ? type : 0;
}

void carbon_event_drop(void *event) { event_release(event_from(event)); }

OSStatus carbon_event_send(void *event, carbon_target *target) {
    return event_from(event) && target ? send_event(event, target) : paramErr;
}

OSStatus carbon_event_call(void *pointer, void *procedure, void *userData, carbon_target *target) {
    EventRef event = event_from(pointer);
    if (!event || !procedure) return paramErr;
    carbon_handler handler = {CARBON_HANDLER_MAGIC, target, CARBON_DARWIN((EventHandlerProc)procedure), userData, NULL, 0, NULL};
    handler_call call = {&target, 1, 0, &handler};
    EventRef saved = current_event;
    current_event = event;
    OSStatus status = handler.procedure(&call, event, userData);
    current_event = saved;
    return status == eventNotHandledErr ? default_handling(event, target) : status;
}

OSStatus carbon_target_install(carbon_target *target, void *procedure, size_t count, const uint32_t *types, void *userData) {
    return carbon_InstallEventHandler(target, (EventHandlerProc)procedure, count, (const EventTypeSpec *)types, userData, NULL);
}

void *carbon_target_owner(carbon_target *target) {
    static carbon_object application = {CARBON_OBJECT_MAGIC, 1, &application_target};
    if (target == &application_target) target->owner = &application;
    return target ? target->owner : NULL;
}

bool carbon_target_is_idle(carbon_target *target) { return !carbon_has_delegates && (!target || !target->handlers); }

// Composited views receive kEventControlDraw with a local, top-down
// context. Their window port holds the shared backing pixels.
void carbon_draw_control_event(WindowRef window, carbon_target *target, ControlRef control, Rect bounds, Point origin,
                               RgnHandle damage, void *given) {
    const uint32_t cls = FOUR('c','n','t','l'), contextKey = FOUR('c','n','t','x');
    carbon_handler *handler = target ? target->handlers : NULL;
    while (handler && !handles(handler, cls, 4)) handler = handler->next;
    if (!handler || bounds.right <= bounds.left || bounds.bottom <= bounds.top) return;
    const char *graphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics";
    void (*translate)(void *, CGFloat, CGFloat) = carbon_function(graphics, "_CGContextTranslateCTM");
    void (*scale)(void *, CGFloat, CGFloat) = carbon_function(graphics, "_CGContextScaleCTM");
    void (*clip)(void *, NSRect) = carbon_function(graphics, "_CGContextClipToRect");
    void (*release)(void *) = carbon_function(graphics, "_CGContextRelease");
    void (*save)(void *) = carbon_function(graphics, "_CGContextSaveGState");
    void (*restore)(void *) = carbon_function(graphics, "_CGContextRestoreGState");
    void *context = given;
    // The bitmap context converts between big-endian QuickDraw pixels
    // and native words on every paint. Limit that work to the dirty rows.
    int top = bounds.top, bottom = bounds.bottom;
    if (damage) {
        top += (*damage)->rgnBBox.top - origin.v;
        bottom = bounds.top + (*damage)->rgnBBox.bottom - origin.v;
    }
    if (!translate || !scale || !clip || !release || !save || !restore) return;
    if (given) {
        save(context);
        translate(context, bounds.left - origin.h, bounds.top - origin.v);
    } else {
        const Rect *whole = &(*window->port->pixmap)->bounds;
        if (top < 0) top = 0;
        if (bottom > whole->bottom - whole->top) bottom = whole->bottom - whole->top;
        if (top >= bottom || carbon_port_rows(window->port, top, bottom, &context)) return;
        translate(context, bounds.left, bottom - bounds.top);
        scale(context, 1, -1);
        translate(context, -origin.h, -origin.v);
    }
    clip(context, (NSRect){{origin.h, origin.v}, {bounds.right - bounds.left, bounds.bottom - bounds.top}});
    if (damage) {
        void (*clipRects)(void *, const NSRect *, size_t) = carbon_function(graphics, "_CGContextClipToRects");
        int32_t count = 0;
        Rect *pieces = carbon_region_rects(damage, &count);
        NSRect *rects = count > 0 ? malloc(count * sizeof *rects) : NULL;
        if (clipRects && rects && pieces) {
            for (int32_t i = 0; i < count; i++) {
                Rect r = pieces[i];
                rects[i] = (NSRect){{r.left, r.top}, {r.right - r.left, r.bottom - r.top}};
            }
            clipRects(context, rects, count);
        }
        free(rects);
        free(pieces);
    }
    EventRef event = event_new(cls, 4, carbon_now());
    if (event) {
        CGrafPtr saved = carbon_current_port();
        CGrafPtr port = window->port;
        carbon_SetPort(port);
        // QuickDraw's coordinates are the view's too, in a window that
        // composites, and it draws in nothing but the view.
        const bool isLocal = !given && window->attributes & CARBON_WINDOW_COMPOSITES;
        const Point corner = {port->portRect.top, port->portRect.left};
        RgnHandle visible = NULL, clip = NULL;
        if (isLocal) {
            carbon_SetOrigin((int16_t)(origin.h - bounds.left), (int16_t)(origin.v - bounds.top));
            Rect all = {-32767, -32767, 32767, 32767};
            RgnHandle open = carbon_region_new(&all);
            if (open) clip = port->clip, port->clip = open;
        }
        const Point moved = {(int16_t)(port->portRect.top - corner.v), (int16_t)(port->portRect.left - corner.h)};
        if (damage) {
            const uint32_t key = FOUR('r','g','n','h');
            event_set(event, key, key, sizeof damage, &damage);
        }
        if (damage || isLocal) {
            Rect place = {origin.v, origin.h, (int16_t)(origin.v + bounds.bottom - bounds.top), (int16_t)(origin.h + bounds.right - bounds.left)};
            RgnHandle clipped = carbon_region_new(&place);
            if (clipped) {
                visible = port->visible;
                if (damage) carbon_SectRgn(damage, clipped, clipped);
                // Without its own coordinates it has the port's.
                if (!isLocal) carbon_region_offset(clipped, (int16_t)(bounds.left - origin.h), (int16_t)(bounds.top - origin.v));
                carbon_SectRgn(visible, clipped, clipped);
                port->visible = clipped;
            }
        }
        event_set(event, kEventParamDirectObject, FOUR('c','t','r','l'), sizeof control, &control);
        event_set(event, contextKey, contextKey, sizeof context, &context);
        event_set(event, kEventParamWindowRef, typeWindowRef, sizeof window, &window);
        // Defer implicit QuickDraw flushes until all views have painted.
        if (!given) window->drawingViews = true;
        send_event(event, target);
        const bool isOpen = carbon_window_from(window) && window->port == port;
        if (isOpen) {
            // The handler may have moved the port's origin itself.
            int16_t dh = (int16_t)(corner.h - port->portRect.left), dv = (int16_t)(corner.v - port->portRect.top);
            if (isLocal) {
                carbon_OffsetRect(&port->portRect, dh, dv);
                carbon_OffsetRect(&(*port->pixmap)->bounds, dh, dv);
            }
            if (visible) {
                carbon_region_dispose(port->visible);
                port->visible = visible;
                carbon_region_offset(visible, (int16_t)-moved.h, (int16_t)-moved.v);
            } else if (isLocal) {
                carbon_region_offset(port->visible, dh, dv);
            }
            if (clip) {
                carbon_region_dispose(port->clip);
                port->clip = clip;
            }
        } else {
            carbon_region_dispose(visible);
            carbon_region_dispose(clip);
        }
        if (saved != port || carbon_window_from(window)) carbon_SetPort(saved);
        event_release(event);
    }
    if (given) restore(context);
    else release(context);
}

OSStatus carbon_SendEventToEventTarget(EventRef event, carbon_target *target) CARBON_SYMBOL(SendEventToEventTarget);
OSStatus carbon_SendEventToEventTarget(EventRef event, carbon_target *target) {
    if (!(event = event_from(event)) || !target) return paramErr;
    return send_event(event, target);
}

OSStatus carbon_SendEventToEventTargetWithOptions(EventRef event, carbon_target *target, uint32_t options)
    CARBON_SYMBOL(SendEventToEventTargetWithOptions);
OSStatus carbon_SendEventToEventTargetWithOptions(EventRef event, carbon_target *target, uint32_t options) {
    (void)options;
    return carbon_SendEventToEventTarget(event, target);
}

// MARK: - The event loop

static int loop_token, quit_requested, loop_depth;

void *carbon_GetMainEventLoop(void) CARBON_SYMBOL(GetMainEventLoop);
void *carbon_GetMainEventLoop(void) { return &loop_token; }

void *carbon_GetCurrentEventLoop(void) CARBON_SYMBOL(GetCurrentEventLoop);
void *carbon_GetCurrentEventLoop(void) { return &loop_token; }

void *carbon_GetCFRunLoopFromEventLoop(void *loop) CARBON_SYMBOL(GetCFRunLoopFromEventLoop);
void *carbon_GetCFRunLoopFromEventLoop(void *loop) {
    if (loop != &loop_token) return NULL;
    void *(*main_loop)(void) = (void *(*)(void))carbon_function(COREFOUNDATION, "_CFRunLoopGetMain");
    return main_loop ? main_loop() : NULL;
}

void *carbon_GetMainEventQueue(void) CARBON_SYMBOL(GetMainEventQueue);
void *carbon_GetMainEventQueue(void) { return &loop_token; }

void *carbon_GetCurrentEventQueue(void) CARBON_SYMBOL(GetCurrentEventQueue);
void *carbon_GetCurrentEventQueue(void) { return &loop_token; }

typedef void (*EventLoopTimerProc)(void *timer, void *userData);

typedef void (*IdleTimerProc)(void *timer, uint16_t message, void *userData);
extern void *perry_idle_create(double now, double delay, double interval);
extern uint16_t perry_idle_update(void *state, double now, bool input, double *deadline);
extern void perry_idle_reschedule(void *state, double deadline);
extern void perry_idle_destroy(void *state);

typedef struct carbon_timer {
    uint32_t magic;
    double fire, interval;
    EventLoopTimerProc procedure;
    IdleTimerProc idleProcedure;
    void *idleState;
    bool pendingStop;
    void *userData;
    bool firing, removed;
    struct carbon_timer *next;
} carbon_timer;

#define CARBON_TIMER_MAGIC 0x544d5252u   // 'TMRR'

static carbon_timer *timers;
static OSStatus install_timer(void *, double, double, EventLoopTimerProc, IdleTimerProc, void *, carbon_timer **);

OSStatus carbon_InstallEventLoopTimer(void *loop, double delay, double interval, EventLoopTimerProc procedure, void *userData,
                                      carbon_timer **out) CARBON_SYMBOL(InstallEventLoopTimer);
OSStatus carbon_InstallEventLoopTimer(void *loop, double delay, double interval, EventLoopTimerProc procedure, void *userData,
                                      carbon_timer **out) {
    return install_timer(loop, delay, interval, procedure, NULL, userData, out);
}

OSStatus carbon_InstallEventLoopIdleTimer(void *loop, double delay, double interval, IdleTimerProc procedure,
                                         void *data, carbon_timer **out) CARBON_SYMBOL(InstallEventLoopIdleTimer);
OSStatus carbon_InstallEventLoopIdleTimer(void *loop, double delay, double interval, IdleTimerProc procedure,
                                         void *data, carbon_timer **out) {
    return install_timer(loop, delay, interval, NULL, procedure, data, out);
}

static OSStatus install_timer(void *loop, double delay, double interval, EventLoopTimerProc procedure,
                              IdleTimerProc idle, void *userData, carbon_timer **out) {
    (void)loop;
    if (!procedure && !idle) return paramErr;
    carbon_timer *timer = calloc(1, sizeof *timer);
    if (!timer) return memFullErr;
    timer->magic = CARBON_TIMER_MAGIC;
    double now = carbon_now();
    timer->fire = now + delay;
    timer->interval = interval;
    if (idle) {
        timer->idleProcedure = CARBON_DARWIN(idle);
        timer->idleState = perry_idle_create(now, delay, interval);
    } else timer->procedure = CARBON_DARWIN(procedure);
    timer->userData = userData;
    timer->next = timers;
    timers = timer;
    if (out) *out = timer;
    CARBON_TRACE("timer %p: in %.3f s, every %.3f s", (void *)timer, delay, interval);
    return noErr;
}

static void timer_free(carbon_timer *timer) {
    for (carbon_timer **link = &timers; *link; link = &(*link)->next)
        if (*link == timer) {
            *link = timer->next;
            break;
        }
    if (timer->idleState) perry_idle_destroy(timer->idleState);
    timer->magic = 0;
    free(timer);
}

OSStatus carbon_RemoveEventLoopTimer(carbon_timer *timer) CARBON_SYMBOL(RemoveEventLoopTimer);
OSStatus carbon_RemoveEventLoopTimer(carbon_timer *timer) {
    if (!timer || timer->magic != CARBON_TIMER_MAGIC) return paramErr;
    // A timer removing itself while it fires goes once it returns.
    if (timer->firing) timer->removed = true;
    else timer_free(timer);
    return noErr;
}

OSStatus carbon_SetEventLoopTimerNextFireTime(carbon_timer *timer, double delay) CARBON_SYMBOL(SetEventLoopTimerNextFireTime);
OSStatus carbon_SetEventLoopTimerNextFireTime(carbon_timer *timer, double delay) {
    if (!timer || timer->magic != CARBON_TIMER_MAGIC) return paramErr;
    // kEventDurationForever: never, until set again.
    timer->fire = delay >= 1e9 ? INFINITY : carbon_now() + delay;
    if (timer->idleState) perry_idle_reschedule(timer->idleState, timer->fire);
    return noErr;
}

// Mark every timer before invoking guest code. A callback may remove
// itself or any other timer, or enter another event loop.
static void idle_input(void) {
    double now = carbon_now();
    for (carbon_timer *t = timers; t; t = t->next)
        if (t->idleState && perry_idle_update(t->idleState, now, true, &t->fire)) t->pendingStop = true;
}

static bool timer_due(carbon_timer *timer, double now) {
    return !timer->firing && (timer->pendingStop || timer->fire <= now);
}

/// Fires the timers that are due; the time until the next one.
static double fire_timers(void) {
    double now = carbon_now();
    for (carbon_timer *timer = timers, *next; timer; timer = next) {
        next = timer->next;
        if (!timer_due(timer, now)) continue;
        timer->firing = true;
        if (timer->idleState) {
            uint16_t message = timer->pendingStop ? 3 : perry_idle_update(timer->idleState, now, false, &timer->fire);
            timer->pendingStop = false;
            if (message) timer->idleProcedure(timer, message, timer->userData);
        } else {
            timer->fire = timer->interval > 0 ? now + timer->interval : INFINITY;
            timer->procedure(timer, timer->userData);
        }
        timer->firing = false;
        // The list may have changed while it fired: start again from the
        // front the next time round.
        if (timer->removed) timer_free(timer);
        next = NULL;
        now = carbon_now();
        for (carbon_timer *other = timers; other; other = other->next)
            if (timer_due(other, now)) { next = other; break; }
    }
    double soonest = INFINITY;
    for (carbon_timer *timer = timers; timer; timer = timer->next)
        if (!timer->firing && timer->fire < soonest) soonest = timer->fire;
    return soonest - carbon_now();
}

// MARK: - The keyboard and mouse

static uint8_t key_map[16];
static uint32_t modifiers;   // Carbon's
static uint32_t buttons;
static int click_count;

static uint32_t carbon_modifiers(unsigned long flags) {
    uint32_t result = 0;
    if (flags & (1ul << 16)) result |= 0x0400;   // alphaLock
    if (flags & (1ul << 17)) result |= 0x0200;   // shiftKey
    if (flags & (1ul << 18)) result |= 0x1000;   // controlKey
    if (flags & (1ul << 19)) result |= 0x0800;   // optionKey
    if (flags & (1ul << 20)) result |= 0x0100;   // cmdKey
    return result;
}

static void set_key(unsigned code, bool down) {
    if (code >= 128) return;
    if (down) key_map[code >> 3] |= (uint8_t)(1u << (code & 7));
    else key_map[code >> 3] &= (uint8_t)~(1u << (code & 7));
}

void carbon_GetKeys(uint8_t *keys) CARBON_SYMBOL(GetKeys);
void carbon_GetKeys(uint8_t *keys) { if (keys) memcpy(keys, key_map, sizeof key_map); }

uint32_t carbon_GetCurrentKeyModifiers(void) CARBON_SYMBOL(GetCurrentKeyModifiers);
uint32_t carbon_GetCurrentKeyModifiers(void) { return modifiers; }

uint32_t carbon_GetCurrentEventKeyModifiers(void) CARBON_SYMBOL(GetCurrentEventKeyModifiers);
uint32_t carbon_GetCurrentEventKeyModifiers(void) { return modifiers; }

uint32_t carbon_GetCurrentButtonState(void) CARBON_SYMBOL(GetCurrentButtonState);
uint32_t carbon_GetCurrentButtonState(void) { return buttons; }

uint32_t carbon_GetCurrentEventButtonState(void) CARBON_SYMBOL(GetCurrentEventButtonState);
uint32_t carbon_GetCurrentEventButtonState(void) { return buttons; }

Boolean carbon_Button(void) CARBON_SYMBOL(Button);
Boolean carbon_Button(void) { return (buttons & 1) != 0; }

Boolean carbon_StillDown(void) CARBON_SYMBOL(StillDown);
Boolean carbon_StillDown(void) { return (buttons & 1) != 0; }

/// The mouse, in global coordinates: from the top left of the main screen.
static Point global_mouse(void) {
    NSPoint location = ((NSPoint (*)(id, SEL))objc_send_stret)(CLASS("NSEvent"), SELECTOR("mouseLocation"));
    int16_t height = (*carbon_main_device())->gdRect.bottom;
    return (Point){(int16_t)lround(height - location.y), (int16_t)lround(location.x)};
}

void carbon_GetGlobalMouse(Point *point) CARBON_SYMBOL(GetGlobalMouse);
void carbon_GetGlobalMouse(Point *point) { if (point) *point = global_mouse(); }

void carbon_GetMouse(Point *point) CARBON_SYMBOL(GetMouse);
void carbon_GetMouse(Point *point) {
    if (!point) return;
    *point = global_mouse();
    carbon_GlobalToLocal(point);
}

// MARK: - From AppKit's events

enum {
    NSLeftMouseDown = 1, NSLeftMouseUp = 2, NSRightMouseDown = 3, NSRightMouseUp = 4, NSMouseMoved = 5,
    NSLeftMouseDragged = 6, NSRightMouseDragged = 7, NSKeyDown = 10, NSKeyUp = 11, NSFlagsChanged = 12,
    NSScrollWheel = 22, NSOtherMouseDown = 25, NSOtherMouseUp = 26, NSOtherMouseDragged = 27,
};

static unsigned long ns_type(id event) { return ((unsigned long (*)(id, SEL))objc_send)(event, SELECTOR("type")); }

static WindowRef event_window(id event) {
    id nswindow = SEND(event, "window");
    return nswindow ? carbon_window_for_nswindow(nswindow) : NULL;
}

/// The Carbon event an NSEvent is, or NULL.
/// A key's character as Carbon has it: AppKit's has the arrows and the others
/// that type nothing from 0xF700 on, and the two that delete the other way.
static uint16_t mac_key(uint16_t unit) {
    switch (unit) {
    case 0x7F: return 0x08;     // Delete, which is Backspace
    case 0xF700: return 0x1E;   // up
    case 0xF701: return 0x1F;   // down
    case 0xF702: return 0x1C;   // left
    case 0xF703: return 0x1D;   // right
    case 0xF728: return 0x7F;   // forward delete
    case 0xF729: return 0x01;   // Home
    case 0xF72B: return 0x04;   // End
    case 0xF72C: return 0x0B;   // Page Up
    case 0xF72D: return 0x0C;   // Page Down
    case 0xF746: return 0x05;   // Help
    default: return unit >= 0xF704 && unit <= 0xF726 ? 0x10 : unit;   // F1 to F35
    }
}

/// The last mouse down the program had, which MenuSelect follows.
static id last_mouse_down;
/// One AppKit has had already, from MenuSelect.
static bool mouse_down_taken;

static EventRef convert_event(id nsevent, bool consume) {
    unsigned long type = ns_type(nsevent);
    unsigned long flags = ((unsigned long (*)(id, SEL))objc_send)(nsevent, SELECTOR("modifierFlags"));
    double time = ((double (*)(id, SEL))objc_send)(nsevent, SELECTOR("timestamp"));
    uint32_t flagsCarbon = carbon_modifiers(flags), chord = buttons;
    EventRef event = NULL;
    switch (type) {
    case NSLeftMouseDown: case NSRightMouseDown: case NSOtherMouseDown:
    case NSLeftMouseUp: case NSRightMouseUp: case NSOtherMouseUp:
    case NSMouseMoved: case NSLeftMouseDragged: case NSRightMouseDragged: case NSOtherMouseDragged:
    case NSScrollWheel: {
        uint32_t kind;
        uint16_t button = 1;
        if (type == NSRightMouseDown || type == NSRightMouseUp || type == NSRightMouseDragged) button = 2;
        if (type == NSOtherMouseDown || type == NSOtherMouseUp || type == NSOtherMouseDragged) button = 3;
        switch (type) {
        case NSLeftMouseDown: case NSRightMouseDown: case NSOtherMouseDown:
            kind = 1; chord |= 1u << (button - 1); break;
        case NSLeftMouseUp: case NSRightMouseUp: case NSOtherMouseUp:
            kind = 2; chord &= ~(1u << (button - 1)); break;
        case NSMouseMoved: kind = 5; break;
        case NSScrollWheel: kind = 10; break;
        default: kind = 6; break;
        }
        event = event_new(kEventClassMouse, kind, time);
        Point where = global_mouse();
        HIPoint location = {where.h, where.v};
        event_set(event, kEventParamMouseLocation, typeHIPoint, sizeof location, &location);
        WindowRef window = event_window(nsevent);
        if (window) {
            // The desktop may have moved the window after Carbon placed it.
            // Its content and frame share the bottom-left corner in AppKit.
            // Keep FindWindow and subsequent QuickDraw tracking in sync.
            NSPoint origin = ((NSPoint (*)(id, SEL, NSPoint))objc_send_stret)(
                window->nswindow, SELECTOR("convertBaseToScreen:"), (NSPoint){0, 0});
            int16_t left = (int16_t)lround(origin.x);
            int16_t bottom = (int16_t)lround((*carbon_main_device())->gdRect.bottom - origin.y);
            if (left != window->bounds.left || bottom != window->bounds.bottom) {
                carbon_OffsetRect(&window->bounds, left - window->bounds.left, bottom - window->bounds.bottom);
                carbon_window_views_update(window);
            }
            // From the top left of the window's structure, title bar and all.
            Rect structure;
            carbon_GetWindowBounds(window, 32, &structure);
            HIPoint local = {location.x - structure.left, location.y - structure.top};
            event_set(event, kEventParamWindowMouseLocation, typeHIPoint, sizeof local, &local);
            event_set(event, kEventParamWindowRef, typeWindowRef, sizeof window, &window);
        }
        event_set(event, kEventParamKeyModifiers, typeUInt32, sizeof flagsCarbon, &flagsCarbon);
        if (kind == 1 || kind == 2 || kind == 6) {
            event_set(event, kEventParamMouseButton, typeMouseButton, sizeof button, &button);
            long clicks = ((long (*)(id, SEL))objc_send)(nsevent, SELECTOR("clickCount"));
            if (consume) click_count = (int)clicks;
            uint32_t count = (uint32_t)clicks;
            event_set(event, kEventParamClickCount, typeUInt32, sizeof count, &count);
            event_set(event, kEventParamMouseChord, typeUInt32, sizeof chord, &chord);
        }
        if (kind == 5 || kind == 6) {
            CGFloat dx = ((CGFloat (*)(id, SEL))objc_send)(nsevent, SELECTOR("deltaX"));
            CGFloat dy = ((CGFloat (*)(id, SEL))objc_send)(nsevent, SELECTOR("deltaY"));
            HIPoint delta = {dx, dy};
            event_set(event, kEventParamMouseDelta, typeHIPoint, sizeof delta, &delta);
        }
        if (kind == 10) {
            CGFloat dy = ((CGFloat (*)(id, SEL))objc_send)(nsevent, SELECTOR("deltaY"));
            CGFloat dx = ((CGFloat (*)(id, SEL))objc_send)(nsevent, SELECTOR("deltaX"));
            uint16_t axis = fabs((double)dx) > fabs((double)dy) ? 0 : 1;   // kEventMouseWheelAxisX, Y
            int32_t delta = (int32_t)lround(axis ? dy : dx);
            if (delta == 0) delta = (axis ? dy : dx) > 0 ? 1 : -1;
            event_set(event, kEventParamMouseWheelAxis, typeMouseWheelAxis, sizeof axis, &axis);
            event_set(event, kEventParamMouseWheelDelta, typeSInt32, sizeof delta, &delta);
        }
        break;
    }
    case NSKeyDown: case NSKeyUp: {
        unsigned short code = ((unsigned short (*)(id, SEL))objc_send)(nsevent, SELECTOR("keyCode"));
        bool repeat = type == NSKeyDown && ((signed char (*)(id, SEL))objc_send)(nsevent, SELECTOR("isARepeat"));
        if (consume) set_key(code, type == NSKeyDown);
        event = event_new(kEventClassKeyboard, type == NSKeyUp ? 3 : repeat ? 2 : 1, time);
        uint32_t key = code;
        event_set(event, kEventParamKeyCode, typeUInt32, sizeof key, &key);
        event_set(event, kEventParamKeyModifiers, typeUInt32, sizeof flagsCarbon, &flagsCarbon);
        uint32_t keyboard = 40;   // an ANSI keyboard
        event_set(event, kEventParamKeyboardType, typeUInt32, sizeof keyboard, &keyboard);
        id characters = SEND(nsevent, "charactersIgnoringModifiers");
        id typed = SEND(nsevent, "characters");
        const char *utf8 = typed ? ((const char *(*)(id, SEL))objc_send)(typed, SELECTOR("UTF8String")) : NULL;
        if (!utf8 && characters) utf8 = ((const char *(*)(id, SEL))objc_send)(characters, SELECTOR("UTF8String"));
        char mac = utf8 && (unsigned char)utf8[0] < 0x80 ? utf8[0] : 0;
        event_set(event, kEventParamKeyMacCharCodes, typeChar, 1, &mac);
        unsigned long length = typed ? ((unsigned long (*)(id, SEL))objc_send)(typed, SELECTOR("length")) : 0;
        if (length) {
            uint16_t units[16];
            if (length > 16) length = 16;
            for (unsigned long index = 0; index < length; index++)
                units[index] = mac_key(((uint16_t (*)(id, SEL, unsigned long))objc_send)(typed, SELECTOR("characterAtIndex:"), index));
            if (length == 1 && units[0] < 0x80) {
                mac = (char)units[0];
                event_set(event, kEventParamKeyMacCharCodes, typeChar, 1, &mac);
            }
            event_set(event, kEventParamKeyUnicodes, typeUnicodeText, length * 2, units);
        }
        break;
    }
    case NSFlagsChanged: {
        unsigned short code = ((unsigned short (*)(id, SEL))objc_send)(nsevent, SELECTOR("keyCode"));
        // The modifier key's own state, from whether its flag is now set.
        uint32_t bit = 0;
        switch (code) {
        case 56: case 60: bit = 0x0200; break;
        case 59: case 62: bit = 0x1000; break;
        case 58: case 61: bit = 0x0800; break;
        case 55: case 54: bit = 0x0100; break;
        case 57: bit = 0x0400; break;
        }
        if (consume) set_key(code, (flagsCarbon & bit) != 0);
        event = event_new(kEventClassKeyboard, 4, time);
        event_set(event, kEventParamKeyModifiers, typeUInt32, sizeof flagsCarbon, &flagsCarbon);
        break;
    }
    default:
        break;
    }
    if (consume) {
        modifiers = flagsCarbon;
        buttons = chord;
        if (type == NSLeftMouseDown) {
            if (last_mouse_down) SEND(last_mouse_down, "release");
            last_mouse_down = SEND(nsevent, "retain");
            mouse_down_taken = false;
        }
    }
    if (event) event->nsevent = nsevent;
    return event;
}

static EventRef carbon_event_for(id nsevent) { return convert_event(nsevent, true); }

Boolean carbon_IsMouseCoalescingEnabled(void) CARBON_SYMBOL(IsMouseCoalescingEnabled);
Boolean carbon_IsMouseCoalescingEnabled(void) {
    return ((signed char (*)(id, SEL))objc_send)(CLASS("NSEvent"), SELECTOR("isMouseCoalescingEnabled"));
}

OSStatus carbon_SetMouseCoalescingEnabled(Boolean enabled, Boolean *previous) CARBON_SYMBOL(SetMouseCoalescingEnabled);
OSStatus carbon_SetMouseCoalescingEnabled(Boolean enabled, Boolean *previous) {
    if (previous) *previous = carbon_IsMouseCoalescingEnabled();
    ((void (*)(id, SEL, signed char))objc_send)(CLASS("NSEvent"), SELECTOR("setMouseCoalescingEnabled:"), !!enabled);
    return noErr;
}

EventRef carbon_AcquireFirstMatchingEventInQueue(void *, size_t, const EventTypeSpec *, uint32_t)
    CARBON_SYMBOL(AcquireFirstMatchingEventInQueue);
EventRef carbon_AcquireFirstMatchingEventInQueue(void *queue, size_t count, const EventTypeSpec *types, uint32_t options) {
    if (queue != &loop_token || options || (count && !types)) return NULL;
    unsigned long mask = 0, repeats = 0;
    for (size_t i = 0; i < (count ? count : 1); ++i) {
        uint32_t cls = count ? types[i].eventClass : 0;
        uint32_t kind = count ? types[i].kind : 0;
        if (!count || cls == kEventClassMouse) {
            if (!count || kind == 1) mask |= (1ul << NSLeftMouseDown) | (1ul << NSRightMouseDown) | (1ul << NSOtherMouseDown);
            if (!count || kind == 2) mask |= (1ul << NSLeftMouseUp) | (1ul << NSRightMouseUp) | (1ul << NSOtherMouseUp);
            if (!count || kind == 5) mask |= 1ul << NSMouseMoved;
            if (!count || kind == 6) mask |= (1ul << NSLeftMouseDragged) | (1ul << NSRightMouseDragged) | (1ul << NSOtherMouseDragged);
            if (!count || kind == 10) mask |= 1ul << NSScrollWheel;
        }
        if (!count || cls == kEventClassKeyboard) {
            if (!count || kind == 1) mask |= 1ul << NSKeyDown;
            if (!count || kind == 2) repeats |= 1ul << NSKeyDown;
            if (!count || kind == 3) mask |= 1ul << NSKeyUp;
            if (!count || kind == 4) mask |= 1ul << NSFlagsChanged;
        }
    }
    id ns = ((id (*)(id, SEL, unsigned long, unsigned long))objc_send)(
        carbon_application(), SELECTOR("_perryPeekEventMatchingMask:repeatMask:"), mask, repeats);
    return ns ? convert_event(ns, false) : NULL;
}

/// The next of AppKit's events, waiting at most `timeout` seconds.
static id matching_nsevent(double timeout, unsigned long mask, bool dequeue) {
    carbon_show_drawn_windows(timeout);
    if (carbon_yield_for_events() && timeout > 1.0 / 60) timeout = 1.0 / 60;
    id application = carbon_application();
    id date = timeout <= 0 ? SEND(CLASS("NSDate"), "distantPast")
            : timeout >= 1e9 ? SEND(CLASS("NSDate"), "distantFuture")
            : ((id (*)(id, SEL, double))objc_send)(CLASS("NSDate"), SELECTOR("dateWithTimeIntervalSinceNow:"), timeout);
    id mode = carbon_string("kCFRunLoopDefaultMode");
    id result = ((id (*)(id, SEL, unsigned long, id, id, signed char))objc_send)(
        application, SELECTOR("nextEventMatchingMask:untilDate:inMode:dequeue:"), mask, date, mode, dequeue);
    if (result && dequeue) {
        unsigned long type = ns_type(result);
        if ((type >= NSLeftMouseDown && type <= NSFlagsChanged) || type == NSScrollWheel ||
            (type >= NSOtherMouseDown && type <= NSOtherMouseDragged)) idle_input();
    }
    return result;
}

static id next_nsevent(double timeout) {
    carbon_display_views();
    return matching_nsevent(timeout, ~0ul, true);
}

OSStatus carbon_TrackMouseLocationWithOptions(CGrafPtr, uint32_t, double, Point *, uint32_t *, uint16_t *)
    CARBON_SYMBOL(TrackMouseLocationWithOptions);
OSStatus carbon_TrackMouseLocationWithOptions(CGrafPtr port, uint32_t options, double timeout,
                                             Point *point, uint32_t *keys, uint16_t *result) {
    if (!point || !result) return paramErr;
    enum { dontConsumeMouseUp = 1, includeScrollWheel = 8 };
    enum { trackingDown = 1, trackingUp = 2, trackingDragged = 5, trackingModifiers = 6,
           trackingTimedOut = 8, trackingMoved = 9, trackingScroll = 11 };
    unsigned long up = (1ul << NSLeftMouseUp) | (1ul << NSRightMouseUp) | (1ul << NSOtherMouseUp);
    unsigned long mask = up | (1ul << NSLeftMouseDown) | (1ul << NSRightMouseDown) | (1ul << NSOtherMouseDown)
        | (1ul << NSLeftMouseDragged) | (1ul << NSRightMouseDragged) | (1ul << NSOtherMouseDragged)
        | (1ul << NSMouseMoved) | (1ul << NSFlagsChanged);
    if (options & includeScrollWheel) mask |= 1ul << NSScrollWheel;
    double start = carbon_now();
    double deadline = timeout < 0 ? INFINITY : start + timeout;
    // A button can poll with a zero timeout while tracking. Consume a
    // queued release before painting the pressed state. Long waits and
    // drags still let the views draw between tracking events. Give a
    // quick click three frames to finish before drawing an intermediate
    // highlight that would otherwise block the button release.
    *result = trackingTimedOut;
    do {
        double remaining = deadline - carbon_now();
        bool peek = options & dontConsumeMouseUp;
        id ns = matching_nsevent(remaining > 1.0 / 60 ? 1.0 / 60 : remaining, mask, !peek);
        if (ns) {
            if (peek && !(up & (1ul << ns_type(ns)))) ns = matching_nsevent(0, mask, true);
            if (!ns) continue;
            EventRef event = carbon_event_for(ns);
            if (!event) continue;
            if (event->eventClass == kEventClassKeyboard) *result = trackingModifiers;
            else switch (event->kind) {
            case 1: *result = trackingDown; break;
            case 2: *result = trackingUp; break;
            case 5: *result = trackingMoved; break;
            case 6: *result = trackingDragged; break;
            case 10: *result = trackingScroll; break;
            }
            event_release(event);
            if (*result == trackingDragged || *result == trackingMoved) carbon_display_views();
            break;
        }
        // AppKit may already have handled the release in a nested loop.
        unsigned long pressed = ((unsigned long (*)(id, SEL))objc_send)(CLASS("NSEvent"), SELECTOR("pressedMouseButtons"));
        if (buttons && !pressed) {
            buttons = 0;
            *result = trackingUp;
            break;
        }
        if (carbon_now() - start >= 3.0 / 60) carbon_display_views();
    } while (carbon_now() < deadline);
    *point = global_mouse();
    if (!port) carbon_GlobalToLocal(point);
    else if (port != (CGrafPtr)-1 && port->window) {
        point->h -= port->window->bounds.left;
        point->v -= port->window->bounds.top;
    }
    if (keys) *keys = modifiers;
    return noErr;
}

OSStatus carbon_TrackMouseLocation(CGrafPtr, Point *, uint16_t *) CARBON_SYMBOL(TrackMouseLocation);
OSStatus carbon_TrackMouseLocation(CGrafPtr port, Point *point, uint16_t *result) {
    return carbon_TrackMouseLocationWithOptions(port, 0, INFINITY, point, NULL, result);
}

bool carbon_menu_bar_track(void) {
    if (!last_mouse_down || mouse_down_taken) return false;
    WindowRef window = event_window(last_mouse_down);
    if (!window) return false;
    NSPoint point = ((NSPoint (*)(id, SEL))objc_send_stret)(last_mouse_down, SELECTOR("locationInWindow"));
    if (!((signed char (*)(id, SEL, NSPoint))objc_send)(window->nswindow, SELECTOR("_perryMenuBarContainsPoint:"), point)) return false;
    mouse_down_taken = true;
    carbon_show_drawn_windows(1);
    ((void (*)(id, SEL, id))objc_send)(carbon_application(), SELECTOR("sendEvent:"), last_mouse_down);
    // The menu's own loop had the button come up.
    unsigned long pressed = ((unsigned long (*)(id, SEL))objc_send)(CLASS("NSEvent"), SELECTOR("pressedMouseButtons"));
    buttons = (buttons & ~1u) | (pressed & 1 ? 1 : 0);
    return true;
}

bool carbon_track_mouse(Point *global) {
    id nsevent = next_nsevent(1.0 / 60);
    // The event is read for what it says of the button and the keys, and
    // goes no further: the call following the mouse is its only reader.
    if (nsevent) {
        EventRef event = carbon_event_for(nsevent);
        if (event) event_release(event);
    }
    if (global) *global = global_mouse();
    // AppKit says whether the button is down: an event that told of its
    // coming up may have gone to a loop of AppKit's own.
    unsigned long pressed = ((unsigned long (*)(id, SEL))objc_send)(CLASS("NSEvent"), SELECTOR("pressedMouseButtons"));
    buttons = (buttons & ~1u) | (pressed & 1 ? 1 : 0);
    return (buttons & 1) != 0;
}

/// Sends an AppKit event to Carbon's handlers, then to AppKit, which keeps
/// its windows: moving them, closing them, its menus.
static void dispatch(id nsevent) {
    EventRef event = carbon_event_for(nsevent);
    OSStatus status = eventNotHandledErr;
    carbon_text_dispatch saved = carbon_text_events;
    carbon_text_events = (carbon_text_dispatch){.dispatching = true};
    if (event) {
        bool mouse = event->eventClass == kEventClassMouse;
        WindowRef window = mouse ? event_window(nsevent) : NULL;
        carbon_target *target = !mouse ? carbon_GetUserFocusEventTarget() : window ? window->target : &application_target;
        status = send_event(event, target);
        // A window's standard handler has its views follow the mouse.
        if (mouse && carbon_window_from(window))
            carbon_views_mouse(window, event, status == eventNotHandledErr ? event->kind : 0);
        event_release(event);
    }
    (void)status;
    bool typed = carbon_text_events.typed;
    carbon_text_events = saved;
    // A key a handler gave TXNKeyDown is in the text already, and a click
    // one gave MenuSelect has opened its menu.
    if (!typed && !(mouse_down_taken && nsevent == last_mouse_down)) ((void (*)(id, SEL, id))objc_send)(carbon_application(), SELECTOR("sendEvent:"), nsevent);
}

static uint16_t key_unit(EventRef event) {
    uint16_t units[16] = {0};
    carbon_GetEventParameter(event, kEventParamKeyUnicodes, typeUnicodeText, NULL, sizeof units, NULL, units);
    return units[0];
}

/// A key for the text being typed into, as the text input event it is on a
/// Mac: the program's handlers have it first, and can see what it did once
/// they have handed it on, as it is typed where the handlers end. False if
/// no text is, or it is left to the program.
static bool type_key(EventRef key, id nsevent) {
    WindowRef window = carbon_front_window();
    if (!window || modifiers & 0x100 || !carbon_text_focused()) return false;   // cmdKey
    EventRef event = event_new(kEventClassTextInput, 2, key->time);   // kEventTextInputUnicodeForKeyEvent
    if (!event) return false;
    uint16_t units[16];
    size_t size = 0;
    if (carbon_GetEventParameter(key, kEventParamKeyUnicodes, typeUnicodeText, NULL, sizeof units, &size, units) == noErr)
        event_set(event, kEventParamTextInputSendText, typeUnicodeText, size, units);
    event_set(event, kEventParamTextInputSendKeyboardEvent, typeEventRef, sizeof key, &key);
    event->nsevent = nsevent;
    OSStatus status = send_event(event, window->target);
    event->nsevent = NULL;
    event_release(event);
    return status != eventNotHandledErr;
}

/// What happens to an event no handler took: a quit command quits, and a key
/// is typed.
static OSStatus default_handling(EventRef event, carbon_target *target) {
    (void)target;
    if (event->eventClass == kEventClassTextInput && event->kind == 2 && event->nsevent) {
        EventRef key = NULL;
        carbon_GetEventParameter(event, kEventParamTextInputSendKeyboardEvent, typeEventRef, NULL, sizeof key, NULL, &key);
        if (!(key = event_from(key)) || !carbon_text_wants_key(key_unit(key))) return eventNotHandledErr;
        ((void (*)(id, SEL, id))objc_send)(carbon_application(), SELECTOR("sendEvent:"), event->nsevent);
        return noErr;
    }
    // What com.apple.hiview and HIObject do to make an object of theirs.
    if (event->eventClass == kEventClassControl && event->kind == 1000) return noErr;
    if (event->eventClass == kEventClassHIObject && event->kind == 2) return noErr;
    if (event->eventClass == kEventClassCommand && event->kind == 1) {
        uint32_t command[4] = {0};
        if (carbon_GetEventParameter(event, kEventParamDirectObject, typeHICommand, NULL, sizeof command, NULL, command) == noErr &&
            command[1] == kHICommandQuit) {
            return carbon_quit_requested();
        }
    }
    return eventNotHandledErr;
}

/// The application is asked to quit: its Apple event handler for 'quit' if
/// it has one, else the event loop ends.
OSStatus carbon_quit_requested(void) {
    if (!carbon_apple_event_quit()) quit_requested = 1;
    return noErr;
}

/// Runs the loop until it is told to quit, firing the timers and handing
/// on events as they come.
static void run_loop(int *quit) {
    loop_depth++;
    while (!*quit) {
        double wait = fire_timers();
        if (*quit) break;
        id event = next_nsevent(wait < 0 ? 0 : wait > 0.25 ? 0.25 : wait);
        if (event) dispatch(event);
    }
    loop_depth--;
}

/// Runs until QuitApplicationEventLoop, whose request this loop takes: a
/// program that ran it for a while (Age of Empires III, for its license)
/// goes on to its own loop, whose ReceiveNextEvent would answer
/// eventLoopQuitErr from then on otherwise.
void carbon_RunApplicationEventLoop(void) CARBON_SYMBOL(RunApplicationEventLoop);
void carbon_RunApplicationEventLoop(void) {
    carbon_apple_event_open();
    quit_requested = 0;
    run_loop(&quit_requested);
    quit_requested = 0;
}

void carbon_QuitApplicationEventLoop(void) CARBON_SYMBOL(QuitApplicationEventLoop);
void carbon_QuitApplicationEventLoop(void) { quit_requested = 1; }

/// Runs the loop for at most `timeout` seconds.
OSStatus carbon_RunCurrentEventLoop(double timeout) CARBON_SYMBOL(RunCurrentEventLoop);
OSStatus carbon_RunCurrentEventLoop(double timeout) {
    double until = carbon_now() + timeout;
    do {
        double wait = fire_timers();
        double left = until - carbon_now();
        if (wait > left) wait = left;
        id event = next_nsevent(wait < 0 ? 0 : wait);
        if (event) dispatch(event);
    } while (carbon_now() < until && !quit_requested);
    return quit_requested ? eventLoopQuitErr : eventLoopTimedOutErr;
}

// Modal loops: one for each window, until it's told to end.
static int modal_quit[8];
static WindowRef modal_windows[8];
static int modal_depth;

OSStatus carbon_RunAppModalLoopForWindow(WindowRef window) CARBON_SYMBOL(RunAppModalLoopForWindow);
OSStatus carbon_RunAppModalLoopForWindow(WindowRef window) {
    if (modal_depth >= 8) return paramErr;
    int depth = modal_depth++;
    modal_windows[depth] = window;
    modal_quit[depth] = 0;
    run_loop(&modal_quit[depth]);
    modal_depth--;
    return noErr;
}

OSStatus carbon_QuitAppModalLoopForWindow(WindowRef window) CARBON_SYMBOL(QuitAppModalLoopForWindow);
OSStatus carbon_QuitAppModalLoopForWindow(WindowRef window) {
    for (int depth = modal_depth - 1; depth >= 0; depth--)
        if (modal_windows[depth] == window) {
            modal_quit[depth] = 1;
            return noErr;
        }
    return paramErr;
}

OSStatus carbon_BeginAppModalStateForWindow(WindowRef window) CARBON_SYMBOL(BeginAppModalStateForWindow);
OSStatus carbon_BeginAppModalStateForWindow(WindowRef window) { return carbon_window_from(window) ? noErr : errInvalidWindowRef; }

OSStatus carbon_EndAppModalStateForWindow(WindowRef window) CARBON_SYMBOL(EndAppModalStateForWindow);
OSStatus carbon_EndAppModalStateForWindow(WindowRef window) { return carbon_window_from(window) ? noErr : errInvalidWindowRef; }

/// Takes the next event from the queue, firing timers while it waits.
OSStatus carbon_ReceiveNextEvent(size_t count, const EventTypeSpec *types, double timeout, Boolean pull, EventRef *out)
    CARBON_SYMBOL(ReceiveNextEvent);
OSStatus carbon_ReceiveNextEvent(size_t count, const EventTypeSpec *types, double timeout, Boolean pull, EventRef *out) {
    double until = carbon_now() + (timeout > 1e9 ? 1e9 : timeout);
    for (;;) {
        double wait = fire_timers();
        double left = until - carbon_now();
        if (wait > left) wait = left;
        id nsevent = next_nsevent(wait < 0 ? 0 : wait);
        if (nsevent) {
            EventRef event = carbon_event_for(nsevent);
            bool wanted = event && (count == 0 || !types);
            for (size_t index = 0; event && !wanted && index < count; index++)
                wanted = types[index].eventClass == event->eventClass && types[index].kind == event->kind;
            if (wanted) {
                if (out) *out = event;
                else event_release(event);
                (void)pull;
                return noErr;
            }
            event_release(event);
            ((void (*)(id, SEL, id))objc_send)(carbon_application(), SELECTOR("sendEvent:"), nsevent);
        }
        if (quit_requested) return eventLoopQuitErr;
        if (carbon_now() >= until) return eventLoopTimedOutErr;
    }
}

// MARK: - The original Event Manager

enum { nullEvent = 0, mouseDown = 1, mouseUp = 2, keyDown = 3, keyUp = 4, autoKey = 5, osEvt = 15 };

static void fill_record(EventRecord *record, int16_t what, uint32_t message) {
    record->what = what;
    record->message = message;
    record->when = (uint32_t)(carbon_now() * 60.0);
    record->where = global_mouse();
    record->modifiers = (uint16_t)(modifiers | (buttons & 1 ? 0 : 0x80));   // btnState: the button is up
}

Boolean carbon_CheckUpdate(EventRecord *event) CARBON_SYMBOL(CheckUpdate);
Boolean carbon_CheckUpdate(EventRecord *event) {
    WindowRef window = carbon_pending_update();
    if (!window || !event) return 0;
    window->updateDelivered = true;
    fill_record(event, 6, (uint32_t)(uintptr_t)window);
    return 1;
}

/// The next event of those in the mask, waiting at most `sleep` ticks: the
/// mouse's and keyboard's become records; the others go to AppKit.
Boolean carbon_WaitNextEvent(uint16_t mask, EventRecord *record, uint32_t sleep, RgnHandle mouse) CARBON_SYMBOL(WaitNextEvent);
Boolean carbon_WaitNextEvent(uint16_t mask, EventRecord *record, uint32_t sleep, RgnHandle mouse) {
    (void)mouse;
    if ((mask & 0x0400) && carbon_launch_pending()) {
        fill_record(record, 23, FOUR('a','e','v','t'));
        const char *paths = getenv("PERRY_APPKIT_OPEN");
        uint32_t eventID = paths && *paths ? FOUR('o','d','o','c') : FOUR('o','a','p','p');
        memcpy(&record->where, &eventID, sizeof eventID);
        return 1;
    }
    double until = carbon_now() + sleep / 60.0;
    for (;;) {
        double wait = fire_timers();
        double left = until - carbon_now();
        if (wait > left) wait = left;
        // Poll AppKit before handing out an update. Drawing can itself
        // invalidate another view, and must not starve presentation or input.
        if ((mask & (1 << 6)) && carbon_pending_update()) wait = 0;
        id nsevent = next_nsevent(wait < 0 ? 0 : wait);
        if (nsevent) {
            EventRef event = carbon_event_for(nsevent);
            int16_t what = nullEvent;
            uint32_t message = 0;
            if (event && event->eventClass == kEventClassMouse && (event->kind == 1 || event->kind == 2))
                what = event->kind == 1 ? mouseDown : mouseUp;
            if (event && event->eventClass == kEventClassKeyboard && event->kind <= 3) {
                what = event->kind == 1 ? keyDown : event->kind == 2 ? autoKey : keyUp;
                uint32_t code = 0;
                char character = 0;
                carbon_GetEventParameter(event, kEventParamKeyCode, typeUInt32, NULL, sizeof code, NULL, &code);
                carbon_GetEventParameter(event, kEventParamKeyMacCharCodes, typeChar, NULL, 1, NULL, &character);
                message = (code & 0xff) << 8 | (uint8_t)character;
            }
            bool typed = (what == keyDown || what == autoKey) && type_key(event, nsevent);
            event_release(event);
            if (typed) continue;
            if (what != nullEvent && (mask & (1u << what))) {
                fill_record(record, what, message);
                return 1;
            }
            ((void (*)(id, SEL, id))objc_send)(carbon_application(), SELECTOR("sendEvent:"), nsevent);
        }
        if ((mask & (1 << 6)) && carbon_CheckUpdate(record)) return 1;
        if (carbon_now() >= until) break;
    }
    fill_record(record, nullEvent, 0);
    return 0;
}

/// Whether an event of those in the mask is waiting, without taking it.
/// AppKit's queue can't be looked into without taking from it, so none is:
/// the record is a null event's with the mouse and the modifier keys, which
/// is what programs asking with a mask of 0 at startup (is Option down?) want.
Boolean carbon_EventAvail(uint16_t mask, EventRecord *record) CARBON_SYMBOL(EventAvail);
Boolean carbon_EventAvail(uint16_t mask, EventRecord *record) {
    (void)mask;
    if (record) fill_record(record, nullEvent, 0);
    return 0;
}

Boolean carbon_GetNextEvent(uint16_t mask, EventRecord *record) CARBON_SYMBOL(GetNextEvent);
Boolean carbon_GetNextEvent(uint16_t mask, EventRecord *record) { return carbon_WaitNextEvent(mask, record, 0, NULL); }

void carbon_FlushEvents(uint16_t mask, uint16_t stop) CARBON_SYMBOL(FlushEvents);
void carbon_FlushEvents(uint16_t mask, uint16_t stop) {
    (void)mask; (void)stop;
    // AppKit's queue keeps its own; the events already waiting are dropped.
    id event;
    while ((event = next_nsevent(0))) {
        unsigned long type = ns_type(event);
        if (type != NSKeyDown && type != NSKeyUp && type != NSLeftMouseDown && type != NSLeftMouseUp)
            ((void (*)(id, SEL, id))objc_send)(carbon_application(), SELECTOR("sendEvent:"), event);
    }
}

/// Drops the events waiting in the queue, as FlushEvents does all of them.
OSStatus carbon_FlushEventQueue(void *queue) CARBON_SYMBOL(FlushEventQueue);
OSStatus carbon_FlushEventQueue(void *queue) {
    (void)queue;
    carbon_FlushEvents(0xffff, 0);
    return noErr;
}

/// An event as the original Event Manager's record.
Boolean carbon_ConvertEventRefToEventRecord(EventRef event, EventRecord *record) CARBON_SYMBOL(ConvertEventRefToEventRecord);
Boolean carbon_ConvertEventRefToEventRecord(EventRef event, EventRecord *record) {
    if (!(event = event_from(event)) || !record) return 0;
    if (event->eventClass == kEventClassMouse && (event->kind == 1 || event->kind == 2)) {
        fill_record(record, event->kind == 1 ? mouseDown : mouseUp, 0);
        return 1;
    }
    if (event->eventClass == kEventClassKeyboard && event->kind <= 3) {
        uint32_t code = 0;
        char character = 0;
        carbon_GetEventParameter(event, kEventParamKeyCode, typeUInt32, NULL, sizeof code, NULL, &code);
        carbon_GetEventParameter(event, kEventParamKeyMacCharCodes, typeChar, NULL, 1, NULL, &character);
        fill_record(record, event->kind == 1 ? keyDown : event->kind == 2 ? autoKey : keyUp, (code & 0xff) << 8 | (uint8_t)character);
        return 1;
    }
    fill_record(record, nullEvent, 0);
    return 0;
}

// MARK: - Hot keys

OSStatus carbon_RegisterEventHotKey(uint32_t code, uint32_t modifierKeys, uint64_t identifier, carbon_target *target,
                                    uint32_t options, void **out) CARBON_SYMBOL(RegisterEventHotKey);
OSStatus carbon_RegisterEventHotKey(uint32_t code, uint32_t modifierKeys, uint64_t identifier, carbon_target *target,
                                    uint32_t options, void **out) {
    (void)code; (void)modifierKeys; (void)identifier; (void)target; (void)options;
    // System-wide hot keys aren't taken from other programs: the key comes
    // to the program as a key press when it is in front.
    static int token;
    if (out) *out = &token;
    return noErr;
}

OSStatus carbon_UnregisterEventHotKey(void *hotKey) CARBON_SYMBOL(UnregisterEventHotKey);
OSStatus carbon_UnregisterEventHotKey(void *hotKey) { (void)hotKey; return noErr; }

// MARK: - Commands

/// A command from a menu item or a control, as Carbon sends it: a
/// kEventCommandProcess event with its HICommand, to the target (a
/// window's for a control's, the focus's for a menu's), on from there to
/// the application's.
OSStatus carbon_process_command(uint32_t command, void *control, void *menu, uint16_t item, carbon_target *target) {
    // A Dialog Manager dialog's button ends ModalDialog: it is no command
    // of the program's.
    if (carbon_dialog_command(command)) return noErr;
    // HICommandExtended: kHICommandFromMenu with the menu and item, or
    // kHICommandFromControl with the control, which dialogs' handlers
    // look for before they act on a button's command.
#pragma pack(push, 2)
    struct { uint32_t attributes, commandID; void *source; uint16_t menuItemIndex; } hicommand = {
        menu ? 1u : control ? 2u : 0u, command, menu ? menu : control, menu ? item : 0};
#pragma pack(pop)
    EventRef event = event_new(kEventClassCommand, 1, 0);
    if (!event) return memFullErr;
    event_set(event, kEventParamDirectObject, typeHICommand, sizeof hicommand, &hicommand);
    CARBON_TRACE("command %c%c%c%c", (char)(command >> 24), (char)(command >> 16), (char)(command >> 8), (char)command);
    if (!target) target = carbon_GetUserFocusEventTarget();
    OSStatus status = send_event(event, target);
    event_release(event);
    return status;
}
