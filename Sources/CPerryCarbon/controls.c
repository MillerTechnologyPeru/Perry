// The Control Manager and HIView: a control is a view of AppKit's in its
// window's content (a button, a pop-up button, a checkbox, radio buttons, a
// group box, a text field, an image view), with Carbon's ID, bounds in the
// window's coordinates, a parent and a value between its minimum and
// maximum. A window's root control is its content view. Buttons send their
// commands as Carbon's do; a pop-up button's value is its chosen item's
// number, a checkbox's its state, a radio group's its chosen button's
// number; a scrolling text box shows its 'TEXT' resource.

#include "PerryCarbon.h"

#include <stdlib.h>
#include <string.h>

#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

struct carbon_control {
    uint32_t magic;
    uint32_t retains;
    WindowRef window;
    ControlRef parent;
    id view;
    bool accessibilityIgnored;
    id classID;
    Rect bounds;
    OSType kind;
    OSType signature;
    int32_t identifier;
    uint32_t command;
    long refCon;
    bool visible, active;
    int32_t value, minimum, maximum;
    MenuRef menu;      // a pop-up button's
    id *radios;        // a radio group's buttons
    int radio_count;
    carbon_target *target;
    ControlRef next;   // the window's controls
    // The original Control Manager's.
    int16_t procID;
    void *pane;
    uint32_t addedFeatures, removedFeatures;
    uint8_t hilite;
    bool dragTracking, custom, needsDisplay;
    RgnHandle damage;  // View-local. NULL with needsDisplay means the whole view.
    int32_t viewSize;
    void *action, *definition, *colorProc, *keyFilter;
    Handle dataHandle;
    ControlRef supervisor;
    struct control_property *properties;
};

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

static void write_value(ControlRef control);
static void control_forget(ControlRef control);

#define CARBON_CONTROL_MAGIC 0x434e544cu   // 'CNTL'

// The Event Manager's, for HIObjects' classes' handlers.
extern OSStatus install_handler(carbon_target *target, void *procedure, size_t count, const void *types, void *userData,
                                void **out) __asm__("_InstallEventHandler");

static ControlRef controls;

static ControlRef control_from(void *pointer) {
    ControlRef control = pointer;
    return control && control->magic == CARBON_CONTROL_MAGIC ? control : NULL;
}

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

static void perform(id self, SEL selector, id sender) {
    (void)self; (void)selector;
    // A radio button chooses itself in its group, which sends the command.
    for (ControlRef group = controls; group; group = group->next)
        for (int index = 0; index < group->radio_count; index++)
            if (group->radios[index] == sender) {
                group->value = index + 1;
                write_value(group);
                sender = group->view;
            }
    for (action *found = actions; found; found = found->next)
        if (found->sender == sender) {
            WindowRef window = carbon_window_from(found->window);
            // A control's command carries the control.
            ControlRef control = NULL;
            if (!found->menu)
                for (control = controls; control && control->view != sender; control = control->next) {}
            if (found->menu) carbon_menu_chosen(found->menu, found->item);
            carbon_process_command(found->command, control, found->menu, found->item, window ? window->target : NULL);
            return;
        }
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

ControlRef carbon_root_control(WindowRef window) {
    if (!(window = carbon_window_from(window))) return NULL;
    for (ControlRef control = controls; control; control = control->next)
        if (control->window == window && !control->parent) return control;
    Rect bounds = {0, 0, (int16_t)(window->bounds.bottom - window->bounds.top), (int16_t)(window->bounds.right - window->bounds.left)};
    ControlRef root = calloc(1, sizeof *root);
    if (!root) return NULL;
    root->magic = CARBON_CONTROL_MAGIC;
    root->retains = 1;
    root->window = window;
    root->view = window->view;
    root->bounds = bounds;
    root->kind = FOUR('r', 'o', 'o', 't');
    root->target = carbon_target_new(root);
    root->visible = root->active = true;
    root->next = controls;
    controls = root;
    return root;
}

ControlRef carbon_control_new(WindowRef window, ControlRef parent, id view, const Rect *bounds, OSType kind) {
    if (!(window = carbon_window_from(window))) return NULL;
    if (!parent) parent = carbon_root_control(window);
    ControlRef control = calloc(1, sizeof *control);
    if (!control) return NULL;
    control->magic = CARBON_CONTROL_MAGIC;
    control->retains = 1;
    control->window = window;
    control->parent = parent;
    control->view = view;
    control->bounds = *bounds;
    control->kind = kind;
    control->visible = control->active = true;
    control->maximum = 1;
    control->target = carbon_target_new(control);
    control->next = controls;
    controls = control;
    if (view) {
        ((void (*)(id, SEL, NSRect))objc_send)(view, SELECTOR("setFrame:"), carbon_view_frame(window, bounds));
        SEND1(window->view, "addSubview:", view);
    }
    return control;
}

void carbon_control_set_id(ControlRef control, OSType signature, int32_t identifier) {
    if (!(control = control_from(control))) return;
    control->signature = signature;
    control->identifier = identifier;
}

#pragma pack(push, 2)
typedef struct { OSType signature; int32_t id; } ControlID;
const ControlID carbon_kHIViewWindowContentID CARBON_SYMBOL(kHIViewWindowContentID) = {FOUR('w', 'i', 'n', 'd'), 1};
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
    if (!(root = control_from(root)) || !out) return paramErr;
    // A custom window frame can provide its own content view.
    if (root->window && carbon_GetControlByID(root->window, &identifier, out) == noErr) return noErr;
    // Standard windows use the root for content.
    if (identifier.signature == FOUR('w', 'i', 'n', 'd') && identifier.id == 1) {
        *out = root;
        return noErr;
    }
    *out = NULL;
    return -30584;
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
    if (bounds) *bounds = (control = control_from(control)) ? control->bounds : (Rect){0, 0, 0, 0};
    return bounds;
}

void carbon_SetControlBounds(ControlRef control, const Rect *bounds) CARBON_SYMBOL(SetControlBounds);
void carbon_SetControlBounds(ControlRef control, const Rect *bounds) {
    if (!(control = control_from(control)) || !bounds) return;
    control->bounds = *bounds;
    if (control->view && control->parent)
        ((void (*)(id, SEL, NSRect))objc_send)(control->view, SELECTOR("setFrame:"), carbon_view_frame(control->window, bounds));
}

static void set_hidden(ControlRef control, bool hidden) {
    control->visible = !hidden;
    if (control->view && control->parent)
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setHidden:"), hidden ? 1 : 0);
}

void carbon_ShowControl(ControlRef control) CARBON_SYMBOL(ShowControl);
void carbon_ShowControl(ControlRef control) { if ((control = control_from(control))) set_hidden(control, false); }

void carbon_HideControl(ControlRef control) CARBON_SYMBOL(HideControl);
void carbon_HideControl(ControlRef control) { if ((control = control_from(control))) set_hidden(control, true); }

OSStatus carbon_SetControlVisibility(ControlRef control, Boolean visible, Boolean draw) CARBON_SYMBOL(SetControlVisibility);
OSStatus carbon_SetControlVisibility(ControlRef control, Boolean visible, Boolean draw) {
    (void)draw;
    if (!(control = control_from(control))) return paramErr;
    set_hidden(control, !visible);
    return noErr;
}

static void set_enabled(ControlRef control, bool enabled) {
    control->active = enabled;
    if (!control->view || !control->parent) return;
    if (control->kind == KIND_BUTTON || control->kind == KIND_POPUP || control->kind == KIND_CHECKBOX ||
        control->kind == KIND_EDIT_TEXT || control->kind == KIND_RADIO || control->kind == KIND_SLIDER ||
        (control->kind == KIND_SCROLLBAR && (!enabled || control->maximum > control->minimum)))
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setEnabled:"), enabled ? 1 : 0);
    for (int index = 0; index < control->radio_count; index++)
        ((void (*)(id, SEL, signed char))objc_send)(control->radios[index], SELECTOR("setEnabled:"), enabled ? 1 : 0);
}

OSStatus carbon_ActivateControl(ControlRef control) CARBON_SYMBOL(ActivateControl);
OSStatus carbon_ActivateControl(ControlRef control) {
    if (!(control = control_from(control))) return paramErr;
    set_enabled(control, true);
    return noErr;
}

OSStatus carbon_DeactivateControl(ControlRef control) CARBON_SYMBOL(DeactivateControl);
OSStatus carbon_DeactivateControl(ControlRef control) {
    if (!(control = control_from(control))) return paramErr;
    set_enabled(control, false);
    return noErr;
}

OSStatus carbon_EnableControl(ControlRef control) CARBON_SYMBOL(EnableControl);
OSStatus carbon_EnableControl(ControlRef control) { return carbon_ActivateControl(control); }

OSStatus carbon_DisableControl(ControlRef control) CARBON_SYMBOL(DisableControl);
OSStatus carbon_DisableControl(ControlRef control) { return carbon_DeactivateControl(control); }

void carbon_DisposeControl(ControlRef control) CARBON_SYMBOL(DisposeControl);
void carbon_DisposeControl(ControlRef control) {
    if (!(control = control_from(control)) || (!control->parent && control->window)) return;
    for (ControlRef child = controls; child; child = child->next)
        if (child->parent == control) child->parent = NULL;
    control_forget(control);
    for (ControlRef *link = &controls; *link; link = &(*link)->next)
        if (*link == control) {
            *link = control->next;
            break;
        }
    if (control->view) {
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
    if (control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO)
        return (int32_t)((long (*)(id, SEL))objc_send)(control->view, SELECTOR("state"));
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
        ((void (*)(id, SEL, long))objc_send)(control->view, SELECTOR("setState:"), (long)control->value);
    else if (control->kind == KIND_SCROLLBAR) {
        // A scroller shows where the value is in its range, with a knob as
        // long as the part of the whole that is in view.
        double range = (double)control->maximum - control->minimum;
        ((void (*)(id, SEL, double))objc_send)(control->view, SELECTOR("setDoubleValue:"), range > 0 ? (control->value - control->minimum) / range : 0);
        ((void (*)(id, SEL, CGFloat))objc_send)(control->view, SELECTOR("setKnobProportion:"),
            (CGFloat)(control->viewSize > 0 ? control->viewSize / (range + control->viewSize) : range > 0 ? 0.15 : 1));
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setEnabled:"), range > 0 && control->active ? 1 : 0);
    } else if (control->kind == KIND_SLIDER || control->kind == KIND_PROGRESS) {
        ((void (*)(id, SEL, double))objc_send)(control->view, SELECTOR("setMinValue:"), (double)control->minimum);
        ((void (*)(id, SEL, double))objc_send)(control->view, SELECTOR("setMaxValue:"), (double)control->maximum);
        ((void (*)(id, SEL, double))objc_send)(control->view, SELECTOR("setDoubleValue:"), (double)control->value);
    }
    for (int index = 0; index < control->radio_count; index++)
        ((void (*)(id, SEL, long))objc_send)(control->radios[index], SELECTOR("setState:"), index + 1 == control->value ? 1 : 0);
}

static void set_value(ControlRef control, int32_t value) {
    if (value < control->minimum) value = control->minimum;
    if (value > control->maximum) value = control->maximum;
    control->value = value;
    write_value(control);
}

int32_t carbon_GetControl32BitValue(ControlRef control) CARBON_SYMBOL(GetControl32BitValue);
int32_t carbon_GetControl32BitValue(ControlRef control) {
    if (!(control = control_from(control))) return 0;
    return control->value = read_value(control);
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
    if (!(control = control_from(control))) return;
    control->minimum = minimum;
    if (control->value < minimum) set_value(control, minimum);
}

int32_t carbon_GetControl32BitMaximum(ControlRef control) CARBON_SYMBOL(GetControl32BitMaximum);
int32_t carbon_GetControl32BitMaximum(ControlRef control) { return (control = control_from(control)) ? control->maximum : 0; }

void carbon_SetControl32BitMaximum(ControlRef control, int32_t maximum) CARBON_SYMBOL(SetControl32BitMaximum);
void carbon_SetControl32BitMaximum(ControlRef control, int32_t maximum) {
    if (!(control = control_from(control))) return;
    control->maximum = maximum;
    if (control->value > maximum) set_value(control, maximum);
    else write_value(control);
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
    if (tag == FOUR('c', 'f', 's', 't') && control->view && control->kind != KIND_BUTTON) {
        if (actual) *actual = sizeof(id);
        if (data && size >= sizeof(id)) *(id *)data = SEND(SEND(control->view, "stringValue"), "copy");
        return noErr;
    }
    return -30583;   // errDataNotSupported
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

/// A label's or a text field's text: kControlStaticTextCFStringTag
/// ('cfst'), kControlEditTextCFStringTag ('cfst'), and the bytes of
/// kControlStaticTextTextTag ('text').
OSErr carbon_SetControlData(ControlRef control, int16_t part, OSType tag, size_t size, const void *data) CARBON_SYMBOL(SetControlData);
OSErr carbon_SetControlData(ControlRef control, int16_t part, OSType tag, size_t size, const void *data) {
    (void)part;
    if (!(control = control_from(control)) || !data) return paramErr;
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
    if (control->kind == FOUR('b', 'u', 't', 'n')) SEND1(control->view, "setTitle:", text);
    else SEND1(control->view, "setStringValue:", text);
    return noErr;
}

OSStatus carbon_SetControlTitleWithCFString(ControlRef control, id title) CARBON_SYMBOL(SetControlTitleWithCFString);
OSStatus carbon_SetControlTitleWithCFString(ControlRef control, id title) {
    if (!(control = control_from(control))) return paramErr;
    if (control->view && title)
        SEND1(control->view, control->kind == FOUR('b', 'u', 't', 'n') ? "setTitle:" : "setStringValue:", title);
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
    control->minimum = 1;
    control->maximum = 0x7fff;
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
    control->minimum = 1;
    control->maximum = count;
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
    if (!(window = carbon_window_from(window)) || !bounds || !out) return paramErr;
    *out = carbon_control_new(window, NULL, carbon_button_view(title, 0, window, 0), bounds, FOUR('b', 'u', 't', 'n'));
    return *out ? noErr : memFullErr;
}

OSStatus carbon_CreateStaticTextControl(WindowRef window, const Rect *bounds, id text, const void *style, ControlRef *out)
    CARBON_SYMBOL(CreateStaticTextControl);
OSStatus carbon_CreateStaticTextControl(WindowRef window, const Rect *bounds, id text, const void *style, ControlRef *out) {
    (void)style;
    if (!(window = carbon_window_from(window)) || !bounds || !out) return paramErr;
    id label = carbon_label_view(text, false);
    carbon_label_fit(label, bounds, false);
    *out = carbon_control_new(window, NULL, label, bounds, FOUR('s', 't', 'x', 't'));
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

ControlRef carbon_HIViewGetRoot(WindowRef window) CARBON_SYMBOL(HIViewGetRoot);
ControlRef carbon_HIViewGetRoot(WindowRef window) { return carbon_root_control(window); }

/// HIRects are floats, from the parent's top left.
typedef struct { float x, y, width, height; } HIRect;
typedef struct { float x, y; } HIPoint;

OSStatus carbon_GetWindowBounds(WindowRef window, uint16_t region, Rect *bounds) CARBON_SYMBOL(GetWindowBounds);

static bool space_origin(uint32_t space, void *object, HIPoint *origin) {
    enum { kHICoordSpace72DPIGlobal = 1, kHICoordSpaceScreenPixel, kHICoordSpaceWindow, kHICoordSpaceView };
    enum { kWindowStructureRgn = 32, kWindowContentRgn = 33 };
    Rect bounds;
    switch (space) {
    case kHICoordSpace72DPIGlobal:
    case kHICoordSpaceScreenPixel:
        // The Carbon backend runs at a scale factor of one.
        *origin = (HIPoint){0, 0};
        return true;
    case kHICoordSpaceWindow:
        if (carbon_GetWindowBounds(object, kWindowStructureRgn, &bounds) != noErr) return false;
        *origin = (HIPoint){bounds.left, bounds.top};
        return true;
    case kHICoordSpaceView: {
        ControlRef view = controls;
        while (view && view != object) view = view->next;
        if (!view || carbon_GetWindowBounds(view->window, kWindowContentRgn, &bounds) != noErr) return false;
        // Even nested controls store bounds relative to the window's content.
        *origin = (HIPoint){bounds.left + view->bounds.left, bounds.top + view->bounds.top};
        return true;
    }
    default:
        return false;
    }
}

void carbon_HIPointConvert(HIPoint *, uint32_t, void *, uint32_t, void *) CARBON_SYMBOL(HIPointConvert);
void carbon_HIPointConvert(HIPoint *point, uint32_t from, void *source, uint32_t to, void *destination) {
    HIPoint a, b;
    if (!point || !space_origin(from, source, &a) || !space_origin(to, destination, &b)) return;
    point->x += a.x - b.x;
    point->y += a.y - b.y;
}

void carbon_HIRectConvert(HIRect *, uint32_t, void *, uint32_t, void *) CARBON_SYMBOL(HIRectConvert);
void carbon_HIRectConvert(HIRect *rect, uint32_t from, void *source, uint32_t to, void *destination) {
    if (!rect) return;
    HIPoint origin = {rect->x, rect->y};
    carbon_HIPointConvert(&origin, from, source, to, destination);
    rect->x = origin.x;
    rect->y = origin.y;
}

ControlRef carbon_HIViewGetSuperview(ControlRef view) CARBON_SYMBOL(HIViewGetSuperview);
ControlRef carbon_HIViewGetSuperview(ControlRef view) {
    return (view = control_from(view)) ? view->parent : NULL;
}

static ControlRef view_at(ControlRef parent, HIPoint point) {
    for (ControlRef view = controls; view; view = view->next) {
        if (view->parent != parent || !view->visible) continue;
        Rect bounds = view->bounds;
        if (point.x >= bounds.left && point.x < bounds.right && point.y >= bounds.top && point.y < bounds.bottom)
            return view_at(view, point);
    }
    return parent;
}

OSStatus carbon_GetEventParameter(void *, uint32_t, uint32_t, uint32_t *, size_t, size_t *, void *)
    CARBON_SYMBOL(GetEventParameter);
OSStatus carbon_HIViewGetViewForMouseEvent(ControlRef, void *, ControlRef *) CARBON_SYMBOL(HIViewGetViewForMouseEvent);
OSStatus carbon_HIViewGetViewForMouseEvent(ControlRef root, void *event, ControlRef *out) {
    if (!out) return paramErr;
    *out = NULL;
    if (!(root = control_from(root))) return paramErr;
    HIPoint point;
    const uint32_t type = FOUR('h', 'i', 'p', 't');
    if (carbon_GetEventParameter(event, FOUR('w', 'm', 'o', 'u'), type, NULL, sizeof point, NULL, &point) != noErr) {
        OSStatus status = carbon_GetEventParameter(event, FOUR('m', 'l', 'o', 'c'), type, NULL, sizeof point, NULL, &point);
        if (status != noErr) return status;
        Rect bounds;
        if (carbon_GetWindowBounds(root->window, 33, &bounds) != noErr) return paramErr;
        point.x -= bounds.left;
        point.y -= bounds.top;
    }
    *out = view_at(root, point);
    return noErr;
}

static Rect rect_of(HIRect frame) {
    return (Rect){(int16_t)frame.y, (int16_t)frame.x, (int16_t)(frame.y + frame.height), (int16_t)(frame.x + frame.width)};
}

OSStatus carbon_HIViewSetFrame(ControlRef control, const HIRect *frame) CARBON_SYMBOL(HIViewSetFrame);
OSStatus carbon_HIViewSetFrame(ControlRef control, const HIRect *frame) {
    if (!(control = control_from(control)) || !frame) return paramErr;
    Rect bounds = rect_of(*frame);
    if (control->parent && control->parent->parent) carbon_OffsetRect(&bounds, control->parent->bounds.left, control->parent->bounds.top);
    carbon_SetControlBounds(control, &bounds);
    return noErr;
}

OSStatus carbon_HIViewGetBounds(ControlRef control, HIRect *bounds) CARBON_SYMBOL(HIViewGetBounds);
OSStatus carbon_HIViewGetBounds(ControlRef control, HIRect *bounds) {
    if (!(control = control_from(control)) || !bounds) return paramErr;
    *bounds = (HIRect){0, 0, control->bounds.right - control->bounds.left, control->bounds.bottom - control->bounds.top};
    return noErr;
}

OSStatus carbon_HIViewGetFrame(ControlRef control, HIRect *frame) CARBON_SYMBOL(HIViewGetFrame);
OSStatus carbon_HIViewGetFrame(ControlRef control, HIRect *frame) {
    if (!(control = control_from(control)) || !frame) return paramErr;
    *frame = (HIRect){control->bounds.left, control->bounds.top, control->bounds.right - control->bounds.left,
                      control->bounds.bottom - control->bounds.top};
    return noErr;
}

OSStatus carbon_HIViewSetVisible(ControlRef control, Boolean visible) CARBON_SYMBOL(HIViewSetVisible);
OSStatus carbon_HIViewSetVisible(ControlRef control, Boolean visible) {
    if (!(control = control_from(control))) return paramErr;
    set_hidden(control, !visible);
    return noErr;
}

// An HIView invalidation schedules its own draw pass. Turning it into a
// classic updateEvt would ask the window to invalidate its views again.
void carbon_display_views(void) {
    static bool drawing;
    if (drawing) return;
    drawing = true;
    size_t count = 0;
    for (ControlRef each = controls; each; each = each->next)
        if (each->needsDisplay && each->visible) count++;
    ControlRef *pending = count ? malloc(count * sizeof *pending) : NULL;
    if (pending) {
        size_t index = 0;
        for (ControlRef each = controls; each; each = each->next)
            if (each->needsDisplay && each->visible) pending[index++] = each;
        // A drawing handler can remove or invalidate other views.
        while (index) {
            ControlRef view = pending[--index], each = controls;
            while (each && each != view) each = each->next;
            if (!each || !view->needsDisplay || !view->visible) continue;
            WindowRef window = carbon_window_from(view->window);
            if (!window || !window->visible) continue;
            RgnHandle damage = view->damage;
            view->damage = NULL;
            view->needsDisplay = false;
            carbon_draw_control_event(window, view->target, view, view->bounds, damage);
            carbon_region_dispose(damage);
        }
        free(pending);
        carbon_present_views();
    }
    drawing = false;
}

OSStatus carbon_HIViewSetNeedsDisplay(ControlRef control, Boolean needs) CARBON_SYMBOL(HIViewSetNeedsDisplay);
OSStatus carbon_HIViewSetNeedsDisplay(ControlRef control, Boolean needs) {
    if (!(control = control_from(control))) return paramErr;
    carbon_region_dispose(control->damage);
    control->damage = NULL;
    control->needsDisplay = needs;
    if (control->view && needs) ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setNeedsDisplay:"), 1);
    return noErr;
}

OSStatus carbon_HIViewSetBoundsOrigin(ControlRef control, float x, float y) CARBON_SYMBOL(HIViewSetBoundsOrigin);
OSStatus carbon_HIViewSetBoundsOrigin(ControlRef control, float x, float y) {
    (void)x; (void)y;
    return control_from(control) ? noErr : paramErr;
}

/// Adds a view made on its own (HIObjectCreate, HIScrollViewCreate) to a
/// window's: it takes the window's coordinates from its parent.
OSStatus carbon_HIViewAddSubview(ControlRef parent, ControlRef child) CARBON_SYMBOL(HIViewAddSubview);
OSStatus carbon_HIViewAddSubview(ControlRef parent, ControlRef child) {
    if (!(parent = control_from(parent)) || !(child = control_from(child))) return paramErr;
    for (ControlRef ancestor = parent; ancestor; ancestor = ancestor->parent)
        if (ancestor == child) return paramErr;
    child->parent = parent;
    child->window = parent->window;
    if (child->view && parent->window) {
        ((void (*)(id, SEL, NSRect))objc_send)(child->view, SELECTOR("setFrame:"), carbon_view_frame(parent->window, &child->bounds));
        SEND1(parent->window->view, "addSubview:", child->view);
    }
    // A frame and its descendants can be created before their window.
    for (ControlRef each = controls; each; each = each->next)
        if (each->parent == child && each->window != child->window)
            carbon_HIViewAddSubview(child, each);
    return noErr;
}

OSStatus carbon_attach_window_frame(WindowRef window, ControlRef frame) {
    if (!(frame = control_from(frame))) return paramErr;
    ControlRef root = carbon_root_control(window);
    if (!root) return memFullErr;
    frame->bounds = root->bounds;
    return carbon_HIViewAddSubview(root, frame);
}

/// A view that isn't in a window yet: an empty one of AppKit's.
static ControlRef loose_view(OSType kind, const char *className) {
    ControlRef control = calloc(1, sizeof *control);
    if (!control) return NULL;
    control->magic = CARBON_CONTROL_MAGIC;
    control->retains = 1;
    control->kind = kind;
    control->visible = control->active = true;
    control->view = SEND(SEND(objc_class(className), "alloc"), "init");
    control->target = carbon_target_new(control);
    control->next = controls;
    controls = control;
    return control;
}

static ControlRef loose_control(OSType kind) { return loose_view(kind, "NSView"); }

OSStatus carbon_HIScrollViewCreate(uint32_t options, ControlRef *out) CARBON_SYMBOL(HIScrollViewCreate);
OSStatus carbon_HIScrollViewCreate(uint32_t options, ControlRef *out) {
    (void)options;
    if (!out) return paramErr;
    *out = loose_control(FOUR('s', 'c', 'r', 'l'));
    return *out ? noErr : memFullErr;
}

/// An image view: its image a CGImage, as the layer's contents.
OSStatus carbon_HIImageViewSetImage(ControlRef control, void *image) CARBON_SYMBOL(HIImageViewSetImage);
OSStatus carbon_HIImageViewSetImage(ControlRef control, void *image) {
    if (!(control = control_from(control)) || !control->view) return paramErr;
    ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setWantsLayer:"), 1);
    ((void (*)(id, SEL, void *))objc_send)(SEND(control->view, "layer"), SELECTOR("setContents:"), image);
    return noErr;
}

OSStatus carbon_HIImageViewSetScaleToFit(ControlRef control, Boolean scale) CARBON_SYMBOL(HIImageViewSetScaleToFit);
OSStatus carbon_HIImageViewSetScaleToFit(ControlRef control, Boolean scale) {
    (void)scale;
    return control_from(control) ? noErr : paramErr;
}

// HIObject subclasses: their classes are registered, and an object made of
// one is a view whose event handler is the class's, sent its construction.
typedef struct hi_class {
    id identifier;
    void *handler;
    size_t count;
    void *types;
    void *userData;
    struct hi_class *next;
} hi_class;

static hi_class *hi_classes;

static bool *accessibility_ignored(void *object) {
    ControlRef control = control_from(object);
    if (control) return &control->accessibilityIgnored;
    WindowRef window = carbon_window_from(object);
    return window ? &window->accessibilityIgnored : NULL;
}

OSStatus carbon_HIObjectSetAccessibilityIgnored(void *object, Boolean ignored) CARBON_SYMBOL(HIObjectSetAccessibilityIgnored);
OSStatus carbon_HIObjectSetAccessibilityIgnored(void *object, Boolean ignored) {
    bool *flag = accessibility_ignored(object);
    if (!flag) return paramErr;
    *flag = ignored;
    return noErr;
}

Boolean carbon_HIObjectIsAccessibilityIgnored(void *object) CARBON_SYMBOL(HIObjectIsAccessibilityIgnored);
Boolean carbon_HIObjectIsAccessibilityIgnored(void *object) {
    bool *flag = accessibility_ignored(object);
    return flag && *flag;
}

// The HIObject class name is independent of the AppKit view that
// implements the control. Custom classes retain their registered name.
id carbon_HIObjectCopyClassID(void *object) CARBON_SYMBOL(HIObjectCopyClassID);
id carbon_HIObjectCopyClassID(void *object) {
    ControlRef control = control_from(object);
    if (!control) return carbon_window_from(object) ? carbon_copy_string("com.apple.HIWindow") : NULL;
    if (control->classID) return SEND(control->classID, "copy");
    const char *name;
    switch (control->kind) {
    case KIND_EDIT_TEXT: name = "com.apple.HITextField"; break;
    case KIND_STATIC: name = "com.apple.HIStaticText"; break;
    case KIND_BUTTON: name = "com.apple.HIPushButton"; break;
    case KIND_RADIO: name = "com.apple.HIRadioButton"; break;
    case KIND_CHECKBOX: name = "com.apple.HICheckBox"; break;
    case KIND_SCROLLBAR: name = "com.apple.HIScrollBar"; break;
    case KIND_POPUP: name = "com.apple.HIPopupButton"; break;
    case KIND_SLIDER: name = "com.apple.HISlider"; break;
    case KIND_PROGRESS: name = "com.apple.HIProgressBar"; break;
    case KIND_GROUP: name = "com.apple.HIGroupBox"; break;
    case KIND_USER: name = "com.apple.HIUserPane"; break;
    default: name = "com.apple.HIView"; break;
    }
    return carbon_copy_string(name);
}

carbon_target *carbon_HIObjectGetEventTarget(void *object) CARBON_SYMBOL(HIObjectGetEventTarget);
carbon_target *carbon_HIObjectGetEventTarget(void *object) {
    ControlRef control = control_from(object);
    if (control) return control->target;
    WindowRef window = carbon_window_from(object);
    return window ? window->target : NULL;
}

OSStatus carbon_HIObjectRegisterSubclass(id identifier, id base, uint32_t options, void *handler, size_t count, const void *types,
                                         void *userData, void **out) CARBON_SYMBOL(HIObjectRegisterSubclass);
OSStatus carbon_HIObjectRegisterSubclass(id identifier, id base, uint32_t options, void *handler, size_t count, const void *types,
                                         void *userData, void **out) {
    (void)base; (void)options;
    hi_class *class = calloc(1, sizeof *class);
    if (!class) return memFullErr;
    class->identifier = identifier ? SEND(identifier, "copy") : NULL;
    class->handler = handler;
    class->count = count;
    class->types = count ? malloc(count * 8) : NULL;
    if (class->types) memcpy(class->types, types, count * 8);
    class->userData = userData;
    class->next = hi_classes;
    hi_classes = class;
    if (out) *out = class;
    return noErr;
}

OSStatus carbon_HIObjectCreate(id identifier, void *initialization, ControlRef *out) CARBON_SYMBOL(HIObjectCreate);
OSStatus carbon_HIObjectCreate(id identifier, void *initialization, ControlRef *out) {
    (void)initialization;
    if (!out) return paramErr;
    hi_class *class = hi_classes;
    while (class && !((signed char (*)(id, SEL, id))objc_send)(class->identifier, SELECTOR("isEqualToString:"), identifier))
        class = class->next;
    *out = loose_control(FOUR('h', 'i', 'o', 'b'));
    if (!*out) return memFullErr;
    if (identifier) (*out)->classID = SEND(identifier, "copy");
    if (class && class->handler)
        install_handler((*out)->target, class->handler, class->count, class->types, class->userData, NULL);
    return noErr;
}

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
    // A container's controls go with it.
    for (ControlRef each = controls, next; each; each = next) {
        next = each->next;
        if (each->parent == control) {
            carbon_DisposeControl(each);
            next = controls;   // the list changed: start over
        }
    }
    if (control->custom && control->definition)
        ((long (*)(int16_t, ControlRef, int16_t, long))control->definition)((int16_t)(control->procID & 15), control, dispCntl, 0);
    for (control_property *property = control->properties, *next; property; property = next) {
        next = property->next;
        free(property);
    }
    control->properties = NULL;
    if (control->pane) carbon_pane_release(control->pane);
    if (control->classID) SEND(control->classID, "release");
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
    control->refCon = refCon;
    control->menu = menu;
    if (kind == KIND_POPUP) {
        control->minimum = 1;
        control->maximum = menu ? (int32_t)carbon_CountMenuItems(menu) : 0;
        value = value > 0 && value <= control->maximum ? value : 1;
    } else {
        control->minimum = minimum;
        control->maximum = maximum;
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
    if (!(window = carbon_window_from(window)) || !bounds || !out) return paramErr;
    id field = SEND(SEND(CLASS(password ? "NSSecureTextField" : "NSTextField"), "alloc"), "init");
    SEND1(field, "setStringValue:", text ? text : carbon_string(""));
    *out = carbon_control_new(window, NULL, field, bounds, KIND_EDIT_TEXT);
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
    if (!(control = control_from(control))) return;
    uint8_t before = control->hilite;
    control->hilite = (uint8_t)state;
    bool inactive = control->hilite >= kControlDisabledPart, was = before >= kControlDisabledPart;
    if (inactive != was) set_enabled(control, !inactive);
    if (control->view && control->kind == KIND_BUTTON)
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("highlight:"), !inactive && control->hilite != 0);
}

uint16_t carbon_GetControlHilite(ControlRef control) CARBON_SYMBOL(GetControlHilite);
uint16_t carbon_GetControlHilite(ControlRef control) {
    if (!(control = control_from(control))) return 0;
    return control->hilite ? control->hilite : control->active ? 0 : kControlInactivePart;
}

Boolean carbon_IsControlHilited(ControlRef control) CARBON_SYMBOL(IsControlHilited);
Boolean carbon_IsControlHilited(ControlRef control) {
    return (control = control_from(control)) && control->hilite != 0 && control->hilite < kControlDisabledPart;
}

Boolean carbon_IsControlEnabled(ControlRef control) CARBON_SYMBOL(IsControlEnabled);
Boolean carbon_IsControlEnabled(ControlRef control) {
    return (control = control_from(control)) && control->active && control->hilite < kControlDisabledPart;
}

/// Active: enabled, and in containers that all are.
Boolean carbon_IsControlActive(ControlRef control) CARBON_SYMBOL(IsControlActive);
Boolean carbon_IsControlActive(ControlRef control) {
    if (!(control = control_from(control))) return 0;
    for (ControlRef each = control; each; each = each->parent)
        if (!carbon_IsControlEnabled(each)) return 0;
    return 1;
}

Boolean carbon_IsControlVisible(ControlRef control) CARBON_SYMBOL(IsControlVisible);
Boolean carbon_IsControlVisible(ControlRef control) {
    if (!(control = control_from(control))) return 0;
    for (ControlRef each = control; each; each = each->parent)
        if (!each->visible) return 0;
    return 1;
}

void carbon_GetControlTitle(ControlRef control, unsigned char *title) CARBON_SYMBOL(GetControlTitle);
void carbon_GetControlTitle(ControlRef control, unsigned char *title) {
    if (!title) return;
    title[0] = 0;
    if (!(control = control_from(control)) || !control->view || !control->parent) return;
    bool titled = control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO || control->kind == KIND_GROUP;
    if (!titled && control->kind != KIND_STATIC && control->kind != KIND_EDIT_TEXT) return;
    id text = SEND(control->view, titled ? "title" : "stringValue");
    const char *utf8 = text ? ((const char *(*)(id, SEL))objc_send)(text, SELECTOR("UTF8String")) : NULL;
    size_t length = utf8 ? strlen(utf8) : 0;
    if (length > 255) length = 255;
    title[0] = (unsigned char)length;
    if (length) memcpy(title + 1, utf8, length);
}

void carbon_SetControlTitle(ControlRef control, ConstStr255Param title) CARBON_SYMBOL(SetControlTitle);
void carbon_SetControlTitle(ControlRef control, ConstStr255Param title) {
    if (!(control = control_from(control)) || !title || !control->view || !control->parent) return;
    bool titled = control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO || control->kind == KIND_GROUP;
    if (titled) SEND1(control->view, "setTitle:", carbon_pascal_string(title));
    else if (control->kind == KIND_STATIC || control->kind == KIND_EDIT_TEXT) SEND1(control->view, "setStringValue:", carbon_pascal_string(title));
}

OSStatus carbon_CopyControlTitleAsCFString(ControlRef control, id *out) CARBON_SYMBOL(CopyControlTitleAsCFString);
OSStatus carbon_CopyControlTitleAsCFString(ControlRef control, id *out) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!out) return paramErr;
    unsigned char title[256];
    carbon_GetControlTitle(control, title);
    bool titled = control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO || control->kind == KIND_GROUP;
    bool text = control->kind == KIND_STATIC || control->kind == KIND_EDIT_TEXT;
    *out = control->view && control->parent && (titled || text) ? SEND(SEND(control->view, titled ? "title" : "stringValue"), "copy")
                                                                 : SEND(carbon_string(""), "copy");
    return noErr;
}

void carbon_MoveControl(ControlRef control, int16_t h, int16_t v) CARBON_SYMBOL(MoveControl);
void carbon_MoveControl(ControlRef control, int16_t h, int16_t v) {
    if (!(control = control_from(control))) return;
    Rect bounds = control->bounds;
    carbon_OffsetRect(&bounds, (int16_t)(h - bounds.left), (int16_t)(v - bounds.top));
    carbon_SetControlBounds(control, &bounds);
}

void carbon_SizeControl(ControlRef control, int16_t width, int16_t height) CARBON_SYMBOL(SizeControl);
void carbon_SizeControl(ControlRef control, int16_t width, int16_t height) {
    if (!(control = control_from(control))) return;
    Rect bounds = control->bounds;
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
    if (!(control = control_from(control))) return;
    control->viewSize = size < 0 ? 0 : size;
    write_value(control);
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
    control->maximum = (int32_t)carbon_CountMenuItems(menu);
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
    if (!record || !control->view || !control->parent) return noErr;
    bool text = control->kind == KIND_STATIC || control->kind == KIND_EDIT_TEXT || control->kind == KIND_BUTTON ||
                control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO;
    if (!text) return noErr;
    if (record->flags & 0x0002) {   // kControlUseSizeMask
        bool bold = (record->flags & 0x0004) && (record->style & 1);
        id font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"), SELECTOR(bold ? "boldSystemFontOfSize:" : "systemFontOfSize:"),
                                                        (CGFloat)(record->size > 0 ? record->size : 12));
        if (font) SEND1(control->view, "setFont:", font);
    } else if (record->flags & 0x0001) {   // kControlUseFontMask: the small fonts are negative
        CGFloat size = record->font == -2 || record->font == -3 ? 11 : record->font == -5 ? 9 : 13;   // small system, small bold, mini
        id font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"),
            SELECTOR(record->font == -3 || record->font == -4 ? "boldSystemFontOfSize:" : "systemFontOfSize:"), size);
        if (font) SEND1(control->view, "setFont:", font);
    }
    if (record->flags & 0x0040)   // kControlUseJustMask: teCenter 1, teFlushRight -1
        ((void (*)(id, SEL, unsigned long))objc_send)(control->view, SELECTOR("setAlignment:"),
                                                      record->just == 1 ? 2ul : record->just == -1 ? 1ul : 0ul);
    return noErr;
}

static OSType kind_code(ControlRef control) {
    switch (control->kind) {
    case KIND_BUTTON: return FOUR('p', 'u', 's', 'h');
    case KIND_POPUP: return FOUR('p', 'o', 'p', 'b');
    default: return control->kind;
    }
}

#pragma pack(push, 2)
typedef struct { OSType signature, kind; } ControlKind;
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
    uint32_t result = 1u << 4;   // kControlSupportsDataAccess
    if (control->kind == KIND_GROUP || control->kind == KIND_USER || !control->parent) result |= 1u << 1;   // embedding
    if (control->kind == KIND_EDIT_TEXT) result |= (1u << 2) | (1u << 0) | (1u << 6);   // focus, ghosting, idle
    if (control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO) result |= (1u << 17) | (1u << 18);
    if (control->kind == KIND_SCROLLBAR) result |= 1u << 5;   // kControlHasSpecialBackground's neighbor: live feedback
    if (control->pane) result |= carbon_pane_features(control->pane);
    *features = (result | control->addedFeatures) & ~control->removedFeatures;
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
    bool sized = control->view && control->parent &&
                 (control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO ||
                  control->kind == KIND_STATIC || control->kind == KIND_POPUP);
    if (!sized) return errMessageNotSupported;
    NSSize size = label_size(control->view);
    rect->right = (int16_t)(rect->left + (int)(size.width + 0.5));
    rect->bottom = (int16_t)(rect->top + (int)(size.height + 0.5));
    if (baseline) *baseline = (int16_t)-((int)(size.height + 0.5) / 4);
    return noErr;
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

static bool embeds(ControlRef control) { return !control->parent || control->kind == KIND_GROUP || control->kind == KIND_USER; }

OSStatus carbon_CreateRootControl(WindowRef window, ControlRef *out) CARBON_SYMBOL(CreateRootControl);
OSStatus carbon_CreateRootControl(WindowRef window, ControlRef *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    for (ControlRef control = controls; control; control = control->next)
        if (control->window == window && !control->parent) {
            if (out) *out = control;
            return errRootAlreadyExists;
        }
    ControlRef root = carbon_root_control(window);
    if (out) *out = root;
    return root ? noErr : memFullErr;
}

OSStatus carbon_GetRootControl(WindowRef window, ControlRef *out) CARBON_SYMBOL(GetRootControl);
OSStatus carbon_GetRootControl(WindowRef window, ControlRef *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!out) return paramErr;
    *out = carbon_root_control(window);
    return *out ? noErr : errNoRootControl;
}

OSStatus carbon_EmbedControl(ControlRef control, ControlRef container) CARBON_SYMBOL(EmbedControl);
OSStatus carbon_EmbedControl(ControlRef control, ControlRef container) {
    if (!(control = control_from(control)) || !(container = control_from(container))) return errUnknownControl;
    if (!control->parent) return errCantEmbedRoot;
    if (!embeds(container)) return errControlIsNotEmbedder;
    for (ControlRef up = container; up; up = up->parent)
        if (up == control) return errCantEmbedIntoSelf;
    control->parent = container;
    return noErr;
}

/// Embeds a control in the smallest container around it in its window.
OSStatus carbon_AutoEmbedControl(ControlRef control, WindowRef window) CARBON_SYMBOL(AutoEmbedControl);
OSStatus carbon_AutoEmbedControl(ControlRef control, WindowRef window) {
    if (!(control = control_from(control))) return errUnknownControl;
    if (!control->parent) return errCantEmbedRoot;
    if (!(window = carbon_window_from(window))) window = control->window;
    ControlRef best = carbon_root_control(window);
    long area = 0x7fffffff;
    for (ControlRef each = controls; each; each = each->next) {
        if (each == control || each->window != window || !each->parent || !embeds(each)) continue;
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
    *count = 0;
    for (ControlRef each = controls; each; each = each->next)
        if (each->parent == control) (*count)++;
    return noErr;
}

/// The controls in a container, from 1, in the order they were made (the
/// list is kept newest first).
OSStatus carbon_GetIndexedSubControl(ControlRef control, uint16_t index, ControlRef *out) CARBON_SYMBOL(GetIndexedSubControl);
OSStatus carbon_GetIndexedSubControl(ControlRef control, uint16_t index, ControlRef *out) {
    uint16_t count = 0;
    OSStatus status = carbon_CountSubControls(control, &count);
    if (status != noErr) return status;
    if (!out || index < 1 || index > count) return paramErr;
    uint16_t at = count;
    for (ControlRef each = controls; each; each = each->next)
        if (each->parent == control && at-- == index) {
            *out = each;
            return noErr;
        }
    return paramErr;
}

void carbon_KillControls(WindowRef window) CARBON_SYMBOL(KillControls);
void carbon_KillControls(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    for (ControlRef each = controls; each;) {
        if (each->window == window && each->parent) {
            carbon_DisposeControl(each);
            each = controls;
        } else each = each->next;
    }
}

WindowRef carbon_HIViewGetWindow(ControlRef view) CARBON_SYMBOL(HIViewGetWindow);
WindowRef carbon_HIViewGetWindow(ControlRef view) { return (view = control_from(view)) ? view->window : NULL; }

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
    } else if (control->view && control->parent) {
        ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("setNeedsDisplay:"), 1);
    }
}

void carbon_DrawControls(WindowRef window) CARBON_SYMBOL(DrawControls);
void carbon_DrawControls(WindowRef window) {
    if (!(window = carbon_window_from(window))) return;
    for (ControlRef each = controls; each; each = each->next)
        if (each->window == window && each->parent) draw(each, false);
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
    if (!(control = control_from(control)) || !control->parent) return 0;
    if (!carbon_IsControlVisible(control) || !carbon_IsControlActive(control)) return 0;
    if (control->custom)
        return (int16_t)((long (*)(int16_t, ControlRef, int16_t, long))control->definition)(
            (int16_t)(control->procID & 15), control, testCntl, (long)((uint32_t)(uint16_t)point.v << 16 | (uint16_t)point.h));
    if (!in_rect(point, &control->bounds)) return 0;
    switch (control->kind) {
    case KIND_BUTTON: return kControlButtonPart;
    case KIND_CHECKBOX: case KIND_RADIO: return kControlCheckBoxPart;
    case KIND_POPUP: return kControlMenuPart;
    case KIND_EDIT_TEXT: return kControlEditTextPart;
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

/// The control a point in a window is in, and the part of it; the newest
/// control is in front. A point in none gives no control and no part.
int16_t carbon_FindControl(Point point, WindowRef window, ControlRef *out) CARBON_SYMBOL(FindControl);
int16_t carbon_FindControl(Point point, WindowRef window, ControlRef *out) {
    if (out) *out = NULL;
    if (!(window = carbon_window_from(window)) || !window->visible) return 0;
    for (ControlRef each = controls; each; each = each->next) {
        if (each->window != window || !each->parent) continue;
        int16_t part = carbon_TestControl(each, point);
        if (part) {
            if (out) *out = each;
            return part;
        }
    }
    return 0;
}

/// The same, but a control that can't be clicked is still found, with
/// kControlDisabledPart for its part.
ControlRef carbon_FindControlUnderMouse(Point point, WindowRef window, int16_t *part) CARBON_SYMBOL(FindControlUnderMouse);
ControlRef carbon_FindControlUnderMouse(Point point, WindowRef window, int16_t *part) {
    if (part) *part = 0;
    if (!(window = carbon_window_from(window))) return NULL;
    for (ControlRef each = controls; each; each = each->next) {
        if (each->window != window || !each->parent || !carbon_IsControlVisible(each)) continue;
        int16_t found = carbon_TestControl(each, point);
        if (!found && in_rect(point, &each->bounds) && !carbon_IsControlActive(each)) found = kControlDisabledPart;
        if (found) {
            if (part) *part = found;
            return each;
        }
    }
    return NULL;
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
    if (control->kind == KIND_EDIT_TEXT) {
        // A click in a field makes it the one typed into.
        SEND1(window->nswindow, "makeFirstResponder:", control->view);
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
    bool button = control->view && (control->kind == KIND_BUTTON || control->kind == KIND_CHECKBOX || control->kind == KIND_RADIO);
    bool inside = true;
    control->hilite = (uint8_t)part;
    if (button) ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("highlight:"), 1);
    while (carbon_track_mouse(&global)) {
        mouse = local_mouse(window, global);
        bool now = carbon_TestControl(control, mouse) == part;
        if (now != inside) {
            inside = now;
            control->hilite = inside ? (uint8_t)part : 0;
            if (button) ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("highlight:"), inside ? 1 : 0);
        }
        if (inside) act(control, part, action);
    }
    mouse = local_mouse(window, global);
    inside = carbon_TestControl(control, mouse) == part;
    control->hilite = 0;
    if (button) ((void (*)(id, SEL, signed char))objc_send)(control->view, SELECTOR("highlight:"), 0);
    return inside ? part : 0;
}

int16_t carbon_HandleControlClick(ControlRef control, Point where, uint16_t modifiers, void *action) CARBON_SYMBOL(HandleControlClick);
int16_t carbon_HandleControlClick(ControlRef control, Point where, uint16_t modifiers, void *action) {
    (void)modifiers;
    return carbon_TrackControl(control, where, action);
}

/// Moves a control with the mouse, inside the limits, as the user drags it.
void carbon_DragControl(ControlRef control, Point start, const Rect *limit, const Rect *slop, int16_t axis) CARBON_SYMBOL(DragControl);
void carbon_DragControl(ControlRef control, Point start, const Rect *limit, const Rect *slop, int16_t axis) {
    if (!(control = control_from(control)) || !control->parent) return;
    Rect origin = control->bounds;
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
    ControlRef focus;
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
    return control->parent && control->kind == KIND_EDIT_TEXT && carbon_IsControlVisible(control) && carbon_IsControlActive(control);
}

OSStatus carbon_GetKeyboardFocus(WindowRef window, ControlRef *out) CARBON_SYMBOL(GetKeyboardFocus);
OSStatus carbon_GetKeyboardFocus(WindowRef window, ControlRef *out) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!out) return paramErr;
    window_state *state = state_for(window);
    *out = state ? control_from(state->focus) : NULL;
    // The user may have clicked in another field since: AppKit knows.
    id responder = SEND(window->nswindow, "firstResponder");
    for (ControlRef each = controls; each && responder; each = each->next)
        if (each->window == window && each->kind == KIND_EDIT_TEXT && each->view &&
            (each->view == responder || SEND(each->view, "currentEditor") == responder)) {
            *out = each;
            if (state) state->focus = each;
        }
    return noErr;
}

OSStatus carbon_ClearKeyboardFocus(WindowRef window) CARBON_SYMBOL(ClearKeyboardFocus);
OSStatus carbon_ClearKeyboardFocus(WindowRef window) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    window_state *state = state_for(window);
    if (state) state->focus = NULL;
    SEND1(window->nswindow, "makeFirstResponder:", NULL);
    return noErr;
}

OSStatus carbon_SetKeyboardFocus(WindowRef window, ControlRef control, int16_t part) CARBON_SYMBOL(SetKeyboardFocus);
OSStatus carbon_SetKeyboardFocus(WindowRef window, ControlRef control, int16_t part) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    if (!(control = control_from(control)) || part == 0) return carbon_ClearKeyboardFocus(window);   // kControlFocusNoPart
    if (control->window != window) return errUnknownControl;
    if (control->kind != KIND_EDIT_TEXT) return errControlDoesntSupportFocus;
    if (!focusable(control)) return errCouldntSetFocus;
    window_state *state = state_for(window);
    if (state) state->focus = control;
    SEND1(window->nswindow, "makeFirstResponder:", control->view);
    return noErr;
}

/// The next or the previous control that takes the keyboard, around from
/// the one that has it, in the order they were made.
static OSStatus move_focus(WindowRef window, bool forward) {
    if (!(window = carbon_window_from(window))) return errInvalidWindowRef;
    ControlRef order[256], current = NULL;
    int count = 0;
    for (ControlRef each = controls; each && count < 256; each = each->next)
        if (each->window == window && focusable(each)) order[count++] = each;
    if (!count) return errCouldntSetFocus;
    carbon_GetKeyboardFocus(window, &current);
    int at = -1;
    for (int index = 0; index < count; index++)
        if (order[index] == current) at = index;
    // The list is newest first, so the next one made is the one before.
    int next = at < 0 ? (forward ? count - 1 : 0) : (at + (forward ? count - 1 : 1)) % count;
    return carbon_SetKeyboardFocus(window, order[next], kControlEditTextPart);
}

OSStatus carbon_AdvanceKeyboardFocus(WindowRef window) CARBON_SYMBOL(AdvanceKeyboardFocus);
OSStatus carbon_AdvanceKeyboardFocus(WindowRef window) { return move_focus(window, true); }

OSStatus carbon_ReverseKeyboardFocus(WindowRef window) CARBON_SYMBOL(ReverseKeyboardFocus);
OSStatus carbon_ReverseKeyboardFocus(WindowRef window) { return move_focus(window, false); }

/// A key for a control: a field's own filter may refuse it, and what it
/// lets by is typed into the field, which is then the part that was hit.
int16_t carbon_HandleControlKey(ControlRef control, int16_t keyCode, int16_t charCode, uint16_t modifiers) CARBON_SYMBOL(HandleControlKey);
int16_t carbon_HandleControlKey(ControlRef control, int16_t keyCode, int16_t charCode, uint16_t modifiers) {
    if (!(control = control_from(control)) || control->kind != KIND_EDIT_TEXT || !focusable(control)) return 0;
    if (control->keyFilter &&
        ((int16_t (*)(ControlRef, int16_t *, int16_t *, uint16_t *))control->keyFilter)(control, &keyCode, &charCode, &modifiers) == 1)
        return 0;   // kControlKeyFilterBlockKey
    id editor = SEND(control->view, "currentEditor");
    if (!editor) {
        SEND1(control->window->nswindow, "makeFirstResponder:", control->view);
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
    return carbon_SetControlID(view, &identifier);
}

OSStatus carbon_HIViewSetEnabled(ControlRef, Boolean) CARBON_SYMBOL(HIViewSetEnabled);
OSStatus carbon_HIViewSetEnabled(ControlRef view, Boolean enabled) {
    return enabled ? carbon_EnableControl(view) : carbon_DisableControl(view);
}

OSStatus carbon_HIViewChangeFeatures(ControlRef, uint64_t, uint64_t) CARBON_SYMBOL(HIViewChangeFeatures);
OSStatus carbon_HIViewChangeFeatures(ControlRef view, uint64_t set, uint64_t clear) {
    if (!(view = control_from(view))) return paramErr;
    view->addedFeatures = (view->addedFeatures | set) & ~clear;
    view->removedFeatures = (view->removedFeatures & ~set) | clear;
    return noErr;
}

OSStatus carbon_CreateScrollBarControl(WindowRef, const Rect *, int32_t, int32_t, int32_t, int32_t,
                                        Boolean, void *, ControlRef *) CARBON_SYMBOL(CreateScrollBarControl);
OSStatus carbon_CreateScrollBarControl(WindowRef window, const Rect *bounds, int32_t value, int32_t minimum,
                                        int32_t maximum, int32_t size, Boolean live, void *action, ControlRef *out) {
    if (!out || !bounds || (window && !carbon_window_from(window))) return paramErr;
    const unsigned char empty[] = {0};
    ControlRef control = window ? carbon_NewControl(window, bounds, empty, true, 0, 0, 0, live ? 386 : 384, 0)
                                : loose_view(KIND_SCROLLBAR, "NSScroller");
    if (control) control->bounds = *bounds;
    *out = control;
    if (!control) return memFullErr;
    control->minimum = minimum;
    control->maximum = maximum;
    control->viewSize = size;
    control->action = action;
    set_value(control, value);
    return noErr;
}

// Attached controls also belong to the view hierarchy. A CFRelease of
// the caller's reference must leave the window's ownership intact.
OSStatus carbon_retain_control(ControlRef control) {
    if (!(control = control_from(control))) return paramErr;
    control->retains++;
    return noErr;
}

OSStatus carbon_release_control(ControlRef control) {
    if (!(control = control_from(control))) return paramErr;
    if (control->retains) control->retains--;
    if (!control->retains && !control->parent && !control->window) carbon_DisposeControl(control);
    return noErr;
}

OSStatus carbon_HIViewSetNeedsDisplayInRegion(ControlRef, RgnHandle, Boolean) CARBON_SYMBOL(HIViewSetNeedsDisplayInRegion);
OSStatus carbon_HIViewSetNeedsDisplayInRegion(ControlRef control, RgnHandle region, Boolean needs) {
    if (!region) return carbon_HIViewSetNeedsDisplay(control, needs);
    if (!(control = control_from(control)) || !*region) return paramErr;
    if (!control->damage && control->needsDisplay == !!needs) return noErr;
    Rect bounds = {0, 0, control->bounds.bottom - control->bounds.top, control->bounds.right - control->bounds.left};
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

OSStatus carbon_HIViewSetZOrder(ControlRef, uint32_t, ControlRef) CARBON_SYMBOL(HIViewSetZOrder);
OSStatus carbon_HIViewSetZOrder(ControlRef view, uint32_t order, ControlRef other) {
    if (!(view = control_from(view)) || order < 1 || order > 2) return paramErr;
    if (other && (!control_from(other) || other->parent != view->parent || other == view)) return paramErr;
    if (view->window && view->parent && view->view) {
        ((void (*)(id, SEL, id, long, id))objc_send)(view->window->view,
            SELECTOR("addSubview:positioned:relativeTo:"), view->view, order == 1 ? 1 : -1, other ? other->view : NULL);
    }
    return noErr;
}

OSStatus carbon_HIViewSetMinimum(ControlRef, int32_t) CARBON_SYMBOL(HIViewSetMinimum);
OSStatus carbon_HIViewSetMinimum(ControlRef view, int32_t value) {
    if (!control_from(view)) return paramErr;
    carbon_SetControl32BitMinimum(view, value);
    return noErr;
}

int32_t carbon_HIViewGetMinimum(ControlRef) CARBON_SYMBOL(HIViewGetMinimum);
int32_t carbon_HIViewGetMinimum(ControlRef view) { return carbon_GetControl32BitMinimum(view); }

OSStatus carbon_HIViewSetMaximum(ControlRef, int32_t) CARBON_SYMBOL(HIViewSetMaximum);
OSStatus carbon_HIViewSetMaximum(ControlRef view, int32_t value) {
    if (!control_from(view)) return paramErr;
    carbon_SetControl32BitMaximum(view, value);
    return noErr;
}

int32_t carbon_HIViewGetMaximum(ControlRef) CARBON_SYMBOL(HIViewGetMaximum);
int32_t carbon_HIViewGetMaximum(ControlRef view) { return carbon_GetControl32BitMaximum(view); }

OSStatus carbon_HIViewSetValue(ControlRef, int32_t) CARBON_SYMBOL(HIViewSetValue);
OSStatus carbon_HIViewSetValue(ControlRef view, int32_t value) {
    if (!control_from(view)) return paramErr;
    carbon_SetControl32BitValue(view, value);
    return noErr;
}

int32_t carbon_HIViewGetValue(ControlRef) CARBON_SYMBOL(HIViewGetValue);
int32_t carbon_HIViewGetValue(ControlRef view) { return carbon_GetControl32BitValue(view); }

OSStatus carbon_HIViewSetViewSize(ControlRef, int32_t) CARBON_SYMBOL(HIViewSetViewSize);
OSStatus carbon_HIViewSetViewSize(ControlRef view, int32_t value) {
    if (!control_from(view)) return paramErr;
    carbon_SetControlViewSize(view, value);
    return noErr;
}

int32_t carbon_HIViewGetViewSize(ControlRef) CARBON_SYMBOL(HIViewGetViewSize);
int32_t carbon_HIViewGetViewSize(ControlRef view) { return carbon_GetControlViewSize(view); }

Boolean carbon_HIViewIsActive(ControlRef) CARBON_SYMBOL(HIViewIsActive);
Boolean carbon_HIViewIsActive(ControlRef view) { return carbon_IsControlActive(view); }

OSStatus carbon_HIViewSetActivated(ControlRef, Boolean) CARBON_SYMBOL(HIViewSetActivated);
OSStatus carbon_HIViewSetActivated(ControlRef view, Boolean active) {
    return active ? carbon_ActivateControl(view) : carbon_DeactivateControl(view);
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
    control->bounds = *bounds;
    control->minimum = minimum;
    control->maximum = maximum;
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
