// QuickDraw: rectangles, color ports and
// offscreen graphics worlds over memory of their own, the colors and pen
// they draw with, the main graphics device, and CopyBits between pixel
// maps. Pixels are QuickDraw's on Intel too: 32-bit ones are ARGB and
// 16-bit ones xRGB 1-5-5-5, each big-endian. A window's port is shown in
// its content view when the program flushes it (QDFlushPortBuffer).

#include "PerryCarbon.h"

#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// MARK: - Rectangles

void carbon_SetRect(Rect *rect, int16_t left, int16_t top, int16_t right, int16_t bottom) CARBON_SYMBOL(SetRect);
void carbon_SetRect(Rect *rect, int16_t left, int16_t top, int16_t right, int16_t bottom) {
    rect->left = left;
    rect->top = top;
    rect->right = right;
    rect->bottom = bottom;
}

void carbon_OffsetRect(Rect *rect, int16_t dh, int16_t dv) CARBON_SYMBOL(OffsetRect);
void carbon_OffsetRect(Rect *rect, int16_t dh, int16_t dv) {
    rect->left += dh;
    rect->right += dh;
    rect->top += dv;
    rect->bottom += dv;
}

Boolean carbon_EmptyRect(const Rect *rect) CARBON_SYMBOL(EmptyRect);
Boolean carbon_EmptyRect(const Rect *rect) { return rect->right <= rect->left || rect->bottom <= rect->top; }

Boolean carbon_EqualRect(const Rect *a, const Rect *b) CARBON_SYMBOL(EqualRect);
Boolean carbon_EqualRect(const Rect *a, const Rect *b) {
    return a->left == b->left && a->top == b->top && a->right == b->right && a->bottom == b->bottom;
}

Boolean carbon_SectRect(const Rect *a, const Rect *b, Rect *out) CARBON_SYMBOL(SectRect);
Boolean carbon_SectRect(const Rect *a, const Rect *b, Rect *out) {
    Rect result = {
        a->top > b->top ? a->top : b->top, a->left > b->left ? a->left : b->left,
        a->bottom < b->bottom ? a->bottom : b->bottom, a->right < b->right ? a->right : b->right,
    };
    if (carbon_EmptyRect(&result)) result = (Rect){0, 0, 0, 0};
    *out = result;
    return !carbon_EmptyRect(&result);
}

void carbon_UnionRect(const Rect *a, const Rect *b, Rect *out) CARBON_SYMBOL(UnionRect);
void carbon_UnionRect(const Rect *a, const Rect *b, Rect *out) {
    Rect result = {
        a->top < b->top ? a->top : b->top, a->left < b->left ? a->left : b->left,
        a->bottom > b->bottom ? a->bottom : b->bottom, a->right > b->right ? a->right : b->right,
    };
    *out = result;
}

void carbon_InsetRect(Rect *rect, int16_t dh, int16_t dv) CARBON_SYMBOL(InsetRect);
void carbon_InsetRect(Rect *rect, int16_t dh, int16_t dv) {
    rect->left += dh;
    rect->right -= dh;
    rect->top += dv;
    rect->bottom -= dv;
}

Boolean carbon_EqualPt(Point first, Point second) CARBON_SYMBOL(EqualPt);
Boolean carbon_EqualPt(Point first, Point second) { return first.v == second.v && first.h == second.h; }

/// AddPt and SubPt: the destination point, with the source's coordinates
/// added to its own or taken from them.
void carbon_AddPt(Point source, Point *destination) CARBON_SYMBOL(AddPt);
void carbon_AddPt(Point source, Point *destination) {
    if (!destination) return;
    destination->v = (int16_t)(destination->v + source.v);
    destination->h = (int16_t)(destination->h + source.h);
}

void carbon_SubPt(Point source, Point *destination) CARBON_SYMBOL(SubPt);
void carbon_SubPt(Point source, Point *destination) {
    if (!destination) return;
    destination->v = (int16_t)(destination->v - source.v);
    destination->h = (int16_t)(destination->h - source.h);
}

Boolean carbon_PtInRect(Point point, const Rect *rect) CARBON_SYMBOL(PtInRect);
Boolean carbon_PtInRect(Point point, const Rect *rect) {
    return point.h >= rect->left && point.h < rect->right && point.v >= rect->top && point.v < rect->bottom;
}

/// The point, moved into the rectangle: its vertical change in the high
/// word, its horizontal in the low.
int32_t carbon_PinRect(const Rect *rect, Point point) CARBON_SYMBOL(PinRect);
int32_t carbon_PinRect(const Rect *rect, Point point) {
    int16_t h = point.h, v = point.v;
    if (h < rect->left) h = rect->left;
    if (h >= rect->right) h = rect->right - 1;
    if (v < rect->top) v = rect->top;
    if (v >= rect->bottom) v = rect->bottom - 1;
    return ((int32_t)(uint16_t)v << 16) | (uint16_t)h;
}

// MARK: - Pixel maps

CTabHandle carbon_GetCTable(int16_t identifier) CARBON_SYMBOL(GetCTable);
void carbon_DisposeCTable(CTabHandle table) CARBON_SYMBOL(DisposeCTable);

static PixMapHandle pixmap_new(int width, int height, int depth, void *pixels, long rowBytes) {
    PixMapHandle handle = malloc(sizeof *handle);
    PixMap *pixmap = calloc(1, sizeof *pixmap);
    if (!handle || !pixmap) {
        free(handle);
        free(pixmap);
        return NULL;
    }
    if (depth != 16) depth = 32;
    if (!rowBytes) rowBytes = ((long)width * (depth / 8) + 15) & ~15L;
    pixmap->baseAddr = pixels;
    pixmap->rowBytes = (int16_t)(0x8000 | (rowBytes & 0x3fff));
    pixmap->bounds = (Rect){0, 0, (int16_t)height, (int16_t)width};
    pixmap->hRes = pixmap->vRes = 72 << 16;
    pixmap->pixelType = 16;           // RGBDirect
    pixmap->pixelSize = (int16_t)depth;
    pixmap->cmpCount = 3;
    pixmap->cmpSize = depth == 32 ? 8 : 5;
    pixmap->pixelFormat = depth == 32 ? 0x20 : 0x10;   // k32ARGBPixelFormat, k16BE555PixelFormat
    pixmap->pmTable = carbon_GetCTable(8);
    *handle = pixmap;
    return handle;
}

static long row_bytes(const PixMap *pixmap) { return pixmap->rowBytes & 0x3fff; }

// MARK: - Graphics devices

GDHandle carbon_main_device(void) {
    static GDHandle device;
    if (device) return device;
    int width = 1920, height = 1080;
    size_t (*pixels_wide)(uint32_t) = (size_t (*)(uint32_t))carbon_function(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", "_CGDisplayPixelsWide");
    size_t (*pixels_high)(uint32_t) = (size_t (*)(uint32_t))carbon_function(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", "_CGDisplayPixelsHigh");
    if (pixels_wide && pixels_high) {
        width = (int)pixels_wide(1);
        height = (int)pixels_high(1);
    }
    GDPtr record = calloc(1, sizeof *record);
    device = malloc(sizeof *device);
    record->gdType = 2;               // directType
    record->gdFlags = (int16_t)0xb801;   // screen, main screen, active, ram-based
    record->gdPMap = pixmap_new(width, height, 32, NULL, 0);
    record->gdRect = (Rect){0, 0, (int16_t)height, (int16_t)width};
    record->gdMode = 0x80;
    *device = record;
    return device;
}

static GDHandle current_device;

GDHandle carbon_GetMainDevice(void) CARBON_SYMBOL(GetMainDevice);
GDHandle carbon_GetMainDevice(void) { return carbon_main_device(); }

/// The Display Manager's device of a display: the main device, the one
/// display there is.
OSErr carbon_DMGetGDeviceByDisplayID(uint32_t display, GDHandle *device, Boolean failToMain) CARBON_SYMBOL(DMGetGDeviceByDisplayID);
OSErr carbon_DMGetGDeviceByDisplayID(uint32_t display, GDHandle *device, Boolean failToMain) {
    (void)display; (void)failToMain;
    if (!device) return paramErr;
    *device = carbon_main_device();
    return noErr;
}

/// The display of a device: the main one. Mac OS X's display IDs are
/// opaque and large, never 1, which Age of Empires III starts its search
/// for a display it has seen with, as none: one as a Mac's might be.
OSErr carbon_DMGetDisplayIDByGDevice(GDHandle device, uint32_t *display, Boolean failToMain)
    CARBON_SYMBOL(DMGetDisplayIDByGDevice);
OSErr carbon_DMGetDisplayIDByGDevice(GDHandle device, uint32_t *display, Boolean failToMain) {
    (void)device; (void)failToMain;
    if (!display) return paramErr;
    *display = 0x04280A80;
    return noErr;
}

// The Display Manager's lists of a display's modes: the common sizes up to
// the screen's and the screen's own, at 60 Hz, each in 16 and 32 bits. A
// mode reaches a list's iterator as a DMDisplayModeListEntryRec, whose
// resolution, timing and depth records are laid out as the Display
// Manager's (and Age of Empires III reads them).
enum { kDMNotFoundErr = -6229 };

#pragma pack(push, 2)
typedef struct {
    void *vpBaseOffset;
    int16_t vpRowBytes;
    Rect vpBounds;
    int16_t vpVersion, vpPackType;
    int32_t vpPackSize, vpHRes, vpVRes;
    int16_t vpPixelType, vpPixelSize, vpCmpCount, vpCmpSize;
    int32_t vpPlaneBytes;
} VPBlock;
#pragma pack(pop)

_Static_assert(sizeof(void *) != 4 || offsetof(VPBlock, vpPixelSize) == 0x20, "VPBlock's vpPixelSize is at 0x20");

typedef struct {
    uint32_t csPreviousDisplayModeID, csDisplayModeID, csHorizontalPixels, csVerticalLines;
    int32_t csRefreshRate;
    uint32_t csMaxDepthMode, csResolutionFlags, csReserved;
} VDResolutionInfoRec;

typedef struct { uint32_t csTimingMode, csTimingReserved, csTimingFormat, csTimingData, csTimingFlags; } VDTimingInfoRec;
typedef struct { void *depthSwitchInfo; VPBlock *depthVPBlock; uint32_t depthFlags, depthReserved1, depthReserved2; } DMDepthInfoRec;
typedef struct { uint32_t depthBlockCount; DMDepthInfoRec *depthVPBlock; uint32_t depthBlockFlags, depthBlockReserved1, depthBlockReserved2; } DMDepthInfoBlockRec;

typedef struct {
    uint32_t displayModeFlags;
    void *displayModeSwitchInfo;
    VDResolutionInfoRec *displayModeResolutionInfo;
    VDTimingInfoRec *displayModeTimingInfo;
    DMDepthInfoBlockRec *displayModeDepthBlockInfo;
    uint32_t displayModeVersion;
    unsigned char *displayModeName;
    void *displayModeDisplayInfo;
} DMDisplayModeListEntryRec;

typedef struct {
    VDResolutionInfoRec resolution;
    VDTimingInfoRec timing;
    VPBlock pixels[2];
    DMDepthInfoRec depths[2];
    DMDepthInfoBlockRec depthBlock;
    unsigned char name[32];
    DMDisplayModeListEntryRec entry;
} display_mode;

typedef struct { uint32_t count; display_mode modes[16]; } display_mode_list;

static void add_mode(display_mode_list *list, uint32_t width, uint32_t height) {
    for (uint32_t index = 0; index < list->count; index++)
        if (list->modes[index].resolution.csHorizontalPixels == width && list->modes[index].resolution.csVerticalLines == height) return;
    if (list->count >= 16) return;
    display_mode *mode = &list->modes[list->count];
    mode->resolution = (VDResolutionInfoRec){0, 0x80 + list->count, width, height, 60 << 16, 2, 0, 0};
    for (int depth = 0; depth < 2; depth++) {
        int16_t bits = depth ? 32 : 16;
        mode->pixels[depth] = (VPBlock){NULL, (int16_t)(width * (uint32_t)bits / 8), {0, 0, (int16_t)height, (int16_t)width}, 0, 0, 0,
                                        72 << 16, 72 << 16, 16, bits, 3, depth ? 8 : 5, 0};
        mode->depths[depth] = (DMDepthInfoRec){NULL, &mode->pixels[depth], 0, 0, 0};
    }
    mode->depthBlock = (DMDepthInfoBlockRec){2, mode->depths, 0, 0, 0};
    mode->name[0] = (unsigned char)snprintf((char *)mode->name + 1, sizeof mode->name - 1, "%ux%u", width, height);
    mode->entry = (DMDisplayModeListEntryRec){1, NULL, &mode->resolution, &mode->timing, &mode->depthBlock, 0, mode->name, NULL};
    list->count++;
}

OSErr carbon_DMNewDisplayModeList(uint32_t display, uint32_t options, void *parameters, uint32_t *count, void **list)
    CARBON_SYMBOL(DMNewDisplayModeList);
OSErr carbon_DMNewDisplayModeList(uint32_t display, uint32_t options, void *parameters, uint32_t *count, void **list) {
    (void)display; (void)options; (void)parameters;
    display_mode_list *made = calloc(1, sizeof *made);
    if (!made) return memFullErr;
    GDHandle device = carbon_main_device();
    uint32_t screen_width = (uint32_t)((*device)->gdRect.right - (*device)->gdRect.left);
    uint32_t screen_height = (uint32_t)((*device)->gdRect.bottom - (*device)->gdRect.top);
    static const uint16_t sizes[][2] = {{640, 480}, {800, 600}, {1024, 768}, {1152, 864}, {1280, 720}, {1280, 800}, {1280, 1024},
                                        {1440, 900}, {1600, 900}, {1600, 1200}, {1680, 1050}, {1920, 1080}, {1920, 1200}};
    for (size_t index = 0; index < sizeof sizes / sizeof sizes[0]; index++)
        if (sizes[index][0] <= screen_width && sizes[index][1] <= screen_height) add_mode(made, sizes[index][0], sizes[index][1]);
    add_mode(made, screen_width, screen_height);
    if (count) *count = made->count;
    if (list) *list = made;
    else free(made);
    return noErr;
}

/// Calls the iterator with the list's mode at the index:
/// (userData, index, DMDisplayModeListEntryPtr).
OSErr carbon_DMGetIndexedDisplayModeFromList(void *list, uint32_t index, uint32_t options, void *iterator, void *userData)
    CARBON_SYMBOL(DMGetIndexedDisplayModeFromList);
OSErr carbon_DMGetIndexedDisplayModeFromList(void *list, uint32_t index, uint32_t options, void *iterator, void *userData) {
    (void)options;
    display_mode_list *modes = list;
    if (!modes || index >= modes->count) return kDMNotFoundErr;
    if (iterator) ((void (*)(void *, uint32_t, DMDisplayModeListEntryRec *))iterator)(userData, index, &modes->modes[index].entry);
    return noErr;
}

OSErr carbon_DMDisposeList(void *list) CARBON_SYMBOL(DMDisposeList);
OSErr carbon_DMDisposeList(void *list) {
    free(list);
    return noErr;
}

GDHandle carbon_GetGDevice(void) CARBON_SYMBOL(GetGDevice);
GDHandle carbon_GetGDevice(void) { return current_device ? current_device : carbon_main_device(); }

void carbon_SetGDevice(GDHandle device) CARBON_SYMBOL(SetGDevice);
void carbon_SetGDevice(GDHandle device) { current_device = device; }

GDHandle carbon_GetDeviceList(void) CARBON_SYMBOL(GetDeviceList);
GDHandle carbon_GetDeviceList(void) { return carbon_main_device(); }

GDHandle carbon_GetNextDevice(GDHandle device) CARBON_SYMBOL(GetNextDevice);
GDHandle carbon_GetNextDevice(GDHandle device) { (void)device; return NULL; }

/// The Display Manager's screens: the one display's device.
GDHandle carbon_DMGetFirstScreenDevice(Boolean activeOnly) CARBON_SYMBOL(DMGetFirstScreenDevice);
GDHandle carbon_DMGetFirstScreenDevice(Boolean activeOnly) {
    (void)activeOnly;
    return carbon_main_device();
}

GDHandle carbon_DMGetNextScreenDevice(GDHandle device, Boolean activeOnly) CARBON_SYMBOL(DMGetNextScreenDevice);
GDHandle carbon_DMGetNextScreenDevice(GDHandle device, Boolean activeOnly) {
    (void)device, (void)activeOnly;
    return NULL;
}

// MARK: - Ports

CGrafPtr carbon_port_new(int width, int height, int depth, void *pixels, long rowBytes) {
    CGrafPtr port = calloc(1, sizeof *port);
    if (!port) return NULL;
    port->magic = CARBON_PORT_MAGIC;
    port->ownsPixels = pixels == NULL;
    if (!pixels) {
        long stride = ((long)(width > 0 ? width : 1) * (depth == 16 ? 2 : 4) + 15) & ~15L;
        pixels = calloc((size_t)(height > 0 ? height : 1), (size_t)stride);
        rowBytes = stride;
    }
    port->pixmap = pixmap_new(width, height, depth, pixels, rowBytes);
    port->portRect = (Rect){0, 0, (int16_t)height, (int16_t)width};
    port->foreground = (RGBColor){0, 0, 0};
    port->background = (RGBColor){0xffff, 0xffff, 0xffff};
    port->clip = carbon_region_new(&(Rect){-32767, -32767, 32767, 32767});
    port->visible = carbon_region_new(&port->portRect);
    port->penSize = (Point){1, 1};
    port->penMode = 8;   // patCopy
    memset(port->penPattern, 0xff, sizeof port->penPattern);
    port->textSize = 12;
    port->textMode = 1;   // srcOr
    port->device = carbon_main_device();
    return port;
}

// A window port is presented as opaque, big-endian xRGB. Zeroed
// storage would cover the content view in black before the first update.
// Offscreen worlds and caller-supplied pixel buffers keep their contents.
void carbon_clear_window_pixels(CGrafPtr port) {
    if (!port || !port->window || !port->ownsPixels || !port->pixmap || !*port->pixmap) return;
    PixMap *map = *port->pixmap;
    int height = map->bounds.bottom - map->bounds.top;
    int width = map->bounds.right - map->bounds.left;
    size_t stride = map->rowBytes & 0x3fff;
    if (!map->baseAddr || map->pixelSize != 32 || height <= 0 || width <= 0 || (size_t)width * 4 > stride) return;
    RGBColor color = port->background;
    uint8_t pixel[] = {0, color.red >> 8, color.green >> 8, color.blue >> 8};
    uint8_t *base = (uint8_t *)map->baseAddr;
    for (int x = 0; x < width; x++) memcpy(base + x * 4, pixel, 4);
    for (int y = 1; y < height; y++) memcpy(base + y * stride, base, stride);
}

void carbon_port_resize(CGrafPtr port, int width, int height) {
    PixMap *pixmap = *port->pixmap;
    if (pixmap->bounds.right == width && pixmap->bounds.bottom == height) return;
    int depth = pixmap->pixelSize;
    long stride = ((long)(width > 0 ? width : 1) * (depth / 8) + 15) & ~15L;
    if (port->ownsPixels) {
        free(pixmap->baseAddr);
        pixmap->baseAddr = calloc((size_t)(height > 0 ? height : 1), (size_t)stride);
    }
    pixmap->rowBytes = (int16_t)(0x8000 | (stride & 0x3fff));
    pixmap->bounds = (Rect){0, 0, (int16_t)height, (int16_t)width};
    port->portRect = pixmap->bounds;
    carbon_region_set(port->visible, &port->portRect);
    carbon_clear_window_pixels(port);
}

void carbon_port_free(CGrafPtr port) {
    if (!port) return;
    if (port->ownsPixels) free((*port->pixmap)->baseAddr);
    carbon_DisposeCTable((*port->pixmap)->pmTable);
    free(*port->pixmap);
    free(port->pixmap);
    carbon_region_dispose(port->clip);
    carbon_region_dispose(port->visible);
    carbon_region_recording_free(port->recording);
    port->magic = 0;
    free(port);
}

static CGrafPtr current_port;

CGrafPtr carbon_current_port(void) {
    if (!current_port) current_port = carbon_port_new(1, 1, 32, NULL, 0);
    return current_port;
}

CGrafPtr carbon_GetQDGlobalsThePort(void) CARBON_SYMBOL(GetQDGlobalsThePort);
CGrafPtr carbon_GetQDGlobalsThePort(void) { return carbon_current_port(); }

static CGrafPtr port_from(void *pointer) {
    CGrafPtr port = pointer;
    return port && port->magic == CARBON_PORT_MAGIC ? port : NULL;
}

void carbon_GetPort(CGrafPtr *port) CARBON_SYMBOL(GetPort);
void carbon_GetPort(CGrafPtr *port) { if (port) *port = carbon_current_port(); }

void carbon_SetPort(CGrafPtr port) CARBON_SYMBOL(SetPort);
void carbon_SetPort(CGrafPtr port) { if (!port || port_from(port)) current_port = port; }

Boolean carbon_QDSwapPort(CGrafPtr port, CGrafPtr *old) CARBON_SYMBOL(QDSwapPort);
Boolean carbon_QDSwapPort(CGrafPtr port, CGrafPtr *old) {
    CGrafPtr previous = carbon_current_port();
    if (old) *old = previous;
    carbon_SetPort(port);
    return previous != port;
}

void carbon_GetGWorld(CGrafPtr *port, GDHandle *device) CARBON_SYMBOL(GetGWorld);
void carbon_GetGWorld(CGrafPtr *port, GDHandle *device) {
    if (port) *port = carbon_current_port();
    if (device) *device = carbon_GetGDevice();
}

void carbon_SetGWorld(CGrafPtr port, GDHandle device) CARBON_SYMBOL(SetGWorld);
void carbon_SetGWorld(CGrafPtr port, GDHandle device) {
    carbon_SetPort(port);
    if (device) current_device = device;
}

Rect *carbon_GetPortBounds(CGrafPtr port, Rect *bounds) CARBON_SYMBOL(GetPortBounds);
Rect *carbon_GetPortBounds(CGrafPtr port, Rect *bounds) {
    port = port_from(port);
    *bounds = port ? port->portRect : (Rect){0, 0, 0, 0};
    return bounds;
}

void carbon_SetPortBounds(CGrafPtr port, const Rect *bounds) CARBON_SYMBOL(SetPortBounds);
void carbon_SetPortBounds(CGrafPtr port, const Rect *bounds) {
    if ((port = port_from(port)) && bounds) port->portRect = *bounds;
}

PixMapHandle carbon_GetPortPixMap(CGrafPtr port) CARBON_SYMBOL(GetPortPixMap);
PixMapHandle carbon_GetPortPixMap(CGrafPtr port) { return (port = port_from(port)) ? port->pixmap : NULL; }

const BitMap *carbon_GetPortBitMapForCopyBits(CGrafPtr port) CARBON_SYMBOL(GetPortBitMapForCopyBits);
const BitMap *carbon_GetPortBitMapForCopyBits(CGrafPtr port) {
    return (port = port_from(port)) ? (const BitMap *)*port->pixmap : NULL;
}

RgnHandle carbon_GetPortClipRegion(CGrafPtr port, RgnHandle region) CARBON_SYMBOL(GetPortClipRegion);
RgnHandle carbon_GetPortClipRegion(CGrafPtr port, RgnHandle region) {
    if ((port = port_from(port)) && region) carbon_region_copy(port->clip, region);
    return region;
}

RgnHandle carbon_GetPortVisibleRegion(CGrafPtr port, RgnHandle region) CARBON_SYMBOL(GetPortVisibleRegion);
RgnHandle carbon_GetPortVisibleRegion(CGrafPtr port, RgnHandle region) {
    if ((port = port_from(port)) && region) carbon_region_copy(port->visible, region);
    return region;
}

void carbon_SetPortVisibleRegion(CGrafPtr port, RgnHandle region) CARBON_SYMBOL(SetPortVisibleRegion);
void carbon_SetPortVisibleRegion(CGrafPtr port, RgnHandle region) {
    if ((port = port_from(port)) && region && *region) carbon_region_copy(region, port->visible);
}

RgnHandle carbon_GetGrayRgn(void) CARBON_SYMBOL(GetGrayRgn);
RgnHandle carbon_GetGrayRgn(void) {
    static RgnHandle region;
    Rect screen = (*carbon_main_device())->gdRect;
    if (ui_menu_bar_visible()) screen.top += 22;
    if (!region) region = carbon_region_new(&screen);
    else carbon_region_set(region, &screen);
    return region;
}

// Match Graphite's port geometry. PortSize leaves pixel storage alone.
void carbon_PortSize(int16_t width, int16_t height) CARBON_SYMBOL(PortSize);
void carbon_PortSize(int16_t width, int16_t height) {
    CGrafPtr port = carbon_current_port();
    port->portRect.right = port->portRect.left + width;
    port->portRect.bottom = port->portRect.top + height;
}

void carbon_MovePortTo(int16_t left, int16_t top) CARBON_SYMBOL(MovePortTo);
void carbon_MovePortTo(int16_t left, int16_t top) {
    CGrafPtr port = carbon_current_port();
    Rect *pixels = &(*port->pixmap)->bounds;
    carbon_OffsetRect(pixels, port->portRect.left - left - pixels->left, port->portRect.top - top - pixels->top);
}

void carbon_SetOrigin(int16_t horizontal, int16_t vertical) CARBON_SYMBOL(SetOrigin);
void carbon_SetOrigin(int16_t horizontal, int16_t vertical) {
    CGrafPtr port = carbon_current_port();
    int16_t dh = horizontal - port->portRect.left, dv = vertical - port->portRect.top;
    carbon_OffsetRect(&port->portRect, dh, dv);
    carbon_OffsetRect(&(*port->pixmap)->bounds, dh, dv);
    carbon_region_offset(port->visible, dh, dv);
}

/// A context clipped to the port's rectangle. The port's point (h, v) is at
/// (h, height - v) in it wherever the port's origin is, as ClipCGContextToRegion
/// has it and as programs draw in a view, whose draw event moves the origin.
OSStatus carbon_CreateCGContextForPort(CGrafPtr port, void **context) CARBON_SYMBOL(CreateCGContextForPort);
OSStatus carbon_CreateCGContextForPort(CGrafPtr port, void **context) {
    OSStatus status = carbon_port_rows(port, 0, INT32_MAX, context);
    if (status != noErr) return status;
    port = port_from(port);
    const Rect *pixels = &(*port->pixmap)->bounds, *bounds = &port->portRect;
    int width = bounds->right - bounds->left, height = bounds->bottom - bounds->top;
    int h = -pixels->left, v = pixels->bottom - height;
    const char *graphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics";
    void (*translate)(void *, CGFloat, CGFloat) = carbon_function(graphics, "_CGContextTranslateCTM");
    void (*clip)(void *, const CGFloat *, size_t) = carbon_function(graphics, "_CGContextClipToRects");
    if (translate && (h || v)) translate(*context, h, v);
    const CGFloat box[4] = {bounds->left, height - bounds->bottom, width, height};
    if (clip && memcmp(pixels, bounds, sizeof *bounds)) clip(*context, box, 1);
    return noErr;
}

// A composited view can draw into just the affected rows. Keeping the
// original stride allows QuickDraw and CoreGraphics to share the pixels.
OSStatus carbon_port_rows(CGrafPtr port, int top, int bottom, void **context) {
    if (!context) return paramErr;
    *context = NULL;
    if (!(port = port_from(port))) return paramErr;
    PixMap *pixels = *port->pixmap;
    int width = pixels->bounds.right - pixels->bounds.left, height = pixels->bounds.bottom - pixels->bounds.top;
    if (width <= 0 || height <= 0 || !pixels->baseAddr) return paramErr;
    if (pixels->pixelSize != 32) return unimpErr;
    const char *graphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics";
    void *(*color_space)(void) = carbon_function(graphics, "_CGColorSpaceCreateDeviceRGB");
    void *(*bitmap)(void *, size_t, size_t, size_t, size_t, void *, uint32_t) =
        carbon_function(graphics, "_CGBitmapContextCreate");
    void (*release_space)(void *) = carbon_function(graphics, "_CGColorSpaceRelease");
    if (!color_space || !bitmap || !release_space) return unimpErr;
    void *space = color_space();
    if (!space) return memFullErr;
    size_t stride = pixels->rowBytes & 0x3fff;
    if (bottom > height) bottom = height;
    if (top >= 0 && top < bottom)
        *context = bitmap((uint8_t *)pixels->baseAddr + top * stride, width, bottom - top, 8, stride, space, 6 | (4u << 12));
    release_space(space);
    return *context ? noErr : memFullErr;
}

void carbon_GetClip(RgnHandle region) CARBON_SYMBOL(GetClip);
void carbon_GetClip(RgnHandle region) { if (region) carbon_region_copy(carbon_current_port()->clip, region); }

void carbon_SetClip(RgnHandle region) CARBON_SYMBOL(SetClip);
void carbon_SetClip(RgnHandle region) { if (region) carbon_region_copy(region, carbon_current_port()->clip); }

void carbon_ClipRect(const Rect *rect) CARBON_SYMBOL(ClipRect);
void carbon_ClipRect(const Rect *rect) { if (rect) carbon_region_set(carbon_current_port()->clip, rect); }

int16_t carbon_GetPortTextFont(CGrafPtr port) CARBON_SYMBOL(GetPortTextFont);
int16_t carbon_GetPortTextFont(CGrafPtr port) { return (port = port_from(port)) ? port->textFont : 0; }

int16_t carbon_GetPortTextFace(CGrafPtr port) CARBON_SYMBOL(GetPortTextFace);
int16_t carbon_GetPortTextFace(CGrafPtr port) { return (port = port_from(port)) ? port->textFace : 0; }

int16_t carbon_GetPortTextSize(CGrafPtr port) CARBON_SYMBOL(GetPortTextSize);
int16_t carbon_GetPortTextSize(CGrafPtr port) { return (port = port_from(port)) ? port->textSize : 12; }

void carbon_TextFont(int16_t font) CARBON_SYMBOL(TextFont);
void carbon_TextFont(int16_t font) { carbon_current_port()->textFont = font; }

void carbon_TextFace(int16_t face) CARBON_SYMBOL(TextFace);
void carbon_TextFace(int16_t face) { carbon_current_port()->textFace = face; }

void carbon_TextSize(int16_t size) CARBON_SYMBOL(TextSize);
void carbon_TextSize(int16_t size) { carbon_current_port()->textSize = size; }

void carbon_TextMode(int16_t mode) CARBON_SYMBOL(TextMode);
void carbon_TextMode(int16_t mode) { carbon_current_port()->textMode = mode; }

// MARK: - Colors

void carbon_RGBForeColor(const RGBColor *color) CARBON_SYMBOL(RGBForeColor);
void carbon_RGBForeColor(const RGBColor *color) { if (color) carbon_current_port()->foreground = *color; }

void carbon_RGBBackColor(const RGBColor *color) CARBON_SYMBOL(RGBBackColor);
void carbon_RGBBackColor(const RGBColor *color) { if (color) carbon_current_port()->background = *color; }

void carbon_GetForeColor(RGBColor *color) CARBON_SYMBOL(GetForeColor);
void carbon_GetForeColor(RGBColor *color) { if (color) *color = carbon_current_port()->foreground; }

void carbon_GetBackColor(RGBColor *color) CARBON_SYMBOL(GetBackColor);
void carbon_GetBackColor(RGBColor *color) { if (color) *color = carbon_current_port()->background; }

RGBColor *carbon_GetPortForeColor(CGrafPtr port, RGBColor *color) CARBON_SYMBOL(GetPortForeColor);
RGBColor *carbon_GetPortForeColor(CGrafPtr port, RGBColor *color) {
    if ((port = port_from(port)) && color) *color = port->foreground;
    return color;
}

RGBColor *carbon_GetPortBackColor(CGrafPtr port, RGBColor *color) CARBON_SYMBOL(GetPortBackColor);
RGBColor *carbon_GetPortBackColor(CGrafPtr port, RGBColor *color) {
    if ((port = port_from(port)) && color) *color = port->background;
    return color;
}

// The eight colors of the original QuickDraw, by their constants.
static RGBColor classic_color(int32_t color) {
    switch (color) {
    case 33: return (RGBColor){0, 0, 0};                 // blackColor
    case 30: return (RGBColor){0xffff, 0xffff, 0xffff};  // whiteColor
    case 205: return (RGBColor){0xDD6B, 0x08C2, 0x06A2};  // redColor
    case 341: return (RGBColor){0x0000, 0x8000, 0x11B0};  // greenColor
    case 409: return (RGBColor){0x0000, 0x0000, 0xD400};  // blueColor
    case 273: return (RGBColor){0x0241, 0xAB54, 0xEAFF};  // cyanColor
    case 137: return (RGBColor){0xF2D7, 0x0856, 0x84EC};  // magentaColor
    case 69: return (RGBColor){0xFC00, 0xF37D, 0x052F};  // yellowColor
    default: return (RGBColor){0, 0, 0};
    }
}

void carbon_ForeColor(int32_t color) CARBON_SYMBOL(ForeColor);
void carbon_ForeColor(int32_t color) { carbon_current_port()->foreground = classic_color(color); }

void carbon_BackColor(int32_t color) CARBON_SYMBOL(BackColor);
void carbon_BackColor(int32_t color) { carbon_current_port()->background = classic_color(color); }

// MARK: - Color tables and palettes

// Color tables are 8-bit gray ramps; direct pixels don't use them.
CTabHandle carbon_GetCTable(int16_t identifier) CARBON_SYMBOL(GetCTable);
CTabHandle carbon_GetCTable(int16_t identifier) {
    int count = identifier > 0 && identifier <= 8 ? 1 << identifier : 256;
    if (identifier > 32 && identifier <= 40) count = 1 << (identifier - 32);
    CTabHandle handle = malloc(sizeof *handle);
    ColorTable *table = calloc(1, sizeof(ColorTable) + sizeof(ColorSpec) * (size_t)count);
    if (!handle || !table) { free(handle); free(table); return NULL; }
    table->ctSize = (int16_t)(count - 1);
    for (int index = 0; index < count; index++) {
        uint16_t level = (uint16_t)(0xffff - index * (0xffff / (count > 1 ? count - 1 : 1)));
        table->ctTable[index] = (ColorSpec){(int16_t)index, {level, level, level}};
    }
    *handle = table;
    return handle;
}

void carbon_DisposeCTable(CTabHandle table) CARBON_SYMBOL(DisposeCTable);
void carbon_DisposeCTable(CTabHandle table) {
    if (!table) return;
    free(*table);
    free(table);
}

void carbon_CTabChanged(CTabHandle table) CARBON_SYMBOL(CTabChanged);
void carbon_CTabChanged(CTabHandle table) { if (table && *table) (*table)->ctSeed++; }

typedef struct {
    int16_t count;
    struct {
        RGBColor color;
        int16_t usage, tolerance;
    } entries[256];
} carbon_palette;

void carbon_CTab2Palette(CTabHandle table, carbon_palette **palette, int16_t usage, int16_t tolerance)
    CARBON_SYMBOL(CTab2Palette);
void carbon_CTab2Palette(CTabHandle table, carbon_palette **palette, int16_t usage, int16_t tolerance) {
    if (!table || !*table || !palette || !*palette) return;
    int count = (*table)->ctSize + 1;
    if (count < 0 || count > 256) return;
    (*palette)->count = (int16_t)count;
    for (int index = 0; index < count; index++) {
        (*palette)->entries[index].color = (*table)->ctTable[index].rgb;
        (*palette)->entries[index].usage = usage;
        (*palette)->entries[index].tolerance = tolerance;
    }
}

void *carbon_NewPalette(int16_t count, CTabHandle table, int16_t usage, int16_t tolerance) CARBON_SYMBOL(NewPalette);
void *carbon_NewPalette(int16_t count, CTabHandle table, int16_t usage, int16_t tolerance) {
    if (count < 0) return NULL;
    carbon_palette **handle = malloc(sizeof *handle);
    carbon_palette *palette = calloc(1, sizeof *palette);
    if (!handle || !palette) { free(handle); free(palette); return NULL; }
    palette->count = count > 256 ? 256 : count;
    for (int index = 0; index < palette->count; index++) {
        if (table && *table && index <= (*table)->ctSize)
            palette->entries[index].color = (*table)->ctTable[index].rgb;
        palette->entries[index].usage = usage;
        palette->entries[index].tolerance = tolerance;
    }
    *handle = palette;
    return handle;
}

void *carbon_GetNewPalette(int16_t resource) CARBON_SYMBOL(GetNewPalette);
void *carbon_GetNewPalette(int16_t resource) {
    Handle (*get_resource)(uint32_t, int16_t) = carbon_function(CORESERVICES, "_GetResource");
    long (*handle_size)(Handle) = carbon_function(CORESERVICES, "_GetHandleSize");
    Handle handle = get_resource ? get_resource(0x706c7474, resource) : NULL; // 'pltt'
    if (!handle || !*handle || !handle_size) return NULL;
    const uint8_t *bytes = (const uint8_t *)*handle;
    long length = handle_size(handle);
    if (length < 16) return NULL;
    unsigned count = (bytes[0] << 8) | bytes[1];
    if (count > 256 || (long)(16 + count * 16) > length) return NULL;
    carbon_palette **palette = carbon_NewPalette((int16_t)count, NULL, 0, 0);
    if (!palette) return NULL;
    for (unsigned index = 0; index < count; index++) {
        const uint8_t *color = bytes + 16 + index * 16;
        (*palette)->entries[index].color = (RGBColor){(color[0] << 8) | color[1], (color[2] << 8) | color[3], (color[4] << 8) | color[5]};
    }
    return palette;
}

void carbon_DisposePalette(carbon_palette **palette) CARBON_SYMBOL(DisposePalette);
void carbon_DisposePalette(carbon_palette **palette) {
    if (!palette) return;
    free(*palette);
    free(palette);
}

void carbon_SetEntryColor(carbon_palette **palette, int16_t entry, const RGBColor *color) CARBON_SYMBOL(SetEntryColor);
void carbon_SetEntryColor(carbon_palette **palette, int16_t entry, const RGBColor *color) {
    if (palette && color && entry >= 0 && entry < (*palette)->count) (*palette)->entries[entry].color = *color;
}

void carbon_Index2Color(int32_t index, RGBColor *color) CARBON_SYMBOL(Index2Color);
void carbon_Index2Color(int32_t index, RGBColor *color) {
    uint16_t level = (uint16_t)(0xffff - (index & 0xff) * 257);
    *color = (RGBColor){level, level, level};
}

// MARK: - Offscreen graphics worlds

OSErr carbon_NewGWorld(CGrafPtr *world, int16_t depth, const Rect *bounds, CTabHandle table, GDHandle device, uint32_t flags)
    CARBON_SYMBOL(NewGWorld);
OSErr carbon_NewGWorld(CGrafPtr *world, int16_t depth, const Rect *bounds, CTabHandle table, GDHandle device, uint32_t flags) {
    (void)table; (void)device; (void)flags;
    if (!world || !bounds) return paramErr;
    CGrafPtr port = carbon_port_new(bounds->right - bounds->left, bounds->bottom - bounds->top, depth == 16 ? 16 : 32, NULL, 0);
    if (!port) return memFullErr;
    port->portRect = *bounds;
    (*port->pixmap)->bounds = *bounds;
    *world = port;
    return noErr;
}

OSErr carbon_NewGWorldFromPtr(CGrafPtr *world, uint32_t format, const Rect *bounds, CTabHandle table, GDHandle device,
                              uint32_t flags, void *pixels, int32_t rowBytes) CARBON_SYMBOL(NewGWorldFromPtr);
OSErr carbon_NewGWorldFromPtr(CGrafPtr *world, uint32_t format, const Rect *bounds, CTabHandle table, GDHandle device,
                              uint32_t flags, void *pixels, int32_t rowBytes) {
    (void)table; (void)device; (void)flags;
    if (!world || !bounds || !pixels) return paramErr;
    int depth = format == 16 || format == 0x10 ? 16 : 32;
    CGrafPtr port = carbon_port_new(bounds->right - bounds->left, bounds->bottom - bounds->top, depth, pixels, rowBytes);
    if (!port) return memFullErr;
    port->portRect = *bounds;
    (*port->pixmap)->bounds = *bounds;
    if (format != 16 && format != 32) (*port->pixmap)->pixelFormat = format;
    *world = port;
    return noErr;
}

void carbon_DisposeGWorld(CGrafPtr world) CARBON_SYMBOL(DisposeGWorld);
void carbon_DisposeGWorld(CGrafPtr world) {
    if (!port_from(world)) return;
    if (current_port == world) current_port = NULL;
    carbon_port_free(world);
}

/// A color graphics port of its own, for drawing or measuring text with
/// no window: a one-pixel world, its port rectangle empty.
CGrafPtr carbon_CreateNewPort(void) CARBON_SYMBOL(CreateNewPort);
CGrafPtr carbon_CreateNewPort(void) {
    CGrafPtr port = carbon_port_new(1, 1, 32, NULL, 0);
    if (port) port->portRect = (Rect){0, 0, 0, 0};
    return port;
}

void carbon_DisposePort(CGrafPtr port) CARBON_SYMBOL(DisposePort);
void carbon_DisposePort(CGrafPtr port) { carbon_DisposeGWorld(port); }

PixMapHandle carbon_GetGWorldPixMap(CGrafPtr world) CARBON_SYMBOL(GetGWorldPixMap);
PixMapHandle carbon_GetGWorldPixMap(CGrafPtr world) { return carbon_GetPortPixMap(world); }

GDHandle carbon_GetGWorldDevice(CGrafPtr world) CARBON_SYMBOL(GetGWorldDevice);
GDHandle carbon_GetGWorldDevice(CGrafPtr world) { return (world = port_from(world)) ? world->device : carbon_main_device(); }

OSStatus carbon_LockPortBits(CGrafPtr port) CARBON_SYMBOL(LockPortBits);
OSStatus carbon_LockPortBits(CGrafPtr port) { return port_from(port) ? noErr : paramErr; }

OSStatus carbon_UnlockPortBits(CGrafPtr port) CARBON_SYMBOL(UnlockPortBits);
OSStatus carbon_UnlockPortBits(CGrafPtr port) {
    if (!port_from(port)) return paramErr;
    carbon_port_flush(port);
    return noErr;
}

Boolean carbon_LockPixels(PixMapHandle pixmap) CARBON_SYMBOL(LockPixels);
Boolean carbon_LockPixels(PixMapHandle pixmap) { return pixmap != NULL; }

void carbon_UnlockPixels(PixMapHandle pixmap) CARBON_SYMBOL(UnlockPixels);
void carbon_UnlockPixels(PixMapHandle pixmap) { (void)pixmap; }

void *carbon_GetPixBaseAddr(PixMapHandle pixmap) CARBON_SYMBOL(GetPixBaseAddr);
void *carbon_GetPixBaseAddr(PixMapHandle pixmap) { return pixmap ? (*pixmap)->baseAddr : NULL; }

int32_t carbon_GetPixRowBytes(PixMapHandle pixmap) CARBON_SYMBOL(GetPixRowBytes);
int32_t carbon_GetPixRowBytes(PixMapHandle pixmap) { return pixmap ? (int32_t)row_bytes(*pixmap) : 0; }

Rect *carbon_GetPixBounds(PixMapHandle pixmap, Rect *bounds) CARBON_SYMBOL(GetPixBounds);
Rect *carbon_GetPixBounds(PixMapHandle pixmap, Rect *bounds) {
    if (bounds) *bounds = pixmap && *pixmap ? (*pixmap)->bounds : (Rect){0};
    return bounds;
}

int16_t carbon_GetPixDepth(PixMapHandle pixmap) CARBON_SYMBOL(GetPixDepth);
int16_t carbon_GetPixDepth(PixMapHandle pixmap) { return pixmap ? (*pixmap)->pixelSize : 0; }

/// Ports are all in memory: nothing is purged.
uint32_t carbon_GetPixelsState(PixMapHandle pixmap) CARBON_SYMBOL(GetPixelsState);
uint32_t carbon_GetPixelsState(PixMapHandle pixmap) { (void)pixmap; return 0x80; }

void carbon_SetPixelsState(PixMapHandle pixmap, uint32_t state) CARBON_SYMBOL(SetPixelsState);
void carbon_SetPixelsState(PixMapHandle pixmap, uint32_t state) { (void)pixmap; (void)state; }

// MARK: - Pixels

// A pixel from 8-bit ARGB, for color icons.
static void write_pixel(PixMap *pixmap, int x, int y, uint32_t argb) {
    uint8_t *row = (uint8_t *)pixmap->baseAddr + (long)(y - pixmap->bounds.top) * row_bytes(pixmap);
    int column = x - pixmap->bounds.left;
    if (pixmap->pixelSize == 16) {
        uint16_t value = (uint16_t)(((argb >> 19) & 31) << 10 | ((argb >> 11) & 31) << 5 | ((argb >> 3) & 31));
        row[column * 2] = (uint8_t)(value >> 8);
        row[column * 2 + 1] = (uint8_t)value;
        return;
    }
    uint8_t *pixel = row + column * 4;
    pixel[0] = (uint8_t)(argb >> 24);
    pixel[1] = (uint8_t)(argb >> 16);
    pixel[2] = (uint8_t)(argb >> 8);
    pixel[3] = (uint8_t)argb;
}

static uint32_t argb(RGBColor color) {
    return 0xff000000u | (uint32_t)(color.red >> 8) << 16 | (uint32_t)(color.green >> 8) << 8 | (uint32_t)(color.blue >> 8);
}

#pragma pack(push, 2)
typedef struct {
    PixMap pixels;
    BitMap mask, bitmap;
    Handle icon_data;
    uint8_t data[];
} CarbonColorIcon;
#pragma pack(pop)

typedef CarbonColorIcon **ColorIconHandle;

static uint16_t icon_word(const uint8_t *data) { return (uint16_t)(data[0] << 8 | data[1]); }

static Rect icon_bounds(const uint8_t *data) {
    return (Rect){icon_word(data), icon_word(data + 2), icon_word(data + 4), icon_word(data + 6)};
}

ColorIconHandle carbon_GetCIcon(int16_t identifier) CARBON_SYMBOL(GetCIcon);
ColorIconHandle carbon_GetCIcon(int16_t identifier) {
    Handle (*get_resource)(uint32_t, int16_t) = carbon_function(CORESERVICES, "_GetResource");
    long (*handle_size)(Handle) = carbon_function(CORESERVICES, "_GetHandleSize");
    Handle resource = get_resource ? get_resource(0x6369636e, identifier) : NULL; // 'cicn'
    long length = resource && *resource && handle_size ? handle_size(resource) : 0;
    if (length < 82) return NULL;
    const uint8_t *bytes = (const uint8_t *)*resource;
    Rect bounds = icon_bounds(bytes + 6);
    int width = bounds.right - bounds.left, height = bounds.bottom - bounds.top;
    unsigned depth = icon_word(bytes + 32);
    if (width <= 0 || height <= 0 || width > 1024 || height > 1024) return NULL;
    if (depth != 1 && depth != 2 && depth != 4 && depth != 8) return NULL;
    unsigned row = icon_word(bytes + 4) & 0x3fff;
    unsigned mask_row = icon_word(bytes + 54) & 0x3fff;
    unsigned mono_row = icon_word(bytes + 68) & 0x3fff;
    if (row * 8 < width * depth || mask_row * 8 < (unsigned)width || mono_row * 8 < (unsigned)width) return NULL;
    size_t table_offset = 82 + (mask_row + mono_row) * height;
    if (table_offset + 8 > (size_t)length) return NULL;
    unsigned count = icon_word(bytes + table_offset + 6) + 1;
    size_t pixel_offset = table_offset + 8 + count * 8;
    if (count > 256 || pixel_offset + row * height > (size_t)length) return NULL;

    ColorIconHandle handle = malloc(sizeof *handle);
    CarbonColorIcon *icon = calloc(1, sizeof *icon + (size_t)length - 82);
    CTabHandle table = malloc(sizeof *table);
    ColorTable *colors = calloc(1, sizeof *colors + count * sizeof(ColorSpec));
    if (!handle || !icon || !table || !colors) {
        free(handle); free(icon); free(table); free(colors);
        return NULL;
    }
    memcpy(icon->data, bytes + 82, (size_t)length - 82);
    icon->mask = (BitMap){icon->data, (int16_t)mask_row, icon_bounds(bytes + 56)};
    icon->bitmap = (BitMap){icon->data + mask_row * height, (int16_t)mono_row, icon_bounds(bytes + 70)};
    icon->pixels = (PixMap){
        .baseAddr = icon->data + pixel_offset - 82, .rowBytes = (int16_t)(row | 0x8000), .bounds = bounds,
        .hRes = 72 << 16, .vRes = 72 << 16, .pixelSize = (int16_t)depth, .cmpCount = 1,
        .cmpSize = (int16_t)depth, .pmTable = table
    };
    colors->ctSize = (int16_t)(count - 1);
    for (unsigned index = 0; index < count; index++) {
        const uint8_t *entry = bytes + table_offset + 8 + index * 8;
        colors->ctTable[index] = (ColorSpec){icon_word(entry), {icon_word(entry + 2), icon_word(entry + 4), icon_word(entry + 6)}};
    }
    *table = colors;
    icon->icon_data = (Handle)&icon->pixels.baseAddr;
    *handle = icon;
    return handle;
}

void carbon_DisposeCIcon(ColorIconHandle handle) CARBON_SYMBOL(DisposeCIcon);
void carbon_DisposeCIcon(ColorIconHandle handle) {
    if (!handle) return;
    if (*handle) carbon_DisposeCTable((*handle)->pixels.pmTable);
    free(*handle);
    free(handle);
}

void carbon_PlotCIcon(const Rect *rect, ColorIconHandle handle) CARBON_SYMBOL(PlotCIcon);
void carbon_PlotCIcon(const Rect *rect, ColorIconHandle handle) {
    if (!rect || !handle || !*handle) return;
    CGrafPtr port = carbon_current_port();
    PixMap *target = *port->pixmap;
    Rect area;
    if (!target->baseAddr || !carbon_SectRect(rect, &target->bounds, &area)) return;
    CarbonColorIcon *icon = *handle;
    PixMap *source = &icon->pixels;
    ColorTable *colors = *source->pmTable;
    const uint8_t *mask = icon->mask.baseAddr, *pixels = source->baseAddr;
    int width = source->bounds.right - source->bounds.left, height = source->bounds.bottom - source->bounds.top;
    int depth = source->pixelSize, stride = source->rowBytes & 0x3fff;
    int32_t count = 0;
    Rect *pieces = carbon_region_rects(port->clip, &count);
    for (int32_t i = 0; i < count; i++) {
        Rect piece;
        if (!carbon_SectRect(&area, &pieces[i], &piece)) continue;
        for (int y = piece.top; y < piece.bottom; y++) {
            int source_y = (int)((int64_t)(y - rect->top) * height / (rect->bottom - rect->top));
            for (int x = piece.left; x < piece.right; x++) {
                int source_x = (int)((int64_t)(x - rect->left) * width / (rect->right - rect->left));
                if (!(mask[source_y * icon->mask.rowBytes + source_x / 8] & (0x80 >> (source_x % 8)))) continue;
                int bit = source_x * depth;
                unsigned index = (pixels[source_y * stride + bit / 8] >> (8 - depth - bit % 8)) & ((1 << depth) - 1);
                if (index <= (unsigned)colors->ctSize)
                    write_pixel(target, x, y, argb(colors->ctTable[index].rgb));
            }
        }
    }
    free(pieces);
    port->drawn = true;
}

OSErr carbon_PlotCIconHandle(const Rect *rect, int16_t alignment, int16_t transform, ColorIconHandle handle)
    CARBON_SYMBOL(PlotCIconHandle);
OSErr carbon_PlotCIconHandle(const Rect *rect, int16_t alignment, int16_t transform, ColorIconHandle handle) {
    if (!rect || !handle || !*handle) return paramErr;
    if (alignment || transform) return unimpErr;
    carbon_PlotCIcon(rect, handle);
    return noErr;
}

// MARK: - Coordinates

void carbon_GlobalToLocal(Point *point) CARBON_SYMBOL(GlobalToLocal);
void carbon_LocalToGlobal(Point *point) CARBON_SYMBOL(LocalToGlobal);

// MARK: - Calls for Swift

void carbon_SetCursor(const void *cursor) CARBON_SYMBOL(SetCursor);

CTabHandle carbon_ctable_new(int16_t identifier) { return carbon_GetCTable(identifier); }
void carbon_ctable_dispose(CTabHandle table) { carbon_DisposeCTable(table); }
const BitMap *carbon_port_copybits_bitmap(CGrafPtr port) { return carbon_GetPortBitMapForCopyBits(port); }
OSStatus carbon_port_context(CGrafPtr port, void **context) { return carbon_CreateCGContextForPort(port, context); }
void carbon_cursor_arrow(void) { carbon_SetCursor(NULL); }
