// CGL handles wrap an NSOpenGLContext and expose the same inline GLI
// dispatch table as AGL for callers compiled with CGLMacro.h.
// Where the NSOpenGL classes are not Perry's (an AppKit loaded as a Mach-O
// builds its own on these functions), the pixel formats, contexts and
// pixel buffers are CGL's own, and have no drawable.
// The renderer information is one accelerated renderer, the one SDL's
// contexts are on.

#include "PerryOpenGL.h"
#include "perry_interface.h"

#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define OPENGL "/System/Library/Frameworks/OpenGL.framework/Versions/A/OpenGL"

#define CGL_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

typedef int CGLError;
enum {
    kCGLNoError = 0,
    kCGLBadAttribute = 10000,
    kCGLBadProperty = 10001,
    kCGLBadRendererInfo = 10003,
    kCGLBadContext = 10004,
    kCGLBadValue = 10008,
    kCGLBadEnumeration = 10010,
    kCGLBadOffScreen = 10011,
    kCGLBadAddress = 10014,
    kCGLBadAlloc = 10016,
};

typedef void *id;
typedef void *SEL;

static id (*msg_send)(id, SEL, ...);
static SEL (*sel_register)(const char *);
static id (*get_class)(const char *);
static void *(*lookup_symbol)(const char *, const char *);

__attribute__((visibility("default")))
void perry_provider_startup(const perry_startup_info *info) {
    if (info->version < 2 || !info->lookup_symbol) return;
    lookup_symbol = info->lookup_symbol;
    const char *objc = "/usr/lib/libobjc.A.dylib";
    msg_send = (id (*)(id, SEL, ...))info->lookup_symbol(objc, "_objc_msgSend");
    sel_register = (SEL (*)(const char *))info->lookup_symbol(objc, "_sel_registerName");
    get_class = (id (*)(const char *))info->lookup_symbol(objc, "_objc_getClass");
}

// The runtime's functions and the loader's lookup, for AGL's contexts
// (agl.c), which are these.
void *perry_opengl_lookup(const char *library, const char *name) {
    return lookup_symbol ? lookup_symbol(library, name) : NULL;
}

void perry_opengl_objc(id (**send)(id, SEL, ...), SEL (**selector)(const char *), id (**class)(const char *)) {
    *send = msg_send;
    *selector = sel_register;
    *class = get_class;
}

// Selectors and the class, looked up once: games call CGLSetCurrentContext
// thousands of times a frame.
#define SELECTOR(name) ({ static SEL selector_; if (!selector_ && sel_register) selector_ = sel_register(name); selector_; })
#define send(object, name) send_selector(object, SELECTOR(name))

static id send_selector(id object, SEL selector) {
    return object && msg_send && selector ? msg_send(object, selector) : NULL;
}

static id context_class(void) {
    static id class;
    if (!class && get_class) class = get_class("NSOpenGLContext");
    return class;
}

extern const void *const perry_agl_dispatch[];
extern const size_t perry_agl_dispatch_count;

struct cgl_handle {
    id renderer;
    const void *dispatch[];
};

// Owned by the NSOpenGLContext. The renderer word is also the back pointer
// for regular CGL calls. The GLI entries draw on the current SDL context.
__attribute__((visibility("default")))
void *perry_cgl_create_handle(id renderer) {
    size_t bytes = perry_agl_dispatch_count * sizeof(void *);
    struct cgl_handle *handle = malloc(sizeof(*handle) + bytes);
    if (!handle) return NULL;
    handle->renderer = renderer;
    memcpy(handle->dispatch, perry_agl_dispatch, bytes);
    return handle;
}

static id ns_context(struct cgl_handle *context) { return context ? context->renderer : NULL; }

// MARK: - CGL's own objects

// Perry's NSOpenGLContext keeps the context and these functions ask it.
// Any other NSOpenGLContext is built on these functions, so asking it
// would never end: the objects below are what the functions keep then.
// They record what is asked of them (attributes, parameters, the current
// context of a thread); nothing is drawn through them.
static bool own_objects(void) {
    static int perry_classes;   // 1 once Perry's class is seen
    if (perry_classes) return false;
    id class = get_class ? get_class("NSOpenGLContext") : NULL;
    if (!class || !msg_send || !sel_register) return true;
    bool perry = ((bool (*)(id, SEL, SEL))msg_send)(class, SELECTOR("instancesRespondToSelector:"),
                                                    SELECTOR("_perrySurfaceBackingSizeEnabled"));
    if (perry) perry_classes = 1;
    return !perry;
}

#define OWN_ATTRIBUTES 64
struct own_format {
    atomic_int retains;
    int count;
    struct { int name, value; } attributes[OWN_ATTRIBUTES];
};

struct own_buffer {
    atomic_int retains;
    int width, height, level;
    unsigned target, format;
};

#define OWN_PARAMETERS 24
#define OWN_OPTIONS 16
struct own_context {
    atomic_int retains;
    struct own_format *format;
    struct own_buffer *buffer;
    struct cgl_handle *handle;
    int screen;
    int parameter_count;
    struct { int name, values[4]; } parameters[OWN_PARAMETERS];
    int option_count;
    int options[OWN_OPTIONS];
};

static _Thread_local struct cgl_handle *own_current;

/// Whether a pixel format attribute is followed by a number
/// (CGLPixelFormatAttribute's sizes, counts, renderer and profile).
static bool attribute_has_value(int name) {
    switch (name) {
    case 7: case 8: case 11: case 12: case 13: case 14: case 55: case 56: case 70: case 84: case 96: case 99: case 128: return true;
    default: return false;
    }
}

static const int *own_attribute(const struct own_format *format, int name) {
    for (int index = 0; index < format->count; index++)
        if (format->attributes[index].name == name) return &format->attributes[index].value;
    return NULL;
}

/// The format the attributes ask for; NULL where there is none such:
/// another renderer's, sizes past what one draws with, or an accelerated
/// one (kCGLPFAAccelerated), as nothing is drawn through these, like on a
/// Mac with no graphics hardware.
static struct own_format *own_choose(const int *attributes) {
    struct own_format *format = calloc(1, sizeof(*format));
    if (!format) return NULL;
    format->retains = 1;
    for (const int *next = attributes; next && *next && format->count < OWN_ATTRIBUTES; next++) {
        int name = *next, value = 1;
        if (attribute_has_value(name)) value = *++next;
        format->attributes[format->count].name = name;
        format->attributes[format->count].value = value;
        format->count++;
    }
    const int *renderer = own_attribute(format, 70), *color = own_attribute(format, 8), *alpha = own_attribute(format, 11);
    const int *depth = own_attribute(format, 12), *stencil = own_attribute(format, 13);
    if (own_attribute(format, 73) || (renderer && *renderer != 0x00024000) || (color && *color > 128) || (alpha && *alpha > 32)
        || (depth && *depth > 32) || (stencil && *stencil > 8)) {
        free(format);
        return NULL;
    }
    return format;
}

static void own_release_format(struct own_format *format) {
    if (format && atomic_fetch_sub(&format->retains, 1) == 1) free(format);
}

static void own_release_buffer(struct own_buffer *buffer) {
    if (buffer && atomic_fetch_sub(&buffer->retains, 1) == 1) free(buffer);
}

static struct own_context *own_context(struct cgl_handle *context) { return context ? (struct own_context *)context->renderer : NULL; }

static void own_release_context(struct cgl_handle *handle) {
    struct own_context *context = own_context(handle);
    if (!context || atomic_fetch_sub(&context->retains, 1) != 1) return;
    if (own_current == handle) own_current = NULL;
    own_release_format(context->format);
    own_release_buffer(context->buffer);
    free(context);
    free(handle);
}

/// How many numbers a context parameter is: the swap rectangle is four,
/// the backing size two, any other one.
static int parameter_length(int name) {
    return name == 200 ? 4 : name == 304 ? 2 : 1;
}

static int *own_parameter(struct own_context *context, int name, bool make) {
    for (int index = 0; index < context->parameter_count; index++)
        if (context->parameters[index].name == name) return context->parameters[index].values;
    if (!make || context->parameter_count == OWN_PARAMETERS) return NULL;
    context->parameters[context->parameter_count].name = name;
    return context->parameters[context->parameter_count++].values;
}

static bool own_option(struct own_context *context, int option) {
    for (int index = 0; index < context->option_count; index++)
        if (context->options[index] == option) return true;
    return false;
}

static void own_set_option(struct own_context *context, int option, bool on) {
    for (int index = 0; index < context->option_count; index++) {
        if (context->options[index] != option) continue;
        if (!on) context->options[index] = context->options[--context->option_count];
        return;
    }
    if (on && context->option_count < OWN_OPTIONS) context->options[context->option_count++] = option;
}

// MARK: - Current context

CGLError perry_CGLSetCurrentContext(id context) CGL_SYMBOL(CGLSetCurrentContext);
CGLError perry_CGLSetCurrentContext(id context) {
    if (own_objects()) { own_current = context; return kCGLNoError; }
    if (context) send(ns_context(context), "makeCurrentContext");
    else send(context_class(), "clearCurrentContext");
    return kCGLNoError;
}

id perry_CGLGetCurrentContext(void) CGL_SYMBOL(CGLGetCurrentContext);
id perry_CGLGetCurrentContext(void) {
    if (own_objects()) return own_current;
    return send(send(context_class(), "currentContext"), "CGLContextObj");
}

CGLError perry_CGLFlushDrawable(id context) CGL_SYMBOL(CGLFlushDrawable);
CGLError perry_CGLFlushDrawable(id context) {
    if (!context) return kCGLBadContext;
    if (own_objects()) return kCGLNoError;   // no drawable
    // The size the program draws at, where AppKit shows the window scaled
    // to the screen from a display mode's.
    int width = (int)(intptr_t)send(ns_context(context), "_perryPresentationWidth");
    int height = (int)(intptr_t)send(ns_context(context), "_perryPresentationHeight");
    perry_aux_before_swap(width, height);
    send(ns_context(context), "flushBuffer");
    perry_aux_after_swap();
    return kCGLNoError;
}

// OpenGL.framework's glSwapAPPLE, which flushes the current context's
// drawable as CGLFlushDrawable does; Tomorrow Corporation's games present
// their frames with it.
void perry_glSwapAPPLE(void) CGL_SYMBOL(glSwapAPPLE);
void perry_glSwapAPPLE(void) { perry_CGLFlushDrawable(perry_CGLGetCurrentContext()); }

CGLError perry_CGLClearDrawable(id context) CGL_SYMBOL(CGLClearDrawable);
CGLError perry_CGLClearDrawable(id context) {
    if (!context) return kCGLBadContext;
    if (own_objects()) return kCGLNoError;   // no drawable
    send(ns_context(context), "clearDrawable");
    return kCGLNoError;
}

CGLError perry_CGLUpdateContext(id context) CGL_SYMBOL(CGLUpdateContext);
CGLError perry_CGLUpdateContext(id context) {
    if (!context) return kCGLBadContext;
    if (own_objects()) return kCGLNoError;   // no drawable
    send(ns_context(context), "update");
    return kCGLNoError;
}

// MARK: - Pixel formats and contexts

// CGL's own: a pixel format is an NSOpenGLPixelFormat, whose attributes
// CGL's are, and a context an NSOpenGLContext, which draws once it has a
// drawable (CGLSetFullScreen, or a view given it by AppKit or AGL).

CGLError perry_CGLChoosePixelFormat(const int *attributes, id *format, int *count) CGL_SYMBOL(CGLChoosePixelFormat);
CGLError perry_CGLChoosePixelFormat(const int *attributes, id *format, int *count) {
    if (!format) return kCGLBadAttribute;
    *format = NULL;
    if (count) *count = 0;
    if (own_objects()) {
        if (!attributes) return kCGLBadAttribute;
        *format = own_choose(attributes);
        if (*format && count) *count = 1;
        return kCGLNoError;   // none matches: NULL, and no error
    }
    if (!msg_send || !get_class) return kCGLBadAttribute;
    // Only AppKit knows which attributes consume a value. A zero
    // operand is legal and does not terminate the list.
    id pixel_format = msg_send(get_class("NSOpenGLPixelFormat"), SELECTOR("alloc"));
    pixel_format = ((id (*)(id, SEL, const uint32_t *))msg_send)(pixel_format, SELECTOR("initWithAttributes:"), (const uint32_t *)attributes);
    if (!pixel_format) return kCGLNoError;   // none matches: NULL, and no error
    *format = pixel_format;
    if (count) *count = 1;
    return kCGLNoError;
}

CGLError perry_CGLDestroyPixelFormat(id format) CGL_SYMBOL(CGLDestroyPixelFormat);
CGLError perry_CGLDestroyPixelFormat(id format) {
    if (own_objects()) { own_release_format(format); return kCGLNoError; }
    if (format) send(format, "release");
    return kCGLNoError;
}

CGLError perry_CGLReleasePixelFormat(id format) CGL_SYMBOL(CGLReleasePixelFormat);
CGLError perry_CGLReleasePixelFormat(id format) { return perry_CGLDestroyPixelFormat(format); }

id perry_CGLRetainPixelFormat(id format) CGL_SYMBOL(CGLRetainPixelFormat);
id perry_CGLRetainPixelFormat(id format) {
    if (format && own_objects()) { atomic_fetch_add(&((struct own_format *)format)->retains, 1); return format; }
    return format ? send(format, "retain") : NULL;
}

CGLError perry_CGLDescribePixelFormat(id format, int screen, int attribute, int *value) CGL_SYMBOL(CGLDescribePixelFormat);
CGLError perry_CGLDescribePixelFormat(id format, int screen, int attribute, int *value) {
    if (!format || !value) return kCGLBadAttribute;
    if (own_objects()) {
        // kCGLPFAVirtualScreenCount is the format's own: one renderer, one screen.
        const int *kept = own_attribute(format, attribute);
        *value = attribute == 128 ? 1 : kept ? *kept : 0;
        return kCGLNoError;
    }
    ((void (*)(id, SEL, int *, uint32_t, int))msg_send)(format, SELECTOR("getValues:forAttribute:forVirtualScreen:"),
                                                        value, (uint32_t)attribute, screen);
    return kCGLNoError;
}

CGLError perry_CGLCreateContext(id format, id share, id *context) CGL_SYMBOL(CGLCreateContext);
CGLError perry_CGLCreateContext(id format, id share, id *context) {
    if (!context) return kCGLBadContext;
    *context = NULL;
    if (format && own_objects()) {
        struct own_context *state = calloc(1, sizeof(*state));
        struct cgl_handle *handle = state ? perry_cgl_create_handle(state) : NULL;
        if (!handle) { free(state); return kCGLBadAlloc; }
        state->retains = 1;
        state->handle = handle;
        state->format = perry_CGLRetainPixelFormat(format);
        (void)share;   // nothing is drawn, so there are no objects to share
        *context = handle;
        return kCGLNoError;
    }
    if (!format || !msg_send) return kCGLBadAttribute;
    id made = msg_send(context_class(), SELECTOR("alloc"));
    made = ((id (*)(id, SEL, id, id))msg_send)(made, SELECTOR("initWithFormat:shareContext:"), format, ns_context(share));
    if (!made) return 10011;   // kCGLBadMatch
    *context = send(made, "CGLContextObj");
    if (!*context) {
        send(made, "release");
        return kCGLBadAlloc;
    }
    return kCGLNoError;
}

CGLError perry_CGLDestroyContext(id context) CGL_SYMBOL(CGLDestroyContext);
CGLError perry_CGLDestroyContext(id context) {
    if (!context) return kCGLBadContext;
    if (own_objects()) { own_release_context(context); return kCGLNoError; }
    if (send(context_class(), "currentContext") == ns_context(context)) send(context_class(), "clearCurrentContext");
    send(ns_context(context), "clearDrawable");
    send(ns_context(context), "release");
    return kCGLNoError;
}

CGLError perry_CGLReleaseContext(id context) CGL_SYMBOL(CGLReleaseContext);
CGLError perry_CGLReleaseContext(id context) { return perry_CGLDestroyContext(context); }

id perry_CGLRetainContext(id context) CGL_SYMBOL(CGLRetainContext);
id perry_CGLRetainContext(id context) {
    if (own_objects()) {
        if (context) atomic_fetch_add(&own_context(context)->retains, 1);
        return context;
    }
    send(ns_context(context), "retain");
    return context;
}

id perry_CGLGetPixelFormat(id context) CGL_SYMBOL(CGLGetPixelFormat);
id perry_CGLGetPixelFormat(id context) {
    if (context && own_objects()) return own_context(context)->format;
    return context ? send(ns_context(context), "pixelFormat") : NULL;
}

// MARK: - Locks

// One recursive lock per context, as CGLLockContext's are, for programs
// that draw from a thread of their own.
static pthread_mutex_t locks_lock = PTHREAD_MUTEX_INITIALIZER;
static struct context_lock { id context; pthread_mutex_t mutex; struct context_lock *next; } *locks;

static pthread_mutex_t *lock_for(id context) {
    pthread_mutex_lock(&locks_lock);
    struct context_lock *entry = locks;
    while (entry && entry->context != context) entry = entry->next;
    if (!entry && (entry = calloc(1, sizeof(*entry)))) {
        pthread_mutexattr_t attributes;
        pthread_mutexattr_init(&attributes);
        pthread_mutexattr_settype(&attributes, PTHREAD_MUTEX_RECURSIVE);
        pthread_mutex_init(&entry->mutex, &attributes);
        pthread_mutexattr_destroy(&attributes);
        entry->context = context;
        entry->next = locks;
        locks = entry;
    }
    pthread_mutex_unlock(&locks_lock);
    return entry ? &entry->mutex : NULL;
}

CGLError perry_CGLLockContext(id context) CGL_SYMBOL(CGLLockContext);
CGLError perry_CGLLockContext(id context) {
    pthread_mutex_t *mutex = context ? lock_for(context) : NULL;
    if (!mutex) return kCGLBadContext;
    pthread_mutex_lock(mutex);
    return kCGLNoError;
}

CGLError perry_CGLUnlockContext(id context) CGL_SYMBOL(CGLUnlockContext);
CGLError perry_CGLUnlockContext(id context) {
    pthread_mutex_t *mutex = context ? lock_for(context) : NULL;
    if (!mutex) return kCGLBadContext;
    pthread_mutex_unlock(mutex);
    return kCGLNoError;
}

// MARK: - Parameters and options

// CGLContextParameter is NSOpenGLContextParameter: the context keeps them.
CGLError perry_CGLSetParameter(id context, int parameter, const int *values) CGL_SYMBOL(CGLSetParameter);
CGLError perry_CGLSetParameter(id context, int parameter, const int *values) {
    if (!context) return kCGLBadContext;
    if (own_objects()) {
        int *kept = values ? own_parameter(own_context(context), parameter, true) : NULL;
        if (kept) memcpy(kept, values, sizeof(int) * (size_t)parameter_length(parameter));
        return values ? kCGLNoError : kCGLBadAddress;
    }
    if (msg_send && sel_register) msg_send(ns_context(context), SELECTOR("setValues:forParameter:"), values, (intptr_t)parameter);
    return kCGLNoError;
}

CGLError perry_CGLGetParameter(id context, int parameter, int *values) CGL_SYMBOL(CGLGetParameter);
CGLError perry_CGLGetParameter(id context, int parameter, int *values) {
    if (!context) return kCGLBadContext;
    if (own_objects()) {
        if (!values) return kCGLBadAddress;
        // What was set; else nothing, but for the surface, which starts opaque (kCGLCPSurfaceOpacity).
        const int *kept = own_parameter(own_context(context), parameter, false);
        for (int index = 0; index < parameter_length(parameter); index++) values[index] = kept ? kept[index] : parameter == 236;
        return kCGLNoError;
    }
    if (values) *values = 0;
    if (msg_send && sel_register) msg_send(ns_context(context), SELECTOR("getValues:forParameter:"), values, (intptr_t)parameter);
    return kCGLNoError;
}

// Context options: the surface backing size (kCGLCESurfaceBackingSize),
// which the context keeps; the others (multithreaded GL, ...) change
// nothing here.
enum { kCGLCESurfaceBackingSize = 305 };

static void set_option(id context, int option, bool on) {
    if (own_objects()) { own_set_option(own_context(context), option, on); return; }
    if (option == kCGLCESurfaceBackingSize && msg_send && sel_register)
        ((void (*)(id, SEL, bool))msg_send)(ns_context(context), SELECTOR("_perrySetSurfaceBackingSizeEnabled:"), on);
}

CGLError perry_CGLEnable(id context, int option) CGL_SYMBOL(CGLEnable);
CGLError perry_CGLEnable(id context, int option) {
    if (!context) return kCGLBadContext;
    set_option(context, option, true);
    return kCGLNoError;
}

CGLError perry_CGLDisable(id context, int option) CGL_SYMBOL(CGLDisable);
CGLError perry_CGLDisable(id context, int option) {
    if (!context) return kCGLBadContext;
    set_option(context, option, false);
    return kCGLNoError;
}

CGLError perry_CGLIsEnabled(id context, int option, int *enabled) CGL_SYMBOL(CGLIsEnabled);
CGLError perry_CGLIsEnabled(id context, int option, int *enabled) {
    if (enabled) *enabled = 0;
    if (!context) return kCGLBadContext;
    if (own_objects()) {
        if (enabled) *enabled = own_option(own_context(context), option) ? 1 : 0;
        return kCGLNoError;
    }
    if (enabled && option == kCGLCESurfaceBackingSize && msg_send && sel_register)
        *enabled = ((bool (*)(id, SEL))msg_send)(ns_context(context), SELECTOR("_perrySurfaceBackingSizeEnabled")) ? 1 : 0;
    return kCGLNoError;
}

// The library's own options, by CGLGlobalOption (501 on). The host's OpenGL
// has none of them, so they are only kept to be read back: a pixel format
// cache of five is what a Mac starts with, and everything else off.
static int global_options[] = {
    5,   // kCGLGOFormatCacheSize
    0,   // kCGLGOClearFormatCache, which does its work as it is set
    0,   // kCGLGORetainRenderers
    0,   // kCGLGOResetLibrary, as that is
    0,   // kCGLGOUseErrorHandler
    0,   // kCGLGOUseBuildCache
};

static int *global_option(int option) {
    return option >= 501 && option <= 506 ? &global_options[option - 501] : NULL;
}

CGLError perry_CGLSetOption(int option, int value) CGL_SYMBOL(CGLSetOption);
CGLError perry_CGLSetOption(int option, int value) {
    int *kept = global_option(option);
    if (!kept) return kCGLBadEnumeration;
    if (option == 501 && value < 0) return kCGLBadValue;
    if (option != 502 && option != 504) *kept = value;
    return kCGLNoError;
}

CGLError perry_CGLGetOption(int option, int *value) CGL_SYMBOL(CGLGetOption);
CGLError perry_CGLGetOption(int option, int *value) {
    int *kept = global_option(option);
    if (!kept) return kCGLBadEnumeration;
    if (!value) return kCGLBadAddress;
    *value = *kept;
    return kCGLNoError;
}

/// Mac OS X 10.6's names for the same two.
CGLError perry_CGLSetGlobalOption(int option, const int *value) CGL_SYMBOL(CGLSetGlobalOption);
CGLError perry_CGLSetGlobalOption(int option, const int *value) {
    return value ? perry_CGLSetOption(option, *value) : kCGLBadAddress;
}

CGLError perry_CGLGetGlobalOption(int option, int *value) CGL_SYMBOL(CGLGetGlobalOption);
CGLError perry_CGLGetGlobalOption(int option, int *value) { return perry_CGLGetOption(option, value); }

// The share group, for OpenCL's sharing with OpenGL, which isn't here: the
// context stands for it.
id perry_CGLGetShareGroup(id context) CGL_SYMBOL(CGLGetShareGroup);
id perry_CGLGetShareGroup(id context) { return context; }

// MARK: - The current context's profile

int perry_cgl_current_is_core(void) {
    if (own_objects()) {
        const int *profile = own_current ? own_attribute(own_context(own_current)->format, 99) : NULL;
        return profile && *profile >= 0x3200;
    }
    if (!msg_send || !sel_register) return 0;
    id format = send(send(context_class(), "currentContext"), "pixelFormat");
    if (!format) return 0;
    // NSOpenGLPFAOpenGLProfile (99): NSOpenGLProfileVersionLegacy (0x1000),
    // or 3.2 Core (0x3200) and 4.1 Core (0x4100).
    int profile = 0;
    ((void (*)(id, SEL, int *, uint32_t, int))msg_send)(format, SELECTOR("getValues:forAttribute:forVirtualScreen:"),
                                                        &profile, 99, 0);
    return profile >= 0x3200;
}

// MARK: - Renderers

static int renderer_info_token;

CGLError perry_CGLQueryRendererInfo(uint32_t display_mask, void **info, int *count) CGL_SYMBOL(CGLQueryRendererInfo);
CGLError perry_CGLQueryRendererInfo(uint32_t display_mask, void **info, int *count) {
    (void)display_mask;
    if (!info || !count) return kCGLBadAttribute;
    *info = &renderer_info_token;
    *count = 1;
    return kCGLNoError;
}

CGLError perry_CGLDestroyRendererInfo(void *info) CGL_SYMBOL(CGLDestroyRendererInfo);
CGLError perry_CGLDestroyRendererInfo(void *info) { return info == &renderer_info_token ? kCGLNoError : kCGLBadRendererInfo; }

// The renderer's properties, by CGLRendererProperty. Its memory is what a
// mid-range GPU has (2 GB), which programs size their textures by.
CGLError perry_CGLDescribeRenderer(void *info, int index, int property, int *value) CGL_SYMBOL(CGLDescribeRenderer);
CGLError perry_CGLDescribeRenderer(void *info, int index, int property, int *value) {
    if (info != &renderer_info_token || index != 0) return kCGLBadRendererInfo;
    if (!value) return kCGLBadProperty;
    switch (property) {
    case 70: *value = 0x00024000; return kCGLNoError;           // kCGLRPRendererID: an Intel GPU's
    case 73: case 80: case 83: case 129:                          // accelerated, window, compliant, online
    case 122: case 123: case 76: case 78:                         // GPU vertex/fragment processing, backing store, MP safe
        *value = 1; return kCGLNoError;
    case 84: *value = 1; return kCGLNoError;                      // kCGLRPDisplayMask: the one display
    case 128: *value = 1; return kCGLNoError;                     // kCGLRPRendererCount
    case 120: case 121: *value = (int)(2047u << 20); return kCGLNoError;   // video and texture memory, in bytes
    case 131: case 132: *value = 2048; return kCGLNoError;        // the same, in megabytes
    case 108: *value = 1; return kCGLNoError;                     // kCGLRPMaxSampleBuffers
    case 109: *value = 8; return kCGLNoError;                     // kCGLRPMaxSamples
    case 107: *value = 0; return kCGLNoError;                     // kCGLRPMaxAuxBuffers
    // Full screen, as the renderers of Mac OS X before 10.7 said: AGL's
    // full-screen contexts draw in a window covering the screen here.
    case 54: *value = 1; return kCGLNoError;                      // kCGLRPFullScreen
    case 100: *value = 0x4 | 0x8; return kCGLNoError;             // kCGLRPBufferModes: single and double buffered
    case 103: *value = 0x4000 | 0x8000; return kCGLNoError;       // kCGLRPColorModes: RGB888 and ARGB8888
    case 104: *value = 0; return kCGLNoError;                     // kCGLRPAccumModes: none
    case 105: *value = 0x1 | 0x400 | 0x800 | 0x1000; return kCGLNoError;   // kCGLRPDepthModes: 0, 16, 24 and 32 bits
    case 106: *value = 0x1 | 0x80; return kCGLNoError;            // kCGLRPStencilModes: 0 and 8 bits
    case 53: case 81: case 75: case 130: *value = 0; return kCGLNoError;
    default: *value = 0; return kCGLBadProperty;
    }
}

// MARK: - Errors, virtual screens and IOSurface textures

/// const char *CGLErrorString(CGLError): what each code says, as macOS's
/// words (10000 to 10017); "no such error code" for any other.
const char *perry_CGLErrorString(CGLError error) CGL_SYMBOL(CGLErrorString);
const char *perry_CGLErrorString(CGLError error) {
    static const char *const messages[] = {
        "invalid pixel format attribute", "invalid renderer property", "invalid pixel format", "invalid renderer info",
        "invalid context", "invalid drawable", "invalid display", "invalid context state", "invalid numerical value",
        "invalid share context", "invalid enumeration", "invalid offscreen drawable", "invalid fullscreen drawable",
        "invalid window", "invalid address", "invalid code module", "invalid memory allocation", "invalid CoreGraphics connection",
    };
    if (error == kCGLNoError) return "no error";
    if (error >= 10000 && error < 10000 + (int)(sizeof(messages) / sizeof(messages[0]))) return messages[error - 10000];
    return "no such error code";
}

/// GLuint CGLGetContextRetainCount(CGLContextObj): its retain count, 0 for
/// none. The backing NSOpenGLContext owns the handle. Its own reference is the one
/// a Mac's NSOpenGLContext holds its CGL context by, and which a program that
/// only holds the NSOpenGLContext doesn't count: one less than the object's.
unsigned perry_CGLGetContextRetainCount(id context) CGL_SYMBOL(CGLGetContextRetainCount);
unsigned perry_CGLGetContextRetainCount(id context) {
    if (context && own_objects()) return (unsigned)atomic_load(&own_context(context)->retains);
    if (!context || !msg_send) return 0;
    unsigned count = (unsigned)(uintptr_t)msg_send(ns_context(context), SELECTOR("retainCount"));
    return count > 1 ? count - 1 : count;
}

/// CGLError CGLGetVirtualScreen(CGLContextObj, GLint *screen): the context's
/// virtual screen, 0, the one renderer's; kCGLBadContext for none.
CGLError perry_CGLGetVirtualScreen(id context, int *screen) CGL_SYMBOL(CGLGetVirtualScreen);
CGLError perry_CGLGetVirtualScreen(id context, int *screen) {
    if (!context) return kCGLBadContext;
    if (!screen) return kCGLBadValue;
    if (own_objects()) { *screen = own_context(context)->screen; return kCGLNoError; }
    *screen = (int)(intptr_t)(msg_send ? msg_send(ns_context(context), SELECTOR("currentVirtualScreen")) : NULL);
    return kCGLNoError;
}

/// CGLError CGLSetVirtualScreen(CGLContextObj, GLint screen): there is one,
/// so any other is kCGLBadValue, as one past the renderers is on macOS.
CGLError perry_CGLSetVirtualScreen(id context, int screen) CGL_SYMBOL(CGLSetVirtualScreen);
CGLError perry_CGLSetVirtualScreen(id context, int screen) {
    if (!context) return kCGLBadContext;
    if (screen != 0) return kCGLBadValue;
    if (own_objects()) return kCGLNoError;
    if (msg_send) msg_send(ns_context(context), SELECTOR("setCurrentVirtualScreen:"), 0);
    return kCGLNoError;
}

#define IOSURFACE "/System/Library/Frameworks/IOSurface.framework/Versions/A/IOSurface"

// A texture bound to an IOSurface is a copy of it (macOS shares the memory),
// so what is drawn to the texture is copied back to the surface as a flush
// or a finish goes by, for whoever reads the surface: a compositor, in
// another process, for one.
#define SURFACE_TEXTURES 512

static struct surface_texture {
    unsigned texture;
    void *surface;     // retained
    unsigned format, type;
    int width, height;
} surface_textures[SURFACE_TEXTURES];
static unsigned surface_texture_count;
static pthread_mutex_t surface_lock = PTHREAD_MUTEX_INITIALIZER;

static void release_object(void *object) {
    if (object && msg_send) msg_send(object, SELECTOR("release"));
}

static void remember_surface_texture(unsigned texture, void *surface, unsigned format, unsigned type, int width, int height) {
    pthread_mutex_lock(&surface_lock);
    unsigned slot = surface_texture_count;
    for (unsigned index = 0; index < surface_texture_count; index++)
        if (surface_textures[index].texture == texture) { slot = index; break; }
    if (slot == surface_texture_count) {
        if (surface_texture_count == SURFACE_TEXTURES) {
            // The oldest goes, which is most likely deleted already.
            release_object(surface_textures[0].surface);
            memmove(&surface_textures[0], &surface_textures[1], sizeof(surface_textures[0]) * (SURFACE_TEXTURES - 1));
            slot = SURFACE_TEXTURES - 1;
        } else {
            surface_texture_count++;
        }
    } else {
        release_object(surface_textures[slot].surface);
    }
    surface_textures[slot] = (struct surface_texture){ texture, msg_send && surface ? msg_send(surface, SELECTOR("retain")) : surface,
                                                       format, type, width, height };
    pthread_mutex_unlock(&surface_lock);
}

void perry_iosurface_forget(int count, const unsigned *textures) {
    if (!surface_texture_count || !textures) return;
    pthread_mutex_lock(&surface_lock);
    for (int i = 0; i < count; i++) {
        for (unsigned index = 0; index < surface_texture_count; index++) {
            if (surface_textures[index].texture != textures[i]) continue;
            release_object(surface_textures[index].surface);
            surface_textures[index] = surface_textures[--surface_texture_count];
            break;
        }
    }
    pthread_mutex_unlock(&surface_lock);
}

void perry_iosurface_sync(void) {
    enum { GL_TEXTURE_RECTANGLE = 0x84F5, GL_TEXTURE_BINDING_RECTANGLE = 0x84F6, GL_PACK_ROW_LENGTH = 0x0D02, GL_PACK_ALIGNMENT = 0x0D05 };
    static int resolved;
    static size_t (*get_row)(void *), (*get_element)(void *);
    static void *(*get_base)(void *);
    static int (*lock)(void *, unsigned, unsigned *), (*unlock)(void *, unsigned, unsigned *);
    static void (*get_tex_image)(unsigned, int, unsigned, unsigned, void *), (*pixel_store)(unsigned, int), (*bind_texture)(unsigned, unsigned);
    static void (*get_integer)(unsigned, int *);
    static unsigned char (*is_texture)(unsigned);
    if (!surface_texture_count) return;
    if (!resolved) {
        get_row = (size_t (*)(void *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceGetBytesPerRow");
        get_element = (size_t (*)(void *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceGetBytesPerElement");
        get_base = (void *(*)(void *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceGetBaseAddress");
        lock = (int (*)(void *, unsigned, unsigned *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceLock");
        unlock = (int (*)(void *, unsigned, unsigned *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceUnlock");
        get_tex_image = (void (*)(unsigned, int, unsigned, unsigned, void *))perry_opengl_lookup(OPENGL, "_glGetTexImage");
        pixel_store = (void (*)(unsigned, int))perry_opengl_lookup(OPENGL, "_glPixelStorei");
        bind_texture = (void (*)(unsigned, unsigned))perry_opengl_lookup(OPENGL, "_glBindTexture");
        get_integer = (void (*)(unsigned, int *))perry_opengl_lookup(OPENGL, "_glGetIntegerv");
        is_texture = (unsigned char (*)(unsigned))perry_opengl_lookup(OPENGL, "_glIsTexture");
        resolved = 1;
    }
    if (!get_row || !get_element || !get_base || !lock || !unlock || !get_tex_image || !pixel_store || !bind_texture || !get_integer || !is_texture) return;
    // Only a context to draw with, with the textures of its share group.
    if (!perry_CGLGetCurrentContext()) return;
    pthread_mutex_lock(&surface_lock);
    int bound = 0, row_length = 0, alignment = 4;
    int saved = 0;
    for (unsigned index = 0; index < surface_texture_count; index++) {
        struct surface_texture *entry = &surface_textures[index];
        if (!is_texture(entry->texture)) continue;
        if (!saved) {
            get_integer(GL_TEXTURE_BINDING_RECTANGLE, &bound);
            get_integer(GL_PACK_ROW_LENGTH, &row_length);
            get_integer(GL_PACK_ALIGNMENT, &alignment);
            pixel_store(GL_PACK_ALIGNMENT, 1);
            saved = 1;
        }
        size_t element = get_element(entry->surface);
        if (lock(entry->surface, 0, NULL) != 0) continue;
        pixel_store(GL_PACK_ROW_LENGTH, element ? (int)(get_row(entry->surface) / element) : 0);
        bind_texture(GL_TEXTURE_RECTANGLE, entry->texture);
        get_tex_image(GL_TEXTURE_RECTANGLE, 0, entry->format, entry->type, get_base(entry->surface));
        unlock(entry->surface, 0, NULL);
    }
    if (saved) {
        bind_texture(GL_TEXTURE_RECTANGLE, (unsigned)bound);
        pixel_store(GL_PACK_ROW_LENGTH, row_length);
        pixel_store(GL_PACK_ALIGNMENT, alignment);
    }
    pthread_mutex_unlock(&surface_lock);
}

/// CGLError CGLTexImageIOSurface2D(CGLContextObj, GLenum target, GLenum
/// internalFormat, GLsizei width, GLsizei height, GLenum format, GLenum type,
/// IOSurfaceRef, GLuint plane): the texture bound to the rectangle target
/// takes the surface's pixels, a copy of them as they are now (macOS shares
/// the surface's memory, so later changes to it show). Anything else
/// than the rectangle target, the first plane and a size that fits in the
/// surface is kCGLBadValue, as on macOS; no context, kCGLBadContext.
CGLError perry_CGLTexImageIOSurface2D(id context, unsigned target, unsigned internal_format, int width, int height, unsigned format,
                                      unsigned type, void *surface, unsigned plane) CGL_SYMBOL(CGLTexImageIOSurface2D);
CGLError perry_CGLTexImageIOSurface2D(id context, unsigned target, unsigned internal_format, int width, int height, unsigned format,
                                      unsigned type, void *surface, unsigned plane) {
    enum { GL_TEXTURE_RECTANGLE = 0x84F5, GL_UNPACK_ROW_LENGTH = 0x0CF2, GL_UNPACK_ALIGNMENT = 0x0CF5 };
    if (!context) return kCGLBadContext;
    if (!surface || target != GL_TEXTURE_RECTANGLE || plane != 0 || width <= 0 || height <= 0) return kCGLBadValue;
    size_t (*get_width)(void *) = (size_t (*)(void *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceGetWidth");
    size_t (*get_height)(void *) = (size_t (*)(void *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceGetHeight");
    size_t (*get_row)(void *) = (size_t (*)(void *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceGetBytesPerRow");
    size_t (*get_element)(void *) = (size_t (*)(void *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceGetBytesPerElement");
    void *(*get_base)(void *) = (void *(*)(void *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceGetBaseAddress");
    int (*lock)(void *, unsigned, unsigned *) = (int (*)(void *, unsigned, unsigned *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceLock");
    int (*unlock)(void *, unsigned, unsigned *) = (int (*)(void *, unsigned, unsigned *))perry_opengl_lookup(IOSURFACE, "_IOSurfaceUnlock");
    void (*tex_image)(unsigned, int, int, int, int, int, unsigned, unsigned, const void *) =
        (void (*)(unsigned, int, int, int, int, int, unsigned, unsigned, const void *))perry_opengl_lookup(OPENGL, "_glTexImage2D");
    void (*pixel_store)(unsigned, int) = (void (*)(unsigned, int))perry_opengl_lookup(OPENGL, "_glPixelStorei");
    void (*get_integer)(unsigned, int *) = (void (*)(unsigned, int *))perry_opengl_lookup(OPENGL, "_glGetIntegerv");
    if (!get_width || !get_height || !get_row || !get_element || !get_base || !lock || !unlock || !tex_image || !pixel_store || !get_integer)
        return kCGLBadValue;
    if ((size_t)width > get_width(surface) || (size_t)height > get_height(surface)) return kCGLBadValue;
    const unsigned read_only = 1;                    // kIOSurfaceLockReadOnly
    if (lock(surface, read_only, NULL) != 0) return kCGLBadValue;
    size_t element = get_element(surface);
    int row_length = 0, alignment = 4;
    get_integer(GL_UNPACK_ROW_LENGTH, &row_length);
    get_integer(GL_UNPACK_ALIGNMENT, &alignment);
    pixel_store(GL_UNPACK_ROW_LENGTH, element ? (int)(get_row(surface) / element) : 0);
    pixel_store(GL_UNPACK_ALIGNMENT, 1);
    tex_image(target, 0, (int)internal_format, width, height, 0, format, type, get_base(surface));
    pixel_store(GL_UNPACK_ROW_LENGTH, row_length);
    pixel_store(GL_UNPACK_ALIGNMENT, alignment);
    unlock(surface, read_only, NULL);
    int texture = 0;
    get_integer(0x84F6 /* GL_TEXTURE_BINDING_RECTANGLE */, &texture);
    if (texture) remember_surface_texture((unsigned)texture, surface, format, type, width, height);
    return kCGLNoError;
}

// Offscreen surfaces use NSOpenGLPixelBuffer handles. A context keeps
// its drawable alive after the creator gives up its reference.
CGLError perry_CGLCreatePBuffer(int width, int height, unsigned target, unsigned format, int level, id *out) CGL_SYMBOL(CGLCreatePBuffer);
CGLError perry_CGLCreatePBuffer(int width, int height, unsigned target, unsigned format, int level, id *out) {
    if (!out) return kCGLBadAddress;
    *out = NULL;
    if (width <= 0 || height <= 0 || level < 0) return kCGLBadValue;
    if (own_objects()) {
        struct own_buffer *made = calloc(1, sizeof(*made));
        if (!made) return kCGLBadAlloc;
        *made = (struct own_buffer){ .retains = 1, .width = width, .height = height, .level = level, .target = target, .format = format };
        *out = made;
        return kCGLNoError;
    }
    id buffer = get_class ? send(get_class("NSOpenGLPixelBuffer"), "alloc") : NULL;
    if (!buffer) return kCGLBadAlloc;
    *out = msg_send(buffer, SELECTOR("initWithTextureTarget:textureInternalFormat:textureMaxMipMapLevel:pixelsWide:pixelsHigh:"),
                    target, format, level, width, height);
    return *out ? kCGLNoError : kCGLBadAlloc;
}

CGLError perry_CGLSetPBuffer(id context, id buffer, unsigned face, int level, int screen) CGL_SYMBOL(CGLSetPBuffer);
CGLError perry_CGLSetPBuffer(id context, id buffer, unsigned face, int level, int screen) {
    if (!context) return kCGLBadContext;
    if (!buffer) return kCGLBadOffScreen;
    if (face || level || screen) return kCGLBadValue;
    if (own_objects()) {
        struct own_context *state = own_context(context);
        atomic_fetch_add(&((struct own_buffer *)buffer)->retains, 1);
        own_release_buffer(state->buffer);
        state->buffer = buffer;
        return kCGLNoError;
    }
    msg_send(ns_context(context), SELECTOR("setPixelBuffer:cubeMapFace:mipMapLevel:currentVirtualScreen:"), buffer, face, level, screen);
    return kCGLNoError;
}

CGLError perry_CGLDestroyPBuffer(id buffer) CGL_SYMBOL(CGLDestroyPBuffer);
CGLError perry_CGLDestroyPBuffer(id buffer) {
    if (!buffer) return kCGLBadOffScreen;
    if (own_objects()) { own_release_buffer(buffer); return kCGLNoError; }
    send(buffer, "release");
    return kCGLNoError;
}

CGLError perry_CGLReleasePBuffer(id buffer) CGL_SYMBOL(CGLReleasePBuffer);
CGLError perry_CGLReleasePBuffer(id buffer) { return perry_CGLDestroyPBuffer(buffer); }

id perry_CGLRetainPBuffer(id buffer) CGL_SYMBOL(CGLRetainPBuffer);
id perry_CGLRetainPBuffer(id buffer) {
    if (buffer && own_objects()) { atomic_fetch_add(&((struct own_buffer *)buffer)->retains, 1); return buffer; }
    return buffer ? send(buffer, "retain") : NULL;
}

/// CGLError CGLDescribePBuffer(CGLPBufferObj, GLsizei *width, GLsizei
/// *height, GLenum *target, GLenum *internalFormat, GLint *mipmap): what
/// the buffer was made with.
CGLError perry_CGLDescribePBuffer(id buffer, int *width, int *height, unsigned *target, unsigned *format, int *level) CGL_SYMBOL(CGLDescribePBuffer);
CGLError perry_CGLDescribePBuffer(id buffer, int *width, int *height, unsigned *target, unsigned *format, int *level) {
    if (!buffer) return kCGLBadOffScreen;
    if (own_objects()) {
        const struct own_buffer *kept = buffer;
        if (width) *width = kept->width;
        if (height) *height = kept->height;
        if (target) *target = kept->target;
        if (format) *format = kept->format;
        if (level) *level = kept->level;
        return kCGLNoError;
    }
    if (width) *width = (int)(intptr_t)send(buffer, "pixelsWide");
    if (height) *height = (int)(intptr_t)send(buffer, "pixelsHigh");
    if (target) *target = (unsigned)(uintptr_t)send(buffer, "textureTarget");
    if (format) *format = (unsigned)(uintptr_t)send(buffer, "textureInternalFormat");
    if (level) *level = (int)(intptr_t)send(buffer, "textureMaxMipMapLevel");
    return kCGLNoError;
}

/// CGLError CGLTexImagePBuffer(CGLContextObj, CGLPBufferObj, GLenum source):
/// the buffer's picture as the bound texture's. Nothing is drawn into a
/// buffer here, so the texture is left as it is.
CGLError perry_CGLTexImagePBuffer(id context, id buffer, unsigned source) CGL_SYMBOL(CGLTexImagePBuffer);
CGLError perry_CGLTexImagePBuffer(id context, id buffer, unsigned source) {
    (void)source;
    if (!context) return kCGLBadContext;
    return buffer ? kCGLNoError : kCGLBadOffScreen;
}

/// CGLError CGLSetOffScreen(CGLContextObj, GLsizei width, GLsizei height,
/// GLint rowbytes, void *baseaddr): memory to draw into, which only the
/// software renderer of Mac OS X before 10.7 had: kCGLBadOffScreen, as a
/// context of any other renderer answers.
CGLError perry_CGLSetOffScreen(id context, int width, int height, int row_bytes, void *base) CGL_SYMBOL(CGLSetOffScreen);
CGLError perry_CGLSetOffScreen(id context, int width, int height, int row_bytes, void *base) {
    (void)width; (void)height; (void)row_bytes; (void)base;
    return context ? kCGLBadOffScreen : kCGLBadContext;
}

/// CGLError CGLCopyContext(CGLContextObj src, CGLContextObj dst, GLbitfield
/// mask): the state groups of the mask (glPushAttrib's), from one context
/// to the other. Contexts here are one OpenGL state for each drawable, and
/// a program's are told apart by what it sets after: nothing is copied.
CGLError perry_CGLCopyContext(id source, id destination, unsigned mask) CGL_SYMBOL(CGLCopyContext);
CGLError perry_CGLCopyContext(id source, id destination, unsigned mask) {
    (void)mask;
    return source && destination ? kCGLNoError : kCGLBadContext;
}
