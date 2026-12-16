// Carbon's window-backed Multilingual Text Engine, using AppKit for
// document loading, layout, selection and scrolling.
#include "PerryCarbon.h"
#include "PerryCarbonViews.h"
#include <stdlib.h>
#include <string.h>
#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

typedef struct { int32_t top, left, bottom, right; } TXNLongRect;
typedef struct { uintptr_t location, length; } TextRange;
typedef struct {
    WindowRef window;
    id scroll, text;
    ControlRef control;
    void *model;
    uint32_t options;
    int16_t family;
    uint8_t face;
    CGFloat size;
} *TXNObject;

extern void *carbon_txn_create(const Rect *, uint32_t);
extern void carbon_txn_release(void *);
extern void carbon_txn_bounds(void *, Rect *, TXNLongRect *, TXNLongRect *);
extern void carbon_txn_set_bounds(void *, const Rect *, const TXNLongRect *);
extern bool carbon_txn_controls(void *, bool, uint32_t, const OSType *, const uintptr_t *, bool *);
extern bool carbon_txn_select(void *, uint32_t, uint32_t);
extern void carbon_txn_selection(void *, uintptr_t *, uintptr_t *);
extern id carbon_txn_replace(void *, OSType, const void *, uint32_t, uint32_t, uint32_t, uintptr_t *, uintptr_t *);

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
    return true;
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
    carbon_txn_release(object->model);
    if (object->control) carbon_DisposeControl(object->control);
    else SEND(object->scroll, "release");
    SEND(object->text, "release");
    free(object);
}

OSStatus carbon_TXNGetRectBounds(TXNObject, Rect *, TXNLongRect *, TXNLongRect *) CARBON_SYMBOL(TXNGetRectBounds);
OSStatus carbon_TXNGetRectBounds(TXNObject object, Rect *view, TXNLongRect *destination, TXNLongRect *text) {
    if (!object) return paramErr;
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
    id string = carbon_txn_replace(object->model, type, bytes, size, start, end, &range.location, &range.length);
    if (!string) return paramErr;
    ((void (*)(id, SEL, TextRange, id))objc_send)(object->text, SELECTOR("replaceCharactersInRange:withString:"), range, string);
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
    id replaced = utf8 ? carbon_txn_replace(object->model, FOUR('u','t','f','8'), utf8, strlen(utf8),
                                           start, end, &range.location, &range.length) : NULL;
    if (replaced) {
        ((void (*)(id, SEL, TextRange, id))objc_send)(SEND(object->text, "textStorage"),
            SELECTOR("replaceCharactersInRange:withAttributedString:"), range, attributed);
        SEND(object->text, "sizeToFit");
    }
    SEND(attributed, "release");
    if (!replaced) return paramErr;
    return noErr;
}

OSStatus carbon_TXNSetSelection(TXNObject, uint32_t, uint32_t) CARBON_SYMBOL(TXNSetSelection);
OSStatus carbon_TXNSetSelection(TXNObject object, uint32_t start, uint32_t end) {
    if (!object || !carbon_txn_select(object->model, start, end)) return paramErr;
    TextRange range;
    carbon_txn_selection(object->model, &range.location, &range.length);
    ((void (*)(id, SEL, TextRange))objc_send)(object->text, SELECTOR("setSelectedRange:"), range);
    return noErr;
}

/// A click in the text makes it what is typed into. AppKit has the event too,
/// and puts the insertion point where it was.
void carbon_TXNClick(TXNObject, const void *) CARBON_SYMBOL(TXNClick);
void carbon_TXNClick(TXNObject object, const void *event) {
    if (!object || !event) return;
    id window = SEND(object->text, "window");
    if (window) SEND1(window, "makeFirstResponder:", object->text);
}

void carbon_TXNShowSelection(TXNObject, Boolean) CARBON_SYMBOL(TXNShowSelection);
void carbon_TXNShowSelection(TXNObject object, Boolean end) {
    if (!object) return;
    TextRange range;
    carbon_txn_selection(object->model, &range.location, &range.length);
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
    uintptr_t length = ((uintptr_t (*)(id, SEL))objc_send)(string, SELECTOR("length"));
    if (end == INT32_MAX) end = length;
    if (start > end || end > length || end - start > INT32_MAX / 2) return paramErr;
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
