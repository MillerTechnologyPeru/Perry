// The views of AppKit's behind the standard controls that StandardControls.swift
// makes, and the messages it sends them. A view that has no such method is
// sent nothing.

#include "PerryCarbon.h"
#include "PerryCarbonViews.h"
#include <stdlib.h>

#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

static id answers(id view, const char *selector, SEL *out) {
    if (!view) return NULL;
    *out = objc_selector(selector);
    return ((signed char (*)(id, SEL, SEL))objc_send)(view, SELECTOR("respondsToSelector:"), *out) ? view : NULL;
}

/// The view, if the control has one of its own and it has the method.
static id listener(ControlRef control, const char *selector, SEL *out) {
    return control->isRoot ? NULL : answers(control->view, selector, out);
}

void carbon_tell(ControlRef control, const char *selector, id value) {
    SEL name;
    id view = listener(control, selector, &name);
    if (view) ((void (*)(id, SEL, id))objc_send)(view, name, value);
}

void carbon_tell_number(ControlRef control, const char *selector, long value) {
    SEL name;
    id view = listener(control, selector, &name);
    if (view) ((void (*)(id, SEL, long))objc_send)(view, name, value);
}

void carbon_tell_flag(ControlRef control, const char *selector, bool value) {
    SEL name;
    id view = listener(control, selector, &name);
    if (view) ((void (*)(id, SEL, signed char))objc_send)(view, name, value ? 1 : 0);
}

void carbon_tell_double(ControlRef control, const char *selector, double value) {
    SEL name;
    id view = listener(control, selector, &name);
    if (view) ((void (*)(id, SEL, double))objc_send)(view, name, value);
}

void carbon_tell_float(ControlRef control, const char *selector, double value) {
    SEL name;
    id view = listener(control, selector, &name);
    if (view) ((void (*)(id, SEL, CGFloat))objc_send)(view, name, (CGFloat)value);
}

long carbon_ask_number(ControlRef control, const char *selector) {
    SEL name;
    id view = listener(control, selector, &name);
    return view ? ((long (*)(id, SEL))objc_send)(view, name) : 0;
}

// MARK: - Segments and items, numbered from 0

void carbon_tell_segment(ControlRef control, const char *selector, id value, long index) {
    SEL name;
    id view = listener(control, selector, &name);
    if (view) ((void (*)(id, SEL, id, long))objc_send)(view, name, value, index);
}

void carbon_tell_segment_flag(ControlRef control, const char *selector, bool value, long index) {
    SEL name;
    id view = listener(control, selector, &name);
    if (view) ((void (*)(id, SEL, signed char, long))objc_send)(view, name, value ? 1 : 0, index);
}

void carbon_tell_segment_width(ControlRef control, double width, long index) {
    SEL name;
    id view = listener(control, "setWidth:forSegment:", &name);
    if (view) ((void (*)(id, SEL, CGFloat, long))objc_send)(view, name, (CGFloat)width, index);
}

/// An NSImage of a CGImage, or of an NSImage itself, not retained.
id carbon_nsimage(void *image, bool isNSImage) {
    if (!image || isNSImage) return image;
    id made = ((id (*)(id, SEL, void *, NSSize))objc_send)(SEND(CLASS("NSImage"), "alloc"), SELECTOR("initWithCGImage:size:"), image,
                                                           (NSSize){0, 0});
    return SEND(made, "autorelease");
}

// MARK: - Tabs

/// NSTabView tells its delegate of a tab, rather than sending an action. It
/// tells of one a program chooses too, which isn't a click.
static bool choosing;

static void tab_chosen(id self, SEL selector, id view, id item) {
    (void)self; (void)selector; (void)item;
    if (!choosing) SEND1(carbon_action_target(), "perryCarbonPerform:", view);
}

static id tab_delegate(void) {
    static id made;
    if (made) return made;
    id (*allocate)(id, const char *, size_t) = (id (*)(id, const char *, size_t))carbon_function("/usr/lib/libobjc.A.dylib", "_objc_allocateClassPair");
    void (*register_class)(id) = (void (*)(id))carbon_function("/usr/lib/libobjc.A.dylib", "_objc_registerClassPair");
    Boolean (*add_method)(id, SEL, void *, const char *) = (Boolean (*)(id, SEL, void *, const char *))carbon_function(
        "/usr/lib/libobjc.A.dylib", "_class_addMethod");
    if (!allocate || !register_class || !add_method) return NULL;
    id class = allocate(CLASS("NSObject"), "PerryCarbonTabDelegate", 0);
    if (!class) return NULL;
    add_method(class, SELECTOR("tabView:didSelectTabViewItem:"), (void *)tab_chosen, "v@:@@");
    register_class(class);
    made = SEND(SEND(class, "alloc"), "init");
    return made;
}

void carbon_tabs_add(ControlRef control, id label) {
    choosing = true;
    id item = SEND1(SEND(CLASS("NSTabViewItem"), "alloc"), "initWithIdentifier:", NULL);
    SEND1(item, "setLabel:", label ? label : carbon_string(""));
    SEND1(control->view, "addTabViewItem:", item);
    SEND(item, "release");
    choosing = false;
}

void carbon_tabs_remove_last(ControlRef control) {
    long count = carbon_ask_number(control, "numberOfTabViewItems");
    if (count < 1) return;
    choosing = true;
    id item = ((id (*)(id, SEL, long))objc_send)(control->view, SELECTOR("tabViewItemAtIndex:"), count - 1);
    SEND1(control->view, "removeTabViewItem:", item);
    choosing = false;
}

void carbon_tabs_set_label(ControlRef control, long index, id label) {
    id item = ((id (*)(id, SEL, long))objc_send)(control->view, SELECTOR("tabViewItemAtIndex:"), index);
    SEND1(item, "setLabel:", label ? label : carbon_string(""));
    carbon_control_redisplay(control);
}

void carbon_tabs_select(ControlRef control, long index) {
    choosing = true;
    ((void (*)(id, SEL, long))objc_send)(control->view, SELECTOR("selectTabViewItemAtIndex:"), index);
    choosing = false;
}

/// The number of the chosen tab, from 0, or -1.
long carbon_tabs_selected(ControlRef control) {
    id item = SEND(control->view, "selectedTabViewItem");
    return item ? ((long (*)(id, SEL, id))objc_send)(control->view, SELECTOR("indexOfTabViewItem:"), item) : -1;
}

/// The tab at a point from the view's top left, from 0, or -1.
long carbon_tabs_at(ControlRef control, double x, double y) {
    id item = ((id (*)(id, SEL, NSPoint))objc_send)(control->view, SELECTOR("tabViewItemAtPoint:"), (NSPoint){(CGFloat)x, (CGFloat)y});
    return item ? ((long (*)(id, SEL, id))objc_send)(control->view, SELECTOR("indexOfTabViewItem:"), item) : -1;
}

/// Where a tab's contents go, from the view's top left.
void carbon_tabs_content(ControlRef control, Rect *out) {
    NSRect content = ((NSRect (*)(id, SEL))objc_send_rect)(control->view, SELECTOR("contentRect"));
    *out = (Rect){(int16_t)content.origin.y, (int16_t)content.origin.x, (int16_t)(content.origin.y + content.size.height),
                  (int16_t)(content.origin.x + content.size.width)};
}

// MARK: - Making views

/// A button, or another that sends an action, to do what it says.
static id acting(id view) {
    SEL set;
    if (answers(view, "setTarget:", &set)) SEND1(view, "setTarget:", carbon_action_target());
    if (answers(view, "setAction:", &set)) ((void (*)(id, SEL, SEL))objc_send)(view, set, SELECTOR("perryCarbonPerform:"));
    return view;
}

static id plain(id class) { return SEND(SEND(class, "alloc"), "init"); }

static void set_long(id view, const char *selector, long value) { ((void (*)(id, SEL, long))objc_send)(view, objc_selector(selector), value); }
static void set_flag(id view, const char *selector, bool value) { ((void (*)(id, SEL, signed char))objc_send)(view, objc_selector(selector), value ? 1 : 0); }

/// The view for a kind of control StandardControls.swift makes; NULL for
/// another.
id carbon_standard_view(OSType kind) {
    id view = NULL;
    switch (kind) {
    case FOUR('b', 'e', 'v', 'l'):
        view = plain(CLASS("NSButton"));
        SEND1(view, "setTitle:", carbon_string(""));
        set_long(view, "setBezelStyle:", 10);   // NSBezelStyleTexturedSquare: square corners
        return acting(view);
    case FOUR('r', 'n', 'd', 'b'):
        view = plain(CLASS("NSButton"));
        SEND1(view, "setTitle:", carbon_string(""));
        set_long(view, "setBezelStyle:", 7);   // circular
        return acting(view);
    case FOUR('d', 'i', 's', 'b'):
        view = plain(CLASS("NSButton"));
        SEND1(view, "setTitle:", carbon_string(""));
        set_long(view, "setBezelStyle:", 1);
        return acting(view);
    case FOUR('d', 'i', 's', 't'): case FOUR('p', 'a', 'r', 'r'):
        view = plain(CLASS("NSButton"));
        SEND1(view, "setTitle:", carbon_string(""));
        set_flag(view, "setBordered:", false);
        return kind == FOUR('p', 'a', 'r', 'r') ? view : acting(view);
    case FOUR('p', 'o', 'p', 'b'): return acting(plain(CLASS("NSPopUpButton")));
    case FOUR('l', 'a', 'r', 'r'): return acting(plain(CLASS("NSStepper")));
    case FOUR('s', 'l', 'd', 'r'): return acting(plain(CLASS("NSSlider")));
    case FOUR('s', 'g', 'm', 't'): return acting(plain(CLASS("NSSegmentedControl")));
    case FOUR('s', 'r', 'f', 'd'): return plain(CLASS("NSSearchField"));
    case FOUR('c', 'b', 'b', 'x'): return acting(plain(CLASS("NSComboBox")));
    case FOUR('c', 'l', 'c', 'k'): return acting(plain(CLASS("NSDatePicker")));
    case FOUR('w', 'e', 'l', 'l'):
        view = plain(CLASS("NSImageView"));
        set_long(view, "setImageFrameStyle:", 2);   // NSImageFrameGrayBezel
        return view;
    case FOUR('i', 'c', 'o', 'n'): return plain(CLASS("NSImageView"));
    case FOUR('p', 'r', 'g', 'b'):
        view = plain(CLASS("NSProgressIndicator"));
        set_flag(view, "setIndeterminate:", false);
        return view;
    case FOUR('c', 'a', 'r', 'r'):
        view = plain(CLASS("NSProgressIndicator"));
        set_long(view, "setStyle:", 1);   // spinning
        return view;
    case FOUR('s', 'e', 'p', 'a'):
        view = plain(CLASS("NSBox"));
        set_long(view, "setBoxType:", 2);
        return view;
    case FOUR('c', 'g', 'r', 'p'): case FOUR('p', 'g', 'r', 'p'): case FOUR('p', 'l', 'a', 'c'): case FOUR('w', 'h', 'e', 'd'):
        view = plain(CLASS("NSBox"));
        SEND1(view, "setTitle:", carbon_string(""));
        return view;
    case FOUR('t', 'a', 'b', 's'):
        view = plain(CLASS("NSTabView"));
        SEND1(view, "setDelegate:", tab_delegate());
        return view;
    case FOUR('r', 'g', 'r', 'p'): case FOUR('g', 'r', 'o', 'w'): case FOUR('h', 'i', 'n', 's'): return plain(CLASS("NSView"));
    default: return NULL;
    }
}

double carbon_ask_double(ControlRef control, const char *selector) {
    SEL name;
    id view = listener(control, selector, &name);
    return view ? ((double (*)(id, SEL))objc_send)(view, name) : 0;
}

double carbon_text_width(const char *text) {
    id label = carbon_label_view(carbon_string(text), false);
    NSSize size = ((NSSize (*)(id, SEL))objc_send_stret)(SEND(label, "cell"), SELECTOR("cellSize"));
    SEND(label, "release");
    return size.width;
}

// MARK: - Menus

MenuRef carbon_GetMenuHandle(int16_t identifier) CARBON_SYMBOL(GetMenuHandle);
MenuRef carbon_GetMenu(int16_t identifier) CARBON_SYMBOL(GetMenu);
uint16_t carbon_CountMenuItems(MenuRef menu) CARBON_SYMBOL(CountMenuItems);
int32_t carbon_PopUpMenuSelect(MenuRef menu, int16_t top, int16_t left, uint16_t item) CARBON_SYMBOL(PopUpMenuSelect);

OSStatus carbon_RetainMenu(MenuRef menu) CARBON_SYMBOL(RetainMenu);
OSStatus carbon_ReleaseMenu(MenuRef menu) CARBON_SYMBOL(ReleaseMenu);
void carbon_SetControlPopupMenuHandle(ControlRef control, MenuRef menu) CARBON_SYMBOL(SetControlPopupMenuHandle);

void carbon_menu_retain(void *menu) { carbon_RetainMenu(menu); }
void carbon_menu_release(void *menu) { carbon_ReleaseMenu(menu); }
void carbon_popup_set_menu(ControlRef control, void *menu) { carbon_SetControlPopupMenuHandle(control, menu); }
void *carbon_popup_menu(ControlRef control) { return control->menu; }

ControlRef carbon_popup_make(WindowRef window, const Rect *bounds, void *menu, id title) {
    ControlRef control = carbon_popup_control(window, bounds, menu, 1, 0, title);
    if (control) carbon_SetControlPopupMenuHandle(control, menu);
    return control;
}

void *carbon_menu_numbered(int16_t identifier) {
    MenuRef menu = carbon_GetMenuHandle(identifier);
    return menu ? menu : carbon_GetMenu(identifier);
}

int carbon_menu_count(void *menu) { return menu ? carbon_CountMenuItems(menu) : 0; }

int carbon_control_choose(ControlRef control, void *menu, uint16_t item) {
    WindowRef window = control->window;
    if (!window || !menu) return 0;
    int32_t chosen = carbon_PopUpMenuSelect(menu, (int16_t)(control->bounds.bottom + window->bounds.top),
                                            (int16_t)(control->bounds.left + window->bounds.left), item);
    return chosen & 0xFFFF;
}

// MARK: - The checkbox or pop-up button in a group box's title

typedef struct accessory {
    ControlRef control;
    id view;
    struct accessory *next;
} accessory;
static accessory *accessories;

static id accessory_of(ControlRef control) {
    for (accessory *each = accessories; each; each = each->next)
        if (each->control == control) return each->view;
    return NULL;
}

ControlRef carbon_accessory_owner(id view) {
    for (accessory *each = accessories; each; each = each->next)
        if (each->view == view) return each->control;
    return NULL;
}

void carbon_accessory_forget(ControlRef control) {
    for (accessory **link = &accessories; *link; link = &(*link)->next)
        if ((*link)->control == control) {
            accessory *found = *link;
            *link = found->next;
            SEND(found->view, "release");
            free(found);
            return;
        }
}

void carbon_accessory_add(ControlRef control, id title, bool menu, int left) {
    accessory *new = calloc(1, sizeof *new);
    if (!new) return;
    CGFloat width = control->bounds.right - control->bounds.left, height = control->bounds.bottom - control->bounds.top;
    ((void (*)(id, SEL, NSSize))objc_send)(control->view, SELECTOR("setFrameSize:"), (NSSize){width, height});
    new->control = control;
    new->view = menu ? acting(plain(CLASS("NSPopUpButton"))) : carbon_choice_view(title, false);
    NSRect frame = {{left, height - 20}, {width - left - 8, 20}};
    ((void (*)(id, SEL, NSRect))objc_send)(new->view, SELECTOR("setFrame:"), frame);
    if (!menu) SEND(new->view, "sizeToFit");
    set_long(new->view, "setAutoresizingMask:", 8);   // NSViewMinYMargin: stays at the top
    SEND1(control->view, "addSubview:", new->view);
    new->next = accessories;
    accessories = new;
}

void carbon_accessory_set_title(ControlRef control, id title) {
    id view = accessory_of(control);
    if (!view || control->kind != FOUR('c', 'g', 'r', 'p')) return;
    SEND1(view, "setTitle:", title ? title : carbon_string(""));
    SEND(view, "sizeToFit");
}

void carbon_accessory_set_menu(ControlRef control, void *menu) {
    id view = accessory_of(control);
    if (!view || !menu) return;
    carbon_menu_set_plain(menu);
    SEND1(view, "setMenu:", carbon_menu_object(menu));
}

void carbon_accessory_set_value(ControlRef control, long value) {
    id view = accessory_of(control);
    if (!view) return;
    if (control->kind == FOUR('c', 'g', 'r', 'p')) {
        if (value < 0) set_flag(view, "setAllowsMixedState:", true);
        set_long(view, "setState:", value);
    } else set_long(view, "selectItemAtIndex:", value);
}

long carbon_accessory_value(ControlRef control) {
    id view = accessory_of(control);
    return view ? ((long (*)(id, SEL))objc_send)(view, control->kind == FOUR('c', 'g', 'r', 'p') ? SELECTOR("state") : SELECTOR("indexOfSelectedItem")) : 0;
}

void carbon_accessory_enable(ControlRef control, bool enabled) {
    id view = accessory_of(control);
    if (view) set_flag(view, "setEnabled:", enabled);
}

// MARK: - Clocks, whose times are from 2001

void carbon_clock_show(ControlRef control, double time) {
    carbon_tell(control, "setDateValue:",
                ((id (*)(id, SEL, double))objc_send)(CLASS("NSDate"), SELECTOR("dateWithTimeIntervalSinceReferenceDate:"), time));
}

double carbon_clock_read(ControlRef control) {
    id date = SEND(control->view, "dateValue");
    return date ? ((double (*)(id, SEL))objc_send)(date, SELECTOR("timeIntervalSinceReferenceDate")) : 0;
}

// MARK: - Combo boxes

void carbon_items_remove_all(ControlRef control) { carbon_tell(control, "removeAllItems", NULL); }
void carbon_items_add(ControlRef control, id text) { carbon_tell(control, "addItemWithObjectValue:", text); }

long carbon_array_count(id array) { return array ? ((long (*)(id, SEL))objc_send)(array, SELECTOR("count")) : 0; }
id carbon_array_item(id array, long index) { return ((id (*)(id, SEL, long))objc_send)(array, SELECTOR("objectAtIndex:"), index); }

// MARK: - A program's own NSView

void carbon_control_replace_view(ControlRef control, id view) {
    if (control->isRoot) return;
    id old = control->view;
    control->view = view ? SEND(view, "retain") : plain(CLASS("NSView"));
    if (old) {
        SEND(old, "removeFromSuperview");
        SEND(old, "release");
    }
    carbon_control_attach(control, control->window);
}

// MARK: - Procedure pointers

#define UPP(Name)                                                                  \
    void *carbon_New##Name##UPP(void *proc) CARBON_SYMBOL(New##Name##UPP);         \
    void *carbon_New##Name##UPP(void *proc) { return proc; }                       \
    void carbon_Dispose##Name##UPP(void *upp) CARBON_SYMBOL(Dispose##Name##UPP);   \
    void carbon_Dispose##Name##UPP(void *upp) { (void)upp; }

/// Its Invoke, which calls it with what it is given.
#define INVOKE(Result, Name, none, parameters, types, arguments)                                      \
    UPP(Name)                                                                                         \
    Result carbon_Invoke##Name##UPP parameters CARBON_SYMBOL(Invoke##Name##UPP);                      \
    Result carbon_Invoke##Name##UPP parameters { if (!upp) return none; return ((Result (*) types)upp) arguments; }

#define NOTHING
INVOKE(void, ControlUserPaneDraw, NOTHING, (ControlRef control, int16_t part, void *upp), (ControlRef, int16_t), (control, part))
INVOKE(int16_t, ControlUserPaneHitTest, 0, (ControlRef control, Point where, void *upp), (ControlRef, Point), (control, where))
INVOKE(int16_t, ControlUserPaneTracking, 0, (ControlRef control, Point start, void *action, void *upp), (ControlRef, Point, void *),
       (control, start, action))
INVOKE(void, ControlUserPaneIdle, NOTHING, (ControlRef control, void *upp), (ControlRef), (control))
INVOKE(int16_t, ControlUserPaneKeyDown, 0, (ControlRef control, int16_t keyCode, int16_t charCode, int16_t modifiers, void *upp),
       (ControlRef, int16_t, int16_t, int16_t), (control, keyCode, charCode, modifiers))
INVOKE(void, ControlUserPaneActivate, NOTHING, (ControlRef control, Boolean activating, void *upp), (ControlRef, Boolean), (control, activating))
INVOKE(int16_t, ControlUserPaneFocus, 0, (ControlRef control, int16_t action, void *upp), (ControlRef, int16_t), (control, action))
INVOKE(void, ControlUserPaneBackground, NOTHING, (ControlRef control, void *info, void *upp), (ControlRef, void *), (control, info))
INVOKE(void, ControlEditTextValidation, NOTHING, (ControlRef control, void *upp), (ControlRef), (control))
INVOKE(Boolean, EditUnicodePostUpdate, 0, (Handle text, unsigned long length, unsigned long start, unsigned long end, void *refCon, void *upp),
       (Handle, unsigned long, unsigned long, unsigned long, void *), (text, length, start, end, refCon))
