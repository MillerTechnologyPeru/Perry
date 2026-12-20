// The Control Manager and HIView: a control is a view of AppKit's in its
// window's content (a button, a pop-up button, a checkbox, radio buttons, a
// group box, a text field, an image view), with Carbon's ID, bounds in the
// window's coordinates, a parent and a value between its minimum and
// maximum. Which control is in which, where each is and its state are the
// view's behind it (Views.swift); this file shows them. Buttons send their
// commands as Carbon's do; a pop-up button's value is its chosen item's
// number, a checkbox's its state, a radio group's its chosen button's
// number; a scrolling text box shows its 'TEXT' resource.

#include "PerryCarbon.h"
#include "PerryCarbonViews.h"

#include <stdlib.h>
#include <string.h>

#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

typedef struct control_property {
    struct control_property *next;
    OSType creator, tag;
    uint32_t attributes;
    size_t size;
    uint8_t data[];
} control_property;

#define KIND_RADIO FOUR('r', 'd', 'i', 'o')
#define KIND_SCROLLBAR FOUR('s', 'b', 'a', 'r')
#define KIND_SLIDER FOUR('s', 'l', 'd', 'r')
#define KIND_PROGRESS FOUR('p', 'r', 'g', 'b')
#define KIND_STATIC FOUR('s', 't', 'x', 't')
#define KIND_GROUP FOUR('g', 'r', 'p', 'b')
#define KIND_USER FOUR('u', 'p', 'a', 'n')

#define KIND_BUTTON FOUR('b', 'u', 't', 'n')
#define KIND_POPUP FOUR('p', 'o', 'p', 'b')
#define KIND_CHECKBOX FOUR('c', 'b', 'o', 'x')
#define KIND_RADIO_GROUP FOUR('r', 'g', 'r', 'p')
#define KIND_EDIT_TEXT FOUR('e', 't', 'x', 't')
#define KIND_SEARCH FOUR('s', 'r', 'f', 'd')
#define KIND_COMBO FOUR('c', 'b', 'b', 'x')

/// Whether its text is edited in it.
static bool is_field(ControlRef control) {
    return control->kind == KIND_EDIT_TEXT || control->kind == KIND_SEARCH || control->kind == KIND_COMBO;
}

static void write_value(ControlRef control);
static void control_forget(ControlRef control);

#define KIND_IMAGE FOUR('i', 'm', 'a', 'g')
/// A program's own view, whose handlers draw it.
#define KIND_PROGRAM FOUR('h', 'i', 'o', 'b')

enum { controlHandleInvalidErr = -30599 };

static ControlRef controls;

ControlRef carbon_control_from(void *pointer) {
    ControlRef control = pointer;
    return control && control->magic == CARBON_CONTROL_MAGIC ? control : NULL;
}

#define control_from carbon_control_from

// MARK: - Actions

typedef struct action {
    id sender;
    uint32_t command;
    WindowRef window;
    void *menu;
    uint16_t item;
    struct action *next;
} action;

static action *actions;

int32_t carbon_GetControl32BitValue(ControlRef control) CARBON_SYMBOL(GetControl32BitValue);
uint32_t carbon_GetCurrentKeyModifiers(void) CARBON_SYMBOL(GetCurrentKeyModifiers);

void carbon_action_register(id sender, uint32_t command, WindowRef window, void *menu, uint16_t item) {
    for (action *existing = actions; existing; existing = existing->next)
        if (existing->sender == sender) {
            existing->command = command;
            existing->window = window;
            existing->menu = menu;
            existing->item = item;
            return;
        }
    action *made = calloc(1, sizeof *made);
    if (!made) return;
    *made = (action){sender, command, window, menu, item, actions};
    actions = made;
}

static int16_t chosen_part(ControlRef control);

/// Tells a control a part of it was chosen: kEventControlHit.
static OSStatus send_hit(ControlRef control, int16_t part, uint32_t modifiers) {
    if (carbon_target_is_idle(control->target) && (!control->window || carbon_target_is_idle(control->window->target))
        && carbon_target_is_idle(carbon_application_target())) return eventNotHandledErr;
    void *event = carbon_event_make(FOUR('c', 'n', 't', 'l'), 1);
    if (!event) return memFullErr;
    const uint32_t reference = FOUR('c', 't', 'r', 'l'), partName = FOUR('c', 'p', 'r', 't'), number = FOUR('m', 'a', 'g', 'n');
    carbon_event_put(event, FOUR('-', '-', '-', '-'), reference, sizeof control, &control);
    carbon_event_put(event, partName, partName, sizeof part, &part);
    carbon_event_put(event, FOUR('k', 'm', 'o', 'd'), number, sizeof modifiers, &modifiers);
    OSStatus status = carbon_event_send(event, control->target);
    carbon_event_drop(event);
    return status;
}

OSStatus carbon_control_hit(ControlRef control, int16_t part, uint32_t modifiers) {
    if (!(control = control_from(control))) return controlHandleInvalidErr;
    WindowRef window = control->window;
    uint32_t command = control->command;
    OSStatus status = send_hit(control, part, modifiers);
    if (status != eventNotHandledErr || !command) return status;
    // Its handlers may have disposed of it and its window.
    for (ControlRef each = controls; each; each = each->next)
        if (each == control) return carbon_process_command(command, control, NULL, 0, carbon_window_from(window) ? window->target : NULL);
    return status;
}

static void perform(id self, SEL selector, id sender) {
    (void)self; (void)selector;
    // A radio button chooses itself in its group, which sends the command.
    for (ControlRef group = controls; group; group = group->next)
        for (int index = 0; index < group->radio_count; index++)
            if (group->radios[index] == sender) {
                carbon_view_set_value(group, index + 1);
                write_value(group);
                sender = group->view;
            }
    action *found = actions;
    while (found && found->sender != sender) found = found->next;
    if (found && found->menu) {
        WindowRef window = carbon_window_from(found->window);
        uint32_t command = found->command;
        void *menu = found->menu;
        uint16_t item = found->item;
        carbon_menu_chosen(menu, item);
        carbon_menu_command_sent(carbon_process_command(command, NULL, menu, item, window ? window->target : NULL));
        return;
    }
    // A control's command carries the control, and its handlers are told of
    // it whether it has one or not.
    ControlRef control = controls;
    while (control && control->view != sender) control = control->next;
    if (!control) control = carbon_accessory_owner(sender);
    if (!found && !control) return;
    WindowRef window = carbon_window_from(found ? found->window : control->window);
    uint32_t command = found ? found->command : control->command;
    if (control) {
        int16_t part = chosen_part(control);
        if (!carbon_standard_chosen(control, &part, &command)) return;
        carbon_GetControl32BitValue(control);   // as the user left it
        if (control->kind == KIND_RADIO_GROUP) part = chosen_part(control);
        if (send_hit(control, part, carbon_GetCurrentKeyModifiers()) != eventNotHandledErr) return;
        if (window && !(window = carbon_window_from(window))) return;
        if (!command && !found) return;
    }
    carbon_process_command(command, control, NULL, 0, window ? window->target : NULL);
}

/// The object AppKit's controls and menu items send their actions to,
/// of a class made for it.
id carbon_action_target(void) {
    static id target;
    if (target) return target;
    id (*allocate)(id, const char *, size_t) = (id (*)(id, const char *, size_t))carbon_function("/usr/lib/libobjc.A.dylib", "_objc_allocateClassPair");
    void (*register_class)(id) = (void (*)(id))carbon_function("/usr/lib/libobjc.A.dylib", "_objc_registerClassPair");
    Boolean (*add_method)(id, SEL, void *, const char *) = (Boolean (*)(id, SEL, void *, const char *))carbon_function(
        "/usr/lib/libobjc.A.dylib", "_class_addMethod");
    if (!allocate || !register_class || !add_method) return NULL;
    id class = allocate(CLASS("NSObject"), "PerryCarbonActionTarget", 0);
    if (!class) return NULL;
    add_method(class, SELECTOR("perryCarbonPerform:"), (void *)perform, "v@:@");
    register_class(class);
    target = SEND(SEND(class, "alloc"), "init");
    return target;
}

// MARK: - Controls

NSRect carbon_view_frame(WindowRef window, const Rect *bounds) {
    CGFloat height = window->bounds.bottom - window->bounds.top;
    return (NSRect){{bounds->left, height - bounds->bottom}, {bounds->right - bounds->left, bounds->bottom - bounds->top}};
}

/// A control with no window, whose view isn't in one of AppKit's yet.
static ControlRef control_make(id view, OSType kind, bool visible) {
    ControlRef control = calloc(1, sizeof *control);
    if (!control) return NULL;
    control->magic = CARBON_CONTROL_MAGIC;
    control->retains = 1;
    control->view = view;
    control->kind = kind;
    if (kind == KIND_CHECKBOX || kind == KIND_RADIO) control->maximum = 2;
    control->target = carbon_target_new(control);
    control->next = controls;
    controls = control;
    carbon_view_make(control, visible);
    return control;
}

/// In Swift's hands: a window's root view or its content view.
ControlRef carbon_control_make_root(WindowRef window, OSType kind) {
    ControlRef control = calloc(1, sizeof *control);
    if (!control) return NULL;
    control->magic = CARBON_CONTROL_MAGIC;
    control->retains = 1;
    control->window = window;
    control->view = window->view;
    control->kind = kind;
    control->isRoot = true;
    control->target = carbon_target_new(control);
    control->next = controls;
    controls = control;
    return control;
}

ControlRef carbon_root_control(WindowRef window) {
    if (!(window = carbon_window_from(window))) return NULL;
    if (!window->rootView) carbon_window_views_make(window);
    return carbon_window_content(window);
}

void carbon_control_attach(ControlRef control, WindowRef window) {
    if (control->isRoot || !control->view) return;
    if (!window) {
        SEND(control->view, "removeFromSuperview");
        return;
    }
    carbon_control_show_place(control);
    SEND1(window->view, "addSubview:", control->view);
}

void carbon_control_show_place(ControlRef control) {
    if (control->isRoot || !control->view || !control->window) return;
    ((void (*)(id, SEL, NSRect))objc_send)(control->view, SELECTOR("setFrame:"), carbon_view_frame(control->window, &control->bounds));
}

void carbon_controls_stack(WindowRef window, const ControlRef *order, int count) {
    for (int index = 0; index < count; index++)
        if (!order[index]->isRoot && order[index]->view)
            ((void (*)(id, SEL, id, long, id))objc_send)(window->view, SELECTOR("addSubview:positioned:relativeTo:"),
                                                         order[index]->view, 1, NULL);   // NSWindowAbove
}

ControlRef carbon_control_new(WindowRef window, ControlRef parent, id view, const Rect *bounds, OSType kind) {
    if (!(window = carbon_window_from(window))) return NULL;
    if (!parent) parent = carbon_root_control(window);
    ControlRef control = parent ? control_make(view, kind, true) : NULL;
    if (!control) return NULL;
    window->hasRootControl = true;
    Rect place = *bounds;
    if (parent != carbon_root_control(window)) carbon_OffsetRect(&place, -parent->bounds.left, -parent->bounds.top);
    carbon_view_set_bounds(control, &place);
    carbon_view_add(parent, control);
    return control;
}

void carbon_control_set_id(ControlRef control, OSType signature, int32_t identifier) {
    if (!(control = control_from(control))) return;
    control->signature = signature;
    control->identifier = identifier;
}

#pragma pack(push, 2)
#define VIEW_ID(name, number) const ControlID carbon_##name CARBON_SYMBOL(name) = {FOUR('w', 'i', 'n', 'd'), number}
VIEW_ID(kHIViewWindowContentID, 1);
VIEW_ID(kHIViewWindowCloseBoxID, 2);
VIEW_ID(kHIViewWindowCollapseBoxID, 3);
VIEW_ID(kHIViewWindowZoomBoxID, 4);
VIEW_ID(kHIViewWindowToolbarButtonID, 5);
VIEW_ID(kHIViewWindowTitleID, 6);
VIEW_ID(kHIViewWindowGrowBoxID, 7);
VIEW_ID(kHIViewWindowToolbarID, 8);
const ControlID carbon_kHIViewMenuContentID CARBON_SYMBOL(kHIViewMenuContentID) = {FOUR('m', 'e', 'n', 'u'), 0};
#pragma pack(pop)

OSStatus carbon_GetControlByID(WindowRef window, const ControlID *identifier, ControlRef *out) CARBON_SYMBOL(GetControlByID);
OSStatus carbon_GetControlByID(WindowRef window, const ControlID *identifier, ControlRef *out) {
    if (!(window = carbon_window_from(window)) || !identifier || !out) return paramErr;
    for (ControlRef control = controls; control; control = control->next)
        if (control->window == window && control->signature == identifier->signature && control->identifier == identifier->id) {
            *out = control;
            return noErr;
        }
    *out = NULL;
    return -30584;   // errItemNotControl
}

OSStatus carbon_HIViewFindByID(ControlRef root, ControlID identifier, ControlRef *out) CARBON_SYMBOL(HIViewFindByID);
OSStatus carbon_HIViewFindByID(ControlRef root, ControlID identifier, ControlRef *out) {
    if (!out) return paramErr;
    if (!(root = control_from(root))) return paramErr;
    *out = carbon_view_find(root, identifier.signature, identifier.id);
    return *out ? noErr : -30584;
}

OSStatus carbon_GetControlID(ControlRef control, ControlID *identifier) CARBON_SYMBOL(GetControlID);
OSStatus carbon_GetControlID(ControlRef control, ControlID *identifier) {
    if (!(control = control_from(control)) || !identifier) return paramErr;
    *identifier = (ControlID){control->signature, control->identifier};
    return noErr;
}

OSStatus carbon_SetControlID(ControlRef control, const ControlID *identifier) CARBON_SYMBOL(SetControlID);
OSStatus carbon_SetControlID(ControlRef control, const ControlID *identifier) {
    if (!(control = control_from(control)) || !identifier) return paramErr;
    control->signature = identifier->signature;
    control->identifier = identifier->id;
    return noErr;
}

void carbon_SetControlCommandID(ControlRef control, uint32_t command) CARBON_SYMBOL(SetControlCommandID);
void carbon_SetControlCommandID(ControlRef control, uint32_t command) {
    if (!(control = control_from(control))) return;
    control->command = command;
    if (control->view) carbon_action_register(control->view, command, control->window, NULL, 0);
}

OSStatus carbon_GetControlCommandID(ControlRef control, uint32_t *command) CARBON_SYMBOL(GetControlCommandID);
OSStatus carbon_GetControlCommandID(ControlRef control, uint32_t *command) {
    if (!(control = control_from(control)) || !command) return paramErr;
    *command = control->command;
    return noErr;
}

Rect *carbon_GetControlBounds(ControlRef control, Rect *bounds) CARBON_SYMBOL(GetControlBounds);
Rect *carbon_GetControlBounds(ControlRef control, Rect *bounds) {
    if (!bounds) return NULL;
    *bounds = (Rect){0, 0, 0, 0};
    if ((control = control_from(control))) carbon_view_get_bounds(control, bounds);
    return bounds;
}

void carbon_SetControlBounds(ControlRef control, const Rect *bounds) CARBON_SYMBOL(SetControlBounds);
void carbon_SetControlBounds(ControlRef control, const Rect *bounds) {
    if ((control = control_from(control)) && bounds) carbon_view_set_bounds(control, bounds);
}

void carbon_ShowControl(ControlRef control) CARBON_SYMBOL(ShowControl);
void carbon_ShowControl(ControlRef control) { if ((control = control_from(control))) carbon_view_set_visible(control, true); }

void carbon_HideControl(ControlRef control) CARBON_SYMBOL(HideControl);
void carbon_HideControl(ControlRef control) { if ((control = control_from(control))) carbon_view_set_visible(control, false); }

OSStatus carbon_SetControlVisibility(ControlRef control, Boolean visible, Boolean draw) CARBON_SYMBOL(SetControlVisibility);
OSStatus carbon_SetControlVisibility(ControlRef control, Boolean visible, Boolean draw) {
    (void)draw;
    if (!(control = control_from(control))) return paramErr;
    carbon_view_set_visible(control, visible);
    return noErr;
}

void carbon_control_show_state(ControlRef control, bool hidden, bool enabled) {
    if (!control->view || control->isRoot) return;
    ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setHidden:"), hidden ? 1 : 0);
    if (control->kind == KIND_BUTTON || control->kind == KIND_POPUP || control->kind == KIND_CHECKBOX ||
        is_field(control) || control->kind == KIND_RADIO || control->kind == KIND_SLIDER ||
        (control->kind == KIND_SCROLLBAR && (!enabled || control->maximum > control->minimum)))
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setEnabled:"), enabled ? 1 : 0);
    for (int index = 0; index < control->radio_count; index++)
        ((void (*)(id, SEL, signed char))objc_send)(control->radios[index], SELECTOR("setEnabled:"), enabled ? 1 : 0);
    if (carbon_is_standard(control)) carbon_tell_flag(control, "setEnabled:", enabled);
    carbon_accessory_enable(control, enabled);
}

OSStatus carbon_ActivateControl(ControlRef control) CARBON_SYMBOL(ActivateControl);
OSStatus carbon_ActivateControl(ControlRef control) {
    if (!(control = control_from(control))) return paramErr;
    carbon_view_set_active(control, true);
    return noErr;
}

OSStatus carbon_DeactivateControl(ControlRef control) CARBON_SYMBOL(DeactivateControl);
OSStatus carbon_DeactivateControl(ControlRef control) {
    if (!(control = control_from(control))) return paramErr;
    carbon_view_set_active(control, false);
    return noErr;
}

OSStatus carbon_EnableControl(ControlRef control) CARBON_SYMBOL(EnableControl);
OSStatus carbon_EnableControl(ControlRef control) {
    if (!(control = control_from(control))) return paramErr;
    carbon_view_set_enabled(control, true);
    return noErr;
}

OSStatus carbon_DisableControl(ControlRef control) CARBON_SYMBOL(DisableControl);
OSStatus carbon_DisableControl(ControlRef control) {
    if (!(control = control_from(control))) return paramErr;
    carbon_view_set_enabled(control, false);
    return noErr;
}

void carbon_DisposeControl(ControlRef control) CARBON_SYMBOL(DisposeControl);
void carbon_DisposeControl(ControlRef control) {
    if ((control = control_from(control)) && !control->isRoot) carbon_view_dispose(control);
}

void carbon_control_free(ControlRef control) {
    control_forget(control);
    carbon_accessory_forget(control);
    for (ControlRef *link = &controls; *link; link = &(*link)->next)
        if (*link == control) {
            *link = control->next;
            break;
        }
    if (control->view && !control->isRoot) {
        for (action **link = &actions; *link;) {
            action *found = *link;
            if (found->sender != control->view) { link = &found->next; continue; }
            *link = found->next;
            free(found);
        }
        SEND(control->view, "removeFromSuperview");
        SEND(control->view, "release");
    }
    carbon_region_dispose(control->damage);
    free(control->radios);
    carbon_target_free(control->target);
    control->magic = 0;
    free(control);
}

long carbon_GetControlReference(ControlRef control) CARBON_SYMBOL(GetControlReference);
long carbon_GetControlReference(ControlRef control) { return (control = control_from(control)) ? control->refCon : 0; }

void carbon_SetControlReference(ControlRef control, long refCon) CARBON_SYMBOL(SetControlReference);
void carbon_SetControlReference(ControlRef control, long refCon) { if ((control = control_from(control))) control->refCon = refCon; }

carbon_target *carbon_GetControlEventTarget(ControlRef control) CARBON_SYMBOL(GetControlEventTarget);
carbon_target *carbon_GetControlEventTarget(ControlRef control) { return (control = control_from(control)) ? control->target : NULL; }

WindowRef carbon_GetControlOwner(ControlRef control) CARBON_SYMBOL(GetControlOwner);
WindowRef carbon_GetControlOwner(ControlRef control) { return (control = control_from(control)) ? control->window : NULL; }

void carbon_Draw1Control(ControlRef control) CARBON_SYMBOL(Draw1Control);
void carbon_Draw1Control(ControlRef control) {
    if ((control = control_from(control)) && control->view)
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setNeedsDisplay:"), 1);
}

// MARK: - Values

/// The value the control's view shows now, as the user may have changed it.
static int32_t read_value(ControlRef control) {
    if (!control->view) return control->value;
    if (control->kind == KIND_POPUP)
        return (int32_t)((long (*)(id, SEL))objc_send)(control->view, SELECTOR("indexOfSelectedItem")) + 1;
    if (control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO) {
        long state = ((long (*)(id, SEL))objc_send)(control->view, SELECTOR("state"));
        return state < 0 ? 2 : (int32_t)state;   // kControlCheckBoxMixedValue
    }
    if (control->kind == KIND_RADIO_GROUP)
        for (int index = 0; index < control->radio_count; index++)
            if (((long (*)(id, SEL))objc_send)(control->radios[index], SELECTOR("state"))) return index + 1;
    return control->value;
}

/// Shows the control's value in its view.
static void write_value(ControlRef control) {
    if (!control->view) return;
    if (control->kind == KIND_POPUP)
        ((void (*)(id, SEL, long))objc_send)(control->view, SELECTOR("selectItemAtIndex:"), (long)control->value - 1);
    else if (control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO)
        ((void (*)(id, SEL, long))objc_send)(control->view, SELECTOR("setState:"), control->value == 2 ? -1l : (long)control->value);
    else if (control->kind == KIND_SCROLLBAR) {
        // A scroller shows where the value is in its range, with a knob as
        // long as the part of the whole that is in view.
        double range = (double)control->maximum - control->minimum;
        ((void (*)(id, SEL, double))objc_send)(control->view, SELECTOR("setDoubleValue:"), range > 0 ? (control->value - control->minimum) / range : 0);
        ((void (*)(id, SEL, CGFloat))objc_send)(control->view, SELECTOR("setKnobProportion:"),
            (CGFloat)(control->viewSize > 0 ? control->viewSize / (range + control->viewSize) : range > 0 ? 0.15 : 1));
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setEnabled:"), range > 0 && control->active && control->enabled ? 1 : 0);
    } else if (control->kind == KIND_SLIDER || control->kind == KIND_PROGRESS) {
        ((void (*)(id, SEL, double))objc_send)(control->view, SELECTOR("setMinValue:"), (double)control->minimum);
        ((void (*)(id, SEL, double))objc_send)(control->view, SELECTOR("setMaxValue:"), (double)control->maximum);
        ((void (*)(id, SEL, double))objc_send)(control->view, SELECTOR("setDoubleValue:"), (double)control->value);
    }
    for (int index = 0; index < control->radio_count; index++)
        ((void (*)(id, SEL, long))objc_send)(control->radios[index], SELECTOR("setState:"), index + 1 == control->value ? 1 : 0);
}

void carbon_control_show_value(ControlRef control) {
    if (!carbon_standard_show(control)) write_value(control);
}

/// What AppKit shows is written even if it is the value already: the user may
/// have changed that.
static void set_value(ControlRef control, int32_t value) {
    carbon_view_set_value(control, value);
    carbon_control_show_value(control);
}

static void set_limits(ControlRef control, int32_t minimum, int32_t maximum) {
    carbon_view_set_minimum(control, minimum);
    carbon_view_set_maximum(control, maximum);
}

int32_t carbon_GetControl32BitValue(ControlRef control) {
    if (!(control = control_from(control))) return 0;
    if (carbon_is_standard(control)) return control->value;
    int32_t value = read_value(control);
    if (value != control->value) carbon_view_set_value(control, value);
    return value;
}

void carbon_SetControl32BitValue(ControlRef control, int32_t value) CARBON_SYMBOL(SetControl32BitValue);
void carbon_SetControl32BitValue(ControlRef control, int32_t value) { if ((control = control_from(control))) set_value(control, value); }

int16_t carbon_GetControlValue(ControlRef control) CARBON_SYMBOL(GetControlValue);
int16_t carbon_GetControlValue(ControlRef control) { return (int16_t)carbon_GetControl32BitValue(control); }

void carbon_SetControlValue(ControlRef control, int16_t value) CARBON_SYMBOL(SetControlValue);
void carbon_SetControlValue(ControlRef control, int16_t value) { carbon_SetControl32BitValue(control, value); }

int32_t carbon_GetControl32BitMinimum(ControlRef control) CARBON_SYMBOL(GetControl32BitMinimum);
int32_t carbon_GetControl32BitMinimum(ControlRef control) { return (control = control_from(control)) ? control->minimum : 0; }

void carbon_SetControl32BitMinimum(ControlRef control, int32_t minimum) CARBON_SYMBOL(SetControl32BitMinimum);
void carbon_SetControl32BitMinimum(ControlRef control, int32_t minimum) {
    if ((control = control_from(control))) carbon_view_set_minimum(control, minimum);
}

int32_t carbon_GetControl32BitMaximum(ControlRef control) CARBON_SYMBOL(GetControl32BitMaximum);
int32_t carbon_GetControl32BitMaximum(ControlRef control) { return (control = control_from(control)) ? control->maximum : 0; }

void carbon_SetControl32BitMaximum(ControlRef control, int32_t maximum) CARBON_SYMBOL(SetControl32BitMaximum);
void carbon_SetControl32BitMaximum(ControlRef control, int32_t maximum) {
    if ((control = control_from(control))) carbon_view_set_maximum(control, maximum);
}

int16_t carbon_GetControlMinimum(ControlRef control) CARBON_SYMBOL(GetControlMinimum);
int16_t carbon_GetControlMinimum(ControlRef control) { return (int16_t)carbon_GetControl32BitMinimum(control); }

void carbon_SetControlMinimum(ControlRef control, int16_t minimum) CARBON_SYMBOL(SetControlMinimum);
void carbon_SetControlMinimum(ControlRef control, int16_t minimum) { carbon_SetControl32BitMinimum(control, minimum); }

int16_t carbon_GetControlMaximum(ControlRef control) CARBON_SYMBOL(GetControlMaximum);
int16_t carbon_GetControlMaximum(ControlRef control) { return (int16_t)carbon_GetControl32BitMaximum(control); }

void carbon_SetControlMaximum(ControlRef control, int16_t maximum) CARBON_SYMBOL(SetControlMaximum);
void carbon_SetControlMaximum(ControlRef control, int16_t maximum) { carbon_SetControl32BitMaximum(control, maximum); }

// MARK: - Data

extern void *carbon_pane_create(int16_t);
extern void carbon_pane_release(void *);
extern uint32_t carbon_pane_features(void *);
extern bool carbon_pane_get(void *, OSType, uintptr_t *);
extern bool carbon_pane_set(void *, OSType, uintptr_t);

/// A pop-up button's menu (kControlPopupButtonMenuHandleTag, 'mhan'), and
/// a text field's or label's text as a new CFString ('cfst').
OSErr carbon_GetControlData(ControlRef control, int16_t part, OSType tag, size_t size, void *data, size_t *actual)
    CARBON_SYMBOL(GetControlData);
OSErr carbon_GetControlData(ControlRef control, int16_t part, OSType tag, size_t size, void *data, size_t *actual) {
    (void)part;
    if (!(control = control_from(control))) return paramErr;
    OSErr status = carbon_standard_get(control, part, tag, size, data, actual);
    if (status != eventNotHandledErr) return status;
    uintptr_t callback;
    if (control->pane && carbon_pane_get(control->pane, tag, &callback)) {
        if (actual) *actual = sizeof callback;
        if (data && size < sizeof callback) return paramErr;
        if (data) memcpy(data, &callback, sizeof callback);
        return noErr;
    }
    if (tag == FOUR('l', 'h', 'a', 'n') && control->kind == FOUR('l', 'b', 'o', 'x')) {   // a list box's list
        if (actual) *actual = sizeof(Handle);
        if (data && size >= sizeof(Handle)) *(Handle *)data = control->dataHandle;
        return noErr;
    }
    if (tag == FOUR('m', 'h', 'a', 'n') && control->menu) {
        if (actual) *actual = sizeof(MenuRef);
        if (data && size >= sizeof(MenuRef)) *(MenuRef *)data = control->menu;
        return noErr;
    }
    if (tag == FOUR('c', 'f', 's', 't') && control->view && (control->kind == KIND_STATIC || is_field(control))) {
        if (actual) *actual = sizeof(id);
        if (data && size >= sizeof(id)) *(id *)data = SEND(SEND(control->view, "stringValue"), "copy");
        return noErr;
    }
    return -30581;   // errDataNotSupported
}

/// A pop-up button's menu, which an application fills and counts to set
/// the button's range.
MenuRef carbon_GetControlPopupMenuHandle(ControlRef control) CARBON_SYMBOL(GetControlPopupMenuHandle);
MenuRef carbon_GetControlPopupMenuHandle(ControlRef control) { return (control = control_from(control)) ? control->menu : NULL; }

MenuRef carbon_GetControlPopupMenuRef(ControlRef control) CARBON_SYMBOL(GetControlPopupMenuRef);
MenuRef carbon_GetControlPopupMenuRef(ControlRef control) { return carbon_GetControlPopupMenuHandle(control); }

int16_t carbon_GetControlPopupMenuID(ControlRef control) CARBON_SYMBOL(GetControlPopupMenuID);
int16_t carbon_GetControlPopupMenuID(ControlRef control) {
    extern int16_t menu_identifier(MenuRef) __asm__("_GetMenuID");
    return (control = control_from(control)) && control->menu ? menu_identifier(control->menu) : 0;
}

OSErr carbon_GetControlDataSize(ControlRef control, int16_t part, OSType tag, size_t *size) CARBON_SYMBOL(GetControlDataSize);
OSErr carbon_GetControlDataSize(ControlRef control, int16_t part, OSType tag, size_t *size) {
    return carbon_GetControlData(control, part, tag, 0, NULL, size);
}

// MARK: - Text

/// Whether the control's text is a title AppKit puts beside or in it, rather
/// than its value.
static bool titled(ControlRef control) {
    return control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO || control->kind == KIND_GROUP ||
           control->kind == FOUR('b', 'e', 'v', 'l');
}

/// Those whose title StandardControls.swift puts in them.
static bool titled_there(ControlRef control) {
    return control->kind == FOUR('d', 'i', 's', 't') || control->kind == FOUR('c', 'g', 'r', 'p') || control->kind == FOUR('p', 'g', 'r', 'p');
}

static bool has_text(ControlRef control) {
    return control->view && !control->isRoot && (titled(control) || titled_there(control) || control->kind == KIND_STATIC || is_field(control));
}

bool carbon_control_set_text(ControlRef control, id text) {
    if (!has_text(control)) return false;
    if (titled_there(control)) carbon_standard_set_title(control, text);
    else if (titled(control)) SEND1(control->view, "setTitle:", text);
    else SEND1(control->view, "setStringValue:", text);
    return true;
}

id carbon_control_copy_text(ControlRef control) {
    if (!has_text(control)) return NULL;
    if (titled_there(control)) return carbon_standard_copy_title(control);
    return SEND(titled(control) ? SEND(control->view, "title") : SEND(control->view, "stringValue"), "copy");
}

/// A label's or a text field's text: kControlStaticTextCFStringTag
/// ('cfst'), kControlEditTextCFStringTag ('cfst'), and the bytes of
/// kControlStaticTextTextTag ('text').
OSErr carbon_SetControlData(ControlRef control, int16_t part, OSType tag, size_t size, const void *data) CARBON_SYMBOL(SetControlData);
OSErr carbon_SetControlData(ControlRef control, int16_t part, OSType tag, size_t size, const void *data) {
    (void)part;
    if (!(control = control_from(control)) || !data) return paramErr;
    OSErr status = carbon_standard_set(control, part, tag, size, data);
    if (status != eventNotHandledErr) return status;
    if (control->pane && size == sizeof(uintptr_t)) {
        uintptr_t callback;
        memcpy(&callback, data, size);
        if (carbon_pane_set(control->pane, tag, callback)) return noErr;
    }
    id text = NULL;
    if (tag == FOUR('c', 'f', 's', 't') && size >= sizeof(id)) text = *(const id *)data;
    else if (tag == FOUR('t', 'e', 'x', 't')) {
        char *buffer = malloc(size + 1);
        if (!buffer) return memFullErr;
        memcpy(buffer, data, size);
        buffer[size] = 0;
        for (size_t index = 0; index < size; index++) if (buffer[index] == '\r') buffer[index] = '\n';
        text = carbon_string(buffer);
        free(buffer);
    }
    if (!text || !control->view) return noErr;
    if (carbon_control_set_text(control, text)) carbon_view_title_changed(control);
    return noErr;
}

OSStatus carbon_SetControlTitleWithCFString(ControlRef control, id title) CARBON_SYMBOL(SetControlTitleWithCFString);
OSStatus carbon_SetControlTitleWithCFString(ControlRef control, id title) {
    if (!(control = control_from(control))) return paramErr;
    if (title && carbon_control_set_text(control, title)) carbon_view_title_changed(control);
    return noErr;
}

// MARK: - Making controls

static id small_font(void) { return ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"), SELECTOR("systemFontOfSize:"), 11); }

/// A checkbox or radio button, sending its command.
static id choice_button(id title, unsigned long type, bool small) {
    id button = SEND(SEND(CLASS("NSButton"), "alloc"), "init");
    ((void (*)(id, SEL, unsigned long))objc_send)(button, SELECTOR("setButtonType:"), type);
    SEND1(button, "setTitle:", title ? title : carbon_string(""));
    if (small) SEND1(button, "setFont:", small_font());
    SEND1(button, "setTarget:", carbon_action_target());
    ((void (*)(id, SEL, SEL))objc_send)(button, SELECTOR("setAction:"), SELECTOR("perryCarbonPerform:"));
    return button;
}

/// A pop-up button over a Carbon menu, whose items choose.
/// A label's size for its text, on one line.
static NSSize label_size(id field) { return ((NSSize (*)(id, SEL))objc_send_stret)(SEND(field, "cell"), SELECTOR("cellSize")); }

/// Fits a label to its control's bounds as Carbon's static text does: in
/// bounds of more than a line's height its text wraps, and on one line it
/// is never cut short with an ellipsis: a font a little wider than the
/// Mac's gets a size smaller until the text fits.
void carbon_label_fit(id field, const Rect *bounds, bool small) {
    if (!field || !bounds) return;
    CGFloat width = bounds->right - bounds->left, size = small ? 11 : 13;
    if (bounds->bottom - bounds->top >= (small ? 26 : 30)) {
        ((void (*)(id, SEL, long))objc_send)(field, SELECTOR("setLineBreakMode:"), 0);   // NSLineBreakByWordWrapping
        return;
    }
    ((void (*)(id, SEL, long))objc_send)(field, SELECTOR("setLineBreakMode:"), 2);   // NSLineBreakByClipping
    while (size > 9 && label_size(field).width > width) {
        id font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"), SELECTOR("systemFontOfSize:"), --size);
        if (!font) break;
        SEND1(field, "setFont:", font);
    }
}

/// A pop-up button. Its title is drawn at the left of its bounds, as wide
/// as its text, and the button takes the rest: titles of different
/// lengths give buttons of different widths that end together.
ControlRef carbon_popup_control(WindowRef window, const Rect *whole, MenuRef menu, int32_t value, uint32_t command, id title) {
    Rect rest = *whole, *bounds = &rest;
    if (title && ((unsigned long (*)(id, SEL))objc_send)(title, SELECTOR("length")) && carbon_window_from(window)) {
        id label = carbon_label_view(title, false);
        int width = (int)(label_size(label).width + 0.5) + 4;
        if (width < whole->right - whole->left - 40) {
            Rect beside = *whole;
            beside.right = rest.left = (int16_t)(whole->left + width);
            beside.top += 2;
            carbon_control_new(window, NULL, label, &beside, FOUR('s', 't', 'x', 't'));
        }
    }
    id button = SEND(SEND(CLASS("NSPopUpButton"), "alloc"), "init");
    SEND1(button, "setMenu:", carbon_menu_object(menu));
    SEND1(button, "setTarget:", carbon_action_target());
    ((void (*)(id, SEL, SEL))objc_send)(button, SELECTOR("setAction:"), SELECTOR("perryCarbonPerform:"));
    ControlRef control = carbon_control_new(window, NULL, button, bounds, KIND_POPUP);
    if (!control) return NULL;
    control->menu = menu;
    set_limits(control, 1, 0x7fff);
    set_value(control, value > 0 ? value : 1);
    carbon_action_register(button, command, window, NULL, 0);
    control->command = command;
    return control;
}

ControlRef carbon_checkbox_control(WindowRef window, const Rect *bounds, id title, int32_t value, uint32_t command, bool small) {
    id button = choice_button(title, 3, small);   // NSButtonTypeSwitch
    ControlRef control = carbon_control_new(window, NULL, button, bounds, KIND_CHECKBOX);
    if (!control) return NULL;
    set_value(control, value);
    carbon_action_register(button, command, window, NULL, 0);
    control->command = command;
    return control;
}

/// Radio buttons in a column of `rows` (or a row), one apart by `spacing`,
/// the group's view theirs; its value is the chosen one's number.
ControlRef carbon_radio_group_control(WindowRef window, const Rect *bounds, id *titles, int count, int rows, int spacing,
                                      int32_t value, uint32_t command, bool small) {
    id group = SEND(SEND(CLASS("NSView"), "alloc"), "init");
    ControlRef control = carbon_control_new(window, NULL, group, bounds, KIND_RADIO_GROUP);
    if (!control || count <= 0) return control;
    control->radios = calloc((size_t)count, sizeof(id));
    if (!control->radios) return control;
    control->radio_count = count;
    if (rows <= 0) rows = count;
    int columns = (count + rows - 1) / rows;
    CGFloat width = (CGFloat)(bounds->right - bounds->left) / columns;
    CGFloat height = rows > 1 ? ((CGFloat)(bounds->bottom - bounds->top) - spacing * (rows - 1)) / rows
                              : (CGFloat)(bounds->bottom - bounds->top);
    for (int index = 0; index < count; index++) {
        id button = choice_button(titles[index], 4, small);   // NSButtonTypeRadio
        int row = index % rows, column = index / rows;
        NSRect frame = {{column * width, (bounds->bottom - bounds->top) - (row + 1) * height - row * spacing}, {width, height}};
        ((void (*)(id, SEL, NSRect))objc_send)(button, SELECTOR("setFrame:"), frame);
        SEND1(group, "addSubview:", button);
        control->radios[index] = button;
    }
    set_limits(control, 1, count);
    set_value(control, value > 0 ? value : 1);
    carbon_action_register(group, command, window, NULL, 0);
    control->command = command;
    return control;
}

ControlRef carbon_group_box_control(WindowRef window, const Rect *bounds, id title, bool small) {
    id box = SEND(SEND(CLASS("NSBox"), "alloc"), "init");
    SEND1(box, "setTitle:", title ? title : carbon_string(""));
    if (small) SEND1(box, "setTitleFont:", small_font());
    return carbon_control_new(window, NULL, box, bounds, FOUR('g', 'r', 'p', 'b'));
}

ControlRef carbon_edit_text_control(WindowRef window, const Rect *bounds, id text, bool small) {
    id field = SEND(SEND(CLASS("NSTextField"), "alloc"), "init");
    SEND1(field, "setStringValue:", text ? text : carbon_string(""));
    if (small) SEND1(field, "setFont:", small_font());
    return carbon_control_new(window, NULL, field, bounds, KIND_EDIT_TEXT);
}

/// A label: a text field that isn't edited, without a bezel or background.
id carbon_label_view(id text, bool small) {
    id field = SEND1(CLASS("NSTextField"), "labelWithString:", text ? text : carbon_string(""));
    SEND(field, "retain");
    if (small) {
        id font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"), SELECTOR("systemFontOfSize:"), 11);
        if (font) SEND1(field, "setFont:", font);
    }
    return field;
}

/// A push button: buttonType 1 is the default (Return), 2 the cancel (Escape).
id carbon_button_view(id title, uint32_t command, WindowRef window, int type) {
    id button = SEND(SEND(CLASS("NSButton"), "alloc"), "init");
    SEND1(button, "setTitle:", title ? title : carbon_string(""));
    ((void (*)(id, SEL, unsigned long))objc_send)(button, SELECTOR("setBezelStyle:"), 1);   // rounded
    if (type == 1) SEND1(button, "setKeyEquivalent:", carbon_string("\r"));
    if (type == 2) SEND1(button, "setKeyEquivalent:", carbon_string("\x1b"));
    SEND1(button, "setTarget:", carbon_action_target());
    ((void (*)(id, SEL, SEL))objc_send)(button, SELECTOR("setAction:"), SELECTOR("perryCarbonPerform:"));
    carbon_action_register(button, command, window, NULL, 0);
    return button;
}

OSStatus carbon_CreatePushButtonControl(WindowRef window, const Rect *bounds, id title, ControlRef *out)
    CARBON_SYMBOL(CreatePushButtonControl);
OSStatus carbon_CreatePushButtonControl(WindowRef window, const Rect *bounds, id title, ControlRef *out) {
    if (!bounds || !out || (window && !(window = carbon_window_from(window)))) return paramErr;
    *out = carbon_control_create(window, bounds, carbon_button_view(title, 0, window, 0), FOUR('b', 'u', 't', 'n'));
    return *out ? noErr : memFullErr;
}

OSStatus carbon_CreateStaticTextControl(WindowRef window, const Rect *bounds, id text, const void *style, ControlRef *out)
    CARBON_SYMBOL(CreateStaticTextControl);
OSStatus carbon_CreateStaticTextControl(WindowRef window, const Rect *bounds, id text, const void *style, ControlRef *out) {
    (void)style;
    if (!bounds || !out || (window && !(window = carbon_window_from(window)))) return paramErr;
    id label = carbon_label_view(text, false);
    carbon_label_fit(label, bounds, false);
    *out = carbon_control_create(window, bounds, label, FOUR('s', 't', 'x', 't'));
    return *out ? noErr : memFullErr;
}

/// A scrolling text box: its 'TEXT' resource's text, in a label as tall as
/// the box (the box doesn't scroll by itself here).
OSStatus carbon_CreateScrollingTextBoxControl(WindowRef window, const Rect *bounds, int16_t resource, Boolean autoScroll,
                                              uint32_t delay, uint32_t between, uint16_t amount, ControlRef *out)
    CARBON_SYMBOL(CreateScrollingTextBoxControl);
OSStatus carbon_CreateScrollingTextBoxControl(WindowRef window, const Rect *bounds, int16_t resource, Boolean autoScroll,
                                              uint32_t delay, uint32_t between, uint16_t amount, ControlRef *out) {
    (void)autoScroll; (void)delay; (void)between; (void)amount;
    if (!(window = carbon_window_from(window)) || !bounds || !out) return paramErr;
    Handle (*get_resource)(OSType, int16_t) = (Handle (*)(OSType, int16_t))carbon_function(
        "/System/Library/Frameworks/Carbon.framework/Versions/A/Carbon", "_GetResource");
    long (*handle_size)(Handle) = (long (*)(Handle))carbon_function(CORESERVICES, "_GetHandleSize");
    Handle text = get_resource ? get_resource(FOUR('T', 'E', 'X', 'T'), resource) : NULL;
    id view = carbon_label_view(NULL, true);
    *out = carbon_control_new(window, NULL, view, bounds, FOUR('s', 't', 'x', 't'));
    if (!*out) return memFullErr;
    if (text && handle_size) carbon_SetControlData(*out, 0, FOUR('t', 'e', 'x', 't'), (size_t)handle_size(text), *text);
    return noErr;
}

// MARK: - HIView

typedef NSRect HIRect;

static Rect rect_of(HIRect frame) {
    return (Rect){(int16_t)frame.origin.y, (int16_t)frame.origin.x, (int16_t)(frame.origin.y + frame.size.height),
                  (int16_t)(frame.origin.x + frame.size.width)};
}

/// A view's bounds, from its own origin.
static Rect local_bounds(ControlRef control) {
    Rect bounds = control->bounds;
    carbon_OffsetRect(&bounds, (int16_t)(control->origin.h - bounds.left), (int16_t)(control->origin.v - bounds.top));
    return bounds;
}

Boolean carbon_IsControlVisible(ControlRef control) CARBON_SYMBOL(IsControlVisible);

// An HIView invalidation schedules its own draw pass. Turning it into a
// classic updateEvt would ask the window to invalidate its views again.
void carbon_display_views(void) {
    static bool drawing;
    if (drawing) return;
    drawing = true;
    size_t count = 0;
    for (ControlRef each = controls; each; each = each->next)
        if (each->needsDisplay && carbon_IsControlVisible(each)) count++;
    ControlRef *pending = count ? malloc(count * sizeof *pending) : NULL;
    if (pending) {
        size_t index = 0;
        for (ControlRef each = controls; each; each = each->next)
            if (index < count && each->needsDisplay && carbon_IsControlVisible(each)) pending[index++] = each;
        // A drawing handler can remove or invalidate other views.
        while (index) {
            ControlRef view = pending[--index], each = controls;
            while (each && each != view) each = each->next;
            if (!each || !view->needsDisplay || !carbon_IsControlVisible(view)) continue;
            WindowRef window = carbon_window_from(view->window);
            if (!window || !window->visible) continue;
            RgnHandle damage = view->damage;
            view->damage = NULL;
            view->needsDisplay = false;
            carbon_draw_control_event(window, view->target, view, view->bounds, view->origin, damage, NULL);
            carbon_region_dispose(damage);
            if (carbon_window_from(window)) carbon_window_views_drawn(window);
        }
        free(pending);
        carbon_present_views();
    }
    drawing = false;
}

OSStatus carbon_HIViewSetNeedsDisplay(ControlRef control, Boolean needs) CARBON_SYMBOL(HIViewSetNeedsDisplay);
OSStatus carbon_HIViewSetNeedsDisplay(ControlRef control, Boolean needs) {
    if (!(control = control_from(control))) return controlHandleInvalidErr;
    carbon_view_invalidate(control, NULL, needs);
    carbon_region_dispose(control->damage);
    control->damage = NULL;
    control->needsDisplay = needs;
    if (control->view && needs) ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setNeedsDisplay:"), 1);
    return noErr;
}

/// A view that isn't in a window yet: an empty one of AppKit's.
static ControlRef loose_view(OSType kind, const char *className) {
    return control_make(SEND(SEND(objc_class(className), "alloc"), "init"), kind, true);
}

static ControlRef loose_control(OSType kind) { return loose_view(kind, "NSView"); }

OSStatus carbon_HIScrollViewCreate(uint32_t options, ControlRef *out) CARBON_SYMBOL(HIScrollViewCreate);
OSStatus carbon_HIScrollViewCreate(uint32_t options, ControlRef *out) {
    (void)options;
    if (!out) return paramErr;
    *out = loose_control(FOUR('s', 'c', 'r', 'l'));
    return *out ? noErr : memFullErr;
}

/// An image view's image, a CGImage, as its layer's contents.
void carbon_image_view_show(ControlRef control, void *image) {
    ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setWantsLayer:"), 1);
    ((void (*)(id, SEL, void *))objc_send)(SEND(control->view, "layer"), SELECTOR("setContents:"), image);
}

ControlRef carbon_control_for_class(const char *identifier) {
    static const struct { const char *name; OSType kind; const char *view; } classes[] = {
        {"HIStaticTextView", KIND_STATIC, NULL}, {"HIPushButton", KIND_BUTTON, NULL}, {"HICheckBox", KIND_CHECKBOX, NULL},
        {"HIRadioButton", KIND_RADIO, NULL}, {"HITextField", KIND_EDIT_TEXT, "NSTextField"}, {"HISearchField", KIND_SEARCH, "NSSearchField"},
        {"HIScrollBar", KIND_SCROLLBAR, "NSScroller"}, {"HIPopupButton", KIND_POPUP, "NSPopUpButton"}, {"HISlider", KIND_SLIDER, "NSSlider"},
        {"HIProgressBar", KIND_PROGRESS, "NSProgressIndicator"}, {"HIRelevanceBar", KIND_PROGRESS, "NSLevelIndicator"},
        {"HIGroupBox", KIND_GROUP, "NSBox"}, {"HIUserPane", KIND_USER, "NSView"}, {"HIImageView", KIND_IMAGE, "NSView"},
        {"HIScrollView", FOUR('s', 'c', 'r', 'l'), "NSView"}, {"HIPictureView", FOUR('p', 'i', 'c', 't'), "NSView"},
    };
    const char *prefix = "com.apple.";
    if (identifier && !strncmp(identifier, prefix, strlen(prefix)))
        for (size_t index = 0; index < sizeof classes / sizeof *classes; index++) {
            if (strcmp(identifier + strlen(prefix), classes[index].name)) continue;
            OSType kind = classes[index].kind;
            id view = kind == KIND_STATIC ? carbon_label_view(NULL, false) : kind == KIND_BUTTON ? carbon_button_view(NULL, 0, NULL, 0)
                    : kind == KIND_CHECKBOX || kind == KIND_RADIO ? choice_button(NULL, kind == KIND_RADIO ? 4 : 3, false)
                    : SEND(SEND(objc_class(classes[index].view), "alloc"), "init");
            ControlRef control = control_make(view, kind, false);
            if (control && kind == KIND_USER) control->pane = carbon_pane_create(0);
            if (control) control->unicodeText = kind == KIND_EDIT_TEXT;
            return control;
        }
    OSType kind = identifier ? carbon_standard_kind(identifier) : 0;
    id standard = kind ? carbon_standard_view(kind) : NULL;
    if (standard) return control_make(standard, kind, false);
    return control_make(SEND(SEND(CLASS("NSView"), "alloc"), "init"), KIND_PROGRAM, false);
}

ControlRef carbon_control_create(WindowRef window, const Rect *bounds, id view, OSType kind) {
    if (window) return carbon_control_new(window, NULL, view, bounds, kind);
    ControlRef control = control_make(view, kind, bounds != NULL);
    if (control && bounds) carbon_view_set_bounds(control, bounds);
    return control;
}

/// A checkbox, or a radio button, out of any window.
id carbon_choice_view(id title, bool radio) { return choice_button(title, radio ? 4 : 3, false); }

bool carbon_control_is_custom(ControlRef control) { return control->kind == KIND_PROGRAM; }

// MARK: - The rest of the Control Manager

enum {
    errMessageNotSupported = -30580, errDataNotSupported = -30581, errControlDoesntSupportFocus = -30582,
    errUnknownControl = -30584, errCouldntSetFocus = -30585, errNoRootControl = -30586, errRootAlreadyExists = -30587,
    errControlIsNotEmbedder = -30590, errCantEmbedIntoSelf = -30594, errCantEmbedRoot = -30595,
    controlPropertyInvalid = -5603, controlPropertyNotFoundErr = -5604,
};

enum {
    kControlLabelPart = 1, kControlMenuPart = 2, kControlEditTextPart = 5, kControlButtonPart = 10, kControlCheckBoxPart = 11,
    kControlUpButtonPart = 20, kControlDownButtonPart = 21, kControlPageUpPart = 22, kControlPageDownPart = 23,
    kControlIndicatorPart = 129, kControlDisabledPart = 254, kControlInactivePart = 255,
    drawCntl = 0, testCntl = 1, calcCRgns = 2, initCntl = 3, dispCntl = 4,
};

Handle carbon_GetResource(OSType type, int16_t identifier) __asm__("_GetResource");
MenuRef carbon_GetMenu(int16_t identifier) __asm__("_GetMenu");
MenuRef carbon_GetMenuHandle(int16_t identifier) __asm__("_GetMenuHandle");
int16_t carbon_GetMenuID(MenuRef menu) __asm__("_GetMenuID");
int32_t carbon_PopUpMenuSelect(MenuRef menu, int16_t top, int16_t left, uint16_t item) __asm__("_PopUpMenuSelect");
uint16_t carbon_CountMenuItems(MenuRef menu) __asm__("_CountMenuItems");

static void control_forget(ControlRef control) {
    if (control->custom && control->definition)
        ((long (*)(int16_t, ControlRef, int16_t, long))control->definition)((int16_t)(control->procID & 15), control, dispCntl, 0);
    for (control_property *property = control->properties, *next; property; property = next) {
        next = property->next;
        free(property);
    }
    control->properties = NULL;
    if (control->pane) carbon_pane_release(control->pane);
    for (ControlRef each = controls; each; each = each->next)
        if (each->supervisor == control) each->supervisor = NULL;
}

static bool in_rect(Point point, const Rect *rect) {
    return point.h >= rect->left && point.h < rect->right && point.v >= rect->top && point.v < rect->bottom;
}

/// The mouse in a window's own coordinates.
static Point local_mouse(WindowRef window, Point global) {
    return (Point){(int16_t)(global.v - window->bounds.top), (int16_t)(global.h - window->bounds.left)};
}

// MARK: Making controls by what they are

OSStatus carbon_CreateCheckBoxControl(WindowRef window, const Rect *bounds, id title, int32_t value, Boolean autoToggle, ControlRef *out)
    CARBON_SYMBOL(CreateCheckBoxControl);
OSStatus carbon_CreateCheckBoxControl(WindowRef window, const Rect *bounds, id title, int32_t value, Boolean autoToggle, ControlRef *out) {
    if (!bounds || !out || (window && !(window = carbon_window_from(window)))) return paramErr;
    *out = carbon_control_create(window, bounds, choice_button(title, 3, false), KIND_CHECKBOX);
    if (!*out) return memFullErr;
    carbon_standard_set_toggles(*out, autoToggle);
    set_value(*out, value);
    return noErr;
}

OSStatus carbon_CreateEditUnicodeTextControl(WindowRef window, const Rect *bounds, id text, Boolean password, const void *style, ControlRef *out)
    CARBON_SYMBOL(CreateEditUnicodeTextControl);
OSStatus carbon_CreateEditUnicodeTextControl(WindowRef window, const Rect *bounds, id text, Boolean password, const void *style, ControlRef *out) {
    (void)style;
    if (!bounds || !out || (window && !(window = carbon_window_from(window)))) return paramErr;
    id field = SEND(SEND(objc_class(password ? "NSSecureTextField" : "NSTextField"), "alloc"), "init");
    if (text) SEND1(field, "setStringValue:", text);
    *out = carbon_control_create(window, bounds, field, KIND_EDIT_TEXT);
    if (!*out) return memFullErr;
    (*out)->unicodeText = true;
    return noErr;
}

OSStatus carbon_CreateUserPaneControl(WindowRef window, const Rect *bounds, uint32_t features, ControlRef *out) CARBON_SYMBOL(CreateUserPaneControl);
OSStatus carbon_CreateUserPaneControl(WindowRef window, const Rect *bounds, uint32_t features, ControlRef *out) {
    if (!bounds || !out || (window && !(window = carbon_window_from(window)))) return paramErr;
    *out = carbon_control_create(window, bounds, SEND(SEND(CLASS("NSView"), "alloc"), "init"), KIND_USER);
    if (!*out) return memFullErr;
    (*out)->pane = carbon_pane_create((int16_t)features);
    carbon_view_features_changed(*out);
    return noErr;
}

OSStatus carbon_CreateGroupBoxControl(WindowRef window, const Rect *bounds, id title, Boolean primary, ControlRef *out) CARBON_SYMBOL(CreateGroupBoxControl);
OSStatus carbon_CreateGroupBoxControl(WindowRef window, const Rect *bounds, id title, Boolean primary, ControlRef *out) {
    (void)primary;
    if (!bounds || !out || (window && !(window = carbon_window_from(window)))) return paramErr;
    id box = SEND(SEND(CLASS("NSBox"), "alloc"), "init");
    SEND1(box, "setTitle:", title ? title : carbon_string(""));
    *out = carbon_control_create(window, bounds, box, KIND_GROUP);
    return *out ? noErr : memFullErr;
}

// MARK: Making controls the original way

/// NewControl's: the procID says what the control is, its low four bits a
/// variant of it. The first Control Manager's buttons (0, 1, 2), scroll
/// bar (16) and pop-up (1008), and the Appearance Manager's.
ControlRef carbon_NewControl(WindowRef window, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t value,
                             int16_t minimum, int16_t maximum, int16_t procID, long refCon) CARBON_SYMBOL(NewControl);
ControlRef carbon_NewControl(WindowRef window, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t value,
                             int16_t minimum, int16_t maximum, int16_t procID, long refCon) {
    if (!(window = carbon_window_from(window)) || !bounds) return NULL;
    id text = carbon_pascal_string(title);
    int16_t base = (int16_t)(procID & ~15), variant = (int16_t)(procID & 7);
    ControlRef control = NULL;
    id view = NULL;
    OSType kind = KIND_USER;
    MenuRef menu = NULL;
    if ((base == 0 || base == 368) && variant <= 2) {
        if (variant == 0) {
            view = carbon_button_view(text, 0, window, 0);
            kind = KIND_BUTTON;
        } else {
            view = choice_button(text, variant == 1 ? 3 : 4, false);   // a switch, a radio button
            kind = variant == 1 ? KIND_CHECKBOX : KIND_RADIO;
        }
    } else if (base == 16 || base == 384) {
        // A scroller is as its frame is: upright if taller than wide.
        NSRect frame = carbon_view_frame(window, bounds);
        view = ((id (*)(id, SEL, NSRect))objc_send)(SEND(CLASS("NSScroller"), "alloc"), SELECTOR("initWithFrame:"), frame);
        kind = KIND_SCROLLBAR;
    } else if (base == 1008 || base == 400) {
        // The minimum is the menu's resource, the maximum its title's width.
        menu = carbon_GetMenuHandle(minimum);
        if (!menu) menu = carbon_GetMenu(minimum);
        view = SEND(SEND(CLASS("NSPopUpButton"), "alloc"), "init");
        if (menu) {
            carbon_menu_set_plain(menu);
            SEND1(view, "setMenu:", carbon_menu_object(menu));
        }
        kind = KIND_POPUP;
    } else if (base == 288) {
        view = carbon_label_view(text, false);
        kind = KIND_STATIC;
    } else if (base == 272) {
        view = SEND(SEND(CLASS("NSTextField"), "alloc"), "init");
        SEND1(view, "setStringValue:", text);
        kind = KIND_EDIT_TEXT;
    } else if (base == 160) {
        view = SEND(SEND(CLASS("NSBox"), "alloc"), "init");
        SEND1(view, "setTitle:", text);
        kind = KIND_GROUP;
    } else if (base == 48) {
        view = SEND(SEND(CLASS("NSSlider"), "alloc"), "init");
        kind = KIND_SLIDER;
    } else if (base == 80) {
        view = SEND(SEND(CLASS("NSProgressIndicator"), "alloc"), "init");
        ((void (*)(id, SEL, signed char))objc_send)(view, SELECTOR("setIndeterminate:"), 0);
        kind = KIND_PROGRESS;
    } else if (base == 144) {
        view = SEND(SEND(CLASS("NSBox"), "alloc"), "init");
        ((void (*)(id, SEL, unsigned long))objc_send)(view, SELECTOR("setBoxType:"), 2);   // NSBoxSeparator
        kind = FOUR('s', 'e', 'p', 'a');
    } else {
        // A user pane, or a kind there is no view for: a place in the
        // window with a control's state, which the program draws.
        view = SEND(SEND(CLASS("NSView"), "alloc"), "init");
    }
    control = carbon_control_new(window, NULL, view, bounds, kind);
    if (!control) return NULL;
    control->procID = procID;
    // A user pane takes its feature bits from the initial control value.
    if (base == 256) control->pane = carbon_pane_create(value);
    if (control->pane) carbon_view_features_changed(control);
    control->refCon = refCon;
    control->menu = menu;
    if (kind == KIND_POPUP) {
        set_limits(control, 1, menu ? (int32_t)carbon_CountMenuItems(menu) : 0);
        value = value > 0 && value <= control->maximum ? value : 1;
    } else {
        set_limits(control, minimum, maximum);
    }
    set_value(control, value);
    if (!visible) carbon_HideControl(control);
    return control;
}

static uint16_t big16(const uint8_t *data) { return (uint16_t)(data[0] << 8 | data[1]); }

/// A control from a 'CNTL' resource: NewControl's parameters in order.
ControlRef carbon_GetNewControl(int16_t identifier, WindowRef window) CARBON_SYMBOL(GetNewControl);
ControlRef carbon_GetNewControl(int16_t identifier, WindowRef window) {
    Handle resource = carbon_GetResource(FOUR('C', 'N', 'T', 'L'), identifier);
    if (!resource || !*resource) return NULL;
    const uint8_t *data = (const uint8_t *)*resource;
    Rect bounds = {(int16_t)big16(data), (int16_t)big16(data + 2), (int16_t)big16(data + 4), (int16_t)big16(data + 6)};
    long refCon = (long)((uint32_t)big16(data + 18) << 16 | big16(data + 20));
    return carbon_NewControl(window, &bounds, data + 22, (data[10] | data[11]) != 0, (int16_t)big16(data + 8), (int16_t)big16(data + 14),
                             (int16_t)big16(data + 12), (int16_t)big16(data + 16), refCon);
}

typedef struct { uint32_t type; void *definition; } ControlDefSpec;

static struct { int16_t identifier; ControlDefSpec spec; void *conversion; } definitions[64];
static int definition_count;

OSStatus carbon_RegisterControlDefinition(int16_t identifier, const ControlDefSpec *spec, void *conversion) CARBON_SYMBOL(RegisterControlDefinition);
OSStatus carbon_RegisterControlDefinition(int16_t identifier, const ControlDefSpec *spec, void *conversion) {
    if (!spec) return paramErr;
    int slot = 0;
    while (slot < definition_count && definitions[slot].identifier != identifier) slot++;
    if (slot == 64) return memFullErr;
    if (slot == definition_count) definition_count++;
    definitions[slot].identifier = identifier;
    definitions[slot].spec = *spec;
    definitions[slot].conversion = conversion;
    return noErr;
}

/// A control the program's own definition procedure draws and tests: a
/// place in the window, sent the messages the Control Manager sends.
OSStatus carbon_CreateCustomControl(WindowRef window, const Rect *bounds, const ControlDefSpec *spec, void *initData, ControlRef *out)
    CARBON_SYMBOL(CreateCustomControl);
OSStatus carbon_CreateCustomControl(WindowRef window, const Rect *bounds, const ControlDefSpec *spec, void *initData, ControlRef *out) {
    (void)initData;
    if (!(window = carbon_window_from(window)) || !bounds || !spec || !out) return paramErr;
    *out = carbon_control_new(window, NULL, SEND(SEND(CLASS("NSView"), "alloc"), "init"), bounds, KIND_USER);
    if (!*out) return memFullErr;
    (*out)->definition = spec->definition;
    (*out)->custom = spec->type == 0 && spec->definition;   // kControlDefProcPtr
    if ((*out)->custom) ((long (*)(int16_t, ControlRef, int16_t, long))spec->definition)(0, *out, initCntl, 0);
    return noErr;
}

OSStatus carbon_CreateEditTextControl(WindowRef window, const Rect *bounds, id text, Boolean password, Boolean inlineInput,
                                      const void *style, ControlRef *out) CARBON_SYMBOL(CreateEditTextControl);
OSStatus carbon_SetControlFontStyle(ControlRef control, const void *style) CARBON_SYMBOL(SetControlFontStyle);
OSStatus carbon_CreateEditTextControl(WindowRef window, const Rect *bounds, id text, Boolean password, Boolean inlineInput,
                                      const void *style, ControlRef *out) {
    (void)inlineInput;
    if (!bounds || !out || (window && !(window = carbon_window_from(window)))) return paramErr;
    id field = SEND(SEND(objc_class(password ? "NSSecureTextField" : "NSTextField"), "alloc"), "init");
    SEND1(field, "setStringValue:", text ? text : carbon_string(""));
    *out = carbon_control_create(window, bounds, field, KIND_EDIT_TEXT);
    if (!*out) return memFullErr;
    if (style) carbon_SetControlFontStyle(*out, style);
    return noErr;
}

/// A control that shows a picture: the content is kept, and the program
/// draws it where the control is.
OSStatus carbon_CreatePictureControl(WindowRef window, const Rect *bounds, const void *content, Boolean dontTrack, ControlRef *out)
    CARBON_SYMBOL(CreatePictureControl);
OSStatus carbon_CreatePictureControl(WindowRef window, const Rect *bounds, const void *content, Boolean dontTrack, ControlRef *out) {
    if (!(window = carbon_window_from(window)) || !bounds || !out) return paramErr;
    *out = carbon_control_new(window, NULL, SEND(SEND(CLASS("NSView"), "alloc"), "init"), bounds, FOUR('p', 'i', 'c', 't'));
    if (!*out) return memFullErr;
    (*out)->procID = (int16_t)(304 + (dontTrack ? 1 : 0));
    // ControlButtonContentInfo: a type, then the picture's handle or ID.
    if (content) memcpy(&(*out)->dataHandle, (const uint8_t *)content + 2, sizeof(Handle));
    return noErr;
}

// MARK: State

Boolean carbon_IsValidControlHandle(ControlRef control) CARBON_SYMBOL(IsValidControlHandle);
Boolean carbon_IsValidControlHandle(ControlRef control) {
    for (ControlRef each = controls; each; each = each->next)
        if (each == control) return 1;
    return 0;
}

int16_t carbon_GetControlVariant(ControlRef control) CARBON_SYMBOL(GetControlVariant);
int16_t carbon_GetControlVariant(ControlRef control) { return (control = control_from(control)) ? (int16_t)(control->procID & 15) : 0; }

/// A control's hilite: a part of it shown pressed, or 255 for a control
/// that is inactive, which is drawn dimmed and can't be clicked.
void carbon_HiliteControl(ControlRef control, int16_t state) CARBON_SYMBOL(HiliteControl);
void carbon_HiliteControl(ControlRef control, int16_t state) {
    if ((control = control_from(control))) carbon_view_set_hilite(control, state);
}

void carbon_control_show_hilite(ControlRef control) {
    if (control->view && (control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO))
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("highlight:"),
                                                    control->hilite != 0 && control->hilite < kControlDisabledPart);
}

void carbon_control_redisplay(ControlRef control) {
    if (control->view && !control->isRoot) ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setNeedsDisplay:"), 1);
}

uint16_t carbon_GetControlHilite(ControlRef control) CARBON_SYMBOL(GetControlHilite);
uint16_t carbon_GetControlHilite(ControlRef control) { return (control = control_from(control)) ? (uint16_t)carbon_view_hilite(control) : 0; }

Boolean carbon_IsControlHilited(ControlRef control) CARBON_SYMBOL(IsControlHilited);
Boolean carbon_IsControlHilited(ControlRef control) {
    return (control = control_from(control)) && control->hilite != 0 && control->hilite < kControlDisabledPart;
}

Boolean carbon_IsControlEnabled(ControlRef control) CARBON_SYMBOL(IsControlEnabled);
Boolean carbon_IsControlEnabled(ControlRef control) {
    if (!(control = control_from(control))) return 0;
    for (ControlRef each = control; each; each = each->parent)
        if (!each->enabled) return 0;
    return 1;
}

Boolean carbon_IsControlActive(ControlRef control) CARBON_SYMBOL(IsControlActive);
Boolean carbon_IsControlActive(ControlRef control) {
    if (!(control = control_from(control))) return 0;
    for (ControlRef each = control; each; each = each->parent)
        if (!each->active) return 0;
    return 1;
}

Boolean carbon_IsControlVisible(ControlRef control) {
    if (!(control = control_from(control)) || !control->window) return 0;
    if (control->window->attributes & CARBON_WINDOW_COMPOSITES && !control->window->visible) return 0;
    for (ControlRef each = control; each; each = each->parent)
        if (!each->visible) return 0;
    return 1;
}

void carbon_GetControlTitle(ControlRef control, unsigned char *title) CARBON_SYMBOL(GetControlTitle);
void carbon_GetControlTitle(ControlRef control, unsigned char *title) {
    if (!title) return;
    title[0] = 0;
    if (!(control = control_from(control))) return;
    id text = carbon_control_copy_text(control);
    const char *utf8 = text ? ((const char *(*)(id, SEL))objc_send)(text, SELECTOR("UTF8String")) : NULL;
    size_t length = utf8 ? strlen(utf8) : 0;
    if (length > 255) length = 255;
    title[0] = (unsigned char)length;
    if (length) memcpy(title + 1, utf8, length);
    if (text) SEND(text, "release");
}

void carbon_SetControlTitle(ControlRef control, ConstStr255Param title) CARBON_SYMBOL(SetControlTitle);
void carbon_SetControlTitle(ControlRef control, ConstStr255Param title) {
    if ((control = control_from(control)) && title && carbon_control_set_text(control, carbon_pascal_string(title)))
        carbon_view_title_changed(control);
}

OSStatus carbon_CopyControlTitleAsCFString(ControlRef control, id *out) CARBON_SYMBOL(CopyControlTitleAsCFString);
OSStatus carbon_CopyControlTitleAsCFString(ControlRef control, id *out) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!out) return paramErr;
    *out = carbon_control_copy_text(control);
    if (!*out) *out = SEND(carbon_string(""), "copy");
    return noErr;
}

void carbon_MoveControl(ControlRef control, int16_t h, int16_t v) CARBON_SYMBOL(MoveControl);
void carbon_MoveControl(ControlRef control, int16_t h, int16_t v) {
    if (!(control = control_from(control))) return;
    Rect bounds;
    carbon_view_get_bounds(control, &bounds);
    carbon_OffsetRect(&bounds, (int16_t)(h - bounds.left), (int16_t)(v - bounds.top));
    carbon_SetControlBounds(control, &bounds);
}

void carbon_SizeControl(ControlRef control, int16_t width, int16_t height) CARBON_SYMBOL(SizeControl);
void carbon_SizeControl(ControlRef control, int16_t width, int16_t height) {
    if (!(control = control_from(control))) return;
    Rect bounds;
    carbon_view_get_bounds(control, &bounds);
    bounds.right = (int16_t)(bounds.left + width);
    bounds.bottom = (int16_t)(bounds.top + height);
    carbon_SetControlBounds(control, &bounds);
}

void carbon_SetControlAction(ControlRef control, void *action) CARBON_SYMBOL(SetControlAction);
void carbon_SetControlAction(ControlRef control, void *action) { if ((control = control_from(control))) control->action = action; }

void *carbon_GetControlAction(ControlRef control) CARBON_SYMBOL(GetControlAction);
void *carbon_GetControlAction(ControlRef control) { return (control = control_from(control)) ? control->action : NULL; }

void carbon_SetControlDataHandle(ControlRef control, Handle data) CARBON_SYMBOL(SetControlDataHandle);
void carbon_SetControlDataHandle(ControlRef control, Handle data) { if ((control = control_from(control))) control->dataHandle = data; }

Handle carbon_GetControlDataHandle(ControlRef control) CARBON_SYMBOL(GetControlDataHandle);
Handle carbon_GetControlDataHandle(ControlRef control) { return (control = control_from(control)) ? control->dataHandle : NULL; }

void carbon_SetControlViewSize(ControlRef control, int32_t size) CARBON_SYMBOL(SetControlViewSize);
void carbon_SetControlViewSize(ControlRef control, int32_t size) {
    if ((control = control_from(control))) carbon_view_set_size(control, size);
}

int32_t carbon_GetControlViewSize(ControlRef control) CARBON_SYMBOL(GetControlViewSize);
int32_t carbon_GetControlViewSize(ControlRef control) { return (control = control_from(control)) ? control->viewSize : 0; }

void carbon_SetControlPopupMenuHandle(ControlRef control, MenuRef menu) CARBON_SYMBOL(SetControlPopupMenuHandle);
void carbon_SetControlPopupMenuHandle(ControlRef control, MenuRef menu) {
    if (!(control = control_from(control))) return;
    control->menu = menu;
    if (control->kind != KIND_POPUP || !control->view) return;
    carbon_menu_set_plain(menu);
    SEND1(control->view, "setMenu:", carbon_menu_object(menu));
    carbon_view_set_maximum(control, (int32_t)carbon_CountMenuItems(menu));
    set_value(control, control->value);
}

void carbon_SetControlPopupMenuID(ControlRef control, int16_t identifier) CARBON_SYMBOL(SetControlPopupMenuID);
void carbon_SetControlPopupMenuID(ControlRef control, int16_t identifier) {
    MenuRef menu = carbon_GetMenuHandle(identifier);
    if (menu) carbon_SetControlPopupMenuHandle(control, menu);
}

OSStatus carbon_SetControlSupervisor(ControlRef control, ControlRef boss) CARBON_SYMBOL(SetControlSupervisor);
OSStatus carbon_SetControlSupervisor(ControlRef control, ControlRef boss) {
    if (!(control = control_from(control))) return errUnknownControl;
    control->supervisor = control_from(boss);
    return noErr;
}

OSStatus carbon_SetControlColorProc(ControlRef control, void *proc) CARBON_SYMBOL(SetControlColorProc);
OSStatus carbon_SetControlColorProc(ControlRef control, void *proc) {
    if (!(control = control_from(control))) return errUnknownControl;
    control->colorProc = proc;
    return noErr;
}

/// A control's font: the size, and how its text is set in its bounds.
#pragma pack(push, 2)
typedef struct { int16_t flags, font, size, style, mode, just; RGBColor foreColor, backColor; } ControlFontStyleRec;
#pragma pack(pop)

OSStatus carbon_SetControlFontStyle(ControlRef control, const void *style) {
    if (!(control = control_from(control))) return errUnknownControl;
    const ControlFontStyleRec *record = style;
    if (!record || !control->view || control->isRoot) return noErr;
    bool text = control->kind == KIND_STATIC || is_field(control) || control->kind == KIND_BUTTON ||
                control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO;
    if (!text) return noErr;
    if (record->flags & 0x0002) {   // kControlUseSizeMask
        bool bold = (record->flags & 0x0004) && (record->style & 1);
        id font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"), objc_selector(bold ? "boldSystemFontOfSize:" : "systemFontOfSize:"),
                                                        (CGFloat)(record->size > 0 ? record->size : 12));
        if (font) SEND1(control->view, "setFont:", font);
    } else if (record->flags & 0x0001) {   // kControlUseFontMask: the small fonts are negative
        CGFloat size = record->font == -2 || record->font == -3 ? 11 : record->font == -5 ? 9 : 13;   // small system, small bold, mini
        id font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"),
            objc_selector(record->font == -3 || record->font == -4 ? "boldSystemFontOfSize:" : "systemFontOfSize:"), size);
        if (font) SEND1(control->view, "setFont:", font);
    }
    if (record->flags & 0x0040)   // kControlUseJustMask: teCenter 1, teFlushRight -1
        ((void (*)(id, SEL, unsigned long))objc_send)(control->view, SELECTOR("setAlignment:"),
                                                      record->just == 1 ? 2ul : record->just == -1 ? 1ul : 0ul);
    return noErr;
}

static OSType kind_code(ControlRef control) {
    switch (control->kind) {
    case KIND_BUTTON: return control->procID == 374 || control->procID == 375 ? FOUR('p', 'i', 'c', 'n') : FOUR('p', 'u', 's', 'h');
    case KIND_POPUP: return FOUR('p', 'o', 'p', 'b');
    case KIND_PROGRAM: return FOUR('b', 'a', 's', 'e');
    case KIND_EDIT_TEXT: return control->unicodeText ? FOUR('e', 'u', 't', 'x') : KIND_EDIT_TEXT;
    default: return control->kind;
    }
}

#pragma pack(push, 2)
#pragma pack(pop)

OSStatus carbon_GetControlKind(ControlRef control, ControlKind *kind) CARBON_SYMBOL(GetControlKind);
OSStatus carbon_GetControlKind(ControlRef control, ControlKind *kind) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!kind) return paramErr;
    // The system's own kinds are Apple's; a program's control has none.
    *kind = control->custom ? (ControlKind){0, 0} : (ControlKind){FOUR('a', 'p', 'p', 'l'), kind_code(control)};
    return noErr;
}

OSStatus carbon_GetControlFeatures(ControlRef control, uint32_t *features) CARBON_SYMBOL(GetControlFeatures);
OSStatus carbon_GetControlFeatures(ControlRef control, uint32_t *features) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!features) return paramErr;
    *features = carbon_view_features(control);
    return noErr;
}

OSStatus carbon_GetControlRegion(ControlRef control, int16_t part, RgnHandle region) CARBON_SYMBOL(GetControlRegion);
OSStatus carbon_GetControlRegion(ControlRef control, int16_t part, RgnHandle region) {
    (void)part;   // every part's region is the control's bounds: AppKit draws inside them
    if (!(control = control_from(control))) return errUnknownControl;
    if (!region) return paramErr;
    carbon_region_set(region, &control->bounds);
    return noErr;
}

/// The size a control would best be: its cell's, for the ones with text.
OSStatus carbon_GetBestControlRect(ControlRef control, Rect *rect, int16_t *baseline) CARBON_SYMBOL(GetBestControlRect);
OSStatus carbon_GetBestControlRect(ControlRef control, Rect *rect, int16_t *baseline) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!rect) return paramErr;
    *rect = control->bounds;
    if (baseline) *baseline = 0;
    bool sized = control->view && !control->isRoot &&
                 (control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO ||
                  control->kind == KIND_STATIC || control->kind == KIND_POPUP);
    if (!sized) return errMessageNotSupported;
    NSSize size = label_size(control->view);
    rect->right = (int16_t)(rect->left + (int)(size.width + 0.5));
    rect->bottom = (int16_t)(rect->top + (int)(size.height + 0.5));
    if (baseline) *baseline = (int16_t)-((int)(size.height + 0.5) / 4);
    return noErr;
}

/// What HIViewGetOptimalBounds has for them: a control's own height, and how
/// far over its bottom its text's baseline is. False for one without any.
bool carbon_control_best_size(ControlRef control, int *width, int *height, int *baseline) {
    if (!control->view || control->isRoot) return false;
    int across = control->bounds.right - control->bounds.left, down = control->bounds.bottom - control->bounds.top;
    *baseline = 0;
    switch (control->kind) {
    case KIND_BUTTON: case KIND_POPUP: *height = 20; *baseline = -5; break;
    case KIND_CHECKBOX: case KIND_RADIO: *height = 18; *baseline = -4; break;
    case KIND_STATIC: *width = across; *height = 16; *baseline = -3; return true;
    case KIND_EDIT_TEXT: *width = 24; *height = 16; *baseline = -3; return true;
    case KIND_SCROLLBAR: *width = down > across ? 15 : across; *height = down > across ? down : 15; return true;
    default: return false;
    }
    *width = (int)(label_size(control->view).width + 0.5);
    if (control->kind == KIND_BUTTON && *width < 70) *width = 70;   // the narrowest a push button should be
    return true;
}

Boolean carbon_GetAuxiliaryControlRecord(ControlRef control, Handle *record) CARBON_SYMBOL(GetAuxiliaryControlRecord);
Boolean carbon_GetAuxiliaryControlRecord(ControlRef control, Handle *record) {
    (void)control;
    if (record) *record = NULL;   // controls have no color tables of their own
    return 0;
}

// MARK: Properties

static control_property **property_link(ControlRef control, OSType creator, OSType tag) {
    control_property **link = &control->properties;
    while (*link && ((*link)->creator != creator || (*link)->tag != tag)) link = &(*link)->next;
    return link;
}

OSStatus carbon_SetControlProperty(ControlRef control, OSType creator, OSType tag, uint32_t size, const void *data) CARBON_SYMBOL(SetControlProperty);
OSStatus carbon_SetControlProperty(ControlRef control, OSType creator, OSType tag, uint32_t size, const void *data) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!data && size) return paramErr;
    if (creator == FOUR('m', 'a', 'c', 's')) return controlPropertyInvalid;
    control_property **link = property_link(control, creator, tag);
    control_property *property = malloc(sizeof *property + size);
    if (!property) return memFullErr;
    property->next = *link ? (*link)->next : NULL;
    property->creator = creator;
    property->tag = tag;
    property->attributes = *link ? (*link)->attributes : 0;
    property->size = size;
    if (size) memcpy(property->data, data, size);
    free(*link);
    *link = property;
    return noErr;
}

OSStatus carbon_GetControlProperty(ControlRef control, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer)
    CARBON_SYMBOL(GetControlProperty);
OSStatus carbon_GetControlProperty(ControlRef control, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer) {
    if (!(control = control_from(control))) return errUnknownControl;
    control_property *property = *property_link(control, creator, tag);
    if (!property) return controlPropertyNotFoundErr;
    if (actual) *actual = (uint32_t)property->size;
    if (buffer) memcpy(buffer, property->data, size < property->size ? size : property->size);
    return noErr;
}

OSStatus carbon_GetControlPropertySize(ControlRef control, OSType creator, OSType tag, uint32_t *size) CARBON_SYMBOL(GetControlPropertySize);
OSStatus carbon_GetControlPropertySize(ControlRef control, OSType creator, OSType tag, uint32_t *size) {
    return carbon_GetControlProperty(control, creator, tag, 0, size, NULL);
}

OSStatus carbon_RemoveControlProperty(ControlRef control, OSType creator, OSType tag) CARBON_SYMBOL(RemoveControlProperty);
OSStatus carbon_RemoveControlProperty(ControlRef control, OSType creator, OSType tag) {
    if (!(control = control_from(control))) return errUnknownControl;
    control_property **link = property_link(control, creator, tag), *property = *link;
    if (!property) return controlPropertyNotFoundErr;
    *link = property->next;
    free(property);
    return noErr;
}

OSStatus carbon_GetControlPropertyAttributes(ControlRef control, OSType creator, OSType tag, uint32_t *attributes) CARBON_SYMBOL(GetControlPropertyAttributes);
OSStatus carbon_GetControlPropertyAttributes(ControlRef control, OSType creator, OSType tag, uint32_t *attributes) {
    if (!(control = control_from(control))) return errUnknownControl;
    control_property *property = *property_link(control, creator, tag);
    if (!property) return controlPropertyNotFoundErr;
    if (attributes) *attributes = property->attributes;
    return noErr;
}

OSStatus carbon_ChangeControlPropertyAttributes(ControlRef control, OSType creator, OSType tag, uint32_t set, uint32_t clear)
    CARBON_SYMBOL(ChangeControlPropertyAttributes);
OSStatus carbon_ChangeControlPropertyAttributes(ControlRef control, OSType creator, OSType tag, uint32_t set, uint32_t clear) {
    if (!(control = control_from(control))) return errUnknownControl;
    control_property *property = *property_link(control, creator, tag);
    if (!property) return controlPropertyNotFoundErr;
    property->attributes = (property->attributes | set) & ~clear;
    return noErr;
}

// MARK: Embedding

OSStatus carbon_CreateRootControl(WindowRef window, ControlRef *out) CARBON_SYMBOL(CreateRootControl);
OSStatus carbon_CreateRootControl(WindowRef window, ControlRef *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (window->hasRootControl || window->attributes & CARBON_WINDOW_COMPOSITES) return errRootAlreadyExists;
    ControlRef root = carbon_root_control(window);
    if (!root) return memFullErr;
    window->hasRootControl = true;
    if (out) *out = root;
    return noErr;
}

OSStatus carbon_GetRootControl(WindowRef window, ControlRef *out) CARBON_SYMBOL(GetRootControl);
OSStatus carbon_GetRootControl(WindowRef window, ControlRef *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!out) return paramErr;
    *out = NULL;
    if (!window->hasRootControl && !(window->attributes & CARBON_WINDOW_COMPOSITES)) return errNoRootControl;
    *out = carbon_root_control(window);
    return *out ? noErr : errNoRootControl;
}

OSStatus carbon_EmbedControl(ControlRef control, ControlRef container) CARBON_SYMBOL(EmbedControl);
OSStatus carbon_EmbedControl(ControlRef control, ControlRef container) {
    if (!(control = control_from(control)) || !(container = control_from(container))) return errUnknownControl;
    if (control->isRoot) return errCantEmbedRoot;
    if (!carbon_view_allows_subviews(container)) return errControlIsNotEmbedder;
    for (ControlRef up = container; up; up = up->parent)
        if (up == control) return errCantEmbedIntoSelf;
    return carbon_view_embed(container, control);
}

/// Embeds a control in the smallest container around it in its window.
OSStatus carbon_AutoEmbedControl(ControlRef control, WindowRef window) CARBON_SYMBOL(AutoEmbedControl);
OSStatus carbon_AutoEmbedControl(ControlRef control, WindowRef window) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (control->isRoot) return errCantEmbedRoot;
    if (!(window = carbon_window_from(window))) window = control->window;
    ControlRef best = carbon_root_control(window);
    long area = 0x7fffffff;
    for (ControlRef each = controls; each; each = each->next) {
        if (each == control || each->window != window || each->isRoot || !carbon_view_allows_subviews(each)) continue;
        const Rect *in = &each->bounds, *of = &control->bounds;
        if (of->left < in->left || of->top < in->top || of->right > in->right || of->bottom > in->bottom) continue;
        bool inside = false;
        for (ControlRef up = each; up; up = up->parent)
            if (up == control) inside = true;
        long size = (long)(in->right - in->left) * (in->bottom - in->top);
        if (!inside && size < area) { best = each; area = size; }
    }
    return best ? carbon_EmbedControl(control, best) : errNoRootControl;
}

OSStatus carbon_GetSuperControl(ControlRef control, ControlRef *parent) CARBON_SYMBOL(GetSuperControl);
OSStatus carbon_GetSuperControl(ControlRef control, ControlRef *parent) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!parent) return paramErr;
    *parent = control->parent;
    return noErr;
}

OSStatus carbon_CountSubControls(ControlRef control, uint16_t *count) CARBON_SYMBOL(CountSubControls);
OSStatus carbon_CountSubControls(ControlRef control, uint16_t *count) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!count) return paramErr;
    *count = (uint16_t)carbon_view_count(control);
    return noErr;
}

/// The controls in a container, from 1, the one at the back.
OSStatus carbon_GetIndexedSubControl(ControlRef control, uint16_t index, ControlRef *out) CARBON_SYMBOL(GetIndexedSubControl);
OSStatus carbon_GetIndexedSubControl(ControlRef control, uint16_t index, ControlRef *out) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!out) return paramErr;
    ControlRef found = carbon_view_at_index(control, index);
    if (!found) return paramErr;
    *out = found;
    return noErr;
}

void carbon_KillControls(WindowRef window) CARBON_SYMBOL(KillControls);
void carbon_KillControls(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    if (!window->rootView) return;
    // A program's own reference keeps one that is gone from the window.
    for (ControlRef each; (each = carbon_view_at_index(carbon_window_content(window), 1));) carbon_DisposeControl(each);
}

// MARK: Drawing

static void draw(ControlRef control, bool currentPort) {
    if (!control->visible) return;
    uintptr_t callback = 0;
    if (control->pane) carbon_pane_get(control->pane, FOUR('d', 'r', 'a', 'w'), &callback);
    if (callback || control->custom) {
        CGrafPtr saved = carbon_current_port();
        if (!currentPort) carbon_SetPort(control->window->port);
        if (callback)
            ((void (*)(ControlRef, int16_t))callback)(control, 0);
        else
            ((long (*)(int16_t, ControlRef, int16_t, long))control->definition)((int16_t)(control->procID & 15), control, drawCntl, 0);
        carbon_SetPort(saved);
    } else if (control->view && !control->isRoot) {
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setNeedsDisplay:"), 1);
    }
}

void carbon_DrawControls(WindowRef window) CARBON_SYMBOL(DrawControls);
void carbon_DrawControls(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    for (ControlRef each = controls; each; each = each->next)
        if (each->window == window && !each->isRoot) draw(each, false);
}

void carbon_UpdateControls(WindowRef window, RgnHandle region) CARBON_SYMBOL(UpdateControls);
void carbon_UpdateControls(WindowRef window, RgnHandle region) {
    (void)region;
    carbon_DrawControls(window);
}

void carbon_DrawControlInCurrentPort(ControlRef control) CARBON_SYMBOL(DrawControlInCurrentPort);
void carbon_DrawControlInCurrentPort(ControlRef control) {
    if (!(control = control_from(control))) return;
    draw(control, true);
}

void carbon_IdleControls(WindowRef window) CARBON_SYMBOL(IdleControls);
void carbon_IdleControls(WindowRef window) { (void)window; }   // AppKit blinks its own insertion points

void carbon_GetPortBackColor(CGrafPtr port, RGBColor *color) __asm__("_GetPortBackColor");

OSStatus carbon_SetUpControlBackground(ControlRef control, int16_t depth, Boolean color) CARBON_SYMBOL(SetUpControlBackground);
OSStatus carbon_SetUpControlBackground(ControlRef control, int16_t depth, Boolean color) {
    (void)depth; (void)color;
    if (!(control = control_from(control))) return errUnknownControl;
    // The current port erases to what is behind the control: its window's background.
    CGrafPtr port = carbon_current_port();
    if (port && control->window) port->background = control->window->port->background;
    return noErr;
}

OSStatus carbon_SetUpControlTextColor(ControlRef control, int16_t depth, Boolean color) CARBON_SYMBOL(SetUpControlTextColor);
OSStatus carbon_SetUpControlTextColor(ControlRef control, int16_t depth, Boolean color) {
    (void)depth; (void)color;
    if (!(control = control_from(control))) return errUnknownControl;
    CGrafPtr port = carbon_current_port();
    uint16_t level = carbon_IsControlActive(control) ? 0 : 0x7F7F;
    if (port) port->foreground = (RGBColor){level, level, level};
    return noErr;
}

// MARK: Finding and following the mouse

/// A scroll bar's knob, along its length, for where its value is.
static void knob(ControlRef control, long *start, long *length, long *track, bool *upright) {
    long width = control->bounds.right - control->bounds.left, height = control->bounds.bottom - control->bounds.top;
    *upright = height >= width;
    *track = *upright ? height : width;
    double range = (double)control->maximum - control->minimum;
    double proportion = control->viewSize > 0 ? control->viewSize / (range + control->viewSize) : 0.15;
    *length = (long)(*track * proportion);
    if (*length < 16) *length = 16;
    if (*length > *track) *length = *track;
    *start = range > 0 ? (long)((*track - *length) * ((control->value - control->minimum) / range)) : 0;
}

/// The part of a control a point in its window is in: 0 for none, or for a
/// control that can't be clicked.
int16_t carbon_TestControl(ControlRef control, Point point) CARBON_SYMBOL(TestControl);
int16_t carbon_TestControl(ControlRef control, Point point) {
    if (!(control = control_from(control)) || control->isRoot) return 0;
    if (!carbon_IsControlVisible(control) || !carbon_IsControlActive(control) || !carbon_IsControlEnabled(control)) return 0;
    return carbon_control_part(control, point);
}

int16_t carbon_control_part(ControlRef control, Point point) {
    if (control->custom)
        return (int16_t)((long (*)(int16_t, ControlRef, int16_t, long))control->definition)(
            (int16_t)(control->procID & 15), control, testCntl, (long)((uint32_t)(uint16_t)point.v << 16 | (uint16_t)point.h));
    if (!in_rect(point, &control->bounds)) return 0;
    if (carbon_is_standard(control)) return carbon_standard_part(control, point);
    switch (control->kind) {
    case KIND_BUTTON: return kControlButtonPart;
    case KIND_CHECKBOX: case KIND_RADIO: return kControlCheckBoxPart;
    case KIND_POPUP: return kControlMenuPart;
    case KIND_EDIT_TEXT: case KIND_SEARCH: case KIND_COMBO: return kControlEditTextPart;
    case KIND_SLIDER: return kControlIndicatorPart;
    case KIND_SCROLLBAR: {
        if (control->maximum <= control->minimum) return 0;
        long start, length, track;
        bool upright;
        knob(control, &start, &length, &track, &upright);
        long at = upright ? point.v - control->bounds.top : point.h - control->bounds.left;
        return at < start ? kControlPageUpPart : at >= start + length ? kControlPageDownPart : kControlIndicatorPart;
    }
    case KIND_STATIC: case KIND_GROUP: case KIND_PROGRESS: return 0;   // nothing in them is clicked
    default: return kControlButtonPart;   // a pane's whole self
    }
}

/// The part of a control the user chose by what AppKit shows of it.
static int16_t chosen_part(ControlRef control) {
    switch (control->kind) {
    case KIND_CHECKBOX: case KIND_RADIO: return kControlCheckBoxPart;
    case KIND_POPUP: return kControlMenuPart;
    case KIND_RADIO_GROUP: return (int16_t)control->value;
    default: return kControlButtonPart;
    }
}

/// A window's controls front to back, each after those in it, for the caller
/// to free.
static ControlRef *front_to_back(WindowRef window, int *count) {
    int room = carbon_window_view_order(window, NULL, 0);
    ControlRef *order = room ? malloc((size_t)room * sizeof *order) : NULL;
    *count = order ? carbon_window_view_order(window, order, room) : 0;
    return order;
}

/// The control a point in a window is in, and the part of it. A point in
/// none gives no control and no part.
int16_t carbon_FindControl(Point point, WindowRef window, ControlRef *out) CARBON_SYMBOL(FindControl);
int16_t carbon_FindControl(Point point, WindowRef window, ControlRef *out) {
    if (out) *out = NULL;
    if (!(window = carbon_window_from(window)) || !window->visible) return 0;
    int count;
    int16_t part = 0;
    ControlRef *order = front_to_back(window, &count);
    for (int index = 0; index < count && !part; index++)
        if ((part = carbon_TestControl(order[index], point)) && out) *out = order[index];
    free(order);
    return part;
}

/// The same, but a control that can't be clicked is still found, with
/// kControlDisabledPart for its part.
ControlRef carbon_FindControlUnderMouse(Point point, WindowRef window, int16_t *part) CARBON_SYMBOL(FindControlUnderMouse);
ControlRef carbon_FindControlUnderMouse(Point point, WindowRef window, int16_t *part) {
    if (part) *part = 0;
    if (!(window = carbon_window_from(window))) return NULL;
    int count;
    ControlRef result = NULL, *order = front_to_back(window, &count);
    for (int index = 0; index < count && !result; index++) {
        ControlRef each = order[index];
        if (each->isRoot || !carbon_IsControlVisible(each)) continue;
        int16_t found = carbon_TestControl(each, point);
        if (!found && in_rect(point, &each->bounds) && !(carbon_IsControlActive(each) && carbon_IsControlEnabled(each)))
            found = kControlDisabledPart;
        if (!found) continue;
        if (part) *part = found;
        result = each;
    }
    free(order);
    return result;
}

static void act(ControlRef control, int16_t part, void *action) {
    if (action == (void *)-1) action = control->action;
    if (action && action != (void *)-1) ((void (*)(ControlRef, int16_t))action)(control, part);
}

/// Follows the mouse in a control from a click in it until the button
/// comes up: a button is shown pressed while the mouse is in it, a scroll
/// bar's knob goes with the mouse, and the rest of a scroll bar acts again
/// and again while the mouse is held in it. The part the mouse came up in,
/// if it is the one it went down in; else 0.
int16_t carbon_TrackControl(ControlRef control, Point start, void *action) CARBON_SYMBOL(TrackControl);
int16_t carbon_TrackControl(ControlRef control, Point start, void *action) {
    if (!(control = control_from(control))) return 0;
    int16_t part = carbon_TestControl(control, start);
    if (!part) return 0;
    WindowRef window = control->window;
    Point global, mouse = start;
    if (control->kind == KIND_POPUP && control->menu) {
        Point corner = {control->bounds.top, control->bounds.left};
        corner.v = (int16_t)(corner.v + window->bounds.top);
        corner.h = (int16_t)(corner.h + window->bounds.left);
        int32_t chosen = carbon_PopUpMenuSelect(control->menu, corner.v, corner.h, (uint16_t)read_value(control));
        if (!(chosen & 0xFFFF)) return 0;
        set_value(control, chosen & 0xFFFF);
        return kControlMenuPart;
    }
    if (is_field(control)) {
        // A click in a field makes it the one typed into.
        carbon_window_set_focus(window, control, kControlEditTextPart);
        while (carbon_track_mouse(&global)) {}
        return kControlEditTextPart;
    }
    if ((control->kind == KIND_SCROLLBAR || control->kind == KIND_SLIDER) && part == kControlIndicatorPart) {
        long knobStart = 0, length = 0, track = 0;
        bool upright = control->bounds.bottom - control->bounds.top >= control->bounds.right - control->bounds.left;
        if (control->kind == KIND_SCROLLBAR) knob(control, &knobStart, &length, &track, &upright);
        else {
            track = upright ? control->bounds.bottom - control->bounds.top : control->bounds.right - control->bounds.left;
            length = 0;
            knobStart = upright ? start.v - control->bounds.top : start.h - control->bounds.left;
        }
        long grab = (upright ? start.v - control->bounds.top : start.h - control->bounds.left) - knobStart;
        double range = (double)control->maximum - control->minimum;
        while (carbon_track_mouse(&global)) {
            mouse = local_mouse(window, global);
            long at = (upright ? mouse.v - control->bounds.top : mouse.h - control->bounds.left) - grab;
            long room = track - length;
            if (at < 0) at = 0;
            if (at > room) at = room;
            // A slider that stands upright has its least value at the bottom.
            double fraction = room > 0 ? (double)at / room : 0;
            if (control->kind == KIND_SLIDER && upright) fraction = 1 - fraction;
            int32_t value = control->minimum + (int32_t)(range * fraction + 0.5);
            if (value == control->value) continue;
            set_value(control, value);
            act(control, part, action);
        }
        return part;
    }
    if (control->kind == KIND_SCROLLBAR) {
        // A page at once, then again while the mouse stays on that side.
        double next = carbon_now();
        int repeats = 0;
        for (bool down = true; down; down = carbon_track_mouse(&global)) {
            if (repeats) mouse = local_mouse(window, global);
            if (carbon_now() < next || carbon_TestControl(control, mouse) != part) { repeats = repeats ? repeats : 1; continue; }
            act(control, part, action);
            next = carbon_now() + (repeats++ <= 1 ? 0.35 : 0.08);
        }
        return part;
    }
    bool inside = true;
    carbon_view_set_hilite(control, part);
    while (carbon_track_mouse(&global)) {
        mouse = local_mouse(window, global);
        bool now = carbon_TestControl(control, mouse) == part;
        if (now != inside) {
            inside = now;
            carbon_view_set_hilite(control, inside ? part : 0);
        }
        if (inside) act(control, part, action);
    }
    mouse = local_mouse(window, global);
    inside = carbon_TestControl(control, mouse) == part;
    carbon_view_set_hilite(control, 0);
    if (inside) carbon_standard_tracked(control, part);
    return inside ? part : 0;
}

int16_t carbon_control_track(ControlRef control, Point start) { return carbon_TrackControl(control, start, (void *)-1); }

int16_t carbon_HandleControlClick(ControlRef control, Point where, uint16_t modifiers, void *action) CARBON_SYMBOL(HandleControlClick);
int16_t carbon_HandleControlClick(ControlRef control, Point where, uint16_t modifiers, void *action) {
    (void)modifiers;
    return carbon_TrackControl(control, where, action);
}

/// Moves a control with the mouse, inside the limits, as the user drags it.
void carbon_DragControl(ControlRef control, Point start, const Rect *limit, const Rect *slop, int16_t axis) CARBON_SYMBOL(DragControl);
void carbon_DragControl(ControlRef control, Point start, const Rect *limit, const Rect *slop, int16_t axis) {
    if (!(control = control_from(control)) || control->isRoot) return;
    Rect origin;
    carbon_view_get_bounds(control, &origin);
    Point global, mouse = start;
    while (carbon_track_mouse(&global)) {
        mouse = local_mouse(control->window, global);
        if (slop && !in_rect(mouse, slop)) { carbon_SetControlBounds(control, &origin); continue; }
        Point at = mouse;
        if (limit) {
            if (at.h < limit->left) at.h = limit->left;
            if (at.h > limit->right) at.h = limit->right;
            if (at.v < limit->top) at.v = limit->top;
            if (at.v > limit->bottom) at.v = limit->bottom;
        }
        Rect bounds = origin;
        carbon_OffsetRect(&bounds, axis == 2 ? 0 : (int16_t)(at.h - start.h), axis == 1 ? 0 : (int16_t)(at.v - start.v));
        carbon_SetControlBounds(control, &bounds);
    }
    if (slop && !in_rect(mouse, slop)) carbon_SetControlBounds(control, &origin);
}

OSStatus carbon_GetControlClickActivation(ControlRef control, Point where, uint16_t modifiers, uint32_t *result) CARBON_SYMBOL(GetControlClickActivation);
OSStatus carbon_GetControlClickActivation(ControlRef control, Point where, uint16_t modifiers, uint32_t *result) {
    (void)where; (void)modifiers;
    if (!(control = control_from(control))) return errUnknownControl;
    if (!result) return paramErr;
    *result = 3;   // kActivateAndHandleClick
    return noErr;
}

OSStatus carbon_HandleControlContextualMenuClick(ControlRef control, Point where, Boolean *displayed) CARBON_SYMBOL(HandleControlContextualMenuClick);
OSStatus carbon_HandleControlContextualMenuClick(ControlRef control, Point where, Boolean *displayed) {
    (void)where;
    if (displayed) *displayed = 0;   // no control here has a contextual menu of its own
    return control_from(control) ? noErr : errUnknownControl;
}

OSStatus carbon_HandleControlSetCursor(ControlRef control, Point local, uint16_t modifiers, Boolean *wasSet) CARBON_SYMBOL(HandleControlSetCursor);
OSStatus carbon_HandleControlSetCursor(ControlRef control, Point local, uint16_t modifiers, Boolean *wasSet) {
    (void)local; (void)modifiers;
    if (wasSet) *wasSet = 0;   // AppKit's views set their own cursors
    return control_from(control) ? noErr : errUnknownControl;
}

// MARK: Drags

OSStatus carbon_SetControlDragTrackingEnabled(ControlRef control, Boolean tracks) CARBON_SYMBOL(SetControlDragTrackingEnabled);
OSStatus carbon_SetControlDragTrackingEnabled(ControlRef control, Boolean tracks) {
    if (!(control = control_from(control))) return errUnknownControl;
    control->dragTracking = tracks != 0;
    return noErr;
}

OSStatus carbon_IsControlDragTrackingEnabled(ControlRef control, Boolean *tracks) CARBON_SYMBOL(IsControlDragTrackingEnabled);
OSStatus carbon_IsControlDragTrackingEnabled(ControlRef control, Boolean *tracks) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!tracks) return paramErr;
    *tracks = control->dragTracking;
    return noErr;
}

typedef struct window_state {
    WindowRef window;
    bool automaticDrags;
    struct window_state *next;
} window_state;

static window_state *window_states;

static window_state *state_for(WindowRef window) {
    for (window_state *state = window_states; state; state = state->next)
        if (state->window == window) return state;
    window_state *state = calloc(1, sizeof *state);
    if (!state) return NULL;
    state->window = window;
    state->next = window_states;
    window_states = state;
    return state;
}

OSStatus carbon_SetAutomaticControlDragTrackingEnabledForWindow(WindowRef window, Boolean tracks) CARBON_SYMBOL(SetAutomaticControlDragTrackingEnabledForWindow);
OSStatus carbon_SetAutomaticControlDragTrackingEnabledForWindow(WindowRef window, Boolean tracks) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window_state *state = state_for(window);
    if (!state) return memFullErr;
    state->automaticDrags = tracks != 0;
    return noErr;
}

OSStatus carbon_IsAutomaticControlDragTrackingEnabledForWindow(WindowRef window, Boolean *tracks) CARBON_SYMBOL(IsAutomaticControlDragTrackingEnabledForWindow);
OSStatus carbon_IsAutomaticControlDragTrackingEnabledForWindow(WindowRef window, Boolean *tracks) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!tracks) return paramErr;
    window_state *state = state_for(window);
    *tracks = state && state->automaticDrags;
    return noErr;
}

// The Drag Manager isn't here to bring a drag to a control: none likes one.
OSStatus carbon_HandleControlDragTracking(ControlRef control, int16_t message, void *drag, Boolean *likes) CARBON_SYMBOL(HandleControlDragTracking);
OSStatus carbon_HandleControlDragTracking(ControlRef control, int16_t message, void *drag, Boolean *likes) {
    (void)message; (void)drag;
    if (likes) *likes = 0;
    return control_from(control) ? noErr : errUnknownControl;
}

OSStatus carbon_HandleControlDragReceive(ControlRef control, void *drag) CARBON_SYMBOL(HandleControlDragReceive);
OSStatus carbon_HandleControlDragReceive(ControlRef control, void *drag) {
    (void)drag;
    return control_from(control) ? -1857 : errUnknownControl;   // dragNotAcceptedErr
}

// MARK: The keyboard

static bool focusable(ControlRef control) {
    return !control->isRoot && (is_field(control) || control->kind == KIND_PROGRAM) && carbon_IsControlVisible(control) &&
           carbon_IsControlActive(control) && carbon_IsControlEnabled(control);
}

/// A text field's editing, which is AppKit's.
bool carbon_control_is_editing(ControlRef control) {
    if (!is_field(control) || !control->view || !control->window) return false;
    id responder = SEND(control->window->nswindow, "firstResponder");
    return responder && (control->view == responder || SEND(control->view, "currentEditor") == responder);
}

bool carbon_control_edit(ControlRef control) {
    if (!is_field(control) || !focusable(control)) return false;
    if (!carbon_control_is_editing(control)) SEND1(control->window->nswindow, "makeFirstResponder:", control->view);
    return true;
}

void carbon_window_end_editing(WindowRef window) { SEND1(window->nswindow, "makeFirstResponder:", NULL); }

OSStatus carbon_GetKeyboardFocus(WindowRef window, ControlRef *out) CARBON_SYMBOL(GetKeyboardFocus);
OSStatus carbon_GetKeyboardFocus(WindowRef window, ControlRef *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!out) return paramErr;
    *out = carbon_window_focus(window);
    return noErr;
}

OSStatus carbon_ClearKeyboardFocus(WindowRef window) CARBON_SYMBOL(ClearKeyboardFocus);
OSStatus carbon_ClearKeyboardFocus(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    carbon_window_clear_focus(window);
    carbon_window_end_editing(window);
    return noErr;
}

OSStatus carbon_SetKeyboardFocus(WindowRef window, ControlRef control, int16_t part) CARBON_SYMBOL(SetKeyboardFocus);
OSStatus carbon_SetKeyboardFocus(WindowRef window, ControlRef control, int16_t part) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!(control = control_from(control)) || part == 0) return carbon_ClearKeyboardFocus(window);   // kControlFocusNoPart
    if (control->window != window) return errUnknownControl;
    if (!is_field(control) && control->kind != KIND_PROGRAM) return errControlDoesntSupportFocus;
    if (!focusable(control)) return errCouldntSetFocus;
    return carbon_window_set_focus(window, control, part);
}

OSStatus carbon_AdvanceKeyboardFocus(WindowRef window) CARBON_SYMBOL(AdvanceKeyboardFocus);
OSStatus carbon_AdvanceKeyboardFocus(WindowRef window) {
    return (window = carbon_window_from(window)) ? carbon_window_advance_focus(window, false) : errInvalidWindowRef;
}

OSStatus carbon_ReverseKeyboardFocus(WindowRef window) CARBON_SYMBOL(ReverseKeyboardFocus);
OSStatus carbon_ReverseKeyboardFocus(WindowRef window) {
    return (window = carbon_window_from(window)) ? carbon_window_advance_focus(window, true) : errInvalidWindowRef;
}

/// A key for a control: a field's own filter may refuse it, and what it
/// lets by is typed into the field, which is then the part that was hit.
int16_t carbon_HandleControlKey(ControlRef control, int16_t keyCode, int16_t charCode, uint16_t modifiers) CARBON_SYMBOL(HandleControlKey);
int16_t carbon_HandleControlKey(ControlRef control, int16_t keyCode, int16_t charCode, uint16_t modifiers) {
    if (!(control = control_from(control)) || !is_field(control) || !focusable(control)) return 0;
    if (control->keyFilter &&
        ((int16_t (*)(ControlRef, int16_t *, int16_t *, uint16_t *))control->keyFilter)(control, &keyCode, &charCode, &modifiers) == 1)
        return 0;   // kControlKeyFilterBlockKey
    id editor = SEND(control->view, "currentEditor");
    if (!editor) {
        carbon_window_set_focus(control->window, control, kControlEditTextPart);
        editor = SEND(control->view, "currentEditor");
    }
    if (!editor) return 0;
    uint8_t character = (uint8_t)charCode;
    if (character == 8) SEND1(editor, "deleteBackward:", NULL);
    else if (character == 0x1C) SEND1(editor, "moveLeft:", NULL);
    else if (character == 0x1D) SEND1(editor, "moveRight:", NULL);
    else if (character >= 0x20 && character != 0x7F) {
        unsigned char text[2] = {1, character};
        SEND1(editor, "insertText:", carbon_pascal_string(text));
    } else return 0;
    return kControlEditTextPart;
}

/// A message for a control's definition: a program's own gets it; the
/// system's controls are AppKit's views, which take none.
long carbon_SendControlMessage(ControlRef control, int16_t message, void *parameter) CARBON_SYMBOL(SendControlMessage);
long carbon_SendControlMessage(ControlRef control, int16_t message, void *parameter) {
    if (!(control = control_from(control)) || !control->custom) return 0;
    return ((long (*)(int16_t, ControlRef, int16_t, long))control->definition)((int16_t)(control->procID & 15), control, message, (long)parameter);
}

// MARK: Procedure pointers

#define CONTROL_UPP(Name)                                                          \
    void *carbon_New##Name##UPP(void *proc) CARBON_SYMBOL(New##Name##UPP);         \
    void *carbon_New##Name##UPP(void *proc) { return proc; }                       \
    void carbon_Dispose##Name##UPP(void *upp) CARBON_SYMBOL(Dispose##Name##UPP);   \
    void carbon_Dispose##Name##UPP(void *upp) { (void)upp; }

CONTROL_UPP(ControlCNTLToCollection)
CONTROL_UPP(ControlColor)
CONTROL_UPP(ControlDef)
CONTROL_UPP(ControlKeyFilter)

void carbon_InvokeControlActionUPP(ControlRef control, int16_t part, void *upp) CARBON_SYMBOL(InvokeControlActionUPP);
void carbon_InvokeControlActionUPP(ControlRef control, int16_t part, void *upp) {
    if (upp) ((void (*)(ControlRef, int16_t))upp)(control, part);
}

OSStatus carbon_InvokeControlCNTLToCollectionUPP(const Rect *bounds, int16_t value, Boolean visible, int16_t maximum, int16_t minimum,
                                                 int16_t procID, long refCon, ConstStr255Param title, void *collection, void *upp)
    CARBON_SYMBOL(InvokeControlCNTLToCollectionUPP);
OSStatus carbon_InvokeControlCNTLToCollectionUPP(const Rect *bounds, int16_t value, Boolean visible, int16_t maximum, int16_t minimum,
                                                 int16_t procID, long refCon, ConstStr255Param title, void *collection, void *upp) {
    if (!upp) return paramErr;
    return ((OSStatus (*)(const Rect *, int16_t, Boolean, int16_t, int16_t, int16_t, long, ConstStr255Param, void *))upp)(
        bounds, value, visible, maximum, minimum, procID, refCon, title, collection);
}

OSStatus carbon_InvokeControlColorUPP(ControlRef control, int16_t message, int16_t depth, Boolean color, void *upp) CARBON_SYMBOL(InvokeControlColorUPP);
OSStatus carbon_InvokeControlColorUPP(ControlRef control, int16_t message, int16_t depth, Boolean color, void *upp) {
    if (!upp) return paramErr;
    return ((OSStatus (*)(ControlRef, int16_t, int16_t, Boolean))upp)(control, message, depth, color);
}

long carbon_InvokeControlDefUPP(int16_t variant, ControlRef control, int16_t message, long parameter, void *upp) CARBON_SYMBOL(InvokeControlDefUPP);
long carbon_InvokeControlDefUPP(int16_t variant, ControlRef control, int16_t message, long parameter, void *upp) {
    return upp ? ((long (*)(int16_t, ControlRef, int16_t, long))upp)(variant, control, message, parameter) : 0;
}

int16_t carbon_InvokeControlKeyFilterUPP(ControlRef control, int16_t *keyCode, int16_t *charCode, uint16_t *modifiers, void *upp)
    CARBON_SYMBOL(InvokeControlKeyFilterUPP);
int16_t carbon_InvokeControlKeyFilterUPP(ControlRef control, int16_t *keyCode, int16_t *charCode, uint16_t *modifiers, void *upp) {
    return upp ? ((int16_t (*)(ControlRef, int16_t *, int16_t *, uint16_t *))upp)(control, keyCode, charCode, modifiers) : 0;
}

/// A control's view, and its value put back in it: a checkbox AppKit
/// toggled goes back to what the program last set, as the Dialog Manager's
/// checkboxes change only when the program changes them.
id carbon_control_view(ControlRef control) { return (control = control_from(control)) ? control->view : NULL; }
void carbon_control_revert(ControlRef control) { if ((control = control_from(control))) write_value(control); }

OSStatus carbon_HIViewSetID(ControlRef, ControlID) CARBON_SYMBOL(HIViewSetID);
OSStatus carbon_HIViewSetID(ControlRef view, ControlID identifier) {
    return control_from(view) ? carbon_SetControlID(view, &identifier) : controlHandleInvalidErr;
}

OSStatus carbon_HIViewChangeFeatures(ControlRef, uint64_t, uint64_t) CARBON_SYMBOL(HIViewChangeFeatures);
OSStatus carbon_HIViewChangeFeatures(ControlRef view, uint64_t set, uint64_t clear) {
    if (!(view = control_from(view))) return controlHandleInvalidErr;
    if ((set | clear) >> 32) return paramErr;
    return carbon_view_change_features(view, (uint32_t)set, (uint32_t)clear);
}

OSStatus carbon_CreateScrollBarControl(WindowRef, const Rect *, int32_t, int32_t, int32_t, int32_t,
                                        Boolean, void *, ControlRef *) CARBON_SYMBOL(CreateScrollBarControl);
OSStatus carbon_CreateScrollBarControl(WindowRef window, const Rect *bounds, int32_t value, int32_t minimum,
                                        int32_t maximum, int32_t size, Boolean live, void *action, ControlRef *out) {
    if (!out || !bounds || (window && !carbon_window_from(window))) return paramErr;
    const unsigned char empty[] = {0};
    ControlRef control = window ? carbon_NewControl(window, bounds, empty, true, 0, 0, 0, live ? 386 : 384, 0)
                                : loose_view(KIND_SCROLLBAR, "NSScroller");
    if (control) carbon_view_set_bounds(control, bounds);
    *out = control;
    if (!control) return memFullErr;
    set_limits(control, minimum, maximum);
    carbon_view_set_size(control, size);
    control->action = action;
    set_value(control, value);
    return noErr;
}

// Attached controls also belong to the view hierarchy. A CFRelease of
// the caller's reference must leave the window's ownership intact.
OSStatus carbon_retain_control(void *object) {
    carbon_object *plain = object;
    ControlRef control = control_from(object);
    if (control) control->retains++;
    else if (plain && plain->magic == CARBON_OBJECT_MAGIC) plain->retains++;
    else return paramErr;
    return noErr;
}

OSStatus carbon_release_control(void *object) {
    carbon_object *plain = object;
    ControlRef control = control_from(object);
    if (control) {
        if (control->retains) control->retains--;
        // In another or not: what a view is in keeps no reference of its own.
        if (!control->retains && !control->isRoot) carbon_view_destroy(control);
    } else if (plain && plain->magic == CARBON_OBJECT_MAGIC) {
        if (!--plain->retains) carbon_object_destroy(plain);
    } else return paramErr;
    return noErr;
}

unsigned long carbon_control_retain_count(void *object) {
    carbon_object *plain = object;
    ControlRef control = control_from(object);
    return control ? control->retains : plain && plain->magic == CARBON_OBJECT_MAGIC ? plain->retains : 0;
}

OSStatus carbon_HIViewSetNeedsDisplayInRegion(ControlRef, RgnHandle, Boolean) CARBON_SYMBOL(HIViewSetNeedsDisplayInRegion);
OSStatus carbon_HIViewSetNeedsDisplayInRegion(ControlRef control, RgnHandle region, Boolean needs) {
    if (!region) return carbon_HIViewSetNeedsDisplay(control, needs);
    if (!(control = control_from(control))) return controlHandleInvalidErr;
    if (!*region) return paramErr;
    carbon_view_invalidate(control, region, needs);
    if (!control->damage && control->needsDisplay == !!needs) return noErr;
    Rect bounds = local_bounds(control);
    RgnHandle limit = carbon_region_new(&bounds);
    if (!limit) return memFullErr;
    if (!control->damage) control->damage = carbon_region_new(control->needsDisplay ? &bounds : NULL);
    if (!control->damage) {
        carbon_region_dispose(limit);
        return memFullErr;
    }
    if (needs) {
        carbon_UnionRgn(control->damage, region, control->damage);
        carbon_SectRgn(control->damage, limit, control->damage);
    } else {
        carbon_DiffRgn(control->damage, region, control->damage);
    }
    carbon_region_dispose(limit);
    if (carbon_EmptyRgn(control->damage)) return carbon_HIViewSetNeedsDisplay(control, false);
    control->needsDisplay = true;
    if (control->view && needs) ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setNeedsDisplay:"), 1);
    return noErr;
}

OSStatus carbon_HIViewSetNeedsDisplayInRect(ControlRef, const HIRect *, Boolean) CARBON_SYMBOL(HIViewSetNeedsDisplayInRect);
OSStatus carbon_HIViewSetNeedsDisplayInRect(ControlRef view, const HIRect *rect, Boolean needs) {
    if (!rect) return carbon_HIViewSetNeedsDisplay(view, needs);
    Rect bounds = rect_of(*rect);
    RgnHandle region = carbon_region_new(&bounds);
    if (!region) return memFullErr;
    OSStatus status = carbon_HIViewSetNeedsDisplayInRegion(view, region, needs);
    carbon_region_dispose(region);
    return status;
}

OSStatus carbon_CreateRelevanceBarControl(WindowRef, const Rect *, int32_t, int32_t, int32_t, ControlRef *)
    CARBON_SYMBOL(CreateRelevanceBarControl);
OSStatus carbon_CreateRelevanceBarControl(WindowRef window, const Rect *bounds, int32_t value, int32_t minimum,
                                           int32_t maximum, ControlRef *out) {
    if (!out || !bounds || (window && !carbon_window_from(window))) return paramErr;
    ControlRef control = window ? carbon_control_new(window, NULL, SEND(SEND(CLASS("NSLevelIndicator"), "alloc"), "init"),
                                                     bounds, KIND_PROGRESS)
                                : loose_view(KIND_PROGRESS, "NSLevelIndicator");
    *out = control;
    if (!control) return memFullErr;
    carbon_view_set_bounds(control, bounds);
    set_limits(control, minimum, maximum);
    set_value(control, value);
    return noErr;
}

OSStatus carbon_AXNotificationHIObjectNotify(id, void *, uint64_t) CARBON_SYMBOL(AXNotificationHIObjectNotify);
OSStatus carbon_AXNotificationHIObjectNotify(id notification, void *object, uint64_t identifier) {
    (void)identifier;
    ControlRef control = control_from(object);
    WindowRef window = carbon_window_from(object);
    id element = control ? control->view : window ? window->nswindow : NULL;
    if (!notification || !element) return paramErr;
    void (*post)(id, id) = (void (*)(id, id))carbon_function(APPKIT, "_NSAccessibilityPostNotification");
    if (!post) return unimpErr;
    post(element, notification);
    return noErr;
}
