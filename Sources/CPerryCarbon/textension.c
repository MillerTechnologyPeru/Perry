// Carbon's window-backed Multilingual Text Engine, using AppKit for
// document loading, layout, selection and scrolling.
#include "PerryCarbon.h"
#include "PerryCarbonViews.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

typedef struct { int32_t top, left, bottom, right; } TXNLongRect;
typedef struct { uintptr_t location, length; } TextRange;
typedef struct text_object {
    WindowRef window;
    id scroll, text;
    ControlRef control;
    void *model;
    uint32_t options;
    int16_t family;
    uint8_t face;
    CGFloat size;
    struct text_object *next;
} *TXNObject;

static TXNObject objects;

extern void *carbon_txn_create(const Rect *, uint32_t);
extern void carbon_txn_release(void *);
extern void carbon_txn_bounds(void *, Rect *, TXNLongRect *, TXNLongRect *);
extern void carbon_txn_set_bounds(void *, const Rect *, const TXNLongRect *);
extern bool carbon_txn_controls(void *, bool, uint32_t, const OSType *, const uintptr_t *, bool *);
extern bool carbon_txn_select(void *, uint32_t, uint32_t);
extern void carbon_txn_selection(void *, uintptr_t *, uintptr_t *);
extern id carbon_txn_replace(void *, OSType, const void *, uint32_t, uint32_t, uint32_t, uintptr_t *, uintptr_t *);

extern void carbon_txn_sync(void *, const uint16_t *, uintptr_t, uintptr_t, uintptr_t);
extern void carbon_txn_set_text_bounds(void *, const int32_t *);
extern bool carbon_txn_range(void *, uint32_t *, uint32_t *);
extern void carbon_txn_word(void *, uint32_t, uint32_t *, uint32_t *);
extern id carbon_txn_key(uint8_t, uint16_t, bool *);
extern bool carbon_txn_encode(void *, OSType, uint32_t, uint32_t, void **, uintptr_t *);

enum {
    kTXNOutsideOfFrameErr = -22018,
    kTXNDisabledFunctionalityErr = -22019,
    kTXNOperationNotAllowedErr = -22020,
};

static uintptr_t text_length(id string) { return ((uintptr_t (*)(id, SEL))objc_send)(string, SELECTOR("length")); }

static TextRange view_selection(TXNObject object) {
    // Two words, which return in registers, or through memory on PowerPC.
    return ((TextRange (*)(id, SEL))objc_send_stret)(object->text, SELECTOR("selectedRange"));
}

static void select_range(TXNObject object, TextRange range) {
    ((void (*)(id, SEL, TextRange))objc_send)(object->text, SELECTOR("setSelectedRange:"), range);
}

/// The document as the view has it: AppKit types into the view, and the
/// document hears of it when a program next asks.
static void sync(TXNObject object) {
    id string = SEND(object->text, "string");
    uintptr_t length = string ? text_length(string) : 0;
    uint16_t *units = length ? malloc(length * sizeof *units) : NULL;
    if (length && !units) return;
    if (length)
        ((void (*)(id, SEL, uint16_t *, TextRange))objc_send)(string, SELECTOR("getCharacters:range:"), units, (TextRange){0, length});
    TextRange selected = view_selection(object);
    carbon_txn_sync(object->model, units, length, selected.location, selected.length);
    free(units);
}

static id new_view(id cls, NSRect frame) {
    return ((id (*)(id, SEL, NSRect))objc_send)(SEND(cls, "alloc"), SELECTOR("initWithFrame:"), frame);
}

static void set_flag(id view, const char *name, Boolean value) {
    ((void (*)(id, SEL, Boolean))objc_send)(view, objc_selector(name), value);
}

void carbon_SetControlBounds(ControlRef control, const Rect *bounds) CARBON_SYMBOL(SetControlBounds);

static void layout(TXNObject object) {
    Rect view;
    carbon_txn_bounds(object->model, &view, NULL, NULL);
    // An HITextView is in whichever window its control is.
    WindowRef window = object->window ? object->window : object->control ? object->control->window : NULL;
    NSRect frame = {{0, 0}, {view.right - view.left, view.bottom - view.top}};
    if (window) frame = carbon_view_frame(window, &view);
    ((void (*)(id, SEL, NSRect))objc_send)(object->scroll, SELECTOR("setFrame:"), frame);
    if (object->control && !object->window) carbon_SetControlBounds(object->control, &view);
    else if (object->control) {
        // Its control goes with it, or it is put back with the others.
        ControlRef parent = object->control->parent;
        if (parent && object->window->attributes & CARBON_WINDOW_COMPOSITES && parent != carbon_root_control(object->window))
            carbon_OffsetRect(&view, (int16_t)-parent->bounds.left, (int16_t)-parent->bounds.top);
        carbon_SetControlBounds(object->control, &view);
    }
    frame.origin = (NSPoint){0, 0};
    if (object->options & 8) frame.size.width -= 16;
    if (frame.size.width < 1) frame.size.width = 1;
    ((void (*)(id, SEL, NSRect))objc_send)(object->text, SELECTOR("setFrame:"), frame);
    SEND(object->text, "sizeToFit");
}

/// An object's views and text, over bounds in a window or out of any.
static bool make_views(TXNObject object, const Rect *r) {
    NSRect bounds = object->window ? carbon_view_frame(object->window, r)
                                     : (NSRect){{0, 0}, {r->right - r->left, r->bottom - r->top}};
    object->scroll = new_view(CLASS("NSScrollView"), bounds);
    bounds.origin = (NSPoint){0, 0};
    object->text = new_view(CLASS("NSTextView"), bounds);
    if (!object->text || !object->scroll) {
        if (object->text) SEND(object->text, "release");
        if (object->scroll) SEND(object->scroll, "release");
        return false;
    }
    object->model = carbon_txn_create(r, object->options);
    set_flag(object->scroll, "setHasVerticalScroller:", !!(object->options & 8));
    set_flag(object->scroll, "setHasHorizontalScroller:", !!(object->options & 4));
    set_flag(object->text, "setEditable:", !(object->options & 32));
    set_flag(object->text, "setSelectable:", !(object->options & 128));
    set_flag(object->text, "setVerticallyResizable:", 1);
    SEND1(object->scroll, "setDocumentView:", object->text);
    object->next = objects;
    objects = object;
    return true;
}

static void forget(TXNObject object) {
    for (TXNObject *each = &objects; *each; each = &(*each)->next) {
        if (*each != object) continue;
        *each = object->next;
        return;
    }
}

OSStatus carbon_TXNNewObject(const void *, WindowRef, const Rect *, uint32_t, uint32_t, OSType, uint32_t,
                            TXNObject *, uint32_t *, void *) CARBON_SYMBOL(TXNNewObject);
OSStatus carbon_TXNNewObject(const void *file, WindowRef window, const Rect *frame, uint32_t options, uint32_t frameType,
                            OSType type, uint32_t encoding, TXNObject *out, uint32_t *frameID, void *refCon) {
    (void)type; (void)encoding; (void)refCon;
    if (!out) return paramErr;
    *out = NULL;
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (file || frameType != 1) return unimpErr;
    TXNObject object = calloc(1, sizeof *object);
    if (!object) return memFullErr;
    object->window = window;
    object->options = options;
    Rect r = frame ? *frame : (Rect){0, 0, window->bounds.bottom - window->bounds.top, window->bounds.right - window->bounds.left};
    if (!make_views(object, &r)) {
        free(object);
        return memFullErr;
    }
    object->control = carbon_control_new(window, NULL, object->scroll, &r, FOUR('t','x','n',' '));
    layout(object);
    *out = object;
    if (frameID) *frameID = 1;
    return noErr;
}

void *carbon_text_view_make(const Rect *bounds, uint32_t options, ControlRef *out) {
    TXNObject object = calloc(1, sizeof *object);
    if (!object) return NULL;
    object->options = options;
    if (!make_views(object, bounds)) {
        free(object);
        return NULL;
    }
    object->control = *out = carbon_control_create(NULL, bounds, object->scroll, FOUR('h', 'i', 't', 'x'));
    return object;
}

/// What is left of an HITextView's object when its control, which has the
/// scroll view, goes.
void carbon_text_view_free(void *pointer) {
    TXNObject object = pointer;
    if (!object) return;
    forget(object);
    carbon_txn_release(object->model);
    SEND(object->text, "release");
    free(object);
}

void carbon_text_view_set_background(void *pointer, void *color) {
    TXNObject object = pointer;
    if (!object) return;
    set_flag(object->text, "setDrawsBackground:", color != NULL);
    if (color) SEND1(object->text, "setBackgroundColor:", SEND1(CLASS("NSColor"), "colorWithCGColor:", color));
}

void carbon_DisposeControl(ControlRef) CARBON_SYMBOL(DisposeControl);
void carbon_TXNDeleteObject(TXNObject object) CARBON_SYMBOL(TXNDeleteObject);
void carbon_TXNDeleteObject(TXNObject object) {
    if (!object) return;
    forget(object);
    carbon_txn_release(object->model);
    if (object->control) carbon_DisposeControl(object->control);
    else SEND(object->scroll, "release");
    SEND(object->text, "release");
    free(object);
}

static NSRect send_rect(id object, SEL selector) { return ((NSRect (*)(id, SEL))objc_send_rect)(object, selector); }

static id layout_manager(TXNObject object) { return SEND(object->text, "layoutManager"); }

/// The text's bounds, as it is laid out and scrolled now.
static void measure(TXNObject object) {
    Rect view;
    carbon_txn_bounds(object->model, &view, NULL, NULL);
    NSRect used = ((NSRect (*)(id, SEL, id))objc_send_rect)(layout_manager(object), SELECTOR("usedRectForTextContainer:"),
                                                            SEND(object->text, "textContainer"));
    NSRect visible = send_rect(object->scroll, SELECTOR("documentVisibleRect"));
    int32_t top = view.top - (int32_t)visible.origin.y, left = view.left - (int32_t)visible.origin.x;
    carbon_txn_set_text_bounds(object->model, (int32_t[]){top, left, top + (int32_t)ceil(used.size.height), left + (int32_t)ceil(used.size.width)});
}

OSStatus carbon_TXNGetRectBounds(TXNObject, Rect *, TXNLongRect *, TXNLongRect *) CARBON_SYMBOL(TXNGetRectBounds);
OSStatus carbon_TXNGetRectBounds(TXNObject object, Rect *view, TXNLongRect *destination, TXNLongRect *text) {
    if (!object) return paramErr;
    if (text) measure(object);
    carbon_txn_bounds(object->model, view, destination, text);
    return noErr;
}

void carbon_TXNSetRectBounds(TXNObject, const Rect *, const TXNLongRect *, Boolean) CARBON_SYMBOL(TXNSetRectBounds);
void carbon_TXNSetRectBounds(TXNObject object, const Rect *view, const TXNLongRect *destination, Boolean update) {
    if (!object) return;
    carbon_txn_set_bounds(object->model, view, destination);
    if (update) layout(object);
}

void carbon_TXNRecalcTextLayout(TXNObject object) CARBON_SYMBOL(TXNRecalcTextLayout);
void carbon_TXNRecalcTextLayout(TXNObject object) { if (object) layout(object); }

typedef struct { uint32_t type; RGBColor color; } Background;
OSStatus carbon_TXNSetBackground(TXNObject, const Background *) CARBON_SYMBOL(TXNSetBackground);
OSStatus carbon_TXNSetBackground(TXNObject object, const Background *background) {
    if (!object || !background || background->type != 1) return paramErr;
    RGBColor c = background->color;
    id color = ((id (*)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat))objc_send)(CLASS("NSColor"),
        SELECTOR("colorWithCalibratedRed:green:blue:alpha:"), c.red / 65535., c.green / 65535., c.blue / 65535., 1);
    SEND1(object->text, "setBackgroundColor:", color);
    return noErr;
}

OSStatus carbon_TXNSetTXNObjectControls(TXNObject, Boolean, uint32_t, const OSType *, const uintptr_t *)
    CARBON_SYMBOL(TXNSetTXNObjectControls);
OSStatus carbon_TXNSetTXNObjectControls(TXNObject object, Boolean clear, uint32_t count, const OSType *tags, const uintptr_t *data) {
    if (!object || (count && (!tags || !data))) return paramErr;
    bool editable;
    bool supported = carbon_txn_controls(object->model, clear, count, tags, data, &editable);
    set_flag(object->text, "setEditable:", editable);
    return supported ? noErr : unimpErr;
}

OSStatus carbon_TXNSetData(TXNObject, OSType, const void *, uint32_t, uint32_t, uint32_t) CARBON_SYMBOL(TXNSetData);
OSStatus carbon_TXNSetData(TXNObject object, OSType type, const void *bytes, uint32_t size, uint32_t start, uint32_t end) {
    TextRange range;
    if (!object || (!bytes && size)) return paramErr;
    sync(object);
    if (!carbon_txn_range(object->model, &start, &end)) return paramErr;
    id string = carbon_txn_replace(object->model, type, bytes, size, start, end, &range.location, &range.length);
    if (!string) return paramErr;
    ((void (*)(id, SEL, TextRange, id))objc_send)(object->text, SELECTOR("replaceCharactersInRange:withString:"), range, string);
    carbon_txn_selection(object->model, &range.location, &range.length);
    select_range(object, range);
    return noErr;
}

OSStatus carbon_TXNSetDataFromCFURLRef(TXNObject, id, uint32_t, uint32_t) CARBON_SYMBOL(TXNSetDataFromCFURLRef);
OSStatus carbon_TXNSetDataFromCFURLRef(TXNObject object, id url, uint32_t start, uint32_t end) {
    TextRange range;
    if (!object || !url) return paramErr;
    id data = SEND1(CLASS("NSData"), "dataWithContentsOfURL:", url);
    if (!data) return -43;
    const void *bytes = SEND(data, "bytes");
    uintptr_t size = ((uintptr_t (*)(id, SEL))objc_send)(data, SELECTOR("length"));
    CARBON_TRACE("text document: %zu bytes", (size_t)size);
    if (size < 5 || memcmp(bytes, "{\\rtf", 5))
        return carbon_TXNSetData(object, FOUR('T','E','X','T'), bytes, size, start, end);
    id attributed = ((id (*)(id, SEL, id, void *))objc_send)(SEND(CLASS("NSAttributedString"), "alloc"),
        SELECTOR("initWithRTF:documentAttributes:"), data, NULL);
    if (!attributed) return paramErr;
    const char *utf8 = SEND(SEND(attributed, "string"), "UTF8String");
    sync(object);
    id replaced = utf8 && carbon_txn_range(object->model, &start, &end) ? carbon_txn_replace(object->model, FOUR('u','t','f','8'), utf8, strlen(utf8),
                                           start, end, &range.location, &range.length) : NULL;
    if (replaced) {
        ((void (*)(id, SEL, TextRange, id))objc_send)(SEND(object->text, "textStorage"),
            SELECTOR("replaceCharactersInRange:withAttributedString:"), range, attributed);
        SEND(object->text, "sizeToFit");
        carbon_txn_selection(object->model, &range.location, &range.length);
        select_range(object, range);
    }
    SEND(attributed, "release");
    if (!replaced) return paramErr;
    return noErr;
}

OSStatus carbon_TXNSetSelection(TXNObject, uint32_t, uint32_t) CARBON_SYMBOL(TXNSetSelection);
OSStatus carbon_TXNSetSelection(TXNObject object, uint32_t start, uint32_t end) {
    if (!object) return paramErr;
    sync(object);
    if (!carbon_txn_range(object->model, &start, &end) || !carbon_txn_select(object->model, start, end)) return paramErr;
    TextRange range;
    carbon_txn_selection(object->model, &range.location, &range.length);
    select_range(object, range);
    return noErr;
}

void carbon_TXNShowSelection(TXNObject, Boolean) CARBON_SYMBOL(TXNShowSelection);
void carbon_TXNShowSelection(TXNObject object, Boolean end) {
    if (!object) return;
    TextRange range = view_selection(object);
    if (end) range.location += range.length;
    range.length = 0;
    ((void (*)(id, SEL, TextRange))objc_send)(object->text, SELECTOR("scrollRangeToVisible:"), range);
}

typedef struct {
    OSType tag;
    uint32_t size;
    uintptr_t value;
} TXNTypeAttribute;

// Whole-document and insertion styles for plain-text frames.
OSStatus carbon_TXNSetTypeAttributes(TXNObject, uint32_t, const TXNTypeAttribute *, uint32_t, uint32_t)
    CARBON_SYMBOL(TXNSetTypeAttributes);
OSStatus carbon_TXNSetTypeAttributes(TXNObject object, uint32_t count, const TXNTypeAttribute *attributes,
                                      uint32_t start, uint32_t end) {
    if (!object || (count && !attributes) || end < start) return paramErr;
    if (start || (end && end != INT32_MAX)) return unimpErr;
    for (uint32_t i = 0; i < count; i++) {
        uintptr_t value = attributes[i].value;
        switch (attributes[i].tag) {
        case FOUR('f','o','n','t'): object->family = (int16_t)value; break;
        case FOUR('s','i','z','e'): object->size = (int32_t)value / 65536.; break;
        case FOUR('f','a','c','e'): object->face = (uint8_t)value; break;
        case FOUR('k','l','o','r'): {
            if (!value || attributes[i].size != sizeof(RGBColor)) return paramErr;
            RGBColor rgb;
            memcpy(&rgb, (const void *)value, sizeof rgb);
            id color = ((id (*)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat))objc_send)(CLASS("NSColor"),
                SELECTOR("colorWithCalibratedRed:green:blue:alpha:"), rgb.red / 65535., rgb.green / 65535., rgb.blue / 65535., 1);
            SEND1(object->text, "setTextColor:", color);
            break;
        }
        default: return unimpErr;
        }
    }
    CGFloat size = object->size > 0 ? object->size : 12;
    id font = NULL;
    if (object->family > 1 && !object->face) {
        Str255 name = {0};
        carbon_classic_font_name(object->family, name);
        if (name[0]) font = ((id (*)(id, SEL, id, CGFloat))objc_send)(CLASS("NSFont"),
            SELECTOR("fontWithName:size:"), carbon_pascal_string(name), size);
    }
    if (!font) font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"),
        object->face & 1 ? SELECTOR("boldSystemFontOfSize:") : SELECTOR("systemFontOfSize:"), size);
    if (font) SEND1(object->text, "setFont:", font);
    return noErr;
}

OSStatus carbon_TXNGetAccessibilityHIObject(TXNObject, ControlRef *) CARBON_SYMBOL(TXNGetAccessibilityHIObject);
OSStatus carbon_TXNGetAccessibilityHIObject(TXNObject object, ControlRef *out) {
    if (!object || !out) return paramErr;
    *out = object->control;
    return *out ? noErr : memFullErr;
}

void carbon_TXNSetFrameBounds(TXNObject, int32_t, int32_t, int32_t, int32_t, uint32_t) CARBON_SYMBOL(TXNSetFrameBounds);
void carbon_TXNSetFrameBounds(TXNObject object, int32_t top, int32_t left, int32_t bottom, int32_t right, uint32_t frameID) {
    if (!object || frameID != 1) return;
    TXNLongRect destination = {top, left, bottom, right};
    Rect view = {top, left, bottom, right};
    carbon_TXNSetRectBounds(object, &view, &destination, true);
}

OSStatus carbon_TXNGetDataEncoded(TXNObject, uint32_t, uint32_t, Handle *, OSType) CARBON_SYMBOL(TXNGetDataEncoded);
OSStatus carbon_TXNGetDataEncoded(TXNObject object, uint32_t start, uint32_t end, Handle *out, OSType encoding) {
    if (!object || !out) return paramErr;
    *out = NULL;
    if (encoding != FOUR('u','t','x','t')) return unimpErr;
    id string = SEND(object->text, "string");
    sync(object);
    if (!carbon_txn_range(object->model, &start, &end) || end - start > INT32_MAX / 2) return paramErr;
    Handle (*make)(long) = (Handle (*)(long))carbon_function(CORESERVICES, "_NewHandleClear");
    if (!make) return unimpErr;
    *out = make((end - start) * 2);
    if (!*out) return memFullErr;
    if (start != end)
        ((void (*)(id, SEL, void *, TextRange))objc_send)(string, SELECTOR("getCharacters:range:"), **out,
                                                         (TextRange){start, end - start});
    return noErr;
}

void carbon_TXNDraw(TXNObject) CARBON_SYMBOL(TXNDraw);
void carbon_TXNDraw(TXNObject object) {
    if (!object) return;
    set_flag(object->text, "setNeedsDisplay:", 1);
    set_flag(object->scroll, "setNeedsDisplay:", 1);
}

// MARK: - Points and lines

/// A point over the view, from its top left, as one in the text.
static NSPoint text_point(TXNObject object, CGFloat x, CGFloat y) {
    NSRect visible = send_rect(object->scroll, SELECTOR("documentVisibleRect"));
    return (NSPoint){visible.origin.x + x, visible.origin.y + y};
}

/// From the owner's coordinates: the window's content's, or an HITextView's
/// own, which its text fills.
static NSPoint from_view(TXNObject object, CGFloat x, CGFloat y, bool *inside) {
    Rect view;
    carbon_txn_bounds(object->model, &view, NULL, NULL);
    if (object->window) {
        x -= view.left;
        y -= view.top;
    }
    if (inside) *inside = x >= 0 && y >= 0 && x < view.right - view.left && y < view.bottom - view.top;
    return text_point(object, x, y);
}

/// The offset nearest a point in the text.
static uint32_t offset_at(TXNObject object, NSPoint point) {
    id string = SEND(object->text, "string"), manager = layout_manager(object), container = SEND(object->text, "textContainer");
    uintptr_t length = text_length(string);
    if (!length) return 0;
    NSPoint origin = ((NSPoint (*)(id, SEL))objc_send_stret)(object->text, SELECTOR("textContainerOrigin"));
    point.x -= origin.x;
    point.y -= origin.y;
    uintptr_t index = ((uintptr_t (*)(id, SEL, NSPoint, id))objc_send)(manager, SELECTOR("glyphIndexForPoint:inTextContainer:"), point, container);
    if (index + 1 < length) return (uint32_t)index;
    // It answers with a character, so the place after the last is this one's
    // to tell: past the last one's middle, or below it.
    NSRect last = ((NSRect (*)(id, SEL, TextRange, id))objc_send_rect)(manager, SELECTOR("boundingRectForGlyphRange:inTextContainer:"),
                                                                       (TextRange){length - 1, 1}, container);
    uint16_t character = ((uint16_t (*)(id, SEL, uintptr_t))objc_send)(string, SELECTOR("characterAtIndex:"), length - 1);
    bool below = point.y >= last.origin.y + last.size.height, breaks = character == '\n' || character == '\r';
    bool after = point.y >= last.origin.y && point.x > last.origin.x + last.size.width / 2;
    return (uint32_t)(below || (after && !breaks) ? length : length - 1);
}

OSStatus carbon_TXNHIPointToOffset(TXNObject, const NSPoint *, uint32_t *) CARBON_SYMBOL(TXNHIPointToOffset);
OSStatus carbon_TXNHIPointToOffset(TXNObject object, const NSPoint *point, uint32_t *offset) {
    if (!object || !point || !offset) return paramErr;
    bool inside;
    NSPoint at = from_view(object, point->x, point->y, &inside);
    if (!inside) return kTXNOutsideOfFrameErr;
    *offset = offset_at(object, at);
    return noErr;
}

OSStatus carbon_TXNPointToOffset(TXNObject, Point, uint32_t *) CARBON_SYMBOL(TXNPointToOffset);
OSStatus carbon_TXNPointToOffset(TXNObject object, Point point, uint32_t *offset) {
    return carbon_TXNHIPointToOffset(object, &(NSPoint){point.h, point.v}, offset);
}

/// A line's width and height, the lines counted from 0.
OSStatus carbon_TXNGetLineMetrics(TXNObject, uintptr_t, int32_t *, int32_t *) CARBON_SYMBOL(TXNGetLineMetrics);
OSStatus carbon_TXNGetLineMetrics(TXNObject object, uintptr_t line, int32_t *width, int32_t *height) {
    if (!object || !width || !height) return paramErr;
    *width = *height = 0;
    uintptr_t length = text_length(SEND(object->text, "string"));
    id manager = layout_manager(object);
    if (!length) {
        // Text with nothing in it has one line, of its font's height.
        if (line) return paramErr;
        id font = SEND(object->text, "font");
        if (font) *height = (int32_t)(((CGFloat (*)(id, SEL, id))objc_send)(manager, SELECTOR("defaultLineHeightForFont:"), font) * 65536);
        return noErr;
    }
    for (uintptr_t at = 0; at < length; line--) {
        TextRange range = {at, 1};
        NSRect used = ((NSRect (*)(id, SEL, uintptr_t, TextRange *))objc_send_rect)(
            manager, SELECTOR("lineFragmentUsedRectForGlyphAtIndex:effectiveRange:"), at, &range);
        if (!line) {
            *width = (int32_t)(used.size.width * 65536);
            *height = (int32_t)(used.size.height * 65536);
            return noErr;
        }
        uintptr_t next = range.location + range.length;
        at = next > at ? next : at + 1;
    }
    return paramErr;
}

/// One of the object's rectangles, in its owner's coordinates. A scroll bar
/// it hasn't is an empty one.
OSStatus carbon_TXNGetHIRect(TXNObject, uint32_t, NSRect *) CARBON_SYMBOL(TXNGetHIRect);
OSStatus carbon_TXNGetHIRect(TXNObject object, uint32_t key, NSRect *out) {
    if (!object || !out) return paramErr;
    Rect view;
    TXNLongRect destination, text;
    carbon_TXNGetRectBounds(object, &view, &destination, &text);
    CGFloat width = view.right - view.left, height = view.bottom - view.top;
    bool vertical = object->options & 8, horizontal = object->options & 4;
    NSRect rect = {{0, 0}, {0, 0}};
    switch (key) {
    case 0: rect = (NSRect){{view.left, view.top}, {width, height}}; break;
    case 1: rect = (NSRect){{destination.left, destination.top}, {destination.right - destination.left, destination.bottom - destination.top}}; break;
    case 2: rect = (NSRect){{text.left, text.top}, {text.right - text.left, text.bottom - text.top}}; break;
    case 3: if (vertical) rect = (NSRect){{view.right - 15, view.top}, {15, height - (horizontal ? 15 : 0)}}; break;
    case 4: if (horizontal) rect = (NSRect){{view.left, view.bottom - 15}, {width - (vertical ? 15 : 0), 15}}; break;
    default: return paramErr;
    }
    if (!object->window && (key < 3 || rect.size.width)) {
        rect.origin.x -= view.left;
        rect.origin.y -= view.top;
    }
    *out = rect;
    return noErr;
}

void carbon_TXNResizeFrame(TXNObject, uint32_t, uint32_t, uint32_t) CARBON_SYMBOL(TXNResizeFrame);
void carbon_TXNResizeFrame(TXNObject object, uint32_t width, uint32_t height, uint32_t frameID) {
    (void)frameID;   // 0 or the only one's
    if (!object || width > INT16_MAX || height > INT16_MAX) return;
    Rect view;
    carbon_txn_bounds(object->model, &view, NULL, NULL);
    int32_t right = view.left + (int32_t)width, bottom = view.top + (int32_t)height;
    carbon_TXNSetFrameBounds(object, view.top, view.left, bottom > INT16_MAX ? INT16_MAX : bottom, right > INT16_MAX ? INT16_MAX : right, 1);
}

// MARK: - The keyboard and the mouse

static bool is_focused(TXNObject object) {
    id window = SEND(object->text, "window");
    return window && SEND(window, "firstResponder") == object->text;
}

/// Being typed into, or not. A scroll view's scroll bars work either way.
void carbon_TXNFocus(TXNObject, Boolean) CARBON_SYMBOL(TXNFocus);
void carbon_TXNFocus(TXNObject object, Boolean focused) {
    id window = object ? SEND(object->text, "window") : NULL;
    if (!window || !!focused == is_focused(object)) return;
    SEND1(window, "makeFirstResponder:", focused ? object->text : NULL);
}

OSStatus carbon_TXNActivate(TXNObject, uint32_t, Boolean) CARBON_SYMBOL(TXNActivate);
OSStatus carbon_TXNActivate(TXNObject object, uint32_t frameID, Boolean always) {
    (void)frameID; (void)always;
    return object ? noErr : paramErr;
}

/// AppKit blinks the insertion point itself.
void carbon_TXNIdle(TXNObject) CARBON_SYMBOL(TXNIdle);
void carbon_TXNIdle(TXNObject object) { (void)object; }

carbon_text_dispatch carbon_text_events;

/// A key typed into the text: a character it inserts, or one of the keys that
/// delete and move. The event is the program's to hand on, so this types it
/// itself, and AppKit isn't given it as well.
void carbon_TXNKeyDown(TXNObject, const EventRecord *) CARBON_SYMBOL(TXNKeyDown);
void carbon_TXNKeyDown(TXNObject object, const EventRecord *event) {
    if (!object || !event || (event->what != 3 && event->what != 5)) return;   // keyDown and autoKey
    bool command = false;
    id what = carbon_txn_key((uint8_t)event->message, event->modifiers, &command);
    if (!what) return;
    if (command) {
        SEL selector = objc_selector(SEND(what, "UTF8String"));
        if (((Boolean (*)(id, SEL, SEL))objc_send)(object->text, SELECTOR("respondsToSelector:"), selector))
            ((id (*)(id, SEL, id))objc_send)(object->text, selector, object->text);
    } else {
        SEND1(object->text, "insertText:", what);
    }
    if (carbon_text_events.dispatching) carbon_text_events.typed = true;
    carbon_TXNShowSelection(object, true);
}

/// The text being typed into, in the window that has the keys. One never to
/// have text input (kTXNNoTSMEverMask), or that is only read, is left out:
/// the program has its keys.
static TXNObject typed_into(void) {
    id window = SEND(carbon_application(), "keyWindow");
    if (!window) return NULL;
    for (TXNObject each = objects; each; each = each->next)
        if (SEND(each->text, "window") == window && is_focused(each)) return each->options & (16 | 32) ? NULL : each;
    return NULL;
}

bool carbon_text_focused(void) { return typed_into() != NULL; }

/// Whether a key is typed into that text. Escape and the function keys are
/// the program's, and so are Return, Enter and Tab in a text of one line.
bool carbon_text_wants_key(uint16_t unit) {
    TXNObject object = typed_into();
    if (!object || unit == 0 || unit == 0x10 || unit == 0x1B || unit == 5) return false;
    bool leaves = unit == '\r' || unit == 3 || unit == '\t';
    return !(leaves && object->options & 1 << 14);   // kTXNSingleLineOnlyMask
}

void carbon_GetGlobalMouse(Point *point) CARBON_SYMBOL(GetGlobalMouse);
uint32_t carbon_GetDblTime(void) CARBON_SYMBOL(GetDblTime);

static WindowRef owner(TXNObject object) {
    return object->window ? object->window : object->control ? object->control->window : NULL;
}

/// A global point as one in the text, and whether the text is shown there.
static NSPoint from_global(TXNObject object, Point global, bool *inside) {
    WindowRef window = owner(object);
    if (inside) *inside = false;
    if (!window) return (NSPoint){0, 0};
    NSPoint base = {global.h - window->bounds.left, window->bounds.bottom - global.v};
    NSPoint point = ((NSPoint (*)(id, SEL, NSPoint, id))objc_send_stret)(object->text, SELECTOR("convertPoint:fromView:"), base, NULL);
    NSRect visible = send_rect(object->scroll, SELECTOR("documentVisibleRect"));
    if (inside)
        *inside = point.x >= visible.origin.x && point.y >= visible.origin.y && point.x < visible.origin.x + visible.size.width &&
                  point.y < visible.origin.y + visible.size.height;
    return point;
}

/// A click in the text: the insertion point goes there, a drag selects, two
/// clicks select a word, and with Shift the selection reaches to here. Where
/// the event is on its way to AppKit too, which does the same, that is left
/// to it, and the text only becomes what is typed into.
void carbon_TXNClick(TXNObject, const EventRecord *) CARBON_SYMBOL(TXNClick);
void carbon_TXNClick(TXNObject object, const EventRecord *event) {
    if (!object || !event || object->options & 128) return;   // kTXNNoSelectionMask
    bool inside;
    NSPoint point = from_global(object, event->where, &inside);
    if (!inside) return;
    carbon_TXNFocus(object, true);
    if (carbon_text_events.dispatching) return;
    sync(object);
    static struct { TXNObject object; uint32_t when, at; } last;
    uint32_t at = offset_at(object, point), low = at, high = at;
    bool words = last.object == object && last.at == at && event->when - last.when <= carbon_GetDblTime();
    last.object = object;
    last.when = event->when;
    last.at = at;
    if (event->modifiers & 0x200) {
        // The end of the selection farther from the click stays.
        TextRange old = view_selection(object);
        uintptr_t end = old.location + old.length;
        low = high = (uint32_t)(at < (old.location + end) / 2 ? end : old.location);
        words = false;
    } else if (words) {
        carbon_txn_word(object->model, at, &low, &high);
    }
    uint32_t over = at, shown = UINT32_MAX;
    do {
        if (over != shown) {
            shown = over;
            uint32_t from = over < low ? over : low, to = over > high ? over : high, edge;
            if (words && over < low) carbon_txn_word(object->model, over, &from, &edge);
            if (words && over > high) carbon_txn_word(object->model, over - 1, &edge, &to);
            select_range(object, (TextRange){from, to - from});
        }
        Point mouse;
        if (!carbon_track_mouse(&mouse)) break;
        over = offset_at(object, from_global(object, mouse, NULL));
    } while (true);
}

/// An I-beam over the text, an arrow elsewhere.
void carbon_TXNAdjustCursor(TXNObject, RgnHandle) CARBON_SYMBOL(TXNAdjustCursor);
void carbon_TXNAdjustCursor(TXNObject object, RgnHandle region) {
    if (!object) return;
    Point mouse;
    carbon_GetGlobalMouse(&mouse);
    bool inside;
    from_global(object, mouse, &inside);
    carbon_cursor_named(inside && !(object->options & 128) ? "IBeamCursor" : "arrowCursor");
    WindowRef window = owner(object);
    if (!region || !inside || !window) return;
    // The cursor stays the same for as long as the mouse is in the region.
    NSRect visible = send_rect(object->scroll, SELECTOR("documentVisibleRect"));
    NSRect base = ((NSRect (*)(id, SEL, NSRect, id))objc_send_rect)(object->text, SELECTOR("convertRect:toView:"), visible, NULL);
    int16_t left = (int16_t)(window->bounds.left + base.origin.x), bottom = (int16_t)(window->bounds.bottom - base.origin.y);
    carbon_region_set(region, &(Rect){(int16_t)(bottom - base.size.height), left, bottom, (int16_t)(left + base.size.width)});
}

// MARK: - The selection and the pasteboard

void carbon_TXNGetSelection(TXNObject, uint32_t *, uint32_t *) CARBON_SYMBOL(TXNGetSelection);
void carbon_TXNGetSelection(TXNObject object, uint32_t *start, uint32_t *end) {
    TextRange range = object ? view_selection(object) : (TextRange){0, 0};
    if (start) *start = (uint32_t)range.location;
    if (end) *end = (uint32_t)(range.location + range.length);
}

Boolean carbon_TXNIsSelectionEmpty(TXNObject) CARBON_SYMBOL(TXNIsSelectionEmpty);
Boolean carbon_TXNIsSelectionEmpty(TXNObject object) { return !object || view_selection(object).length == 0; }

void carbon_TXNSelectAll(TXNObject) CARBON_SYMBOL(TXNSelectAll);
void carbon_TXNSelectAll(TXNObject object) { if (object) SEND1(object->text, "selectAll:", NULL); }

static bool editable(TXNObject object) { return ((Boolean (*)(id, SEL))objc_send)(object->text, SELECTOR("isEditable")); }

OSStatus carbon_TXNCopy(TXNObject) CARBON_SYMBOL(TXNCopy);
OSStatus carbon_TXNCopy(TXNObject object) {
    if (!object) return paramErr;
    SEND1(object->text, "copy:", NULL);
    return noErr;
}

OSStatus carbon_TXNCut(TXNObject) CARBON_SYMBOL(TXNCut);
OSStatus carbon_TXNCut(TXNObject object) {
    if (!object) return paramErr;
    if (!editable(object)) return kTXNOperationNotAllowedErr;
    SEND1(object->text, "cut:", NULL);
    return noErr;
}

OSStatus carbon_TXNPaste(TXNObject) CARBON_SYMBOL(TXNPaste);
OSStatus carbon_TXNPaste(TXNObject object) {
    if (!object) return paramErr;
    if (!editable(object)) return kTXNOperationNotAllowedErr;
    SEND1(object->text, "paste:", NULL);
    return noErr;
}

OSStatus carbon_TXNClear(TXNObject) CARBON_SYMBOL(TXNClear);
OSStatus carbon_TXNClear(TXNObject object) {
    if (!object) return paramErr;
    if (!editable(object)) return kTXNOperationNotAllowedErr;
    SEND1(object->text, "delete:", NULL);
    return noErr;
}

Boolean carbon_TXNIsScrapPastable(void) CARBON_SYMBOL(TXNIsScrapPastable);
Boolean carbon_TXNIsScrapPastable(void) {
    carbon_application();
    id board = SEND(CLASS("NSPasteboard"), "generalPasteboard");
    return board && SEND1(board, "stringForType:", carbon_string("NSStringPboardType"));
}

/// The pasteboard is the one there is, and pasting reads it.
OSStatus carbon_TXNConvertFromPublicScrap(void) CARBON_SYMBOL(TXNConvertFromPublicScrap);
OSStatus carbon_TXNConvertFromPublicScrap(void) { return noErr; }

/// Which of the Edit menu's, the spelling and the font commands the text
/// handles by itself. It handles none: the program's own handlers have them.
OSStatus carbon_TXNSetCommandEventSupport(TXNObject, uint32_t) CARBON_SYMBOL(TXNSetCommandEventSupport);
OSStatus carbon_TXNSetCommandEventSupport(TXNObject object, uint32_t options) {
    if (!object) return paramErr;
    if (options) CARBON_TRACE("text commands 0x%x are the program's to handle", options);
    return noErr;
}

// MARK: - Documents

/// The bytes the text takes, in UTF-16, which it is kept in.
size_t carbon_TXNDataSize(TXNObject) CARBON_SYMBOL(TXNDataSize);
size_t carbon_TXNDataSize(TXNObject object) { return object ? text_length(SEND(object->text, "string")) * 2 : 0; }

/// A range as a document's bytes, for the caller to free.
static OSStatus encode(TXNObject object, OSType type, uint32_t start, uint32_t end, void **bytes, uintptr_t *size) {
    if (type != FOUR('T','E','X','T') && type != FOUR('u','t','x','t') && type != FOUR('u','t','f','8') && type != FOUR('R','T','F',' '))
        return kTXNDisabledFunctionalityErr;   // MLTE's own format, and those of movies
    sync(object);
    if (!carbon_txn_range(object->model, &start, &end)) return paramErr;
    return carbon_txn_encode(object->model, type, start, end, bytes, size) ? noErr : memFullErr;
}

/// The whole text as data, which is the caller's to release.
OSStatus carbon_TXNFlattenObjectToCFDataRef(TXNObject, OSType, id *) CARBON_SYMBOL(TXNFlattenObjectToCFDataRef);
OSStatus carbon_TXNFlattenObjectToCFDataRef(TXNObject object, OSType type, id *out) {
    if (!object || !out) return paramErr;
    *out = NULL;
    void *bytes;
    uintptr_t size;
    OSStatus status = encode(object, type, 0, INT32_MAX, &bytes, &size);
    if (status) return status;
    id data = ((id (*)(id, SEL, const void *, uintptr_t))objc_send)(CLASS("NSData"), SELECTOR("dataWithBytes:length:"), bytes, size);
    free(bytes);
    *out = data ? SEND(data, "retain") : NULL;
    return *out ? noErr : memFullErr;
}

// MacTextEditor.h's options for reading and writing a document.
extern id carbon_kTXNDataOptionDocumentTypeKey CARBON_SYMBOL(kTXNDataOptionDocumentTypeKey);
extern id carbon_kTXNDataOptionCharacterEncodingKey CARBON_SYMBOL(kTXNDataOptionCharacterEncodingKey);
extern id carbon_kTXNRTFDocumentType CARBON_SYMBOL(kTXNRTFDocumentType);
extern id carbon_kTXNPlainTextDocumentType CARBON_SYMBOL(kTXNPlainTextDocumentType);

/// The type a document's options say: 0 for none.
static OSStatus document_type(id options, OSType *type) {
    *type = 0;
    id kind = options ? SEND1(options, "objectForKey:", carbon_kTXNDataOptionDocumentTypeKey) : NULL;
    if (!kind) return noErr;
    if (((Boolean (*)(id, SEL, id))objc_send)(kind, SELECTOR("isEqual:"), carbon_kTXNRTFDocumentType)) {
        *type = FOUR('R','T','F',' ');
        return noErr;
    }
    if (!((Boolean (*)(id, SEL, id))objc_send)(kind, SELECTOR("isEqual:"), carbon_kTXNPlainTextDocumentType)) return kTXNDisabledFunctionalityErr;
    id encoding = SEND1(options, "objectForKey:", carbon_kTXNDataOptionCharacterEncodingKey);
    switch (encoding ? ((int (*)(id, SEL))objc_send)(encoding, SELECTOR("intValue")) : 0) {
    case 0: *type = FOUR('T','E','X','T'); return noErr;
    case 0x100: *type = FOUR('u','t','x','t'); return noErr;
    case 0x08000100: *type = FOUR('u','t','f','8'); return noErr;
    default: return kTXNDisabledFunctionalityErr;
    }
}

OSStatus carbon_TXNReadFromCFURL(TXNObject, uint32_t, uint32_t, id, id, id *) CARBON_SYMBOL(TXNReadFromCFURL);
OSStatus carbon_TXNReadFromCFURL(TXNObject object, uint32_t start, uint32_t end, id options, id url, id *attributes) {
    if (attributes) *attributes = NULL;
    if (!object || !url) return paramErr;
    OSType type;
    OSStatus status = document_type(options, &type);
    if (status) return status;
    // RTF says it is, so a file of no given type is read as what it is.
    if (type != FOUR('u','t','x','t') && type != FOUR('u','t','f','8')) return carbon_TXNSetDataFromCFURLRef(object, url, start, end);
    id data = SEND1(CLASS("NSData"), "dataWithContentsOfURL:", url);
    if (!data) return -43;   // fnfErr
    return carbon_TXNSetData(object, type, SEND(data, "bytes"), (uint32_t)text_length(data), start, end);
}

OSStatus carbon_TXNWriteRangeToCFURL(TXNObject, uint32_t, uint32_t, id, id, id) CARBON_SYMBOL(TXNWriteRangeToCFURL);
OSStatus carbon_TXNWriteRangeToCFURL(TXNObject object, uint32_t start, uint32_t end, id options, id attributes, id url) {
    (void)attributes;
    if (!object || !url) return paramErr;
    OSType type;
    OSStatus status = document_type(options, &type);
    if (status) return status;
    void *bytes;
    uintptr_t size;
    if ((status = encode(object, type, start, end, &bytes, &size))) return status;   // without options, MLTE's own format
    id data = ((id (*)(id, SEL, const void *, uintptr_t))objc_send)(CLASS("NSData"), SELECTOR("dataWithBytes:length:"), bytes, size);
    free(bytes);
    if (!data) return memFullErr;
    return ((Boolean (*)(id, SEL, id, Boolean))objc_send)(data, SELECTOR("writeToURL:atomically:"), url, 1) ? noErr : -36;   // ioErr
}

OSErr carbon_FSWrite(int16_t, int32_t *, const void *) CARBON_SYMBOL(FSWrite);

/// Writes the text at the mark of a fork the program has open. The styles of
/// a 'TEXT' file, which go in its resource fork, aren't written.
OSStatus carbon_TXNSave(TXNObject, OSType, OSType, uint32_t, const FSSpec *, int16_t, int16_t) CARBON_SYMBOL(TXNSave);
OSStatus carbon_TXNSave(TXNObject object, OSType type, OSType resource, uint32_t encoding, const FSSpec *file, int16_t data, int16_t resources) {
    (void)resource; (void)file; (void)resources;
    if (!object) return paramErr;
    if (type == FOUR('T','E','X','T') && encoding == 2) type = FOUR('u','t','x','t');   // kTXNUnicodeEncoding
    void *bytes;
    uintptr_t size;
    OSStatus status = encode(object, type, 0, INT32_MAX, &bytes, &size);
    if (status) return status;
    int32_t count = (int32_t)size;
    status = carbon_FSWrite(data, &count, bytes);
    free(bytes);
    return status;
}
