// The Window Manager: a Carbon window is an NSWindow whose content view
// its port's pixels are shown in, and which AGL draws into. Bounds are
// Carbon's, global coordinates from the top left of the main screen; AppKit's
// are from the bottom left. Window groups keep a level for their windows.

#include "PerryCarbon.h"
#include "PerryCarbonViews.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

static carbon_window *windows;

/// The window a pointer is, if it is one of the windows there are: a
/// program hands over what it kept, which may be a window it disposed of,
/// or no pointer at all (MacSoft's Halo asks the kind of "window" 2), and
/// neither is to be read.
WindowRef carbon_window_from(void *pointer) {
    for (carbon_window *window = windows; window; window = window->next)
        if (window == pointer) return window->magic == CARBON_WINDOW_MAGIC ? window : NULL;
    return NULL;
}

WindowRef carbon_window_for_nswindow(id nswindow) {
    for (carbon_window *window = windows; window; window = window->next)
        if (window->nswindow == nswindow) return window;
    return NULL;
}

static CGFloat screen_height(void) {
    GDHandle device = carbon_main_device();
    return (CGFloat)(*device)->gdRect.bottom;
}

/// The titled classes have a title bar of 22 points above the content.
static bool titled(uint32_t windowClass, uint32_t attributes) {
    if (attributes & (1u << 9)) return false;   // kWindowNoTitleBarAttribute
    switch (windowClass) {
    case 2: case 4: case 5: case 6: case 8: return true;   // movable alert and modal, floating, document, utility
    default: return false;
    }
}

static NSRect ns_content(const Rect *bounds) {
    return (NSRect){{bounds->left, screen_height() - bounds->bottom},
                    {bounds->right - bounds->left, bounds->bottom - bounds->top}};
}

static void place(WindowRef window, const Rect *bounds) {
    NSRect content = ns_content(bounds);
    ((void (*)(id, SEL, NSSize))objc_send)(window->nswindow, SELECTOR("setContentSize:"), content.size);
    CGFloat title = titled(window->windowClass, window->attributes) ? 22 : 0;
    NSPoint topLeft = {content.origin.x, content.origin.y + content.size.height + title};
    ((void (*)(id, SEL, NSPoint))objc_send)(window->nswindow, SELECTOR("setFrameTopLeftPoint:"), topLeft);
    carbon_port_resize(window->port, bounds->right - bounds->left, bounds->bottom - bounds->top);
}

/// A window the size of a display mode is the program's full screen: of the
/// mode the program switched to, which on the Mac the display it covered
/// was in, or of the screen's own. The screen here keeps its mode, so AppKit
/// shows the window alone at that resolution, and as a window again once it
/// is another size.
static void fit_display_mode(WindowRef window) {
    if (!window->visible) return;
    int32_t width = 0, height = 0;
    void (*switched)(int32_t *, int32_t *) = (void (*)(int32_t *, int32_t *))carbon_function(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", "_PerryCGDisplaySwitchedSize");
    if (switched) switched(&width, &height);
    if (width <= 0 || height <= 0) {
        Rect screen = (*carbon_main_device())->gdRect;
        width = screen.right - screen.left;
        height = screen.bottom - screen.top;
    }
    if (width != window->bounds.right - window->bounds.left || height != window->bounds.bottom - window->bounds.top) width = height = 0;
    if (width > 0) CARBON_TRACE("window %p: the size of a display mode, %d×%d", (void *)window, (int)width, (int)height);
    ((void (*)(id, SEL, long, long))objc_send)(window->nswindow, SELECTOR("_perryShowInDisplayModeOfWidth:height:"), width, height);
}

static Rect content_bounds(WindowRef window) {
    // The bounds kept are the content's, global: the window's port's
    // bounds are those, from its own origin.
    return window->bounds;
}

static void window_forget(WindowRef window);

// MARK: - Making windows

/// A window with its fields set, no NSWindow or port yet.
static WindowRef window_new(uint32_t windowClass, uint32_t attributes, const Rect *bounds) {
    WindowRef window = calloc(1, sizeof *window);
    if (!window) return NULL;
    window->magic = CARBON_WINDOW_MAGIC;
    window->windowClass = windowClass;
    window->attributes = attributes;
    window->kind = 8;   // kApplicationWindowKind
    window->retains = 1;
    window->hilite = -1;
    window->drawerState = 4;   // kWindowDrawerClosed
    window->maximumSize = (NSSize){32767, 32767};
    window->userState = window->standardState = *bounds;
    window->activationScope = windowClass == 5 || windowClass == 8 ? 1 : 2;   // independent for palettes, else all
    window->bounds = *bounds;
    return window;
}

/// Gives a window its NSWindow and port, and puts it in front of the list.
static void window_attach(WindowRef window, id nswindow) {
    const Rect *bounds = &window->bounds;
    window->nswindow = nswindow;
    window->view = SEND(nswindow, "contentView");
    window->port = carbon_port_new(bounds->right - bounds->left, bounds->bottom - bounds->top, 32, NULL, 0);
    window->port->window = window;
    window->target = carbon_target_new(window);
    window->next = windows;
    windows = window;
    carbon_clear_window_pixels(window->port);
}

/// -[NSWindow windowRef]: a Cocoa window's Carbon window, made the first
/// time over its content view, for a program that draws into it with AGL.
/// The frame is the content's, in AppKit's coordinates.
WindowRef carbon_PerryCarbonWindowForNSWindow(id nswindow, int x, int y, int width, int height, Boolean visible)
    CARBON_SYMBOL(PerryCarbonWindowForNSWindow);
WindowRef carbon_PerryCarbonWindowForNSWindow(id nswindow, int x, int y, int width, int height, Boolean visible) {
    if (!nswindow) return NULL;
    carbon_application();
    int top = (int)screen_height() - (y + height);
    Rect bounds = {(short)top, (short)x, (short)(top + height), (short)(x + width)};
    WindowRef window = carbon_window_for_nswindow(nswindow);
    if (window) {
        window->bounds = bounds;
        carbon_port_resize(window->port, width, height);
    } else {
        window = window_new(6 /* kDocumentWindowClass */, 0, &bounds);
        if (!window) return NULL;
        // DisposeWindow releases the NSWindow of a window it made.
        window_attach(window, SEND(nswindow, "retain"));
    }
    window->visible = visible;
    carbon_window_views_update(window);
    return window;
}

OSStatus carbon_CreateNewWindow(uint32_t windowClass, uint32_t attributes, const Rect *bounds, WindowRef *out)
    CARBON_SYMBOL(CreateNewWindow);
OSStatus carbon_CreateNewWindow(uint32_t windowClass, uint32_t attributes, const Rect *bounds, WindowRef *out) {
    if (!bounds || !out) return paramErr;
    carbon_application();
    WindowRef window = window_new(windowClass, attributes, bounds);
    if (!window) return memFullErr;
    unsigned long style = 0;
    if (titled(windowClass, attributes)) {
        style = 1;                                 // NSWindowStyleMaskTitled
        if (attributes & 1) style |= 2;            // kWindowCloseBoxAttribute
        if (attributes & 8) style |= 4;            // kWindowCollapseBoxAttribute
        if (attributes & 16) style |= 8;           // kWindowResizableAttribute
    }
    NSRect content = ns_content(bounds);
    id nswindow = SEND(CLASS("NSWindow"), "alloc");
    nswindow = ((id (*)(id, SEL, NSRect, unsigned long, unsigned long, signed char))objc_send)(
        nswindow, SELECTOR("initWithContentRect:styleMask:backing:defer:"), content, style, 2, 0);
    if (!nswindow) {
        free(window);
        return errUnknownWindowClass;
    }
    ((void (*)(id, SEL, signed char))objc_send)(nswindow, SELECTOR("setReleasedWhenClosed:"), 0);
    window_attach(window, nswindow);
    *out = window;
    CARBON_TRACE("window %p: class %u, %d×%d at %d,%d", (void *)window, windowClass,
                 bounds->right - bounds->left, bounds->bottom - bounds->top, bounds->left, bounds->top);
    return noErr;
}

/// The original Window Manager's: a document window unless the procID asks
/// for a plain or dialog one.
WindowRef carbon_NewCWindow(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID,
                            WindowRef behind, Boolean goAway, long refCon) CARBON_SYMBOL(NewCWindow);
WindowRef carbon_NewCWindow(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID,
                            WindowRef behind, Boolean goAway, long refCon) {
    (void)storage; (void)behind;
    uint32_t windowClass = 6;
    if (procID == 2 || procID == 3) windowClass = 13;          // plainDBox, altDBoxProc
    else if (procID == 1) windowClass = 3;                     // dBoxProc: modal
    else if (procID == 5) windowClass = 4;                     // movableDBoxProc: movable modal
    WindowRef window = NULL;
    if (carbon_CreateNewWindow(windowClass, goAway ? 1 : 0, bounds, &window) != noErr) return NULL;
    window->refCon = refCon;
    if (title && title[0]) {
        char name[256];
        memcpy(name, title + 1, title[0]);
        name[title[0]] = 0;
        ((void (*)(id, SEL, id))objc_send)(window->nswindow, SELECTOR("setTitle:"), carbon_string(name));
    }
    if (visible) carbon_ShowWindow(window);
    return window;
}

WindowRef carbon_NewWindow(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID,
                           WindowRef behind, Boolean goAway, long refCon) CARBON_SYMBOL(NewWindow);
WindowRef carbon_NewWindow(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID,
                           WindowRef behind, Boolean goAway, long refCon) {
    return carbon_NewCWindow(storage, bounds, title, visible, procID, behind, goAway, refCon);
}

void carbon_DisposeWindow(WindowRef window) CARBON_SYMBOL(DisposeWindow);
void carbon_DisposeWindow(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    carbon_window_views_close(window);
    for (carbon_window **link = &windows; *link; link = &(*link)->next)
        if (*link == window) {
            *link = window->next;
            break;
        }
    window_forget(window);
    SEND1(window->nswindow, "orderOut:", NULL);
    SEND(window->nswindow, "close");
    SEND(window->nswindow, "release");
    carbon_region_dispose(window->updateRegion);
    carbon_region_dispose(window->savedVisible);
    carbon_target_free(window->target);
    if (carbon_current_port() == window->port) {
        carbon_SetPort(NULL);
    }
    carbon_port_free(window->port);
    window->magic = 0;
    free(window);
}

// MARK: - Showing windows

void carbon_ShowWindow(WindowRef window) CARBON_SYMBOL(ShowWindow);
void carbon_ShowWindow(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    window->visible = true;
    carbon_window_views_update(window);
    carbon_InvalWindowRect(window, &window->port->portRect);
    // A program may spend some time loading before its first WaitNextEvent.
    // Present the port (including any drawing done while hidden) immediately.
    carbon_port_flush(window->port);
    SEND1(window->nswindow, "makeKeyAndOrderFront:", NULL);
    fit_display_mode(window);
    SEND(window->nswindow, "displayIfNeeded");
}

void carbon_HideWindow(WindowRef window) CARBON_SYMBOL(HideWindow);
void carbon_HideWindow(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    window->visible = false;
    carbon_window_views_update(window);
    SEND1(window->nswindow, "orderOut:", NULL);
}

void carbon_ShowHide(WindowRef window, Boolean show) CARBON_SYMBOL(ShowHide);
void carbon_ShowHide(WindowRef window, Boolean show) {
    if (show) carbon_ShowWindow(window);
    else carbon_HideWindow(window);
}

Boolean carbon_IsWindowVisible(WindowRef window) CARBON_SYMBOL(IsWindowVisible);
Boolean carbon_IsWindowVisible(WindowRef window) { return (window = carbon_window_from(window)) && window->visible; }

void carbon_SelectWindow(WindowRef window) CARBON_SYMBOL(SelectWindow);
void carbon_SelectWindow(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    // The front of the list is the front window.
    for (carbon_window **link = &windows; *link; link = &(*link)->next)
        if (*link == window) {
            *link = window->next;
            break;
        }
    window->next = windows;
    windows = window;
    if (window->visible) SEND1(window->nswindow, "makeKeyAndOrderFront:", NULL);
}

void carbon_BringToFront(WindowRef window) CARBON_SYMBOL(BringToFront);
void carbon_BringToFront(WindowRef window) {
    if ((window = carbon_window_from(window)) && window->visible) SEND1(window->nswindow, "orderFront:", NULL);
}

OSStatus carbon_ActivateWindow(WindowRef window, Boolean activate) CARBON_SYMBOL(ActivateWindow);
OSStatus carbon_ActivateWindow(WindowRef window, Boolean activate) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (activate && window->visible) SEND(window->nswindow, "makeKeyWindow");
    return noErr;
}

WindowRef carbon_front_window(void) {
    for (carbon_window *window = windows; window; window = window->next)
        if (window->visible) return window;
    return NULL;
}

WindowRef carbon_FrontWindow(void) CARBON_SYMBOL(FrontWindow);
WindowRef carbon_FrontWindow(void) { return carbon_front_window(); }

WindowRef carbon_FrontNonFloatingWindow(void) CARBON_SYMBOL(FrontNonFloatingWindow);
WindowRef carbon_FrontNonFloatingWindow(void) {
    for (carbon_window *window = windows; window; window = window->next)
        if (window->visible && window->windowClass != 5 && window->windowClass != 8) return window;
    return NULL;
}

WindowRef carbon_ActiveNonFloatingWindow(void) CARBON_SYMBOL(ActiveNonFloatingWindow);
WindowRef carbon_ActiveNonFloatingWindow(void) { return carbon_FrontNonFloatingWindow(); }

WindowRef carbon_GetNextWindow(WindowRef window) CARBON_SYMBOL(GetNextWindow);
WindowRef carbon_GetNextWindow(WindowRef window) { return (window = carbon_window_from(window)) ? window->next : NULL; }

WindowRef carbon_GetWindowList(void) CARBON_SYMBOL(GetWindowList);
WindowRef carbon_GetWindowList(void) { return windows; }

// MARK: - Ports

CGrafPtr carbon_GetWindowPort(WindowRef window) CARBON_SYMBOL(GetWindowPort);
CGrafPtr carbon_GetWindowPort(WindowRef window) { return (window = carbon_window_from(window)) ? window->port : NULL; }

WindowRef carbon_GetWindowFromPort(CGrafPtr port) CARBON_SYMBOL(GetWindowFromPort);
WindowRef carbon_GetWindowFromPort(CGrafPtr port) {
    return port && port->magic == CARBON_PORT_MAGIC ? port->window : NULL;
}

void carbon_SetPortWindowPort(WindowRef window) CARBON_SYMBOL(SetPortWindowPort);
void carbon_SetPortWindowPort(WindowRef window) {
    if ((window = carbon_window_from(window))) carbon_SetPort(window->port);
}

Boolean carbon_IsValidWindowPtr(WindowRef window) CARBON_SYMBOL(IsValidWindowPtr);
Boolean carbon_IsValidWindowPtr(WindowRef window) { return carbon_window_from(window) != NULL; }

/// The content view AGL draws into, for a port (agl.c).
id carbon_PerryCarbonPortView(CGrafPtr port) CARBON_SYMBOL(PerryCarbonPortView);
id carbon_PerryCarbonPortView(CGrafPtr port) {
    WindowRef window = carbon_GetWindowFromPort(port);
    return window ? window->view : NULL;
}

/// The port of the window a content view is of (aglGetDrawable).
CGrafPtr carbon_PerryCarbonViewPort(id view) CARBON_SYMBOL(PerryCarbonViewPort);
CGrafPtr carbon_PerryCarbonViewPort(id view) {
    for (carbon_window *window = windows; window; window = window->next)
        if (window->view == view) return window->port;
    return NULL;
}

CGrafPtr carbon_PerryQuickDrawViewPort(id view, CGrafPtr port, int width, int height)
    CARBON_SYMBOL(PerryQuickDrawViewPort);
CGrafPtr carbon_PerryQuickDrawViewPort(id view, CGrafPtr port, int width, int height) {
    // A PixMap has 14 bits of row bytes. Leave room for stride alignment.
    if (width <= 0 || width > 4092 || height <= 0 || height > INT16_MAX) return NULL;
    if (port) carbon_port_resize(port, width, height);
    else port = carbon_port_new(width, height, 32, NULL, 0);
    if (port) port->quickDrawView = view;
    return port;
}

static id port_view(CGrafPtr port) {
    if (!port) return NULL;
    return port->window ? port->window->view : port->quickDrawView;
}

// What QuickDraw drew into a window's port, shown in its content view: an
// image of the port's pixels as the content view's layer's contents.
static int updates_disabled;

static void present_port(CGrafPtr port) {
    id view = port_view(port);
    if (!view) return;
    // Between DisableScreenUpdates and EnableScreenUpdates nothing is shown:
    // every window is flushed when the last of them is undone.
    if (updates_disabled) return;
    static void *(*color_space)(void), *(*provider)(void *, const void *, size_t, void *),
        *(*image)(size_t, size_t, size_t, size_t, size_t, void *, uint32_t, void *, const void *, bool, int);
    static void (*release_provider)(void *), (*release_image)(void *);
    const char *library = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices";
    if (!image) {
        color_space = (void *(*)(void))carbon_function(library, "_CGColorSpaceCreateDeviceRGB");
        provider = (void *(*)(void *, const void *, size_t, void *))carbon_function(library, "_CGDataProviderCreateWithData");
        image = (void *(*)(size_t, size_t, size_t, size_t, size_t, void *, uint32_t, void *, const void *, bool, int))
            carbon_function(library, "perry_native_CGImageCreate");
        release_provider = (void (*)(void *))carbon_function(library, "_CGDataProviderRelease");
        release_image = (void (*)(void *))carbon_function(library, "_CGImageRelease");
        if (!color_space || !provider || !image || !release_provider || !release_image) {
            image = NULL;
            return;
        }
    }
    PixMap *pixmap = *port->pixmap;
    int width = pixmap->bounds.right - pixmap->bounds.left, height = pixmap->bounds.bottom - pixmap->bounds.top;
    if (width <= 0 || height <= 0 || !pixmap->baseAddr) return;
    size_t stride = (size_t)(pixmap->rowBytes & 0x3fff);
    // A copy, which the image keeps: the port goes on being drawn into.
    void *copy = malloc(stride * (size_t)height);
    if (!copy) return;
    memcpy(copy, pixmap->baseAddr, stride * (size_t)height);
    void *data = provider(copy, copy, stride * (size_t)height, (void *)free);
    static void *space;
    if (!space) space = color_space();
    // kCGImageAlphaNoneSkipFirst, big-endian: QuickDraw's xRGB.
    uint32_t info = 6 | (4u << 12);
    int bits = pixmap->pixelSize == 16 ? 5 : 8;
    if (pixmap->pixelSize == 16) info = 6 | (1u << 12);   // big-endian 16-bit xRGB 1-5-5-5
    void *picture = image((size_t)width, (size_t)height, (size_t)bits, (size_t)pixmap->pixelSize, stride, space, info, data, NULL, false, 0);
    release_provider(data);
    if (!picture) return;
    ((void (*)(id, SEL, signed char))objc_send)(view, SELECTOR("setWantsLayer:"), 1);
    ((void (*)(id, SEL, void *))objc_send)(SEND(view, "layer"), SELECTOR("setContents:"), picture);
    release_image(picture);
    port->drawn = false;
}

void carbon_show_drawn_windows(double timeout) {
    static double shown;
    double now = carbon_now();
    if (timeout <= 0 && now - shown < 1.0 / 60) return;
    for (WindowRef window = windows; window; window = window->next) {
        if (!window->visible || !window->port->drawn) continue;
        carbon_port_flush(window->port);
        shown = now;
    }
}

void carbon_port_flush(CGrafPtr port) {
    if (port && port->window && port->window->drawingViews) return;
    present_port(port);
}

void carbon_present_views(void) {
    for (WindowRef window = windows; window; window = window->next) {
        if (!window->drawingViews) continue;
        window->drawingViews = false;
        if (window->visible) present_port(window->port);
    }
}

void carbon_QDFlushPortBuffer(CGrafPtr port, RgnHandle region) CARBON_SYMBOL(QDFlushPortBuffer);
void carbon_QDFlushPortBuffer(CGrafPtr port, RgnHandle region) {
    (void)region;
    if (!port || port->magic != CARBON_PORT_MAGIC) return;
    present_port(port);
    // On the screen now, not when the event loop next runs: a program
    // flushes what it drew before work that keeps it from its events (a
    // picture to look at while it loads).
    id view = port_view(port);
    if (view) {
        id window = SEND(view, "window");
        if (window) {
            SEND(window, "display");
            SEND(window, "displayIfNeeded");
        }
    }
}

// MARK: - Bounds

enum {
    kWindowTitleBarRgn = 0, kWindowStructureRgn = 32, kWindowContentRgn = 33, kWindowUpdateRgn = 34,
    kWindowGlobalPortRgn = 40,
};

static Rect region_bounds(WindowRef window, uint16_t region) {
    Rect bounds = content_bounds(window);
    int16_t title = titled(window->windowClass, window->attributes) ? 22 : 0;
    switch (region) {
    case kWindowStructureRgn: bounds.top -= title; break;
    case kWindowTitleBarRgn: bounds.bottom = bounds.top; bounds.top -= title; break;
    default: break;
    }
    return bounds;
}

OSStatus carbon_GetWindowBounds(WindowRef window, uint16_t region, Rect *bounds) CARBON_SYMBOL(GetWindowBounds);
OSStatus carbon_GetWindowBounds(WindowRef window, uint16_t region, Rect *bounds) {
    if (!(window = carbon_window_from(window)) || !bounds) return errInvalidWindowRef;
    *bounds = region_bounds(window, region);
    return noErr;
}

// What the user is doing to a window, and its bounds when that began.
enum { kWindowBoundsChangeUserDrag = 1, kWindowBoundsChangeUserResize = 2 };
static uint32_t user_change;
static Rect user_original;

/// kEventWindowBoundsChanging, whose handler may say others, and
/// kEventWindowBoundsChanged.
static void bounds_event(WindowRef window, uint32_t kind, const Rect *previous, Rect *bounds) {
    enum { typeQDRectangle = FOUR('q', 'd', 'r', 't'), typeUInt32 = FOUR('m', 'a', 'g', 'n'), current = FOUR('c', 'r', 'c', 't') };
    const bool isSized = bounds->right - bounds->left != previous->right - previous->left
                      || bounds->bottom - bounds->top != previous->bottom - previous->top;
    const bool isMoved = bounds->left != previous->left || bounds->top != previous->top;
    if (!isSized && !isMoved) return;
    void *event = carbon_event_make(FOUR('w', 'i', 'n', 'd'), kind);
    if (!event) return;
    const uint32_t attributes = user_change | (isSized ? 4 : 0) | (isMoved ? 8 : 0);
    carbon_event_put(event, FOUR('-', '-', '-', '-'), FOUR('w', 'i', 'n', 'd'), sizeof window, &window);
    carbon_event_put(event, FOUR('a', 't', 't', 'r'), typeUInt32, sizeof attributes, &attributes);
    carbon_event_put(event, FOUR('o', 'r', 'c', 't'), typeQDRectangle, sizeof(Rect), user_change ? &user_original : previous);
    carbon_event_put(event, FOUR('p', 'r', 'c', 't'), typeQDRectangle, sizeof(Rect), previous);
    carbon_event_put(event, current, typeQDRectangle, sizeof(Rect), bounds);
    if (carbon_event_send(event, window->target) == noErr && kind == 26) {
        Rect wanted;
        if (carbon_event_take(event, current, typeQDRectangle, sizeof wanted, &wanted)) *bounds = wanted;
    }
    carbon_event_drop(event);
}

OSStatus carbon_SetWindowBounds(WindowRef window, uint16_t region, const Rect *bounds) CARBON_SYMBOL(SetWindowBounds);
OSStatus carbon_SetWindowBounds(WindowRef window, uint16_t region, const Rect *bounds) {
    if (!(window = carbon_window_from(window)) || !bounds) return errInvalidWindowRef;
    Rect content = *bounds;
    if (region == kWindowStructureRgn) content.top += titled(window->windowClass, window->attributes) ? 22 : 0;
    const Rect previous = window->bounds;
    bounds_event(window, 26, &previous, &content);
    if (!carbon_window_from(window)) return noErr;
    window->bounds = content;
    place(window, &content);
    carbon_window_views_update(window);
    fit_display_mode(window);
    bounds_event(window, 27, &previous, &content);
    return noErr;
}

OSStatus carbon_GetWindowRegion(WindowRef window, uint16_t region, RgnHandle out) CARBON_SYMBOL(GetWindowRegion);
OSStatus carbon_GetWindowRegion(WindowRef window, uint16_t region, RgnHandle out) {
    if (!(window = carbon_window_from(window)) || !out) return errInvalidWindowRef;
    if (region == kWindowUpdateRgn && window->updateRegion) {
        Rect content = content_bounds(window);
        carbon_region_copy(window->updateRegion, out);
        carbon_region_offset(out, content.left, content.top);
        return noErr;
    }
    Rect bounds = region == kWindowUpdateRgn ? (Rect){0, 0, 0, 0} : region_bounds(window, region);
    carbon_region_set(out, &bounds);
    return noErr;
}

Rect *carbon_GetWindowPortBounds(WindowRef window, Rect *bounds) CARBON_SYMBOL(GetWindowPortBounds);
Rect *carbon_GetWindowPortBounds(WindowRef window, Rect *bounds) {
    if (!bounds) return NULL;
    *bounds = (window = carbon_window_from(window)) ? window->port->portRect : (Rect){0, 0, 0, 0};
    return bounds;
}

void carbon_MoveWindow(WindowRef window, int16_t h, int16_t v, Boolean front) CARBON_SYMBOL(MoveWindow);
void carbon_MoveWindow(WindowRef window, int16_t h, int16_t v, Boolean front) {
    if (!(window = carbon_window_from(window))) return;
    Rect bounds = window->bounds;
    bounds.right += h - bounds.left;
    bounds.bottom += v - bounds.top;
    bounds.left = h;
    bounds.top = v;
    carbon_SetWindowBounds(window, kWindowContentRgn, &bounds);
    if (front) carbon_SelectWindow(window);
}

void carbon_SizeWindow(WindowRef window, int16_t width, int16_t height, Boolean update) CARBON_SYMBOL(SizeWindow);
void carbon_SizeWindow(WindowRef window, int16_t width, int16_t height, Boolean update) {
    (void)update;
    if (!(window = carbon_window_from(window))) return;
    Rect bounds = window->bounds;
    bounds.right = bounds.left + width;
    bounds.bottom = bounds.top + height;
    carbon_SetWindowBounds(window, kWindowContentRgn, &bounds);
}

/// Centered on the main screen (kWindowCenterOnMainScreen and the rest).
OSStatus carbon_RepositionWindow(WindowRef window, WindowRef parent, uint32_t method) CARBON_SYMBOL(RepositionWindow);
OSStatus carbon_RepositionWindow(WindowRef window, WindowRef parent, uint32_t method) {
    (void)parent; (void)method;
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    Rect screen = (*carbon_main_device())->gdRect;
    int width = window->bounds.right - window->bounds.left, height = window->bounds.bottom - window->bounds.top;
    Rect bounds;
    bounds.left = (int16_t)((screen.right - width) / 2);
    bounds.top = (int16_t)((screen.bottom - height) / 3);
    bounds.right = (int16_t)(bounds.left + width);
    bounds.bottom = (int16_t)(bounds.top + height);
    return carbon_SetWindowBounds(window, kWindowContentRgn, &bounds);
}

// The front window's content origin, for local coordinates.
static Point origin(void) {
    CGrafPtr port = carbon_current_port();
    if (!port->window) return (Point){0, 0};
    return (Point){port->window->bounds.top, port->window->bounds.left};
}

void carbon_GlobalToLocal(Point *point) {
    Point at = origin();
    point->h -= at.h;
    point->v -= at.v;
}

void carbon_LocalToGlobal(Point *point) {
    Point at = origin();
    point->h += at.h;
    point->v += at.v;
}

/// Where a point is: in a window's content, its title bar, or the desktop.
WindowRef carbon_menu_bar_window(Point global) {
    for (carbon_window *window = windows; window; window = window->next) {
        if (!window->visible) continue;
        const Rect *content = &window->bounds;
        // The middle of the pixel, from the content's bottom left corner.
        NSPoint point = {(CGFloat)(global.h - content->left + 0.5), (CGFloat)(content->bottom - global.v - 0.5)};
        if (((signed char (*)(id, SEL, NSPoint))objc_send)(window->nswindow, SELECTOR("_perryMenuBarContainsPoint:"), point)) return window;
        if (global.h >= content->left && global.h < content->right && global.v >= content->top && global.v < content->bottom) return NULL;
    }
    return NULL;
}

int16_t carbon_FindWindow(Point point, WindowRef *out) CARBON_SYMBOL(FindWindow);
int16_t carbon_FindWindow(Point point, WindowRef *out) {
    if (out) *out = NULL;
    if (carbon_menu_bar_window(point)) return 1;   // inMenuBar
    if (point.v < 22 && ui_menu_bar_visible()) return 1;   // inMenuBar
    for (carbon_window *window = windows; window; window = window->next) {
        if (!window->visible) continue;
        Rect content = window->bounds, structure = region_bounds(window, kWindowStructureRgn);
        if (out && (point.h >= structure.left && point.h < structure.right &&
                    point.v >= structure.top && point.v < structure.bottom)) *out = window;
        if (point.h >= content.left && point.h < content.right && point.v >= content.top && point.v < content.bottom)
            return 3;   // inContent
        if (point.h >= structure.left && point.h < structure.right && point.v >= structure.top && point.v < structure.bottom)
            return 4;   // inDrag
    }
    return 0;   // inDesk
}

// MARK: - Properties

OSStatus carbon_SetWindowTitleWithCFString(WindowRef window, id title) CARBON_SYMBOL(SetWindowTitleWithCFString);
OSStatus carbon_SetWindowTitleWithCFString(WindowRef window, id title) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    ((void (*)(id, SEL, id))objc_send)(window->nswindow, SELECTOR("setTitle:"), title ? title : carbon_string(""));
    return noErr;
}

void carbon_SetWTitle(WindowRef window, ConstStr255Param title) CARBON_SYMBOL(SetWTitle);
void carbon_SetWTitle(WindowRef window, ConstStr255Param title) {
    char name[256] = "";
    if (title) {
        memcpy(name, title + 1, title[0]);
        name[title[0]] = 0;
    }
    carbon_SetWindowTitleWithCFString(window, carbon_string(name));
}

long carbon_GetWRefCon(WindowRef window) CARBON_SYMBOL(GetWRefCon);
long carbon_GetWRefCon(WindowRef window) { return (window = carbon_window_from(window)) ? window->refCon : 0; }

void carbon_SetWRefCon(WindowRef window, long refCon) CARBON_SYMBOL(SetWRefCon);
void carbon_SetWRefCon(WindowRef window, long refCon) { if ((window = carbon_window_from(window))) window->refCon = refCon; }

int16_t carbon_GetWindowKind(WindowRef window) CARBON_SYMBOL(GetWindowKind);
int16_t carbon_GetWindowKind(WindowRef window) { return (window = carbon_window_from(window)) ? window->kind : 0; }

void carbon_SetWindowKind(WindowRef window, int16_t kind) CARBON_SYMBOL(SetWindowKind);
void carbon_SetWindowKind(WindowRef window, int16_t kind) { if ((window = carbon_window_from(window))) window->kind = kind; }

OSStatus carbon_GetWindowClass(WindowRef window, uint32_t *windowClass) CARBON_SYMBOL(GetWindowClass);
OSStatus carbon_GetWindowClass(WindowRef window, uint32_t *windowClass) {
    if (!(window = carbon_window_from(window)) || !windowClass) return errInvalidWindowRef;
    *windowClass = window->windowClass;
    return noErr;
}

OSStatus carbon_GetWindowAttributes(WindowRef window, uint32_t *attributes) CARBON_SYMBOL(GetWindowAttributes);
OSStatus carbon_GetWindowAttributes(WindowRef window, uint32_t *attributes) {
    if (!(window = carbon_window_from(window)) || !attributes) return errInvalidWindowRef;
    *attributes = window->attributes;
    return noErr;
}

OSStatus carbon_SetWindowContentColor(WindowRef window, const RGBColor *color) CARBON_SYMBOL(SetWindowContentColor);
OSStatus carbon_SetWindowContentColor(WindowRef window, const RGBColor *color) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (color) window->port->background = *color;
    return noErr;
}

OSStatus carbon_SetWindowModified(WindowRef window, Boolean modified) CARBON_SYMBOL(SetWindowModified);
OSStatus carbon_SetWindowModified(WindowRef window, Boolean modified) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    ((void (*)(id, SEL, signed char))objc_send)(window->nswindow, SELECTOR("setDocumentEdited:"), modified ? 1 : 0);
    return noErr;
}

OSStatus carbon_SetWindowProxyCreatorAndType(WindowRef window, OSType creator, OSType type, int16_t volume)
    CARBON_SYMBOL(SetWindowProxyCreatorAndType);
OSStatus carbon_SetWindowProxyCreatorAndType(WindowRef window, OSType creator, OSType type, int16_t volume) {
    (void)creator; (void)type; (void)volume;
    return carbon_window_from(window) ? noErr : errInvalidWindowRef;
}

// MARK: - Updates

// Keep invalidations in port coordinates. An update event identifies a
// window, while BeginUpdate consumes the region accumulated up to that point.
WindowRef carbon_pending_update(void) {
    for (WindowRef window = windows; window; window = window->next)
        if (window->visible && window->updateRegion && !window->updateDelivered && !window->savedVisible)
            return window;
    return NULL;
}

void carbon_BeginUpdate(WindowRef window) CARBON_SYMBOL(BeginUpdate);
void carbon_BeginUpdate(WindowRef window) {
    if (!(window = carbon_window_from(window)) || window->savedVisible || !window->updateRegion) return;
    window->savedVisible = window->port->visible;
    window->port->visible = window->updateRegion;
    window->updateRegion = NULL;
    carbon_SectRgn(window->savedVisible, window->port->visible, window->port->visible);
}

void carbon_EndUpdate(WindowRef window) CARBON_SYMBOL(EndUpdate);
void carbon_EndUpdate(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    if (window->savedVisible) {
        carbon_region_dispose(window->port->visible);
        window->port->visible = window->savedVisible;
        window->savedVisible = NULL;
    }
    carbon_port_flush(window->port);
}

static OSStatus change_update(WindowRef window, RgnHandle region, bool invalidate) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!region || !*region) return paramErr;
    if (invalidate) {
        if (!window->updateRegion) window->updateRegion = carbon_region_new(NULL);
        if (!window->updateRegion) return memFullErr;
        carbon_UnionRgn(window->updateRegion, region, window->updateRegion);
        window->updateDelivered = false;
    } else if (window->updateRegion) {
        carbon_DiffRgn(window->updateRegion, region, window->updateRegion);
    }
    if (window->updateRegion && carbon_EmptyRgn(window->updateRegion)) {
        carbon_region_dispose(window->updateRegion);
        window->updateRegion = NULL;
    }
    return noErr;
}

static OSStatus change_update_rect(WindowRef window, const Rect *bounds, bool invalidate) {
    if (!bounds) return paramErr;
    RgnHandle region = carbon_region_new(bounds);
    if (!region) return memFullErr;
    OSStatus result = change_update(window, region, invalidate);
    carbon_region_dispose(region);
    return result;
}

OSStatus carbon_InvalWindowRect(WindowRef window, const Rect *bounds) {
    return change_update_rect(window, bounds, true);
}

OSStatus carbon_ValidWindowRect(WindowRef window, const Rect *bounds) CARBON_SYMBOL(ValidWindowRect);
OSStatus carbon_ValidWindowRect(WindowRef window, const Rect *bounds) {
    return change_update_rect(window, bounds, false);
}

OSStatus carbon_InvalWindowRgn(WindowRef window, RgnHandle region) CARBON_SYMBOL(InvalWindowRgn);
OSStatus carbon_InvalWindowRgn(WindowRef window, RgnHandle region) {
    return change_update(window, region, true);
}

void carbon_DrawGrowIcon(WindowRef window) CARBON_SYMBOL(DrawGrowIcon);
void carbon_DrawGrowIcon(WindowRef window) { (void)window; }

// MARK: - Window groups

typedef struct carbon_window_group {
    int32_t level;
    int retains;
    uint32_t attributes;
    // The levels its windows have while the application is inactive and
    // while it is promoted, with whether each was set; its name, its owner
    // and the group it is in.
    int32_t otherLevels[2];
    bool otherLevelSet[2];
    id name;
    WindowRef owner;
    struct carbon_window_group *parent, *next;
} carbon_window_group;

static carbon_window_group *groups;

/// A group's level as AppKit's: the floating and modal levels above
/// documents, the overlay and alert levels above those.
static long ns_level(int32_t level) {
    if (level >= 1000) return 101;   // kCGPopUpMenuWindowLevel and above
    if (level >= 8) return 8;        // modal panels
    if (level >= 3) return 3;        // floating
    return 0;
}

OSStatus carbon_CreateWindowGroup(uint32_t attributes, carbon_window_group **out) CARBON_SYMBOL(CreateWindowGroup);
OSStatus carbon_CreateWindowGroup(uint32_t attributes, carbon_window_group **out) {
    if (!out) return paramErr;
    carbon_window_group *group = calloc(1, sizeof *group);
    if (!group) return memFullErr;
    group->attributes = attributes;
    group->retains = 1;
    group->next = groups;
    groups = group;
    *out = group;
    return noErr;
}

OSStatus carbon_ReleaseWindowGroup(carbon_window_group *group) CARBON_SYMBOL(ReleaseWindowGroup);
OSStatus carbon_ReleaseWindowGroup(carbon_window_group *group) {
    if (!group) return paramErr;
    if (--group->retains == 0) {
        for (carbon_window *window = windows; window; window = window->next)
            if (window->group == group) window->group = NULL;
        for (carbon_window_group **link = &groups; *link; link = &(*link)->next)
            if (*link == group) { *link = group->next; break; }
        for (carbon_window_group *other = groups; other; other = other->next)
            if (other->parent == group) other->parent = group->parent;
        if (group->name) SEND(group->name, "release");
        free(group);
    }
    return noErr;
}

OSStatus carbon_RetainWindowGroup(carbon_window_group *group) CARBON_SYMBOL(RetainWindowGroup);
OSStatus carbon_RetainWindowGroup(carbon_window_group *group) {
    if (!group) return paramErr;
    group->retains++;
    return noErr;
}

OSStatus carbon_SetWindowGroupLevel(carbon_window_group *group, int32_t level) CARBON_SYMBOL(SetWindowGroupLevel);
OSStatus carbon_SetWindowGroupLevel(carbon_window_group *group, int32_t level) {
    if (!group) return paramErr;
    group->level = level;
    for (carbon_window *window = windows; window; window = window->next)
        if (window->group == group)
            ((void (*)(id, SEL, long))objc_send)(window->nswindow, SELECTOR("setLevel:"), ns_level(level));
    return noErr;
}

OSStatus carbon_GetWindowGroupLevel(carbon_window_group *group, int32_t *level) CARBON_SYMBOL(GetWindowGroupLevel);
OSStatus carbon_GetWindowGroupLevel(carbon_window_group *group, int32_t *level) {
    if (!group || !level) return paramErr;
    *level = group->level;
    return noErr;
}

OSStatus carbon_SetWindowGroup(WindowRef window, carbon_window_group *group) CARBON_SYMBOL(SetWindowGroup);
OSStatus carbon_SetWindowGroup(WindowRef window, carbon_window_group *group) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->group = group;
    ((void (*)(id, SEL, long))objc_send)(window->nswindow, SELECTOR("setLevel:"), group ? ns_level(group->level) : 0);
    return noErr;
}

carbon_window_group *carbon_GetWindowGroup(WindowRef window) CARBON_SYMBOL(GetWindowGroup);
carbon_window_group *carbon_GetWindowGroup(WindowRef window) { return (window = carbon_window_from(window)) ? window->group : NULL; }

Boolean carbon_IsWindowContainedInGroup(WindowRef window, carbon_window_group *group) CARBON_SYMBOL(IsWindowContainedInGroup);
Boolean carbon_IsWindowContainedInGroup(WindowRef window, carbon_window_group *group) {
    return (window = carbon_window_from(window)) && window->group == group;
}

// MARK: - Full screen

/// AGL's full-screen drawable: a window without a frame over the main
/// screen, at the size asked for, above the others.
CGrafPtr carbon_PerryCarbonFullScreenPort(int width, int height) CARBON_SYMBOL(PerryCarbonFullScreenPort);
CGrafPtr carbon_PerryCarbonFullScreenPort(int width, int height) {
    static WindowRef window;
    Rect screen = (*carbon_main_device())->gdRect;
    if (width <= 0 || height <= 0) {
        width = screen.right;
        height = screen.bottom;
    }
    Rect bounds = {0, 0, (int16_t)height, (int16_t)width};
    if (!window) {
        if (carbon_CreateNewWindow(13, 0, &bounds, &window) != noErr) return NULL;   // kPlainWindowClass
        ((void (*)(id, SEL, long))objc_send)(window->nswindow, SELECTOR("setLevel:"), 1000);   // the shielding level
    } else {
        window->bounds = bounds;
        place(window, &bounds);
        carbon_window_views_update(window);
    }
    carbon_ShowWindow(window);
    return window->port;
}

/// A port over a display, for drawing to it full screen: the full-screen
/// port, at the size of the mode the program switched the display to.
CGrafPtr carbon_CreateNewPortForCGDisplayID(uint32_t display) CARBON_SYMBOL(CreateNewPortForCGDisplayID);
CGrafPtr carbon_CreateNewPortForCGDisplayID(uint32_t display) {
    (void)display;
    int32_t width = 0, height = 0;
    void (*switched)(int32_t *, int32_t *) = (void (*)(int32_t *, int32_t *))carbon_function(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", "_PerryCGDisplaySwitchedSize");
    if (switched) switched(&width, &height);
    return carbon_PerryCarbonFullScreenPort(width, height);
}

// MARK: - The rest of the Window Manager

enum {
    errWindowDoesNotHaveProxy = -5602, errInvalidWindowProperty = -5603, errWindowPropertyNotFound = -5604,
    errUnrecognizedWindowClass = -5605, errCorruptWindowDescription = -5606, errUserWantsToDragWindow = -5607,
    errWindowNotFound = -5610, windowGroupInvalidErr = -5616, errWindowRegionCodeInvalid = -30593,
    userCanceledErr = -128,
};

enum {
    kDocumentWindowClass = 6, kFloatingWindowClass = 5, kUtilityWindowClass = 8, kSheetWindowClass = 11,
    kDrawerWindowClass = 20, kAllWindowClasses = 0xFFFFFFFFu,
    inDesk = 0, inMenuBar = 1, inContent = 3, inDrag = 4, inGrow = 5, inGoAway = 6, inZoomIn = 7, inZoomOut = 8,
    inCollapseBox = 11, inProxyIcon = 12, inToolbarButton = 13, inStructure = 15,
};

typedef NSRect HIRect;
typedef NSSize HISize;
typedef NSPoint HIPoint;

Handle carbon_GetResource(OSType type, int16_t identifier) __asm__("_GetResource");
void carbon_ScrollRect(const Rect *rect, int16_t dh, int16_t dv, RgnHandle update) __asm__("_ScrollRect");
void carbon_CopyPixPat(PixPatHandle source, PixPatHandle destination) __asm__("_CopyPixPat");
OSStatus carbon_CreateNewMenu(int16_t identifier, uint32_t attributes, MenuRef *out) __asm__("_CreateNewMenu");
OSStatus carbon_AppendMenuItemTextWithCFString(MenuRef menu, id text, uint32_t attributes, uint32_t command, uint16_t *item)
    __asm__("_AppendMenuItemTextWithCFString");
OSStatus carbon_SetMenuTitleWithCFString(MenuRef menu, id title) __asm__("_SetMenuTitleWithCFString");

struct carbon_window_property {
    struct carbon_window_property *next;
    OSType creator, tag;
    uint32_t attributes;
    size_t size;
    uint8_t data[];
};

void carbon_GetGlobalMouse(Point *point) __asm__("_GetGlobalMouse");
uint32_t carbon_GetCurrentKeyModifiers(void) __asm__("_GetCurrentKeyModifiers");

static void window_forget(WindowRef window) {
    for (struct carbon_window_property *property = window->properties, *next; property; property = next) {
        next = property->next;
        free(property);
    }
    window->properties = NULL;
    if (window->alternateTitle) SEND(window->alternateTitle, "release");
    if (window->colorSpace) SEND(window->colorSpace, "release");
    if (window->dockPort) carbon_port_free(window->dockPort);
    for (carbon_window *other = windows; other; other = other->next) {
        if (other->sheetParent == window) other->sheetParent = NULL;
        if (other->drawerParent == window) other->drawerParent = NULL;
        if (other->unavailable == window) other->unavailable = NULL;
    }
    for (carbon_window_group *group = groups; group; group = group->next)
        if (group->owner == window) group->owner = NULL;
}

static bool point_in(Point point, const Rect *rect) {
    return point.h >= rect->left && point.h < rect->right && point.v >= rect->top && point.v < rect->bottom;
}

static int16_t clamp16(long value) { return (int16_t)(value < -32768 ? -32768 : value > 32767 ? 32767 : value); }

static Rect rect_from(HIRect rect) {
    return (Rect){clamp16(lround(rect.origin.y)), clamp16(lround(rect.origin.x)),
                  clamp16(lround(rect.origin.y + rect.size.height)), clamp16(lround(rect.origin.x + rect.size.width))};
}

static HIRect hirect_from(Rect rect) {
    return (HIRect){{rect.left, rect.top}, {rect.right - rect.left, rect.bottom - rect.top}};
}

/// Where windows may be put: the main screen, less the menu bar.
static Rect available_bounds(void) {
    Rect bounds = (*carbon_main_device())->gdRect;
    if (ui_menu_bar_visible()) bounds.top += 22;
    return bounds;
}

static int16_t title_height(WindowRef window) { return titled(window->windowClass, window->attributes) ? 22 : 0; }

/// The style AppKit's window has for a class and attributes.
static void restyle(WindowRef window) {
    unsigned long style = 0;
    if (titled(window->windowClass, window->attributes)) {
        style = 1;
        if (window->attributes & 1) style |= 2;
        if (window->attributes & 8) style |= 4;
        if (window->attributes & 16) style |= 8;
    }
    ((void (*)(id, SEL, unsigned long))objc_send)(window->nswindow, SELECTOR("setStyleMask:"), style);
    place(window, &window->bounds);
    carbon_window_views_update(window);
}

// MARK: Reference counts

OSStatus carbon_RetainWindow(WindowRef window) CARBON_SYMBOL(RetainWindow);
OSStatus carbon_RetainWindow(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->retains++;
    return noErr;
}

OSStatus carbon_CloneWindow(WindowRef window) CARBON_SYMBOL(CloneWindow);
OSStatus carbon_CloneWindow(WindowRef window) { return carbon_RetainWindow(window); }

OSStatus carbon_ReleaseWindow(WindowRef window) CARBON_SYMBOL(ReleaseWindow);
OSStatus carbon_ReleaseWindow(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (--window->retains <= 0) carbon_DisposeWindow(window);
    return noErr;
}

unsigned long carbon_GetWindowRetainCount(WindowRef window) CARBON_SYMBOL(GetWindowRetainCount);
unsigned long carbon_GetWindowRetainCount(WindowRef window) {
    return (window = carbon_window_from(window)) ? (unsigned long)window->retains : 0;
}

OSStatus carbon_GetWindowOwnerCount(WindowRef window, unsigned long *count) CARBON_SYMBOL(GetWindowOwnerCount);
OSStatus carbon_GetWindowOwnerCount(WindowRef window, unsigned long *count) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!count) return paramErr;
    *count = (unsigned long)window->retains;
    return noErr;
}

// MARK: Properties

static struct carbon_window_property **property_link(WindowRef window, OSType creator, OSType tag) {
    struct carbon_window_property **link = &window->properties;
    while (*link && ((*link)->creator != creator || (*link)->tag != tag)) link = &(*link)->next;
    return link;
}

OSStatus carbon_SetWindowProperty(WindowRef window, OSType creator, OSType tag, uint32_t size, const void *buffer)
    CARBON_SYMBOL(SetWindowProperty);
OSStatus carbon_SetWindowProperty(WindowRef window, OSType creator, OSType tag, uint32_t size, const void *buffer) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!buffer && size) return paramErr;
    // Apple's own: a creator of 'macs' is not a program's to set.
    if (creator == 0x6d616373) return errInvalidWindowProperty;
    struct carbon_window_property **link = property_link(window, creator, tag);
    uint32_t attributes = *link ? (*link)->attributes : 0;
    struct carbon_window_property *property = malloc(sizeof *property + size);
    if (!property) return memFullErr;
    property->next = *link ? (*link)->next : NULL;
    property->creator = creator;
    property->tag = tag;
    property->attributes = attributes;
    property->size = size;
    if (size) memcpy(property->data, buffer, size);
    free(*link);
    *link = property;
    return noErr;
}

OSStatus carbon_GetWindowProperty(WindowRef window, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer)
    CARBON_SYMBOL(GetWindowProperty);
OSStatus carbon_GetWindowProperty(WindowRef window, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    struct carbon_window_property *property = *property_link(window, creator, tag);
    if (!property) return errWindowPropertyNotFound;
    if (actual) *actual = (uint32_t)property->size;
    if (buffer) memcpy(buffer, property->data, size < property->size ? size : property->size);
    return noErr;
}

OSStatus carbon_GetWindowPropertySize(WindowRef window, OSType creator, OSType tag, uint32_t *size) CARBON_SYMBOL(GetWindowPropertySize);
OSStatus carbon_GetWindowPropertySize(WindowRef window, OSType creator, OSType tag, uint32_t *size) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    struct carbon_window_property *property = *property_link(window, creator, tag);
    if (!property) return errWindowPropertyNotFound;
    if (size) *size = (uint32_t)property->size;
    return noErr;
}

OSStatus carbon_RemoveWindowProperty(WindowRef window, OSType creator, OSType tag) CARBON_SYMBOL(RemoveWindowProperty);
OSStatus carbon_RemoveWindowProperty(WindowRef window, OSType creator, OSType tag) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    struct carbon_window_property **link = property_link(window, creator, tag), *property = *link;
    if (!property) return errWindowPropertyNotFound;
    *link = property->next;
    free(property);
    return noErr;
}

OSStatus carbon_GetWindowPropertyAttributes(WindowRef window, OSType creator, OSType tag, uint32_t *attributes)
    CARBON_SYMBOL(GetWindowPropertyAttributes);
OSStatus carbon_GetWindowPropertyAttributes(WindowRef window, OSType creator, OSType tag, uint32_t *attributes) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    struct carbon_window_property *property = *property_link(window, creator, tag);
    if (!property) return errWindowPropertyNotFound;
    if (attributes) *attributes = property->attributes;
    return noErr;
}

OSStatus carbon_ChangeWindowPropertyAttributes(WindowRef window, OSType creator, OSType tag, uint32_t set, uint32_t clear)
    CARBON_SYMBOL(ChangeWindowPropertyAttributes);
OSStatus carbon_ChangeWindowPropertyAttributes(WindowRef window, OSType creator, OSType tag, uint32_t set, uint32_t clear) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    struct carbon_window_property *property = *property_link(window, creator, tag);
    if (!property) return errWindowPropertyNotFound;
    property->attributes = (property->attributes | set) & ~clear;
    return noErr;
}

// MARK: Classes, attributes and features

Boolean carbon_IsValidWindowClass(uint32_t windowClass) CARBON_SYMBOL(IsValidWindowClass);
Boolean carbon_IsValidWindowClass(uint32_t windowClass) {
    // Alerts to the overlay class; 15 and 16 were never given out.
    return (windowClass >= 1 && windowClass <= 14) || (windowClass >= 17 && windowClass <= 20) || windowClass == 12;
}

/// The attributes a class's windows may have: the title bar's widgets for
/// the classes with one, and the ones any window may have.
uint32_t carbon_GetAvailableWindowAttributes(uint32_t windowClass) CARBON_SYMBOL(GetAvailableWindowAttributes);
uint32_t carbon_GetAvailableWindowAttributes(uint32_t windowClass) {
    if (!carbon_IsValidWindowClass(windowClass)) return 0;
    uint32_t common = (1u << 9) | (1u << 16) | (1u << 17) | (1u << 18) | (1u << 19) | (1u << 23) | (1u << 24) |
                      (1u << 25) | (1u << 26) | (1u << 27) | (1u << 28) | (1u << 29) | (1u << 30) | (1u << 31);
    switch (windowClass) {
    case kDocumentWindowClass: return common | 0x1F | (1u << 6) | (1u << 7) | (1u << 8) | (1u << 10) | (1u << 13) | (1u << 20) | (1u << 21);
    case kFloatingWindowClass: case kUtilityWindowClass: return common | 0x1F | (1u << 5) | (1u << 6) | (1u << 8);
    case 2: case 4: return common | (1u << 4);   // movable alert and modal: resizable
    case kSheetWindowClass: case kDrawerWindowClass: return common | (1u << 4);
    default: return common;
    }
}

Boolean carbon_HIWindowIsAttributeAvailable(uint32_t windowClass, int attribute) CARBON_SYMBOL(HIWindowIsAttributeAvailable);
Boolean carbon_HIWindowIsAttributeAvailable(uint32_t windowClass, int attribute) {
    if (attribute < 1 || attribute > 64) return 0;
    if (attribute > 32) return carbon_IsValidWindowClass(windowClass);
    return (carbon_GetAvailableWindowAttributes(windowClass) >> (attribute - 1)) & 1;
}

OSStatus carbon_ChangeWindowAttributes(WindowRef window, uint32_t set, uint32_t clear) CARBON_SYMBOL(ChangeWindowAttributes);
OSStatus carbon_ChangeWindowAttributes(WindowRef window, uint32_t set, uint32_t clear) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    uint32_t before = window->attributes;
    window->attributes = (before | set) & ~clear;
    if ((before ^ window->attributes) & ((1u << 9) | 0x1F)) restyle(window);
    return noErr;
}

/// The attributes by number: 1 is the close box's bit, and so on up.
OSStatus carbon_HIWindowChangeAttributes(WindowRef window, const int *set, const int *clear) CARBON_SYMBOL(HIWindowChangeAttributes);
OSStatus carbon_HIWindowChangeAttributes(WindowRef window, const int *set, const int *clear) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    uint32_t setLow = 0, clearLow = 0;
    for (; set && *set; set++) {
        if (*set < 1 || *set > 64) return paramErr;
        if (*set <= 32) setLow |= 1u << (*set - 1); else window->attributesHigh |= 1u << (*set - 33);
    }
    for (; clear && *clear; clear++) {
        if (*clear < 1 || *clear > 64) return paramErr;
        if (*clear <= 32) clearLow |= 1u << (*clear - 1); else window->attributesHigh &= ~(1u << (*clear - 33));
    }
    return carbon_ChangeWindowAttributes(window, setLow, clearLow);
}

Boolean carbon_HIWindowTestAttribute(WindowRef window, int attribute) CARBON_SYMBOL(HIWindowTestAttribute);
Boolean carbon_HIWindowTestAttribute(WindowRef window, int attribute) {
    if (!(window = carbon_window_from(window)) || attribute < 1 || attribute > 64) return 0;
    return attribute <= 32 ? (window->attributes >> (attribute - 1)) & 1 : (window->attributesHigh >> (attribute - 33)) & 1;
}

OSStatus carbon_SetWindowClass(WindowRef window, uint32_t windowClass) CARBON_SYMBOL(SetWindowClass);
OSStatus carbon_SetWindowClass(WindowRef window, uint32_t windowClass) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!carbon_IsValidWindowClass(windowClass)) return errUnrecognizedWindowClass;
    window->windowClass = windowClass;
    restyle(window);
    return noErr;
}

OSStatus carbon_HIWindowChangeClass(WindowRef window, uint32_t windowClass) CARBON_SYMBOL(HIWindowChangeClass);
OSStatus carbon_HIWindowChangeClass(WindowRef window, uint32_t windowClass) { return carbon_SetWindowClass(window, windowClass); }

static uint32_t features(WindowRef window) {
    uint32_t result = (1u << 4) | (1u << 7) | (1u << 10) | (1u << 11) | (1u << 12) | (1u << 13) | (1u << 14) |
                      (1u << 15) | (1u << 16) | (1u << 17) | (1u << 18) | (1u << 19);
    if (window->attributes & 16) result |= 1u << 0;                       // kWindowCanGrow
    if (window->attributes & 6) result |= 1u << 1;                        // kWindowCanZoom
    if (window->attributes & 8) result |= 1u << 2;                        // kWindowCanCollapse
    if (window->windowClass >= 1 && window->windowClass <= 4) result |= 1u << 3;   // kWindowIsModal
    if (window->windowClass == 1 || window->windowClass == 2) result |= 1u << 5;   // kWindowIsAlert
    if (title_height(window)) result |= 1u << 6;                          // kWindowHasTitleBar
    result |= (uint32_t)window->featuresSet;
    result &= ~(uint32_t)window->featuresCleared;
    return result;
}

OSStatus carbon_GetWindowFeatures(WindowRef window, uint32_t *out) CARBON_SYMBOL(GetWindowFeatures);
OSStatus carbon_GetWindowFeatures(WindowRef window, uint32_t *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!out) return paramErr;
    *out = features(window);
    return noErr;
}

OSStatus carbon_HIWindowChangeFeatures(WindowRef window, uint64_t set, uint64_t clear) CARBON_SYMBOL(HIWindowChangeFeatures);
OSStatus carbon_HIWindowChangeFeatures(WindowRef window, uint64_t set, uint64_t clear) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->featuresSet = (window->featuresSet | set) & ~clear;
    window->featuresCleared = (window->featuresCleared | clear) & ~set;
    return noErr;
}

int16_t carbon_GetWVariant(WindowRef window) CARBON_SYMBOL(GetWVariant);
int16_t carbon_GetWVariant(WindowRef window) { return (window = carbon_window_from(window)) ? window->variant : 0; }

OSStatus carbon_GetWindowWidgetHilite(WindowRef window, uint16_t *hilite) CARBON_SYMBOL(GetWindowWidgetHilite);
OSStatus carbon_GetWindowWidgetHilite(WindowRef window, uint16_t *hilite) {
    if (!carbon_window_from(window)) return errInvalidWindowRef;
    if (!hilite) return paramErr;
    *hilite = 0;   // no widget is pressed outside a tracking call
    return noErr;
}

OSStatus carbon_HIWindowChangeAvailability(WindowRef window, uint32_t set, uint32_t clear) CARBON_SYMBOL(HIWindowChangeAvailability);
OSStatus carbon_HIWindowChangeAvailability(WindowRef window, uint32_t set, uint32_t clear) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->availability = (window->availability | set) & ~clear;
    return noErr;
}

OSStatus carbon_HIWindowGetAvailability(WindowRef window, uint32_t *out) CARBON_SYMBOL(HIWindowGetAvailability);
OSStatus carbon_HIWindowGetAvailability(WindowRef window, uint32_t *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!out) return paramErr;
    *out = window->availability;
    return noErr;
}

// MARK: Titles

/// A string as a Pascal string of at most 255 of its UTF-8 bytes.
static void pascal_from(id string, unsigned char *out) {
    const char *utf8 = string ? ((const char *(*)(id, SEL))objc_send)(string, SELECTOR("UTF8String")) : NULL;
    size_t length = utf8 ? strlen(utf8) : 0;
    if (length > 255) length = 255;
    out[0] = (unsigned char)length;
    if (length) memcpy(out + 1, utf8, length);
}

void carbon_GetWTitle(WindowRef window, unsigned char *title) CARBON_SYMBOL(GetWTitle);
void carbon_GetWTitle(WindowRef window, unsigned char *title) {
    if (!title) return;
    title[0] = 0;
    if ((window = carbon_window_from(window))) pascal_from(SEND(window->nswindow, "title"), title);
}

OSStatus carbon_CopyWindowTitleAsCFString(WindowRef window, id *out) CARBON_SYMBOL(CopyWindowTitleAsCFString);
OSStatus carbon_CopyWindowTitleAsCFString(WindowRef window, id *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!out) return paramErr;
    *out = SEND(SEND(window->nswindow, "title"), "copy");
    return noErr;
}

OSStatus carbon_SetWindowAlternateTitle(WindowRef window, id title) CARBON_SYMBOL(SetWindowAlternateTitle);
OSStatus carbon_SetWindowAlternateTitle(WindowRef window, id title) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    id copy = title ? SEND(title, "copy") : NULL;
    if (window->alternateTitle) SEND(window->alternateTitle, "release");
    window->alternateTitle = copy;
    // The Window menu and the Dock show the alternate title.
    ((void (*)(id, SEL, id))objc_send)(window->nswindow, SELECTOR("setMiniwindowTitle:"),
                                       copy ? copy : SEND(window->nswindow, "title"));
    return noErr;
}

OSStatus carbon_CopyWindowAlternateTitle(WindowRef window, id *out) CARBON_SYMBOL(CopyWindowAlternateTitle);
OSStatus carbon_CopyWindowAlternateTitle(WindowRef window, id *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!out) return paramErr;
    *out = window->alternateTitle ? SEND(window->alternateTitle, "copy") : NULL;
    return noErr;
}

// MARK: The list

WindowRef carbon_GetPreviousWindow(WindowRef window) CARBON_SYMBOL(GetPreviousWindow);
WindowRef carbon_GetPreviousWindow(WindowRef window) {
    for (carbon_window *other = windows; other; other = other->next)
        if (other->next == window) return other;
    return NULL;
}

static bool of_class(WindowRef window, uint32_t windowClass, Boolean mustBeVisible) {
    return (windowClass == kAllWindowClasses || window->windowClass == windowClass) && (!mustBeVisible || window->visible);
}

WindowRef carbon_GetFrontWindowOfClass(uint32_t windowClass, Boolean mustBeVisible) CARBON_SYMBOL(GetFrontWindowOfClass);
WindowRef carbon_GetFrontWindowOfClass(uint32_t windowClass, Boolean mustBeVisible) {
    WindowRef front = carbon_front_window();
    if (front && of_class(front, windowClass, mustBeVisible)) return front;
    for (carbon_window *window = windows; window; window = window->next)
        if (of_class(window, windowClass, mustBeVisible)) return window;
    return NULL;
}

WindowRef carbon_GetNextWindowOfClass(WindowRef window, uint32_t windowClass, Boolean mustBeVisible) CARBON_SYMBOL(GetNextWindowOfClass);
WindowRef carbon_GetNextWindowOfClass(WindowRef window, uint32_t windowClass, Boolean mustBeVisible) {
    if (!(window = carbon_window_from(window))) return NULL;
    for (window = window->next; window; window = window->next)
        if (of_class(window, windowClass, mustBeVisible)) return window;
    return NULL;
}

/// The part of a window a point is in: the title bar's widgets where AppKit
/// draws them, the grow corner of a window that can be resized.
static int16_t part_at(WindowRef window, Point point) {
    Rect content = window->bounds, structure = region_bounds(window, kWindowStructureRgn);
    if (!point_in(point, &structure)) return inDesk;
    if (point_in(point, &content)) {
        if ((window->attributes & 16) && point.h >= content.right - 15 && point.v >= content.bottom - 15) return inGrow;
        return inContent;
    }
    int16_t offset = (int16_t)(point.h - structure.left);
    if ((window->attributes & 1) && offset >= 7 && offset < 21) return inGoAway;
    if ((window->attributes & 8) && offset >= 27 && offset < 41) return inCollapseBox;
    if ((window->attributes & 6) && offset >= 47 && offset < 61) return inZoomOut;
    if ((window->attributes & (1u << 6)) && point.h >= structure.right - 26) return inToolbarButton;
    return inDrag;
}

OSStatus carbon_FindWindowOfClass(const Point *where, uint32_t windowClass, WindowRef *out, int16_t *part) CARBON_SYMBOL(FindWindowOfClass);
OSStatus carbon_FindWindowOfClass(const Point *where, uint32_t windowClass, WindowRef *out, int16_t *part) {
    if (!where) return paramErr;
    if (out) *out = NULL;
    if (part) *part = inDesk;
    for (carbon_window *window = windows; window; window = window->next) {
        if (!of_class(window, windowClass, 1)) continue;
        int16_t found = part_at(window, *where);
        if (found == inDesk) continue;
        if (out) *out = window;
        if (part) *part = found;
        return noErr;
    }
    return errWindowNotFound;
}

OSStatus carbon_HIWindowFindAtLocation(const HIPoint *location, uint32_t space, WindowRef start, uint32_t options,
                                       WindowRef *out, int16_t *part, HIPoint *windowLocation) CARBON_SYMBOL(HIWindowFindAtLocation);
OSStatus carbon_HIWindowFindAtLocation(const HIPoint *location, uint32_t space, WindowRef start, uint32_t options,
                                       WindowRef *out, int16_t *part, HIPoint *windowLocation) {
    (void)space; (void)options;
    if (!location) return paramErr;
    if (out) *out = NULL;
    if (part) *part = inDesk;
    Point where = {clamp16(lround(location->y)), clamp16(lround(location->x))};
    for (carbon_window *window = (start = carbon_window_from(start)) ? start : windows; window; window = window->next) {
        if (!window->visible) continue;
        int16_t found = part_at(window, where);
        if (found == inDesk) continue;
        if (out) *out = window;
        if (part) *part = found;
        if (windowLocation) {
            Rect structure = region_bounds(window, kWindowStructureRgn);
            *windowLocation = (HIPoint){location->x - structure.left, location->y - structure.top};
        }
        return noErr;
    }
    return noErr;   // no window there is not an error: the window is NULL
}

void carbon_SendBehind(WindowRef window, WindowRef behind) CARBON_SYMBOL(SendBehind);
void carbon_SendBehind(WindowRef window, WindowRef behind) {
    if (!(window = carbon_window_from(window))) return;
    for (carbon_window **link = &windows; *link; link = &(*link)->next)
        if (*link == window) { *link = window->next; break; }
    if ((behind = carbon_window_from(behind)) && behind != window) {
        window->next = behind->next;
        behind->next = window;
        long number = ((long (*)(id, SEL))objc_send)(behind->nswindow, SELECTOR("windowNumber"));
        ((void (*)(id, SEL, long, long))objc_send)(window->nswindow, SELECTOR("orderWindow:relativeTo:"), -1, number);
    } else {
        carbon_window **link = &windows;
        while (*link) link = &(*link)->next;
        window->next = NULL;
        *link = window;
        if (window->visible) SEND1(window->nswindow, "orderBack:", NULL);
    }
}

// MARK: Hiliting and focus

static WindowRef user_focus;

void carbon_HiliteWindow(WindowRef window, Boolean hilite) CARBON_SYMBOL(HiliteWindow);
void carbon_HiliteWindow(WindowRef window, Boolean hilite) {
    if ((window = carbon_window_from(window))) window->hilite = hilite ? 1 : 0;
}

Boolean carbon_IsWindowHilited(WindowRef window) CARBON_SYMBOL(IsWindowHilited);
Boolean carbon_IsWindowHilited(WindowRef window) {
    if (!(window = carbon_window_from(window))) return 0;
    return window->hilite >= 0 ? window->hilite : window->visible && window == carbon_front_window();
}

Boolean carbon_IsWindowActive(WindowRef window) CARBON_SYMBOL(IsWindowActive);
Boolean carbon_IsWindowActive(WindowRef window) {
    if (!(window = carbon_window_from(window)) || !window->visible) return 0;
    // A palette is active with the application; another window, in front.
    if (window->activationScope == 1) return 1;
    return window == carbon_front_window();
}

OSStatus carbon_HiliteWindowFrameForDrag(WindowRef window, Boolean hilited) CARBON_SYMBOL(HiliteWindowFrameForDrag);
OSStatus carbon_HiliteWindowFrameForDrag(WindowRef window, Boolean hilited) {
    (void)hilited;   // the frame is AppKit's, which has no drag hilite
    return carbon_window_from(window) ? noErr : errInvalidWindowRef;
}

OSStatus carbon_SetUserFocusWindow(WindowRef window) CARBON_SYMBOL(SetUserFocusWindow);
OSStatus carbon_SetUserFocusWindow(WindowRef window) {
    // kUserFocusAuto: the focus follows the active window again.
    if (window == (WindowRef)-1) { user_focus = NULL; return noErr; }
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    user_focus = window;
    if (window->visible) SEND(window->nswindow, "makeKeyWindow");
    return noErr;
}

WindowRef carbon_GetUserFocusWindow(void) CARBON_SYMBOL(GetUserFocusWindow);
WindowRef carbon_GetUserFocusWindow(void) {
    WindowRef focus = carbon_window_from(user_focus);
    return focus ? focus : carbon_front_window();
}

Boolean carbon_HIWindowShowsFocus(WindowRef window) CARBON_SYMBOL(HIWindowShowsFocus);
Boolean carbon_HIWindowShowsFocus(WindowRef window) {
    return (window = carbon_window_from(window)) && window->visible && window == carbon_GetUserFocusWindow();
}

OSStatus carbon_SetWindowActivationScope(WindowRef window, uint32_t scope) CARBON_SYMBOL(SetWindowActivationScope);
OSStatus carbon_SetWindowActivationScope(WindowRef window, uint32_t scope) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (scope > 2) return paramErr;
    window->activationScope = scope;
    return noErr;
}

OSStatus carbon_GetWindowActivationScope(WindowRef window, uint32_t *scope) CARBON_SYMBOL(GetWindowActivationScope);
OSStatus carbon_GetWindowActivationScope(WindowRef window, uint32_t *scope) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!scope) return paramErr;
    *scope = window->activationScope;
    return noErr;
}

OSStatus carbon_SetWindowModality(WindowRef window, uint32_t modality, WindowRef unavailable) CARBON_SYMBOL(SetWindowModality);
OSStatus carbon_SetWindowModality(WindowRef window, uint32_t modality, WindowRef unavailable) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (modality > 3) return paramErr;
    window->modality = modality;
    window->unavailable = modality == 3 ? carbon_window_from(unavailable) : NULL;   // kWindowModalityWindowModal
    return noErr;
}

OSStatus carbon_GetWindowModality(WindowRef window, uint32_t *modality, WindowRef *unavailable) CARBON_SYMBOL(GetWindowModality);
OSStatus carbon_GetWindowModality(WindowRef window, uint32_t *modality, WindowRef *unavailable) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (modality) *modality = window->modality;
    if (unavailable) *unavailable = window->unavailable;
    return noErr;
}

Boolean carbon_HIWindowIsDocumentModalTarget(WindowRef window, WindowRef *owner) CARBON_SYMBOL(HIWindowIsDocumentModalTarget);
Boolean carbon_HIWindowIsDocumentModalTarget(WindowRef window, WindowRef *owner) {
    if (owner) *owner = NULL;
    if (!(window = carbon_window_from(window))) return 0;
    for (carbon_window *other = windows; other; other = other->next)
        if (other->visible && (other->sheetParent == window || (other->modality == 3 && other->unavailable == window))) {
            if (owner) *owner = other;
            return 1;
        }
    return 0;
}

OSStatus carbon_SetWindowDefaultButton(WindowRef window, ControlRef control) CARBON_SYMBOL(SetWindowDefaultButton);
OSStatus carbon_SetWindowDefaultButton(WindowRef window, ControlRef control) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->defaultButton = control;
    return noErr;
}

OSStatus carbon_GetWindowDefaultButton(WindowRef window, ControlRef *control) CARBON_SYMBOL(GetWindowDefaultButton);
OSStatus carbon_GetWindowDefaultButton(WindowRef window, ControlRef *control) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!control) return paramErr;
    *control = window->defaultButton;
    return noErr;
}

OSStatus carbon_SetWindowCancelButton(WindowRef window, ControlRef control) CARBON_SYMBOL(SetWindowCancelButton);
OSStatus carbon_SetWindowCancelButton(WindowRef window, ControlRef control) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->cancelButton = control;
    return noErr;
}

OSStatus carbon_GetWindowCancelButton(WindowRef window, ControlRef *control) CARBON_SYMBOL(GetWindowCancelButton);
OSStatus carbon_GetWindowCancelButton(WindowRef window, ControlRef *control) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!control) return paramErr;
    *control = window->cancelButton;
    return noErr;
}

// MARK: Floating windows

static bool floating_hidden;

static bool floats(WindowRef window) { return window->windowClass == kFloatingWindowClass || window->windowClass == kUtilityWindowClass; }

OSStatus carbon_HideFloatingWindows(void) CARBON_SYMBOL(HideFloatingWindows);
OSStatus carbon_HideFloatingWindows(void) {
    if (floating_hidden) return noErr;
    floating_hidden = true;
    for (carbon_window *window = windows; window; window = window->next)
        if (floats(window) && window->visible) {
            window->wasVisible = true;
            carbon_HideWindow(window);
        }
    return noErr;
}

OSStatus carbon_ShowFloatingWindows(void) CARBON_SYMBOL(ShowFloatingWindows);
OSStatus carbon_ShowFloatingWindows(void) {
    if (!floating_hidden) return noErr;
    floating_hidden = false;
    for (carbon_window *window = windows; window; window = window->next)
        if (floats(window) && window->wasVisible) {
            window->wasVisible = false;
            window->visible = true;
            carbon_window_views_update(window);
            SEND1(window->nswindow, "orderFront:", NULL);
        }
    return noErr;
}

Boolean carbon_AreFloatingWindowsVisible(void) CARBON_SYMBOL(AreFloatingWindowsVisible);
Boolean carbon_AreFloatingWindowsVisible(void) { return !floating_hidden; }

Boolean carbon_IsWindowLatentVisible(WindowRef window, uint32_t *latent) CARBON_SYMBOL(IsWindowLatentVisible);
Boolean carbon_IsWindowLatentVisible(WindowRef window, uint32_t *latent) {
    if (latent) *latent = 0;
    if (!(window = carbon_window_from(window))) return 0;
    if (window->visible) return 1;
    // Hidden only because the palettes are: kWindowLatentVisibleFloater.
    if (floating_hidden && window->wasVisible) {
        if (latent) *latent = 1u << 0;
        return 1;
    }
    return 0;
}

// MARK: Sizes and states

OSStatus carbon_SetWindowResizeLimits(WindowRef window, const HISize *minimum, const HISize *maximum) CARBON_SYMBOL(SetWindowResizeLimits);
OSStatus carbon_SetWindowResizeLimits(WindowRef window, const HISize *minimum, const HISize *maximum) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (minimum) {
        window->minimumSize = *minimum;
        ((void (*)(id, SEL, NSSize))objc_send)(window->nswindow, SELECTOR("setContentMinSize:"), *minimum);
    }
    if (maximum) {
        window->maximumSize = *maximum;
        ((void (*)(id, SEL, NSSize))objc_send)(window->nswindow, SELECTOR("setContentMaxSize:"), *maximum);
    }
    return noErr;
}

OSStatus carbon_GetWindowResizeLimits(WindowRef window, HISize *minimum, HISize *maximum) CARBON_SYMBOL(GetWindowResizeLimits);
OSStatus carbon_GetWindowResizeLimits(WindowRef window, HISize *minimum, HISize *maximum) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (minimum) *minimum = window->minimumSize;
    if (maximum) *maximum = window->maximumSize;
    return noErr;
}

void carbon_SetWindowStandardState(WindowRef window, const Rect *rect) CARBON_SYMBOL(SetWindowStandardState);
void carbon_SetWindowStandardState(WindowRef window, const Rect *rect) {
    if ((window = carbon_window_from(window)) && rect) window->standardState = *rect;
}

Rect *carbon_GetWindowStandardState(WindowRef window, Rect *rect) CARBON_SYMBOL(GetWindowStandardState);
Rect *carbon_GetWindowStandardState(WindowRef window, Rect *rect) {
    if (rect) *rect = (window = carbon_window_from(window)) ? window->standardState : (Rect){0, 0, 0, 0};
    return rect;
}

void carbon_SetWindowUserState(WindowRef window, const Rect *rect) CARBON_SYMBOL(SetWindowUserState);
void carbon_SetWindowUserState(WindowRef window, const Rect *rect) {
    if ((window = carbon_window_from(window)) && rect) window->userState = *rect;
}

Rect *carbon_GetWindowUserState(WindowRef window, Rect *rect) CARBON_SYMBOL(GetWindowUserState);
Rect *carbon_GetWindowUserState(WindowRef window, Rect *rect) {
    if (rect) *rect = (window = carbon_window_from(window)) ? window->userState : (Rect){0, 0, 0, 0};
    return rect;
}

OSStatus carbon_SetWindowIdealUserState(WindowRef window, const Rect *rect) CARBON_SYMBOL(SetWindowIdealUserState);
OSStatus carbon_SetWindowIdealUserState(WindowRef window, const Rect *rect) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!rect) return paramErr;
    window->idealUserState = *rect;
    window->hasIdealUserState = true;
    return noErr;
}

OSStatus carbon_GetWindowIdealUserState(WindowRef window, Rect *rect) CARBON_SYMBOL(GetWindowIdealUserState);
OSStatus carbon_GetWindowIdealUserState(WindowRef window, Rect *rect) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!rect) return paramErr;
    // Until one is set, it is where the window is.
    *rect = window->hasIdealUserState ? window->idealUserState : window->bounds;
    return noErr;
}

OSStatus carbon_HIWindowSetIdealUserState(WindowRef window, uint32_t space, const HIRect *rect) CARBON_SYMBOL(HIWindowSetIdealUserState);
OSStatus carbon_HIWindowSetIdealUserState(WindowRef window, uint32_t space, const HIRect *rect) {
    (void)space;
    if (!rect) return paramErr;
    Rect bounds = rect_from(*rect);
    return carbon_SetWindowIdealUserState(window, &bounds);
}

OSStatus carbon_HIWindowGetIdealUserState(WindowRef window, uint32_t space, HIRect *rect) CARBON_SYMBOL(HIWindowGetIdealUserState);
OSStatus carbon_HIWindowGetIdealUserState(WindowRef window, uint32_t space, HIRect *rect) {
    (void)space;
    Rect bounds;
    OSStatus status = carbon_GetWindowIdealUserState(window, &bounds);
    if (status == noErr && rect) *rect = hirect_from(bounds);
    return status;
}

/// The standard state for an ideal content size: that size where the window
/// is, pulled onto the screen and no larger than it; the whole of the
/// screen for no ideal size.
static Rect ideal_standard(WindowRef window, const Point *ideal) {
    Rect screen = available_bounds();
    int16_t title = title_height(window);
    screen.top += title;
    long width = screen.right - screen.left, height = screen.bottom - screen.top;
    if (ideal && ideal->h > 0 && ideal->h < width) width = ideal->h;
    if (ideal && ideal->v > 0 && ideal->v < height) height = ideal->v;
    long left = window->bounds.left, top = window->bounds.top;
    if (left + width > screen.right) left = screen.right - width;
    if (top + height > screen.bottom) top = screen.bottom - height;
    if (left < screen.left) left = screen.left;
    if (top < screen.top) top = screen.top;
    return (Rect){(int16_t)top, (int16_t)left, (int16_t)(top + height), (int16_t)(left + width)};
}

static bool same_rect(Rect a, Rect b, int slop) {
    return abs(a.top - b.top) <= slop && abs(a.left - b.left) <= slop && abs(a.bottom - b.bottom) <= slop && abs(a.right - b.right) <= slop;
}

Boolean carbon_IsWindowInStandardState(WindowRef window, const Point *ideal, Rect *standard) CARBON_SYMBOL(IsWindowInStandardState);
Boolean carbon_IsWindowInStandardState(WindowRef window, const Point *ideal, Rect *standard) {
    if (!(window = carbon_window_from(window))) return 0;
    Rect state = ideal_standard(window, ideal);
    if (standard) *standard = state;
    return same_rect(window->bounds, state, 7);
}

Boolean carbon_HIWindowIsInStandardState(WindowRef window, const HISize *ideal, uint32_t space, HIRect *standard)
    CARBON_SYMBOL(HIWindowIsInStandardState);
Boolean carbon_HIWindowIsInStandardState(WindowRef window, const HISize *ideal, uint32_t space, HIRect *standard) {
    (void)space;
    Point size = ideal ? (Point){clamp16(lround(ideal->height)), clamp16(lround(ideal->width))} : (Point){0, 0};
    Rect state;
    Boolean result = carbon_IsWindowInStandardState(window, ideal ? &size : NULL, &state);
    if (standard) *standard = hirect_from(state);
    return result;
}

void carbon_ZoomWindow(WindowRef window, int16_t part, Boolean front) CARBON_SYMBOL(ZoomWindow);
void carbon_ZoomWindow(WindowRef window, int16_t part, Boolean front) {
    if (!(window = carbon_window_from(window))) return;
    if (part == inZoomOut) window->userState = window->bounds;
    Rect target = part == inZoomOut ? window->standardState : window->userState;
    carbon_SetWindowBounds(window, kWindowContentRgn, &target);
    if (front) carbon_SelectWindow(window);
}

OSStatus carbon_ZoomWindowIdeal(WindowRef window, int16_t part, Point *ideal) CARBON_SYMBOL(ZoomWindowIdeal);
OSStatus carbon_ZoomWindowIdeal(WindowRef window, int16_t part, Point *ideal) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (part != inZoomIn && part != inZoomOut) return paramErr;
    if (part == inZoomOut) {
        // The user state is kept only for a window that isn't zoomed already.
        Rect standard = ideal_standard(window, ideal);
        if (!same_rect(window->bounds, standard, 7)) {
            window->idealUserState = window->bounds;
            window->hasIdealUserState = true;
        }
        window->standardState = standard;
        return carbon_SetWindowBounds(window, kWindowContentRgn, &standard);
    }
    Rect user = window->hasIdealUserState ? window->idealUserState : window->userState;
    return carbon_SetWindowBounds(window, kWindowContentRgn, &user);
}

OSStatus carbon_MoveWindowStructure(WindowRef window, int16_t h, int16_t v) CARBON_SYMBOL(MoveWindowStructure);
OSStatus carbon_MoveWindowStructure(WindowRef window, int16_t h, int16_t v) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    carbon_MoveWindow(window, h, (int16_t)(v + title_height(window)), 0);
    return noErr;
}

OSStatus carbon_GetWindowStructureWidths(WindowRef window, Rect *widths) CARBON_SYMBOL(GetWindowStructureWidths);
OSStatus carbon_GetWindowStructureWidths(WindowRef window, Rect *widths) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!widths) return paramErr;
    *widths = (Rect){title_height(window), 0, 0, 0};
    return noErr;
}

CGrafPtr carbon_GetWindowStructurePort(WindowRef window) CARBON_SYMBOL(GetWindowStructurePort);
CGrafPtr carbon_GetWindowStructurePort(WindowRef window) {
    // The frame is AppKit's to draw: the only port a window has is its content's.
    return (window = carbon_window_from(window)) ? window->port : NULL;
}

OSStatus carbon_HIWindowGetBounds(WindowRef window, uint16_t region, uint32_t space, HIRect *bounds) CARBON_SYMBOL(HIWindowGetBounds);
OSStatus carbon_HIWindowGetBounds(WindowRef window, uint16_t region, uint32_t space, HIRect *bounds) {
    (void)space;
    Rect rect;
    OSStatus status = carbon_GetWindowBounds(window, region, &rect);
    if (status == noErr && bounds) *bounds = hirect_from(rect);
    return status;
}

OSStatus carbon_HIWindowSetBounds(WindowRef window, uint16_t region, uint32_t space, const HIRect *bounds) CARBON_SYMBOL(HIWindowSetBounds);
OSStatus carbon_HIWindowSetBounds(WindowRef window, uint16_t region, uint32_t space, const HIRect *bounds) {
    (void)space;
    if (!bounds) return paramErr;
    Rect rect = rect_from(*bounds);
    return carbon_SetWindowBounds(window, region, &rect);
}

// MARK: Screens

OSStatus carbon_GetAvailableWindowPositioningBounds(GDHandle device, Rect *bounds) CARBON_SYMBOL(GetAvailableWindowPositioningBounds);
OSStatus carbon_GetAvailableWindowPositioningBounds(GDHandle device, Rect *bounds) {
    if (!bounds) return paramErr;
    *bounds = !device || device == carbon_main_device() ? available_bounds() : (*device)->gdRect;
    return noErr;
}

OSStatus carbon_GetAvailableWindowPositioningRegion(GDHandle device, RgnHandle region) CARBON_SYMBOL(GetAvailableWindowPositioningRegion);
OSStatus carbon_GetAvailableWindowPositioningRegion(GDHandle device, RgnHandle region) {
    if (!region) return paramErr;
    Rect bounds;
    carbon_GetAvailableWindowPositioningBounds(device, &bounds);
    carbon_region_set(region, &bounds);
    return noErr;
}

OSStatus carbon_HIWindowGetAvailablePositioningBounds(uint32_t display, uint32_t space, HIRect *bounds)
    CARBON_SYMBOL(HIWindowGetAvailablePositioningBounds);
OSStatus carbon_HIWindowGetAvailablePositioningBounds(uint32_t display, uint32_t space, HIRect *bounds) {
    (void)display; (void)space;
    if (!bounds) return paramErr;
    *bounds = hirect_from(available_bounds());
    return noErr;
}

OSStatus carbon_GetWindowGreatestAreaDevice(WindowRef window, uint16_t region, GDHandle *device, Rect *rect)
    CARBON_SYMBOL(GetWindowGreatestAreaDevice);
OSStatus carbon_GetWindowGreatestAreaDevice(WindowRef window, uint16_t region, GDHandle *device, Rect *rect) {
    (void)region;
    if (!carbon_window_from(window)) return errInvalidWindowRef;
    // One screen, so the one a window is most on is that one.
    if (device) *device = carbon_main_device();
    if (rect) *rect = (*carbon_main_device())->gdRect;
    return noErr;
}

static uint32_t main_display(void) {
    static uint32_t (*function)(void);
    if (!function) function = (uint32_t (*)(void))carbon_function(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", "_CGMainDisplayID");
    return function ? function() : 0;
}

OSStatus carbon_HIWindowGetGreatestAreaDisplay(WindowRef window, uint16_t region, uint32_t space, uint32_t *display, HIRect *rect)
    CARBON_SYMBOL(HIWindowGetGreatestAreaDisplay);
OSStatus carbon_HIWindowGetGreatestAreaDisplay(WindowRef window, uint16_t region, uint32_t space, uint32_t *display, HIRect *rect) {
    (void)region; (void)space;
    if (!carbon_window_from(window)) return errInvalidWindowRef;
    if (display) *display = main_display();
    if (rect) *rect = hirect_from((*carbon_main_device())->gdRect);
    return noErr;
}

/// Fits a rectangle in another: moved in, and made smaller if it may be.
static Rect constrained(Rect rect, Rect within, bool mayResize) {
    long width = rect.right - rect.left, height = rect.bottom - rect.top;
    if (mayResize) {
        if (width > within.right - within.left) width = within.right - within.left;
        if (height > within.bottom - within.top) height = within.bottom - within.top;
    }
    long left = rect.left, top = rect.top;
    if (left + width > within.right) left = within.right - width;
    if (top + height > within.bottom) top = within.bottom - height;
    if (left < within.left) left = within.left;
    if (top < within.top) top = within.top;
    return (Rect){(int16_t)top, (int16_t)left, (int16_t)(top + height), (int16_t)(left + width)};
}

OSStatus carbon_ConstrainWindowToScreen(WindowRef window, uint16_t region, uint32_t options, const Rect *screen, Rect *structure)
    CARBON_SYMBOL(ConstrainWindowToScreen);
OSStatus carbon_ConstrainWindowToScreen(WindowRef window, uint16_t region, uint32_t options, const Rect *screen, Rect *structure) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (region != kWindowStructureRgn && region != kWindowContentRgn && region != kWindowTitleBarRgn) return errWindowRegionCodeInvalid;
    Rect within = screen ? *screen : available_bounds();
    Rect before = region_bounds(window, region), after = constrained(before, within, options & 1);
    if (!same_rect(before, after, 0)) {
        Rect content = window->bounds;
        content.left = (int16_t)(content.left + after.left - before.left);
        content.top = (int16_t)(content.top + after.top - before.top);
        content.right = (int16_t)(content.right + after.right - before.right);
        content.bottom = (int16_t)(content.bottom + after.bottom - before.bottom);
        carbon_SetWindowBounds(window, kWindowContentRgn, &content);
    }
    if (structure) *structure = region_bounds(window, kWindowStructureRgn);
    return noErr;
}

OSStatus carbon_HIWindowConstrain(WindowRef window, uint16_t region, uint32_t options, uint32_t space, const HIRect *screen,
                                  const HISize *minimum, HIRect *bounds) CARBON_SYMBOL(HIWindowConstrain);
OSStatus carbon_HIWindowConstrain(WindowRef window, uint16_t region, uint32_t options, uint32_t space, const HIRect *screen,
                                  const HISize *minimum, HIRect *bounds) {
    (void)space; (void)minimum;
    Rect within = screen ? rect_from(*screen) : available_bounds();
    if (bounds && (bounds->size.width > 0 || bounds->size.height > 0) && !carbon_window_from(window)) {
        // No window: the rectangle given is the one fitted.
        *bounds = hirect_from(constrained(rect_from(*bounds), within, options & 1));
        return noErr;
    }
    Rect structure;
    OSStatus status = carbon_ConstrainWindowToScreen(window, region, options, &within, &structure);
    if (status == noErr && bounds) *bounds = hirect_from(structure);
    return status;
}

// MARK: Collapsing

Boolean carbon_IsWindowCollapsable(WindowRef window) CARBON_SYMBOL(IsWindowCollapsable);
Boolean carbon_IsWindowCollapsable(WindowRef window) {
    return (window = carbon_window_from(window)) && (window->attributes & 8) && title_height(window);
}

Boolean carbon_IsWindowCollapsed(WindowRef window) CARBON_SYMBOL(IsWindowCollapsed);
Boolean carbon_IsWindowCollapsed(WindowRef window) { return (window = carbon_window_from(window)) && window->collapsed; }

OSStatus carbon_CollapseWindow(WindowRef window, Boolean collapse) CARBON_SYMBOL(CollapseWindow);
OSStatus carbon_CollapseWindow(WindowRef window, Boolean collapse) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!carbon_IsWindowCollapsable(window)) return -5601;   // errUnsupportedWindowAttributesForClass
    if (window->collapsed == (collapse != 0)) return noErr;
    window->collapsed = collapse != 0;
    ((id (*)(id, SEL, id))objc_send)(window->nswindow, objc_selector(collapse ? "miniaturize:" : "deminiaturize:"), NULL);
    return noErr;
}

OSStatus carbon_CollapseAllWindows(Boolean collapse) CARBON_SYMBOL(CollapseAllWindows);
OSStatus carbon_CollapseAllWindows(Boolean collapse) {
    for (carbon_window *window = windows; window; window = window->next)
        if (window->visible && carbon_IsWindowCollapsable(window)) carbon_CollapseWindow(window, collapse);
    return noErr;
}

/// A collapsed window's Dock tile, to draw into: a port of the tile's size,
/// kept until it is released.
OSStatus carbon_CreateQDContextForCollapsedWindowDockTile(WindowRef window, CGrafPtr *port) CARBON_SYMBOL(CreateQDContextForCollapsedWindowDockTile);
OSStatus carbon_CreateQDContextForCollapsedWindowDockTile(WindowRef window, CGrafPtr *port) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!port) return paramErr;
    if (!window->collapsed) return -5615;   // windowWrongStateErr
    if (!window->dockPort) window->dockPort = carbon_port_new(128, 128, 32, NULL, 0);
    if (!window->dockPort) return memFullErr;
    *port = window->dockPort;
    return noErr;
}

OSStatus carbon_ReleaseQDContextForCollapsedWindowDockTile(WindowRef window, CGrafPtr port) CARBON_SYMBOL(ReleaseQDContextForCollapsedWindowDockTile);
OSStatus carbon_ReleaseQDContextForCollapsedWindowDockTile(WindowRef window, CGrafPtr port) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!port || port != window->dockPort) return paramErr;
    if (carbon_current_port() == port) carbon_SetPort(NULL);
    carbon_port_free(port);
    window->dockPort = NULL;
    return noErr;
}

OSStatus carbon_HIWindowCreateCollapsedDockTileContext(WindowRef window, void **context, HISize *size) CARBON_SYMBOL(HIWindowCreateCollapsedDockTileContext);
OSStatus carbon_HIWindowCreateCollapsedDockTileContext(WindowRef window, void **context, HISize *size) {
    CGrafPtr port;
    OSStatus status = carbon_CreateQDContextForCollapsedWindowDockTile(window, &port);
    if (status != noErr) return status;
    if (size) *size = (HISize){128, 128};
    return context ? carbon_port_context(port, context) : noErr;
}

OSStatus carbon_HIWindowReleaseCollapsedDockTileContext(WindowRef window, void *context) CARBON_SYMBOL(HIWindowReleaseCollapsedDockTileContext);
OSStatus carbon_HIWindowReleaseCollapsedDockTileContext(WindowRef window, void *context) {
    (void)context;
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    return window->dockPort ? carbon_ReleaseQDContextForCollapsedWindowDockTile(window, window->dockPort) : paramErr;
}

OSStatus carbon_UpdateCollapsedWindowDockTile(WindowRef window) CARBON_SYMBOL(UpdateCollapsedWindowDockTile);
OSStatus carbon_UpdateCollapsedWindowDockTile(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    return window->collapsed ? noErr : -5615;
}

OSStatus carbon_SetWindowDockTileMenu(WindowRef window, MenuRef menu) CARBON_SYMBOL(SetWindowDockTileMenu);
OSStatus carbon_SetWindowDockTileMenu(WindowRef window, MenuRef menu) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->dockMenu = menu;
    return noErr;
}

MenuRef carbon_GetWindowDockTileMenu(WindowRef window) CARBON_SYMBOL(GetWindowDockTileMenu);
MenuRef carbon_GetWindowDockTileMenu(WindowRef window) { return (window = carbon_window_from(window)) ? window->dockMenu : NULL; }

// MARK: Content, pictures and looks

OSStatus carbon_GetWindowContentColor(WindowRef window, RGBColor *color) CARBON_SYMBOL(GetWindowContentColor);
OSStatus carbon_GetWindowContentColor(WindowRef window, RGBColor *color) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!color) return paramErr;
    *color = window->port->background;
    return noErr;
}

OSStatus carbon_SetWindowContentPattern(WindowRef window, PixPatHandle pattern) CARBON_SYMBOL(SetWindowContentPattern);
OSStatus carbon_SetWindowContentPattern(WindowRef window, PixPatHandle pattern) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->contentPattern = pattern;
    return noErr;
}

OSStatus carbon_GetWindowContentPattern(WindowRef window, PixPatHandle pattern) CARBON_SYMBOL(GetWindowContentPattern);
OSStatus carbon_GetWindowContentPattern(WindowRef window, PixPatHandle pattern) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!pattern) return paramErr;
    if (window->contentPattern) carbon_CopyPixPat(window->contentPattern, pattern);
    return noErr;
}

void carbon_SetWindowPic(WindowRef window, Handle picture) CARBON_SYMBOL(SetWindowPic);
void carbon_SetWindowPic(WindowRef window, Handle picture) { if ((window = carbon_window_from(window))) window->picture = picture; }

Handle carbon_GetWindowPic(WindowRef window) CARBON_SYMBOL(GetWindowPic);
Handle carbon_GetWindowPic(WindowRef window) { return (window = carbon_window_from(window)) ? window->picture : NULL; }

OSStatus carbon_SetWindowAlpha(WindowRef window, CGFloat alpha) CARBON_SYMBOL(SetWindowAlpha);
OSStatus carbon_SetWindowAlpha(WindowRef window, CGFloat alpha) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (alpha < 0) alpha = 0;
    if (alpha > 1) alpha = 1;
    ((void (*)(id, SEL, CGFloat))objc_send)(window->nswindow, SELECTOR("setAlphaValue:"), alpha);
    return noErr;
}

OSStatus carbon_GetWindowAlpha(WindowRef window, CGFloat *alpha) CARBON_SYMBOL(GetWindowAlpha);
OSStatus carbon_GetWindowAlpha(WindowRef window, CGFloat *alpha) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!alpha) return paramErr;
    *alpha = ((CGFloat (*)(id, SEL))objc_send)(window->nswindow, SELECTOR("alphaValue"));
    return noErr;
}

Boolean carbon_IsWindowModified(WindowRef window) CARBON_SYMBOL(IsWindowModified);
Boolean carbon_IsWindowModified(WindowRef window) {
    return (window = carbon_window_from(window)) &&
           ((signed char (*)(id, SEL))objc_send)(window->nswindow, SELECTOR("isDocumentEdited")) != 0;
}

OSStatus carbon_SetThemeWindowBackground(WindowRef window, int16_t brush, Boolean update) CARBON_SYMBOL(SetThemeWindowBackground);
OSStatus carbon_SetThemeWindowBackground(WindowRef window, int16_t brush, Boolean update) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->themeBrush = brush;
    // The dialog and document brushes are the window gray and white.
    uint16_t level = brush == 15 || brush == 16 ? 0xFFFF : 0xEDED;
    window->port->background = (RGBColor){level, level, level};
    if (update) carbon_port_flush(window->port);
    return noErr;
}

OSStatus carbon_HIWindowGetThemeBackground(WindowRef window, int16_t *brush) CARBON_SYMBOL(HIWindowGetThemeBackground);
OSStatus carbon_HIWindowGetThemeBackground(WindowRef window, int16_t *brush) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!brush) return paramErr;
    if (!window->themeBrush) return -30568;   // themeNoAppropriateBrushErr: none was set
    *brush = window->themeBrush;
    return noErr;
}

OSStatus carbon_SetThemeTextColorForWindow(WindowRef window, Boolean active, int16_t depth, Boolean color) CARBON_SYMBOL(SetThemeTextColorForWindow);
OSStatus carbon_SetThemeTextColorForWindow(WindowRef window, Boolean active, int16_t depth, Boolean color) {
    (void)depth; (void)color;
    if (!carbon_window_from(window)) return errInvalidWindowRef;
    // The current port's: black on an active window, gray on one that isn't.
    uint16_t level = active ? 0 : 0x7F7F;
    carbon_current_port()->foreground = (RGBColor){level, level, level};
    return noErr;
}

OSStatus carbon_InstallWindowContentPaintProc(WindowRef window, void *proc, uint32_t options, void *refCon) CARBON_SYMBOL(InstallWindowContentPaintProc);
OSStatus carbon_InstallWindowContentPaintProc(WindowRef window, void *proc, uint32_t options, void *refCon) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->paintProc = proc;
    window->paintOptions = options;
    window->paintRefCon = refCon;
    return noErr;
}

OSStatus carbon_InvokeWindowPaintUPP(GDHandle device, CGrafPtr port, WindowRef window, RgnHandle client, RgnHandle system, void *refCon, void *upp)
    CARBON_SYMBOL(InvokeWindowPaintUPP);
OSStatus carbon_InvokeWindowPaintUPP(GDHandle device, CGrafPtr port, WindowRef window, RgnHandle client, RgnHandle system, void *refCon, void *upp) {
    if (!upp) return paramErr;
    return ((OSStatus (*)(GDHandle, CGrafPtr, WindowRef, RgnHandle, RgnHandle, void *))upp)(device, port, window, client, system, refCon);
}

void *carbon_NewWindowDefUPP(void *proc) CARBON_SYMBOL(NewWindowDefUPP);
void *carbon_NewWindowDefUPP(void *proc) { return proc; }
void carbon_DisposeWindowDefUPP(void *upp) CARBON_SYMBOL(DisposeWindowDefUPP);
void carbon_DisposeWindowDefUPP(void *upp) { (void)upp; }

long carbon_InvokeWindowDefUPP(int16_t variant, WindowRef window, int16_t message, long parameter, void *upp) CARBON_SYMBOL(InvokeWindowDefUPP);
long carbon_InvokeWindowDefUPP(int16_t variant, WindowRef window, int16_t message, long parameter, void *upp) {
    return upp ? ((long (*)(int16_t, WindowRef, int16_t, long))upp)(variant, window, message, parameter) : 0;
}

OSStatus carbon_HIWindowSetContentBorderThickness(WindowRef window, const CGFloat *thickness) CARBON_SYMBOL(HIWindowSetContentBorderThickness);
OSStatus carbon_HIWindowSetContentBorderThickness(WindowRef window, const CGFloat *thickness) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!thickness) return paramErr;
    memcpy(window->border, thickness, sizeof window->border);
    return noErr;
}

typedef struct { CGFloat top, left, bottom, right; } HIContentBorderMetrics;

HIContentBorderMetrics carbon_HIWindowGetContentBorderThickness(WindowRef window) CARBON_SYMBOL(HIWindowGetContentBorderThickness);
HIContentBorderMetrics carbon_HIWindowGetContentBorderThickness(WindowRef window) {
    HIContentBorderMetrics metrics = {0, 0, 0, 0};
    if ((window = carbon_window_from(window))) memcpy(&metrics, window->border, sizeof metrics);
    return metrics;
}

OSStatus carbon_HIWindowSetSharingType(WindowRef window, int32_t type) CARBON_SYMBOL(HIWindowSetSharingType);
OSStatus carbon_HIWindowSetSharingType(WindowRef window, int32_t type) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (type < 0 || type > 2) return paramErr;
    window->sharingType = type + 1;
    ((void (*)(id, SEL, unsigned long))objc_send)(window->nswindow, SELECTOR("setSharingType:"), (unsigned long)type);
    return noErr;
}

int32_t carbon_HIWindowGetSharingType(WindowRef window) CARBON_SYMBOL(HIWindowGetSharingType);
int32_t carbon_HIWindowGetSharingType(WindowRef window) {
    // Read-only until one is set: kHIWindowSharingReadOnly.
    return (window = carbon_window_from(window)) && window->sharingType ? window->sharingType - 1 : 1;
}

OSStatus carbon_HIWindowSetBackingLocation(WindowRef window, int32_t location) CARBON_SYMBOL(HIWindowSetBackingLocation);
OSStatus carbon_HIWindowSetBackingLocation(WindowRef window, int32_t location) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (location < 0 || location > 2) return paramErr;
    window->backingLocation = location;
    return noErr;
}

/// Where the pixels are: main memory always (2), whatever was preferred.
int32_t carbon_HIWindowGetBackingLocation(WindowRef window, int32_t *preferred) CARBON_SYMBOL(HIWindowGetBackingLocation);
int32_t carbon_HIWindowGetBackingLocation(WindowRef window, int32_t *preferred) {
    window = carbon_window_from(window);
    if (preferred) *preferred = window ? window->backingLocation : 0;
    return 2;
}

OSStatus carbon_HIWindowSetDepth(WindowRef window, int32_t depth) CARBON_SYMBOL(HIWindowSetDepth);
OSStatus carbon_HIWindowSetDepth(WindowRef window, int32_t depth) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (depth != 0 && depth != 32 && depth != 64) return paramErr;
    window->depth = depth;
    return noErr;
}

int32_t carbon_HIWindowGetDepth(WindowRef window) CARBON_SYMBOL(HIWindowGetDepth);
int32_t carbon_HIWindowGetDepth(WindowRef window) { return (window = carbon_window_from(window)) && window->depth ? window->depth : 32; }

OSStatus carbon_HIWindowGetScaleMode(WindowRef window, uint32_t *mode, CGFloat *factor) CARBON_SYMBOL(HIWindowGetScaleMode);
OSStatus carbon_HIWindowGetScaleMode(WindowRef window, uint32_t *mode, CGFloat *factor) {
    if (!carbon_window_from(window)) return errInvalidWindowRef;
    if (mode) *mode = 0;      // kHIWindowScaleModeUnscaled
    if (factor) *factor = 1;
    return noErr;
}

OSStatus carbon_HIWindowSetColorSpace(WindowRef window, id space) CARBON_SYMBOL(HIWindowSetColorSpace);
OSStatus carbon_HIWindowSetColorSpace(WindowRef window, id space) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (space) SEND(space, "retain");
    if (window->colorSpace) SEND(window->colorSpace, "release");
    window->colorSpace = space;
    return noErr;
}

id carbon_HIWindowCopyColorSpace(WindowRef window) CARBON_SYMBOL(HIWindowCopyColorSpace);
id carbon_HIWindowCopyColorSpace(WindowRef window) {
    if (!(window = carbon_window_from(window))) return NULL;
    if (window->colorSpace) return SEND(window->colorSpace, "retain");
    static void *(*create)(void);
    if (!create) create = (void *(*)(void))carbon_function(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", "_CGColorSpaceCreateDeviceRGB");
    return create ? (id)create() : NULL;
}

OSStatus carbon_HIWindowInvalidateShadow(WindowRef window) CARBON_SYMBOL(HIWindowInvalidateShadow);
OSStatus carbon_HIWindowInvalidateShadow(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    SEND(window->nswindow, "invalidateShadow");
    return noErr;
}

OSStatus carbon_HIWindowFlush(WindowRef window) CARBON_SYMBOL(HIWindowFlush);
OSStatus carbon_HIWindowFlush(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    carbon_port_flush(window->port);
    return noErr;
}

uint32_t carbon_HIWindowGetCGWindowID(WindowRef window) CARBON_SYMBOL(HIWindowGetCGWindowID);
uint32_t carbon_HIWindowGetCGWindowID(WindowRef window) {
    if (!(window = carbon_window_from(window))) return 0;
    long number = ((long (*)(id, SEL))objc_send)(window->nswindow, SELECTOR("windowNumber"));
    return number > 0 ? (uint32_t)number : 0;
}

WindowRef carbon_HIWindowFromCGWindowID(uint32_t identifier) CARBON_SYMBOL(HIWindowFromCGWindowID);
WindowRef carbon_HIWindowFromCGWindowID(uint32_t identifier) {
    if (!identifier) return NULL;
    for (carbon_window *window = windows; window; window = window->next)
        if (carbon_HIWindowGetCGWindowID(window) == identifier) return window;
    return NULL;
}

Boolean carbon_HIWindowIsOnActiveSpace(WindowRef window) CARBON_SYMBOL(HIWindowIsOnActiveSpace);
Boolean carbon_HIWindowIsOnActiveSpace(WindowRef window) { return carbon_window_from(window) != NULL; }

OSStatus carbon_DisableScreenUpdates(void) CARBON_SYMBOL(DisableScreenUpdates);
OSStatus carbon_DisableScreenUpdates(void) {
    updates_disabled++;
    return noErr;
}

OSStatus carbon_EnableScreenUpdates(void) CARBON_SYMBOL(EnableScreenUpdates);
OSStatus carbon_EnableScreenUpdates(void) {
    if (updates_disabled > 0 && --updates_disabled == 0)
        for (carbon_window *window = windows; window; window = window->next)
            if (window->visible) carbon_port_flush(window->port);
    return noErr;
}

// MARK: Toolbars

OSStatus carbon_SetWindowToolbar(WindowRef window, void *toolbar) CARBON_SYMBOL(SetWindowToolbar);
OSStatus carbon_SetWindowToolbar(WindowRef window, void *toolbar) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->toolbar = toolbar;
    if (!toolbar) window->toolbarVisible = false;
    return noErr;
}

OSStatus carbon_GetWindowToolbar(WindowRef window, void **toolbar) CARBON_SYMBOL(GetWindowToolbar);
OSStatus carbon_GetWindowToolbar(WindowRef window, void **toolbar) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!toolbar) return paramErr;
    *toolbar = window->toolbar;
    return noErr;
}

OSStatus carbon_HIWindowSetToolbarView(WindowRef window, void *view) CARBON_SYMBOL(HIWindowSetToolbarView);
OSStatus carbon_HIWindowSetToolbarView(WindowRef window, void *view) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->toolbarView = view;
    if (!view && !window->toolbar) window->toolbarVisible = false;
    return noErr;
}

OSStatus carbon_ShowHideWindowToolbar(WindowRef window, Boolean show, Boolean animate) CARBON_SYMBOL(ShowHideWindowToolbar);
OSStatus carbon_ShowHideWindowToolbar(WindowRef window, Boolean show, Boolean animate) {
    (void)animate;
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!window->toolbar && !window->toolbarView) return -5615;   // windowWrongStateErr: nothing to show
    window->toolbarVisible = show != 0;
    return noErr;
}

Boolean carbon_IsWindowToolbarVisible(WindowRef window) CARBON_SYMBOL(IsWindowToolbarVisible);
Boolean carbon_IsWindowToolbarVisible(WindowRef window) { return (window = carbon_window_from(window)) && window->toolbarVisible; }

// MARK: Proxies

static bool has_proxy(WindowRef window) {
    return window->proxyAlias || window->hasProxySpec || window->hasProxyRef || window->proxyIcon;
}

OSStatus carbon_SetWindowProxyAlias(WindowRef window, Handle alias) CARBON_SYMBOL(SetWindowProxyAlias);
OSStatus carbon_SetWindowProxyAlias(WindowRef window, Handle alias) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->proxyAlias = alias;
    return noErr;
}

OSStatus carbon_GetWindowProxyAlias(WindowRef window, Handle *alias) CARBON_SYMBOL(GetWindowProxyAlias);
OSStatus carbon_GetWindowProxyAlias(WindowRef window, Handle *alias) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!alias) return paramErr;
    if (!window->proxyAlias) return errWindowDoesNotHaveProxy;
    *alias = window->proxyAlias;
    return noErr;
}

OSStatus carbon_SetWindowProxyFSSpec(WindowRef window, const FSSpec *file) CARBON_SYMBOL(SetWindowProxyFSSpec);
OSStatus carbon_SetWindowProxyFSSpec(WindowRef window, const FSSpec *file) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!file) return paramErr;
    window->proxySpec = *file;
    window->hasProxySpec = true;
    return noErr;
}

OSStatus carbon_GetWindowProxyFSSpec(WindowRef window, FSSpec *file) CARBON_SYMBOL(GetWindowProxyFSSpec);
OSStatus carbon_GetWindowProxyFSSpec(WindowRef window, FSSpec *file) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!file) return paramErr;
    if (!window->hasProxySpec) return errWindowDoesNotHaveProxy;
    *file = window->proxySpec;
    return noErr;
}

OSStatus carbon_HIWindowSetProxyFSRef(WindowRef window, const FSRef *ref) CARBON_SYMBOL(HIWindowSetProxyFSRef);
OSStatus carbon_HIWindowSetProxyFSRef(WindowRef window, const FSRef *ref) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!ref) return paramErr;
    window->proxyRef = *ref;
    window->hasProxyRef = true;
    // The title bar shows the file: its icon, and its path on a Command-click.
    uint8_t path[1024];
    OSStatus (*make_path)(const FSRef *, uint8_t *, uint32_t) = carbon_function(CORESERVICES, "_FSRefMakePath");
    if (make_path && make_path(ref, path, sizeof path) == noErr)
        ((void (*)(id, SEL, id))objc_send)(window->nswindow, SELECTOR("setRepresentedFilename:"), carbon_string((const char *)path));
    return noErr;
}

OSStatus carbon_HIWindowGetProxyFSRef(WindowRef window, FSRef *ref) CARBON_SYMBOL(HIWindowGetProxyFSRef);
OSStatus carbon_HIWindowGetProxyFSRef(WindowRef window, FSRef *ref) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!ref) return paramErr;
    if (!window->hasProxyRef) return errWindowDoesNotHaveProxy;
    *ref = window->proxyRef;
    return noErr;
}

OSStatus carbon_SetWindowProxyIcon(WindowRef window, void *icon) CARBON_SYMBOL(SetWindowProxyIcon);
OSStatus carbon_SetWindowProxyIcon(WindowRef window, void *icon) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->proxyIcon = icon;
    return noErr;
}

OSStatus carbon_GetWindowProxyIcon(WindowRef window, void **icon) CARBON_SYMBOL(GetWindowProxyIcon);
OSStatus carbon_GetWindowProxyIcon(WindowRef window, void **icon) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!icon) return paramErr;
    if (!window->proxyIcon) return errWindowDoesNotHaveProxy;
    *icon = window->proxyIcon;
    return noErr;
}

OSStatus carbon_RemoveWindowProxy(WindowRef window) CARBON_SYMBOL(RemoveWindowProxy);
OSStatus carbon_RemoveWindowProxy(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->proxyAlias = NULL;
    window->proxyIcon = NULL;
    window->hasProxySpec = window->hasProxyRef = false;
    ((void (*)(id, SEL, id))objc_send)(window->nswindow, SELECTOR("setRepresentedFilename:"), carbon_string(""));
    return noErr;
}

/// A click that asks for the proxy's path: a Command-click in the title of
/// a window that has a proxy.
Boolean carbon_IsWindowPathSelectClick(WindowRef window, const EventRecord *event) CARBON_SYMBOL(IsWindowPathSelectClick);
Boolean carbon_IsWindowPathSelectClick(WindowRef window, const EventRecord *event) {
    if (!(window = carbon_window_from(window)) || !event || !has_proxy(window)) return 0;
    if (event->what != 1 || !(event->modifiers & 0x0100)) return 0;   // mouseDown with cmdKey
    Rect title = region_bounds(window, kWindowTitleBarRgn);
    return point_in(event->where, &title);
}

OSStatus carbon_GetEventParameter(void *event, OSType name, OSType type, OSType *actualType, uint32_t size, uint32_t *actualSize, void *data)
    __asm__("_GetEventParameter");
uint32_t carbon_GetEventClass(void *event) __asm__("_GetEventClass");
uint32_t carbon_GetEventKind(void *event) __asm__("_GetEventKind");

Boolean carbon_IsWindowPathSelectEvent(WindowRef window, void *event) CARBON_SYMBOL(IsWindowPathSelectEvent);
Boolean carbon_IsWindowPathSelectEvent(WindowRef window, void *event) {
    if (!(window = carbon_window_from(window)) || !event || !has_proxy(window)) return 0;
    if (carbon_GetEventClass(event) != 0x6d6f7573 || carbon_GetEventKind(event) != 1) return 0;   // 'mous', mouse down
    uint32_t modifiers = 0;
    HIPoint location = {0, 0};
    carbon_GetEventParameter(event, 0x6b6d6f64, 0x6d61676e, NULL, sizeof modifiers, NULL, &modifiers);   // 'kmod' as 'magn'
    if (!(modifiers & 0x0100)) return 0;
    if (carbon_GetEventParameter(event, 0x6d6c6f63, 0x68697074, NULL, sizeof location, NULL, &location) != noErr) return 0;   // 'mloc' as 'hipt'
    Rect title = region_bounds(window, kWindowTitleBarRgn);
    return point_in((Point){clamp16(lround(location.y)), clamp16(lround(location.x))}, &title);
}

int32_t carbon_PopUpMenuSelect(MenuRef menu, int16_t top, int16_t left, int16_t item) __asm__("_PopUpMenuSelect");

OSStatus carbon_WindowPathSelect(WindowRef window, MenuRef menu, int32_t *result) CARBON_SYMBOL(WindowPathSelect);
OSStatus carbon_WindowPathSelect(WindowRef window, MenuRef menu, int32_t *result) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (result) *result = 0;
    if (!has_proxy(window)) return errWindowDoesNotHaveProxy;
    // The path's own menu is AppKit's, shown by its title bar; a menu the
    // program made is popped up under the title.
    if (!menu) return userCanceledErr;
    Rect title = region_bounds(window, kWindowTitleBarRgn);
    int32_t chosen = carbon_PopUpMenuSelect(menu, title.bottom, (int16_t)((title.left + title.right) / 2), 1);
    if (result) *result = chosen;
    return (chosen >> 16) ? noErr : userCanceledErr;
}

// The Drag Manager isn't here to carry a proxy, so a drag of one is never
// begun: the user "wants to drag the window", which is what a program then does.
OSStatus carbon_TrackWindowProxyDrag(WindowRef window, Point start) CARBON_SYMBOL(TrackWindowProxyDrag);
OSStatus carbon_TrackWindowProxyDrag(WindowRef window, Point start) {
    (void)start;
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    return has_proxy(window) ? errUserWantsToDragWindow : errWindowDoesNotHaveProxy;
}

OSStatus carbon_TrackWindowProxyFromExistingDrag(WindowRef window, Point start, void *drag, RgnHandle outline) CARBON_SYMBOL(TrackWindowProxyFromExistingDrag);
OSStatus carbon_TrackWindowProxyFromExistingDrag(WindowRef window, Point start, void *drag, RgnHandle outline) {
    (void)drag; (void)outline;
    return carbon_TrackWindowProxyDrag(window, start);
}

OSStatus carbon_HIWindowTrackProxyDrag(WindowRef window, void *event, void *drag) CARBON_SYMBOL(HIWindowTrackProxyDrag);
OSStatus carbon_HIWindowTrackProxyDrag(WindowRef window, void *event, void *drag) {
    (void)event; (void)drag;
    return carbon_TrackWindowProxyDrag(window, (Point){0, 0});
}

OSStatus carbon_BeginWindowProxyDrag(WindowRef window, void **drag, RgnHandle outline) CARBON_SYMBOL(BeginWindowProxyDrag);
OSStatus carbon_BeginWindowProxyDrag(WindowRef window, void **drag, RgnHandle outline) {
    (void)outline;
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (drag) *drag = NULL;
    return has_proxy(window) ? unimpErr : errWindowDoesNotHaveProxy;
}

OSStatus carbon_EndWindowProxyDrag(WindowRef window, void *drag) CARBON_SYMBOL(EndWindowProxyDrag);
OSStatus carbon_EndWindowProxyDrag(WindowRef window, void *drag) {
    (void)drag;
    return carbon_window_from(window) ? noErr : errInvalidWindowRef;
}

// MARK: Sheets and drawers

OSStatus carbon_ShowSheetWindow(WindowRef sheet, WindowRef parent) CARBON_SYMBOL(ShowSheetWindow);
OSStatus carbon_ShowSheetWindow(WindowRef sheet, WindowRef parent) {
    if (!(sheet = carbon_window_from(sheet)) || !(parent = carbon_window_from(parent)) || sheet == parent) return errInvalidWindowRef;
    if (sheet->sheetParent) return -5615;   // windowWrongStateErr: it is shown already
    // Under the parent's title bar, centered, and moving with it.
    int16_t width = (int16_t)(sheet->bounds.right - sheet->bounds.left), height = (int16_t)(sheet->bounds.bottom - sheet->bounds.top);
    Rect bounds;
    bounds.left = (int16_t)((parent->bounds.left + parent->bounds.right - width) / 2);
    bounds.top = parent->bounds.top;
    bounds.right = (int16_t)(bounds.left + width);
    bounds.bottom = (int16_t)(bounds.top + height);
    carbon_SetWindowBounds(sheet, kWindowContentRgn, &bounds);
    sheet->sheetParent = parent;
    carbon_ShowWindow(sheet);
    ((void (*)(id, SEL, id, long))objc_send)(parent->nswindow, SELECTOR("addChildWindow:ordered:"), sheet->nswindow, 1);
    return noErr;
}

OSStatus carbon_DetachSheetWindow(WindowRef sheet) CARBON_SYMBOL(DetachSheetWindow);
OSStatus carbon_DetachSheetWindow(WindowRef sheet) {
    if (!(sheet = carbon_window_from(sheet))) return errInvalidWindowRef;
    if (!sheet->sheetParent) return -5615;
    SEND1(sheet->sheetParent->nswindow, "removeChildWindow:", sheet->nswindow);
    sheet->sheetParent = NULL;
    return noErr;
}

OSStatus carbon_HideSheetWindow(WindowRef sheet) CARBON_SYMBOL(HideSheetWindow);
OSStatus carbon_HideSheetWindow(WindowRef sheet) {
    if (!(sheet = carbon_window_from(sheet))) return errInvalidWindowRef;
    if (sheet->sheetParent) carbon_DetachSheetWindow(sheet);
    carbon_HideWindow(sheet);
    return noErr;
}

OSStatus carbon_GetSheetWindowParent(WindowRef sheet, WindowRef *parent) CARBON_SYMBOL(GetSheetWindowParent);
OSStatus carbon_GetSheetWindowParent(WindowRef sheet, WindowRef *parent) {
    if (!(sheet = carbon_window_from(sheet))) return errInvalidWindowRef;
    if (!parent) return paramErr;
    *parent = sheet->sheetParent;
    return noErr;
}

enum { kWindowEdgeTop = 1, kWindowEdgeLeft = 2, kWindowEdgeBottom = 4, kWindowEdgeRight = 8,
       kWindowDrawerOpen = 2, kWindowDrawerClosed = 4 };

OSStatus carbon_SetDrawerParent(WindowRef drawer, WindowRef parent) CARBON_SYMBOL(SetDrawerParent);
OSStatus carbon_SetDrawerParent(WindowRef drawer, WindowRef parent) {
    if (!(drawer = carbon_window_from(drawer))) return errInvalidWindowRef;
    if (drawer->windowClass != kDrawerWindowClass) return -5615;
    drawer->drawerParent = carbon_window_from(parent);
    return noErr;
}

WindowRef carbon_GetDrawerParent(WindowRef drawer) CARBON_SYMBOL(GetDrawerParent);
WindowRef carbon_GetDrawerParent(WindowRef drawer) { return (drawer = carbon_window_from(drawer)) ? drawer->drawerParent : NULL; }

OSStatus carbon_SetDrawerPreferredEdge(WindowRef drawer, uint32_t edge) CARBON_SYMBOL(SetDrawerPreferredEdge);
OSStatus carbon_SetDrawerPreferredEdge(WindowRef drawer, uint32_t edge) {
    if (!(drawer = carbon_window_from(drawer))) return errInvalidWindowRef;
    if (edge & ~15u) return paramErr;
    drawer->drawerPreferredEdge = edge;
    return noErr;
}

uint32_t carbon_GetDrawerPreferredEdge(WindowRef drawer) CARBON_SYMBOL(GetDrawerPreferredEdge);
uint32_t carbon_GetDrawerPreferredEdge(WindowRef drawer) { return (drawer = carbon_window_from(drawer)) ? drawer->drawerPreferredEdge : 0; }

uint32_t carbon_GetDrawerCurrentEdge(WindowRef drawer) CARBON_SYMBOL(GetDrawerCurrentEdge);
uint32_t carbon_GetDrawerCurrentEdge(WindowRef drawer) { return (drawer = carbon_window_from(drawer)) ? drawer->drawerEdge : 0; }

uint32_t carbon_GetDrawerState(WindowRef drawer) CARBON_SYMBOL(GetDrawerState);
uint32_t carbon_GetDrawerState(WindowRef drawer) { return (drawer = carbon_window_from(drawer)) ? drawer->drawerState : 0; }

OSStatus carbon_SetDrawerOffsets(WindowRef drawer, CGFloat leading, CGFloat trailing) CARBON_SYMBOL(SetDrawerOffsets);
OSStatus carbon_SetDrawerOffsets(WindowRef drawer, CGFloat leading, CGFloat trailing) {
    if (!(drawer = carbon_window_from(drawer))) return errInvalidWindowRef;
    drawer->drawerLeading = leading;
    drawer->drawerTrailing = trailing;
    return noErr;
}

OSStatus carbon_GetDrawerOffsets(WindowRef drawer, CGFloat *leading, CGFloat *trailing) CARBON_SYMBOL(GetDrawerOffsets);
OSStatus carbon_GetDrawerOffsets(WindowRef drawer, CGFloat *leading, CGFloat *trailing) {
    if (!(drawer = carbon_window_from(drawer))) return errInvalidWindowRef;
    if (leading) *leading = drawer->drawerLeading;
    if (trailing) *trailing = drawer->drawerTrailing;
    return noErr;
}

/// A drawer comes out of its parent's edge: beside it, between the offsets
/// from the edge's ends, as deep as the drawer already is.
OSStatus carbon_OpenDrawer(WindowRef drawer, uint32_t edge, Boolean async) CARBON_SYMBOL(OpenDrawer);
OSStatus carbon_OpenDrawer(WindowRef drawer, uint32_t edge, Boolean async) {
    (void)async;
    if (!(drawer = carbon_window_from(drawer))) return errInvalidWindowRef;
    WindowRef parent = drawer->drawerParent;
    if (!parent) return -5615;
    if (drawer->drawerState == kWindowDrawerOpen) return noErr;
    if (!edge) edge = drawer->drawerPreferredEdge;
    Rect screen = available_bounds(), frame = region_bounds(parent, kWindowStructureRgn);
    int16_t width = (int16_t)(drawer->bounds.right - drawer->bounds.left), height = (int16_t)(drawer->bounds.bottom - drawer->bounds.top);
    if (!edge) edge = frame.left - width >= screen.left ? kWindowEdgeLeft : kWindowEdgeRight;
    Rect bounds;
    if (edge & (kWindowEdgeLeft | kWindowEdgeRight)) {
        bounds.top = (int16_t)(parent->bounds.top + lround(drawer->drawerLeading));
        bounds.bottom = (int16_t)(parent->bounds.bottom - lround(drawer->drawerTrailing));
        bounds.left = edge & kWindowEdgeLeft ? (int16_t)(frame.left - width) : frame.right;
        bounds.right = (int16_t)(bounds.left + width);
    } else {
        bounds.left = (int16_t)(parent->bounds.left + lround(drawer->drawerLeading));
        bounds.right = (int16_t)(parent->bounds.right - lround(drawer->drawerTrailing));
        bounds.top = edge & kWindowEdgeTop ? (int16_t)(frame.top - height) : frame.bottom;
        bounds.bottom = (int16_t)(bounds.top + height);
    }
    if (bounds.bottom <= bounds.top || bounds.right <= bounds.left) return paramErr;
    carbon_SetWindowBounds(drawer, kWindowContentRgn, &bounds);
    drawer->drawerEdge = edge & (kWindowEdgeLeft | kWindowEdgeRight | kWindowEdgeTop | kWindowEdgeBottom);
    drawer->drawerState = kWindowDrawerOpen;
    drawer->visible = true;
    carbon_window_views_update(drawer);
    SEND1(drawer->nswindow, "orderFront:", NULL);
    ((void (*)(id, SEL, id, long))objc_send)(parent->nswindow, SELECTOR("addChildWindow:ordered:"), drawer->nswindow, -1);
    return noErr;
}

OSStatus carbon_CloseDrawer(WindowRef drawer, Boolean async) CARBON_SYMBOL(CloseDrawer);
OSStatus carbon_CloseDrawer(WindowRef drawer, Boolean async) {
    (void)async;
    if (!(drawer = carbon_window_from(drawer))) return errInvalidWindowRef;
    if (drawer->drawerState != kWindowDrawerOpen) return noErr;
    if (drawer->drawerParent) SEND1(drawer->drawerParent->nswindow, "removeChildWindow:", drawer->nswindow);
    carbon_HideWindow(drawer);
    drawer->drawerState = kWindowDrawerClosed;
    drawer->drawerEdge = 0;
    return noErr;
}

OSStatus carbon_ToggleDrawer(WindowRef drawer) CARBON_SYMBOL(ToggleDrawer);
OSStatus carbon_ToggleDrawer(WindowRef drawer) {
    if (!(drawer = carbon_window_from(drawer))) return errInvalidWindowRef;
    return drawer->drawerState == kWindowDrawerOpen ? carbon_CloseDrawer(drawer, 1) : carbon_OpenDrawer(drawer, 0, 1);
}

OSStatus carbon_HIWindowCopyDrawers(WindowRef window, void **drawers) CARBON_SYMBOL(HIWindowCopyDrawers);
OSStatus carbon_HIWindowCopyDrawers(WindowRef window, void **drawers) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!drawers) return paramErr;
    static void *(*create)(void *, const void **, long, const void *);
    if (!create) create = (void *(*)(void *, const void **, long, const void *))carbon_function(
        "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", "_CFArrayCreate");
    if (!create) return unimpErr;
    const void *found[64];
    long count = 0;
    for (carbon_window *other = windows; other && count < 64; other = other->next)
        if (other->drawerParent == window) found[count++] = other;
    *drawers = create(NULL, found, count, NULL);
    return *drawers ? noErr : memFullErr;
}

// MARK: Transitions

/// The effects aren't animated: a transition is its end.
OSStatus carbon_TransitionWindow(WindowRef window, uint32_t effect, uint32_t action, const Rect *rect) CARBON_SYMBOL(TransitionWindow);
OSStatus carbon_TransitionWindow(WindowRef window, uint32_t effect, uint32_t action, const Rect *rect) {
    (void)effect;
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    switch (action) {
    case 1: carbon_ShowWindow(window); return noErr;
    case 2: carbon_HideWindow(window); return noErr;
    case 3: case 4:
        if (!rect) return paramErr;
        return carbon_SetWindowBounds(window, kWindowStructureRgn, rect);
    default: return paramErr;
    }
}

OSStatus carbon_TransitionWindowAndParent(WindowRef window, WindowRef parent, uint32_t effect, uint32_t action, const Rect *rect)
    CARBON_SYMBOL(TransitionWindowAndParent);
OSStatus carbon_TransitionWindowAndParent(WindowRef window, WindowRef parent, uint32_t effect, uint32_t action, const Rect *rect) {
    if (!carbon_window_from(parent)) return errInvalidWindowRef;
    // Sheets come from, and go back to, their parent.
    if (action == 1) return carbon_ShowSheetWindow(window, parent);
    if (action == 2) return carbon_HideSheetWindow(window);
    return carbon_TransitionWindow(window, effect, action, rect);
}

OSStatus carbon_TransitionWindowWithOptions(WindowRef window, uint32_t effect, uint32_t action, const HIRect *bounds, Boolean async,
                                            const void *options) CARBON_SYMBOL(TransitionWindowWithOptions);
OSStatus carbon_TransitionWindowWithOptions(WindowRef window, uint32_t effect, uint32_t action, const HIRect *bounds, Boolean async,
                                            const void *options) {
    (void)async; (void)options;
    Rect rect = bounds ? rect_from(*bounds) : (Rect){0, 0, 0, 0};
    return carbon_TransitionWindow(window, effect, action, bounds ? &rect : NULL);
}

// MARK: Following the mouse

/// Moves a rectangle's corner with the mouse until the button comes up,
/// calling back with each new place. Returns the last offset from the start.
static Point follow(Point start, void (*moved)(Point offset, void *context), void *context) {
    Point mouse = start, offset = {0, 0};
    while (carbon_track_mouse(&mouse)) {
        Point now = {(int16_t)(mouse.v - start.v), (int16_t)(mouse.h - start.h)};
        if (now.h == offset.h && now.v == offset.v) continue;
        offset = now;
        if (moved) moved(offset, context);
    }
    return (Point){(int16_t)(mouse.v - start.v), (int16_t)(mouse.h - start.h)};
}

typedef struct { WindowRef window; Rect start; const Rect *limit; Point grab; } drag_state;

static void drag_moved(Point offset, void *context) {
    drag_state *state = context;
    Point at = {(int16_t)(state->grab.v + offset.v), (int16_t)(state->grab.h + offset.h)};
    // The mouse outside the bounds leaves the window where it last was.
    if (state->limit && !point_in(at, state->limit)) return;
    carbon_MoveWindow(state->window, (int16_t)(state->start.left + offset.h), (int16_t)(state->start.top + offset.v), 0);
}

void carbon_DragWindow(WindowRef window, Point start, const Rect *bounds) CARBON_SYMBOL(DragWindow);
void carbon_DragWindow(WindowRef window, Point start, const Rect *bounds) {
    if (!(window = carbon_window_from(window))) return;
    drag_state state = {window, window->bounds, bounds, start};
    user_change = kWindowBoundsChangeUserDrag;
    user_original = state.start;
    follow(start, drag_moved, &state);
    user_change = 0;
    // A click that didn't hold Command brings the window forward.
    if (!(carbon_GetCurrentKeyModifiers() & 0x0100)) carbon_SelectWindow(window);
}

static Point limited_size(WindowRef window, long width, long height, const Rect *limits) {
    long minimumH = limits ? limits->left : lround(window->minimumSize.width), maximumH = limits ? limits->right : lround(window->maximumSize.width);
    long minimumV = limits ? limits->top : lround(window->minimumSize.height), maximumV = limits ? limits->bottom : lround(window->maximumSize.height);
    if (maximumH <= 0) maximumH = 32767;
    if (maximumV <= 0) maximumV = 32767;
    if (width < minimumH) width = minimumH;
    if (width > maximumH) width = maximumH;
    if (height < minimumV) height = minimumV;
    if (height > maximumV) height = maximumV;
    if (width < 1) width = 1;
    if (height < 1) height = 1;
    return (Point){clamp16(height), clamp16(width)};
}

/// The size the user drags a window's corner to, which the program then
/// gives the window: the height in the high word, the width in the low, or
/// 0 for no change.
long carbon_GrowWindow(WindowRef window, Point start, const Rect *limits) CARBON_SYMBOL(GrowWindow);
long carbon_GrowWindow(WindowRef window, Point start, const Rect *limits) {
    if (!(window = carbon_window_from(window))) return 0;
    Point offset = follow(start, NULL, NULL);
    if (!offset.h && !offset.v) return 0;
    long width = window->bounds.right - window->bounds.left, height = window->bounds.bottom - window->bounds.top;
    Point size = limited_size(window, width + offset.h, height + offset.v, limits);
    return ((long)(uint16_t)size.v << 16) | (uint16_t)size.h;
}

typedef struct { WindowRef window; Rect start; const Rect *limits; } resize_state;

static void resize_moved(Point offset, void *context) {
    resize_state *state = context;
    Point size = limited_size(state->window, state->start.right - state->start.left + offset.h,
                              state->start.bottom - state->start.top + offset.v, state->limits);
    Rect bounds = state->start;
    bounds.right = (int16_t)(bounds.left + size.h);
    bounds.bottom = (int16_t)(bounds.top + size.v);
    carbon_SetWindowBounds(state->window, kWindowContentRgn, &bounds);
}

/// The window resized as the user drags its corner. Whether it changed.
Boolean carbon_ResizeWindow(WindowRef window, Point start, const Rect *limits, Rect *content) CARBON_SYMBOL(ResizeWindow);
Boolean carbon_ResizeWindow(WindowRef window, Point start, const Rect *limits, Rect *content) {
    if (!(window = carbon_window_from(window))) return 0;
    resize_state state = {window, window->bounds, limits};
    user_change = kWindowBoundsChangeUserResize;
    user_original = state.start;
    follow(start, resize_moved, &state);
    user_change = 0;
    if (content) *content = window->bounds;
    return !same_rect(state.start, window->bounds, 0);
}

/// Whether the button comes up over the part it went down in.
static Boolean track_part(WindowRef window, int16_t part) {
    Point mouse = {0, 0};
    carbon_GetGlobalMouse(&mouse);
    while (carbon_track_mouse(&mouse)) {}
    int16_t found = part_at(window, mouse);
    return found == part || ((part == inZoomIn || part == inZoomOut) && (found == inZoomIn || found == inZoomOut));
}

Boolean carbon_TrackGoAway(WindowRef window, Point point) CARBON_SYMBOL(TrackGoAway);
Boolean carbon_TrackGoAway(WindowRef window, Point point) {
    (void)point;
    return (window = carbon_window_from(window)) ? track_part(window, inGoAway) : 0;
}

Boolean carbon_TrackBox(WindowRef window, Point point, int16_t part) CARBON_SYMBOL(TrackBox);
Boolean carbon_TrackBox(WindowRef window, Point point, int16_t part) {
    (void)point;
    return (window = carbon_window_from(window)) ? track_part(window, part) : 0;
}

/// A region dragged by the mouse: how far it went, the vertical in the high
/// word, or 0x80008000 if it was let go outside the slop rectangle. The
/// gray outline a Mac drew on the desktop has nowhere to be drawn; the
/// action procedure is still called as the mouse moves.
long carbon_DragGrayRgn(RgnHandle region, Point start, const Rect *limit, const Rect *slop, int16_t axis, void *action) CARBON_SYMBOL(DragGrayRgn);
long carbon_DragGrayRgn(RgnHandle region, Point start, const Rect *limit, const Rect *slop, int16_t axis, void *action) {
    (void)region;
    Point mouse = start;
    carbon_LocalToGlobal(&mouse);
    Point origin = {(int16_t)(mouse.v - start.v), (int16_t)(mouse.h - start.h)}, local = start;
    while (carbon_track_mouse(&mouse)) {
        local = (Point){(int16_t)(mouse.v - origin.v), (int16_t)(mouse.h - origin.h)};
        if (action) ((void (*)(void))action)();
    }
    local = (Point){(int16_t)(mouse.v - origin.v), (int16_t)(mouse.h - origin.h)};
    if (slop && !point_in(local, slop)) return (long)0x80008000;
    // Inside the slop but outside the limit, the region stops at the limit.
    if (limit) {
        if (local.h < limit->left) local.h = limit->left;
        if (local.h > limit->right) local.h = limit->right;
        if (local.v < limit->top) local.v = limit->top;
        if (local.v > limit->bottom) local.v = limit->bottom;
    }
    int16_t dh = axis == 2 ? 0 : (int16_t)(local.h - start.h), dv = axis == 1 ? 0 : (int16_t)(local.v - start.v);   // vAxisOnly, hAxisOnly
    return ((long)(uint16_t)dv << 16) | (uint16_t)dh;
}

long carbon_DragTheRgn(RgnHandle region, Point start, const Rect *limit, const Rect *slop, int16_t axis, void *action) CARBON_SYMBOL(DragTheRgn);
long carbon_DragTheRgn(RgnHandle region, Point start, const Rect *limit, const Rect *slop, int16_t axis, void *action) {
    return carbon_DragGrayRgn(region, start, limit, slop, axis, action);
}

// MARK: Scrolling and updates

OSStatus carbon_ScrollWindowRect(WindowRef window, const Rect *rect, int16_t dh, int16_t dv, uint32_t options, RgnHandle exposed) CARBON_SYMBOL(ScrollWindowRect);
OSStatus carbon_ScrollWindowRect(WindowRef window, const Rect *rect, int16_t dh, int16_t dv, uint32_t options, RgnHandle exposed) {
    (void)options;   // there is no update region to add the exposed part to
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!rect) return paramErr;
    CGrafPtr saved = carbon_current_port();
    carbon_SetPort(window->port);
    RgnHandle update = exposed ? exposed : carbon_region_new(&(Rect){0, 0, 0, 0});
    carbon_ScrollRect(rect, dh, dv, update);
    if (!exposed) carbon_region_dispose(update);
    carbon_SetPort(saved);
    carbon_port_flush(window->port);
    return noErr;
}

OSStatus carbon_ScrollWindowRegion(WindowRef window, RgnHandle region, int16_t dh, int16_t dv, uint32_t options, RgnHandle exposed) CARBON_SYMBOL(ScrollWindowRegion);
OSStatus carbon_ScrollWindowRegion(WindowRef window, RgnHandle region, int16_t dh, int16_t dv, uint32_t options, RgnHandle exposed) {
    if (!region) return paramErr;
    // The region's bounds are what moves: its rectangles all lie in them.
    int32_t count = 0;
    Rect *rects = carbon_region_rects(region, &count);
    if (!rects || count <= 0) { free(rects); return noErr; }
    Rect bounds = rects[0];
    for (int32_t index = 1; index < count; index++) {
        if (rects[index].top < bounds.top) bounds.top = rects[index].top;
        if (rects[index].left < bounds.left) bounds.left = rects[index].left;
        if (rects[index].bottom > bounds.bottom) bounds.bottom = rects[index].bottom;
        if (rects[index].right > bounds.right) bounds.right = rects[index].right;
    }
    free(rects);
    return carbon_ScrollWindowRect(window, &bounds, dh, dv, options, exposed);
}

OSStatus carbon_ValidWindowRgn(WindowRef window, RgnHandle region) CARBON_SYMBOL(ValidWindowRgn);
OSStatus carbon_ValidWindowRgn(WindowRef window, RgnHandle region) {
    return change_update(window, region, false);
}

Boolean carbon_IsWindowUpdatePending(WindowRef window) CARBON_SYMBOL(IsWindowUpdatePending);
Boolean carbon_IsWindowUpdatePending(WindowRef window) {
    return carbon_window_from(window) && window->updateRegion != NULL;
}


void carbon_CalcVis(WindowRef window) CARBON_SYMBOL(CalcVis);
void carbon_CalcVis(WindowRef window) {
    // All of a window's content is its visible region.
    if ((window = carbon_window_from(window)) && window->port->visible) carbon_region_set(window->port->visible, &window->port->portRect);
}

void carbon_CalcVisBehind(WindowRef start, RgnHandle clobbered) CARBON_SYMBOL(CalcVisBehind);
void carbon_CalcVisBehind(WindowRef start, RgnHandle clobbered) {
    (void)clobbered;
    for (carbon_window *window = carbon_window_from(start); window; window = window->next) carbon_CalcVis(window);
}

void carbon_ClipAbove(WindowRef window) CARBON_SYMBOL(ClipAbove);
void carbon_ClipAbove(WindowRef window) { (void)window; }

/// Paints a window's content its background color where a region covers it.
void carbon_PaintOne(WindowRef window, RgnHandle clobbered) CARBON_SYMBOL(PaintOne);
void carbon_PaintOne(WindowRef window, RgnHandle clobbered) {
    (void)clobbered;
    if (!(window = carbon_window_from(window))) return;
    void carbon_EraseRect(const Rect *) __asm__("_EraseRect");
    CGrafPtr saved = carbon_current_port();
    carbon_SetPort(window->port);
    carbon_EraseRect(&window->port->portRect);
    carbon_SetPort(saved);
    carbon_port_flush(window->port);
}

void carbon_PaintBehind(WindowRef start, RgnHandle clobbered) CARBON_SYMBOL(PaintBehind);
void carbon_PaintBehind(WindowRef start, RgnHandle clobbered) {
    for (carbon_window *window = carbon_window_from(start); window; window = window->next)
        if (window->visible) carbon_PaintOne(window, clobbered);
}

// MARK: Groups

static bool group_valid(carbon_window_group *group) {
    for (carbon_window_group *other = groups; other; other = other->next)
        if (other == group) return true;
    return false;
}

OSStatus carbon_GetWindowGroupAttributes(carbon_window_group *group, uint32_t *attributes) CARBON_SYMBOL(GetWindowGroupAttributes);
OSStatus carbon_GetWindowGroupAttributes(carbon_window_group *group, uint32_t *attributes) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    if (!attributes) return paramErr;
    *attributes = group->attributes;
    return noErr;
}

OSStatus carbon_ChangeWindowGroupAttributes(carbon_window_group *group, uint32_t set, uint32_t clear) CARBON_SYMBOL(ChangeWindowGroupAttributes);
OSStatus carbon_ChangeWindowGroupAttributes(carbon_window_group *group, uint32_t set, uint32_t clear) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    group->attributes = (group->attributes | set) & ~clear;
    return noErr;
}

unsigned long carbon_GetWindowGroupRetainCount(carbon_window_group *group) CARBON_SYMBOL(GetWindowGroupRetainCount);
unsigned long carbon_GetWindowGroupRetainCount(carbon_window_group *group) { return group_valid(group) ? (unsigned long)group->retains : 0; }

OSStatus carbon_SetWindowGroupName(carbon_window_group *group, id name) CARBON_SYMBOL(SetWindowGroupName);
OSStatus carbon_SetWindowGroupName(carbon_window_group *group, id name) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    id copy = name ? SEND(name, "copy") : NULL;
    if (group->name) SEND(group->name, "release");
    group->name = copy;
    return noErr;
}

OSStatus carbon_CopyWindowGroupName(carbon_window_group *group, id *name) CARBON_SYMBOL(CopyWindowGroupName);
OSStatus carbon_CopyWindowGroupName(carbon_window_group *group, id *name) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    if (!name) return paramErr;
    *name = group->name ? SEND(group->name, "copy") : NULL;
    return noErr;
}

OSStatus carbon_SetWindowGroupOwner(carbon_window_group *group, WindowRef window) CARBON_SYMBOL(SetWindowGroupOwner);
OSStatus carbon_SetWindowGroupOwner(carbon_window_group *group, WindowRef window) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    // A group with windows in it already has its place.
    for (carbon_window *other = windows; other; other = other->next)
        if (other->group == group) return -5615;   // windowWrongStateErr
    group->owner = carbon_window_from(window);
    return noErr;
}

WindowRef carbon_GetWindowGroupOwner(carbon_window_group *group) CARBON_SYMBOL(GetWindowGroupOwner);
WindowRef carbon_GetWindowGroupOwner(carbon_window_group *group) { return group_valid(group) ? group->owner : NULL; }

OSStatus carbon_SetWindowGroupParent(carbon_window_group *group, carbon_window_group *parent) CARBON_SYMBOL(SetWindowGroupParent);
OSStatus carbon_SetWindowGroupParent(carbon_window_group *group, carbon_window_group *parent) {
    if (!group_valid(group) || (parent && !group_valid(parent))) return windowGroupInvalidErr;
    for (carbon_window_group *up = parent; up; up = up->parent)
        if (up == group) return paramErr;   // a group can't be inside itself
    group->parent = parent;
    return noErr;
}

carbon_window_group *carbon_GetWindowGroupParent(carbon_window_group *group) CARBON_SYMBOL(GetWindowGroupParent);
carbon_window_group *carbon_GetWindowGroupParent(carbon_window_group *group) { return group_valid(group) ? group->parent : NULL; }

/// The group after or before one among those with its parent.
carbon_window_group *carbon_GetWindowGroupSibling(carbon_window_group *group, Boolean next) CARBON_SYMBOL(GetWindowGroupSibling);
carbon_window_group *carbon_GetWindowGroupSibling(carbon_window_group *group, Boolean next) {
    if (!group_valid(group)) return NULL;
    if (next) {
        for (carbon_window_group *other = group->next; other; other = other->next)
            if (other->parent == group->parent) return other;
        return NULL;
    }
    carbon_window_group *previous = NULL;
    for (carbon_window_group *other = groups; other && other != group; other = other->next)
        if (other->parent == group->parent) previous = other;
    return previous;
}

/// The group every window of a class starts in, made the first time it is
/// asked for, at the class's level.
carbon_window_group *carbon_GetWindowGroupOfClass(uint32_t windowClass) CARBON_SYMBOL(GetWindowGroupOfClass);
carbon_window_group *carbon_GetWindowGroupOfClass(uint32_t windowClass) {
    static carbon_window_group *classes[21];
    if (windowClass < 1 || windowClass > 20 || !carbon_IsValidWindowClass(windowClass)) return NULL;
    if (!classes[windowClass]) {
        if (carbon_CreateWindowGroup(0, &classes[windowClass]) != noErr) return NULL;
        static const int32_t levels[21] = {0, 8, 8, 8, 8, 3, 0, 0, 3, 24, 102, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0};
        classes[windowClass]->level = levels[windowClass];
        classes[windowClass]->retains = 1 << 20;   // the Window Manager's own: never freed
    }
    return classes[windowClass];
}

OSStatus carbon_SetWindowGroupLevelOfType(carbon_window_group *group, uint32_t type, int32_t level) CARBON_SYMBOL(SetWindowGroupLevelOfType);
OSStatus carbon_SetWindowGroupLevelOfType(carbon_window_group *group, uint32_t type, int32_t level) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    if (type < 1 || type > 3) return paramErr;
    if (type == 1) return carbon_SetWindowGroupLevel(group, level);   // kWindowGroupLevelActive
    group->otherLevels[type - 2] = level;
    group->otherLevelSet[type - 2] = true;
    return noErr;
}

OSStatus carbon_GetWindowGroupLevelOfType(carbon_window_group *group, uint32_t type, int32_t *level) CARBON_SYMBOL(GetWindowGroupLevelOfType);
OSStatus carbon_GetWindowGroupLevelOfType(carbon_window_group *group, uint32_t type, int32_t *level) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    if (type < 1 || type > 3 || !level) return paramErr;
    // The inactive and promoted levels are the active one until they are set.
    *level = type > 1 && group->otherLevelSet[type - 2] ? group->otherLevels[type - 2] : group->level;
    return noErr;
}

static bool in_group(WindowRef window, carbon_window_group *group, uint32_t options) {
    if ((options & 2) && !window->visible) return false;   // kWindowGroupContentsVisible
    if (window->group == group) return true;
    if (!(options & 4)) return false;                      // kWindowGroupContentsRecurse
    for (carbon_window_group *up = window->group ? window->group->parent : NULL; up; up = up->parent)
        if (up == group) return true;
    return false;
}

/// A group's contents: its windows, front to back, and its groups unless
/// only the windows are asked for (kWindowGroupContentsReturnWindows).
static unsigned long group_contents(carbon_window_group *group, uint32_t options, unsigned long allowed, void **items) {
    unsigned long count = 0;
    for (carbon_window *window = windows; window; window = window->next)
        if (in_group(window, group, options)) {
            if (items && count < allowed) items[count] = window;
            count++;
        }
    if (!(options & 1))
        for (carbon_window_group *other = groups; other; other = other->next)
            if (other->parent == group) {
                if (items && count < allowed) items[count] = other;
                count++;
            }
    return count;
}

unsigned long carbon_CountWindowGroupContents(carbon_window_group *group, uint32_t options) CARBON_SYMBOL(CountWindowGroupContents);
unsigned long carbon_CountWindowGroupContents(carbon_window_group *group, uint32_t options) {
    return group_valid(group) ? group_contents(group, options, 0, NULL) : 0;
}

OSStatus carbon_GetWindowGroupContents(carbon_window_group *group, uint32_t options, unsigned long allowed, unsigned long *count, void **items)
    CARBON_SYMBOL(GetWindowGroupContents);
OSStatus carbon_GetWindowGroupContents(carbon_window_group *group, uint32_t options, unsigned long allowed, unsigned long *count, void **items) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    unsigned long found = group_contents(group, options, allowed, items);
    if (count) *count = found;
    return noErr;
}

OSStatus carbon_GetIndexedWindow(carbon_window_group *group, unsigned long index, uint32_t options, WindowRef *out) CARBON_SYMBOL(GetIndexedWindow);
OSStatus carbon_GetIndexedWindow(carbon_window_group *group, unsigned long index, uint32_t options, WindowRef *out) {
    if (!group_valid(group)) return windowGroupInvalidErr;
    if (!out || !index) return paramErr;
    *out = NULL;
    unsigned long at = 0;
    for (carbon_window *window = windows; window; window = window->next)
        if (in_group(window, group, options) && ++at == index) {
            *out = window;
            return noErr;
        }
    return errWindowNotFound;
}

OSStatus carbon_GetWindowIndex(WindowRef window, carbon_window_group *start, uint32_t options, unsigned long *index) CARBON_SYMBOL(GetWindowIndex);
OSStatus carbon_GetWindowIndex(WindowRef window, carbon_window_group *start, uint32_t options, unsigned long *index) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!index) return paramErr;
    if (!start) start = window->group;
    unsigned long at = 0;
    for (carbon_window *other = windows; other; other = other->next) {
        if (start ? !in_group(other, start, options) : ((options & 2) && !other->visible)) continue;
        at++;
        if (other == window) {
            *index = at;
            return noErr;
        }
    }
    return errWindowNotFound;
}

OSStatus carbon_SendWindowGroupBehind(carbon_window_group *group, carbon_window_group *behind) CARBON_SYMBOL(SendWindowGroupBehind);
OSStatus carbon_SendWindowGroupBehind(carbon_window_group *group, carbon_window_group *behind) {
    if (!group_valid(group) || (behind && !group_valid(behind))) return windowGroupInvalidErr;
    // Each of the group's windows goes behind the last of the other's.
    WindowRef last = NULL;
    for (carbon_window *window = windows; window; window = window->next)
        if (behind && window->group == behind) last = window;
    WindowRef members[256];
    int count = 0;
    for (carbon_window *window = windows; window && count < 256; window = window->next)
        if (window->group == group) members[count++] = window;
    for (int index = 0; index < count; index++) {
        carbon_SendBehind(members[index], last);
        if (last) last = members[index];
    }
    return noErr;
}

// MARK: Making windows from resources and definitions

/// GetNewWindow's: a 'WIND' resource is the window's bounds, its procID,
/// whether it is visible and has a close box, its refCon and its title.
static WindowRef new_from_resource(int16_t identifier, WindowRef behind) {
    Handle resource = carbon_GetResource(0x57494e44, identifier);   // 'WIND'
    if (!resource || !*resource) return NULL;
    const uint8_t *data = (const uint8_t *)*resource;
    Rect bounds = {(int16_t)(data[0] << 8 | data[1]), (int16_t)(data[2] << 8 | data[3]),
                   (int16_t)(data[4] << 8 | data[5]), (int16_t)(data[6] << 8 | data[7])};
    int16_t procID = (int16_t)(data[8] << 8 | data[9]);
    Boolean visible = (data[10] | data[11]) != 0, goAway = (data[12] | data[13]) != 0;
    long refCon = (long)((uint32_t)data[14] << 24 | (uint32_t)data[15] << 16 | (uint32_t)data[16] << 8 | data[17]);
    WindowRef window = carbon_NewCWindow(NULL, &bounds, data + 18, visible, procID, behind, goAway, refCon);
    if (window) window->variant = procID & 15;
    return window;
}

WindowRef carbon_GetNewWindow(int16_t identifier, void *storage, WindowRef behind) CARBON_SYMBOL(GetNewWindow);
WindowRef carbon_GetNewWindow(int16_t identifier, void *storage, WindowRef behind) {
    (void)storage;
    return new_from_resource(identifier, behind);
}

WindowRef carbon_GetNewCWindow(int16_t identifier, void *storage, WindowRef behind) CARBON_SYMBOL(GetNewCWindow);
WindowRef carbon_GetNewCWindow(int16_t identifier, void *storage, WindowRef behind) {
    (void)storage;
    return new_from_resource(identifier, behind);
}

/// A window definition as a program gives one: a procedure, a class ID or a
/// root view. The frame it would draw is AppKit's here, so a custom window
/// is a window with no frame of its own, which the definition's messages
/// are never sent to draw; it is kept, and the window is the program's to fill.
typedef struct { uint32_t type; void *definition; } WindowDefSpec;

static struct { int16_t identifier; WindowDefSpec spec; } definitions[64];
static int definition_count;

OSStatus carbon_RegisterWindowDefinition(int16_t identifier, const WindowDefSpec *spec) CARBON_SYMBOL(RegisterWindowDefinition);
OSStatus carbon_RegisterWindowDefinition(int16_t identifier, const WindowDefSpec *spec) {
    if (!spec) return paramErr;
    for (int index = 0; index < definition_count; index++)
        if (definitions[index].identifier == identifier) {
            definitions[index].spec = *spec;
            return noErr;
        }
    if (definition_count == 64) return memFullErr;
    definitions[definition_count].identifier = identifier;
    definitions[definition_count++].spec = *spec;
    return noErr;
}

OSStatus carbon_CreateCustomWindow(const WindowDefSpec *spec, uint32_t windowClass, uint32_t attributes, const Rect *bounds, WindowRef *out)
    CARBON_SYMBOL(CreateCustomWindow);
OSStatus carbon_CreateCustomWindow(const WindowDefSpec *spec, uint32_t windowClass, uint32_t attributes, const Rect *bounds, WindowRef *out) {
    if (!spec || !bounds || !out) return paramErr;
    if (!carbon_IsValidWindowClass(windowClass)) return errUnrecognizedWindowClass;
    OSStatus status = carbon_CreateNewWindow(windowClass, attributes | (1u << 9), bounds, out);
    if (status == noErr && spec->type == 3) { // kWindowDefHIView
        status = carbon_attach_window_frame(*out, spec->definition);
        if (status != noErr) {
            carbon_DisposeWindow(*out);
            *out = NULL;
            return status;
        }
    }
    if (status == noErr) (*out)->definition = spec->definition;
    return status;
}

OSStatus carbon_ReshapeCustomWindow(WindowRef window) CARBON_SYMBOL(ReshapeCustomWindow);
OSStatus carbon_ReshapeCustomWindow(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    SEND(window->nswindow, "invalidateShadow");
    return noErr;
}

OSStatus carbon_HIWindowCreate(uint32_t windowClass, const int *attributes, const WindowDefSpec *spec, uint32_t space, const HIRect *bounds,
                               WindowRef *out) CARBON_SYMBOL(HIWindowCreate);
OSStatus carbon_HIWindowCreate(uint32_t windowClass, const int *attributes, const WindowDefSpec *spec, uint32_t space, const HIRect *bounds,
                               WindowRef *out) {
    (void)space;
    if (!bounds || !out) return paramErr;
    if (!carbon_IsValidWindowClass(windowClass)) return errUnrecognizedWindowClass;
    uint32_t low = 0, high = 0;
    for (const int *attribute = attributes; attribute && *attribute; attribute++) {
        if (*attribute < 1 || *attribute > 64) return paramErr;
        if (*attribute <= 32) low |= 1u << (*attribute - 1); else high |= 1u << (*attribute - 33);
    }
    Rect rect = rect_from(*bounds);
    OSStatus status = spec ? carbon_CreateCustomWindow(spec, windowClass, low, &rect, out) : carbon_CreateNewWindow(windowClass, low, &rect, out);
    if (status == noErr) (*out)->attributesHigh = high;
    return status;
}

/// The Window menu every application has: Minimize, Zoom and Bring All to
/// Front, with their commands, which the windows' own handlers answer.
OSStatus carbon_CreateStandardWindowMenu(uint32_t options, MenuRef *out) CARBON_SYMBOL(CreateStandardWindowMenu);
OSStatus carbon_CreateStandardWindowMenu(uint32_t options, MenuRef *out) {
    (void)options;
    if (!out) return paramErr;
    OSStatus status = carbon_CreateNewMenu(0, 0, out);
    if (status != noErr) return status;
    carbon_SetMenuTitleWithCFString(*out, carbon_string("Window"));
    carbon_AppendMenuItemTextWithCFString(*out, carbon_string("Minimize"), 0, 0x6d696e69, NULL);            // 'mini'
    carbon_AppendMenuItemTextWithCFString(*out, carbon_string("Zoom"), 0, 0x7a6f6f6d, NULL);                // 'zoom'
    carbon_AppendMenuItemTextWithCFString(*out, carbon_string("-"), 1u << 6, 0, NULL);                      // a separator
    carbon_AppendMenuItemTextWithCFString(*out, carbon_string("Bring All to Front"), 0, 0x62667274, NULL);  // 'bfrt'
    return noErr;
}

// A window as a Collection, and from a 'wind' resource, which is one
// flattened: the Collection Manager isn't here to read or write either.
OSStatus carbon_StoreWindowIntoCollection(WindowRef window, void *collection) CARBON_SYMBOL(StoreWindowIntoCollection);
OSStatus carbon_StoreWindowIntoCollection(WindowRef window, void *collection) {
    if (!carbon_window_from(window)) return errInvalidWindowRef;
    return collection ? unimpErr : paramErr;
}

OSStatus carbon_CreateWindowFromCollection(void *collection, WindowRef *out) CARBON_SYMBOL(CreateWindowFromCollection);
OSStatus carbon_CreateWindowFromCollection(void *collection, WindowRef *out) {
    if (out) *out = NULL;
    return collection && out ? unimpErr : paramErr;
}

OSStatus carbon_CreateWindowFromResource(int16_t identifier, WindowRef *out) CARBON_SYMBOL(CreateWindowFromResource);
OSStatus carbon_CreateWindowFromResource(int16_t identifier, WindowRef *out) {
    if (!out) return paramErr;
    *out = NULL;
    Handle resource = carbon_GetResource(0x77696e64, identifier);   // 'wind'
    return resource ? unimpErr : resNotFound;
}

// A window's shape as an HIShape, which nothing here makes yet.
OSStatus carbon_HIWindowCopyShape(WindowRef window, uint16_t region, uint32_t space, void **shape) CARBON_SYMBOL(HIWindowCopyShape);
OSStatus carbon_HIWindowCopyShape(WindowRef window, uint16_t region, uint32_t space, void **shape) {
    (void)region; (void)space;
    if (shape) *shape = NULL;
    return carbon_window_from(window) ? unimpErr : errInvalidWindowRef;
}

OSStatus carbon_HIWindowCopyAvailablePositioningShape(uint32_t display, uint32_t space, void **shape) CARBON_SYMBOL(HIWindowCopyAvailablePositioningShape);
OSStatus carbon_HIWindowCopyAvailablePositioningShape(uint32_t display, uint32_t space, void **shape) {
    (void)display; (void)space;
    if (shape) *shape = NULL;
    return unimpErr;
}

OSStatus carbon_HMInstallWindowContentCallback(WindowRef, void *) CARBON_SYMBOL(HMInstallWindowContentCallback);
OSStatus carbon_HMInstallWindowContentCallback(WindowRef window, void *callback) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window->helpCallback = callback;
    return noErr;
}

OSErr carbon_InstallTrackingHandler(void *, WindowRef, void *) CARBON_SYMBOL(InstallTrackingHandler);
OSErr carbon_InstallTrackingHandler(void *handler, WindowRef window, void *data) {
    if (!(window = carbon_window_from(window)) || !handler) return paramErr;
    if (window->dragTracking) return -1859;
    window->dragTracking = handler;
    window->dragTrackingData = data;
    return noErr;
}

OSErr carbon_RemoveTrackingHandler(void *, WindowRef) CARBON_SYMBOL(RemoveTrackingHandler);
OSErr carbon_RemoveTrackingHandler(void *handler, WindowRef window) {
    if (!(window = carbon_window_from(window)) || !handler) return paramErr;
    if (window->dragTracking != handler) return -1856;
    window->dragTracking = window->dragTrackingData = NULL;
    return noErr;
}

OSErr carbon_InstallReceiveHandler(void *, WindowRef, void *) CARBON_SYMBOL(InstallReceiveHandler);
OSErr carbon_InstallReceiveHandler(void *handler, WindowRef window, void *data) {
    if (!(window = carbon_window_from(window)) || !handler) return paramErr;
    if (window->dragReceive) return -1859;
    window->dragReceive = handler;
    window->dragReceiveData = data;
    return noErr;
}

OSErr carbon_RemoveReceiveHandler(void *, WindowRef) CARBON_SYMBOL(RemoveReceiveHandler);
OSErr carbon_RemoveReceiveHandler(void *handler, WindowRef window) {
    if (!(window = carbon_window_from(window)) || !handler) return paramErr;
    if (window->dragReceive != handler) return -1856;
    window->dragReceive = window->dragReceiveData = NULL;
    return noErr;
}
