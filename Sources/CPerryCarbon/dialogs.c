// The original Dialog Manager: dialogs made from 'DLOG' and 'DITL'
// resources, run by ModalDialog, and alerts from 'ALRT' resources. A
// dialog is a window of Carbon's with a control of AppKit's for each item:
// push buttons, static text and edit text (the other kinds, check boxes,
// icons, pictures and user items, take their place and draw nothing). A
// DialogRef is the dialog's WindowRef.
//
// ModalDialog runs the application modally until a button is pressed and
// gives its item; a dialog's filter procedure is not called. Return presses
// the default item's button.

#include "PerryCarbon.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

// A dialog's buttons send 'DLG' and their item's number.
#define DIALOG_COMMAND 0x444c4700u

enum { ITEM_USER = 0, ITEM_CONTROL = 4, ITEM_BUTTON = 4, ITEM_CHECKBOX = 5, ITEM_RADIO = 6, ITEM_RESOURCE_CONTROL = 7,
       ITEM_STATIC_TEXT = 8, ITEM_EDIT_TEXT = 16, ITEM_ICON = 32, ITEM_PICTURE = 64, ITEM_DISABLED = 128 };

#define DIALOG_ITEM_MAGIC 0x4449544du   // 'DITM'

typedef struct {
    uint32_t magic;
    int16_t type;
    Rect bounds;
    id view;
    ControlRef control;
    void *proc;        // a user item's procedure
    Handle handle;     // an icon's or a picture's resource, or what the program set
    bool hidden;
} dialog_item;

#define ITEM_CAPACITY 256   // items are handed out by address: they never move

typedef struct carbon_dialog {
    WindowRef window;
    dialog_item *items;
    int count;
    int16_t default_item;
    int16_t hit;
    bool running;
    struct carbon_dialog *next;
    int16_t cancel_item, timeout_item;
    uint32_t timeout_seconds;
    double timeout_start;
    uint16_t event_mask;
    bool tracks_cursor, sheet;
    void *timer, *notify;
    uint32_t sheet_commands[3];
} carbon_dialog;

static carbon_dialog *dialogs;

static carbon_dialog *dialog_from(void *pointer) {
    for (carbon_dialog *dialog = dialogs; dialog; dialog = dialog->next)
        if (dialog->window == pointer) return dialog;
    return NULL;
}

static dialog_item *item_from(void *pointer) {
    dialog_item *item = pointer;
    return item && item->magic == DIALOG_ITEM_MAGIC ? item : NULL;
}

Handle carbon_GetResource(OSType type, int16_t identifier) CARBON_SYMBOL(GetResource);
void carbon_DisposeWindow(WindowRef window) CARBON_SYMBOL(DisposeWindow);
OSStatus carbon_RunAppModalLoopForWindow(WindowRef window) CARBON_SYMBOL(RunAppModalLoopForWindow);
OSStatus carbon_QuitAppModalLoopForWindow(WindowRef window) CARBON_SYMBOL(QuitAppModalLoopForWindow);
void carbon_SelectWindow(WindowRef window) CARBON_SYMBOL(SelectWindow);

static long resource_size(Handle resource) {
    static long (*size)(Handle);
    if (!size) size = (long (*)(Handle))carbon_function(CORESERVICES, "_GetHandleSize");
    return resource && size ? size(resource) : 0;
}

static int16_t word(const uint8_t *bytes) { return (int16_t)(bytes[0] << 8 | bytes[1]); }

// MARK: - ParamText

static char parameters[4][256];

/// The text that stands for ^0 to ^3 in dialogs' and alerts' static text.
void carbon_ParamText(ConstStr255Param first, ConstStr255Param second, ConstStr255Param third, ConstStr255Param fourth)
    CARBON_SYMBOL(ParamText);
void carbon_ParamText(ConstStr255Param first, ConstStr255Param second, ConstStr255Param third, ConstStr255Param fourth) {
    ConstStr255Param given[4] = {first, second, third, fourth};
    for (int index = 0; index < 4; index++) {
        const char *text = given[index] ? ((const char *(*)(id, SEL))objc_send)(carbon_pascal_string(given[index]), SELECTOR("UTF8String")) : "";
        snprintf(parameters[index], sizeof parameters[index], "%s", text ? text : "");
    }
}

/// An item's text, from its Mac Roman bytes: an NSString, with returns as
/// new lines and ^0 to ^3 replaced.
static id item_text(const uint8_t *bytes, size_t length) {
    unsigned char pascal[256];
    if (length > 255) length = 255;
    pascal[0] = (unsigned char)length;
    memcpy(pascal + 1, bytes, length);
    const char *utf8 = ((const char *(*)(id, SEL))objc_send)(carbon_pascal_string(pascal), SELECTOR("UTF8String"));
    char text[2048];
    size_t written = 0;
    for (const char *character = utf8 ? utf8 : ""; *character && written + 1 < sizeof text; character++) {
        if (character[0] == '^' && character[1] >= '0' && character[1] <= '3') {
            written += (size_t)snprintf(text + written, sizeof text - written, "%s", parameters[character[1] - '0']);
            if (written >= sizeof text) written = sizeof text - 1;
            character++;
        } else {
            text[written++] = *character == '\r' ? '\n' : *character;
        }
    }
    text[written] = '\0';
    return carbon_string(text);
}

// MARK: - Item lists

typedef struct {
    int16_t type;
    Rect bounds;
    const uint8_t *data;
    size_t length;
} parsed_item;

/// A 'DITL': the count less one, then for each item four bytes kept for a
/// handle, its rectangle, its type and its data, a length byte before it
/// and padded to an even length.
static int parse_items(Handle list, parsed_item *out, int capacity) {
    long size = resource_size(list);
    if (!list || !*list || size < 2) return 0;
    const uint8_t *bytes = (const uint8_t *)*list, *end = bytes + size;
    int count = word(bytes) + 1, parsed = 0;
    const uint8_t *next = bytes + 2;
    while (parsed < count && parsed < capacity && next + 14 <= end) {
        parsed_item *item = &out[parsed];
        item->bounds = (Rect){word(next + 4), word(next + 6), word(next + 8), word(next + 10)};
        item->type = next[12];
        item->length = next[13];
        item->data = next + 14;
        if (item->data + item->length > end) break;
        next = item->data + item->length + (item->length & 1);
        parsed++;
    }
    return parsed;
}

// MARK: - Dialogs

ControlRef carbon_GetNewControl(int16_t identifier, WindowRef window) CARBON_SYMBOL(GetNewControl);
ControlRef carbon_NewControl(WindowRef window, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t value,
                             int16_t minimum, int16_t maximum, int16_t procID, long refCon) CARBON_SYMBOL(NewControl);
OSStatus carbon_SetControlCommandID(ControlRef control, uint32_t command) CARBON_SYMBOL(SetControlCommandID);
void carbon_SetControlBounds(ControlRef control, const Rect *bounds) CARBON_SYMBOL(SetControlBounds);
void carbon_DisposeControl(ControlRef control) CARBON_SYMBOL(DisposeControl);

/// Makes a dialog's item at an index from its type, rectangle and data: a
/// button, checkbox or radio button whose click ends ModalDialog with the
/// item's number, text, a control from a 'CNTL', or an icon, a picture or
/// a user item, which are drawn when the dialog is.
static void make_item(carbon_dialog *dialog, int index, int16_t type, const Rect *bounds, const uint8_t *data, size_t length) {
    WindowRef window = dialog->window;
    dialog_item *item = &dialog->items[index];
    memset(item, 0, sizeof *item);
    item->magic = DIALOG_ITEM_MAGIC;
    item->type = type;
    item->bounds = *bounds;
    id text = item_text(data, length);
    uint32_t command = DIALOG_COMMAND | (uint32_t)(index + 1);
    switch (type & 0x7f) {
    case ITEM_BUTTON:
        item->view = carbon_button_view(text, command, window, index == 0 ? 1 : 0);
        item->control = carbon_control_new(window, NULL, item->view, &item->bounds, FOUR('b', 'u', 't', 'n'));
        break;
    case ITEM_CHECKBOX: case ITEM_RADIO: {
        unsigned char title[256];
        title[0] = (unsigned char)(length > 255 ? 255 : length);
        memcpy(title + 1, data, title[0]);
        item->control = carbon_NewControl(window, &item->bounds, title, 1, 0, 0, 1, (type & 0x7f) == ITEM_CHECKBOX ? 1 : 2, 0);
        item->view = carbon_control_view(item->control);
        if (item->control) carbon_SetControlCommandID(item->control, command);
        break;
    }
    case ITEM_RESOURCE_CONTROL:
        if (length >= 2) item->control = carbon_GetNewControl(word(data), window);
        if (item->control) {
            carbon_SetControlBounds(item->control, &item->bounds);
            carbon_SetControlCommandID(item->control, command);
            item->view = carbon_control_view(item->control);
        }
        break;
    case ITEM_STATIC_TEXT: {
        // Static text fills its rectangle's lines, in the small font a
        // dialog's twelve-point text is nearest to here.
        item->view = SEND(SEND1(CLASS("NSTextField"), "wrappingLabelWithString:", text), "retain");
        id font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"), SELECTOR("systemFontOfSize:"), 11);
        if (font) SEND1(item->view, "setFont:", font);
        item->control = carbon_control_new(window, NULL, item->view, &item->bounds, FOUR('s', 't', 'x', 't'));
        break;
    }
    case ITEM_EDIT_TEXT: {
        // The item's rectangle is its text's: the field's frame is
        // three pixels outside it.
        Rect frame = {(int16_t)(item->bounds.top - 3), (int16_t)(item->bounds.left - 3), (int16_t)(item->bounds.bottom + 3),
                      (int16_t)(item->bounds.right + 3)};
        item->view = SEND(SEND(CLASS("NSTextField"), "alloc"), "init");
        SEND1(item->view, "setStringValue:", text);
        item->control = carbon_control_new(window, NULL, item->view, &frame, FOUR('e', 't', 'x', 't'));
        break;
    }
    case ITEM_ICON:
        if (length >= 2) {
            item->handle = carbon_GetResource(FOUR('c', 'i', 'c', 'n'), word(data));
            if (!item->handle) item->handle = carbon_GetResource(FOUR('I', 'C', 'O', 'N'), word(data));
        }
        break;
    case ITEM_PICTURE:
        if (length >= 2) item->handle = carbon_GetResource(FOUR('P', 'I', 'C', 'T'), word(data));
        break;
    default:
        break;
    }
}

/// DialogRef GetNewDialog(SInt16 dialogID, void *storage, WindowRef
/// behind): the dialog of that 'DLOG' and its 'DITL', NULL if there is none.
WindowRef carbon_GetNewDialog(int16_t identifier, void *storage, WindowRef behind) CARBON_SYMBOL(GetNewDialog);
WindowRef carbon_GetNewDialog(int16_t identifier, void *storage, WindowRef behind) {
    (void)storage; (void)behind;
    Handle resource = carbon_GetResource(FOUR('D', 'L', 'O', 'G'), identifier);
    if (!resource || !*resource || resource_size(resource) < 21) {
        CARBON_TRACE("dialog %d: no DLOG", identifier);
        return NULL;
    }
    // bounds, procID, visible, goAway, refCon, the item list's ID, the title.
    const uint8_t *bytes = (const uint8_t *)*resource;
    Rect bounds = {word(bytes), word(bytes + 2), word(bytes + 4), word(bytes + 6)};
    bool visible = bytes[10] != 0;
    int16_t list = word(bytes + 18);
    parsed_item parsed[64];
    int count = parse_items(carbon_GetResource(FOUR('D', 'I', 'T', 'L'), list), parsed, 64);
    carbon_application();
    WindowRef window = NULL;
    // kMovableModalWindowClass (4), at the middle of the screen: the
    // resource's place is on the screen it was laid out for.
    if (carbon_CreateNewWindow(4, 0, &bounds, &window) != noErr || !window) return NULL;
    carbon_SetWindowTitleWithCFString(window, carbon_pascal_string(bytes + 20));
    carbon_RepositionWindow(window, NULL, 1);
    carbon_dialog *dialog = calloc(1, sizeof *dialog);
    dialog_item *items = calloc(ITEM_CAPACITY, sizeof *items);
    if (!dialog || !items) {
        free(dialog); free(items);
        carbon_DisposeWindow(window);
        return NULL;
    }
    dialog->window = window;
    dialog->items = items;
    dialog->count = count;
    dialog->default_item = 1;
    dialog->event_mask = 0x016A;   // mouse down, key down, auto key, update, activate
    dialog->next = dialogs;
    dialogs = dialog;
    id first_field = NULL;
    for (int index = 0; index < count; index++) {
        make_item(dialog, index, parsed[index].type, &parsed[index].bounds, parsed[index].data, parsed[index].length);
        if ((items[index].type & 0x7f) == ITEM_EDIT_TEXT && !first_field) first_field = items[index].view;
    }
    if (first_field) SEND1(window->nswindow, "makeFirstResponder:", first_field);
    CARBON_TRACE("dialog %d: %d items, %d×%d", identifier, count, bounds.right - bounds.left, bounds.bottom - bounds.top);
    if (visible) carbon_ShowWindow(window);
    return window;
}

void carbon_DisposeDialog(WindowRef dialog) CARBON_SYMBOL(DisposeDialog);
void carbon_DisposeDialog(WindowRef dialog) {
    for (carbon_dialog **link = &dialogs; *link; link = &(*link)->next) {
        if ((*link)->window != dialog) continue;
        carbon_dialog *found = *link;
        *link = found->next;
        for (int index = 0; index < found->count; index++) found->items[index].magic = 0;
        free(found->items);
        free(found);
        break;
    }
    carbon_DisposeWindow(dialog);
}

void carbon_SetPortDialogPort(WindowRef dialog) CARBON_SYMBOL(SetPortDialogPort);
void carbon_SetPortDialogPort(WindowRef dialog) {
    if ((dialog = carbon_window_from(dialog)) && dialog->port) carbon_SetPort((CGrafPtr)dialog->port);
}

/// The item Return presses.
OSErr carbon_SetDialogDefaultItem(WindowRef dialog, int16_t number) CARBON_SYMBOL(SetDialogDefaultItem);
OSErr carbon_SetDialogDefaultItem(WindowRef dialog, int16_t number) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return paramErr;
    for (int index = 0; index < found->count; index++) {
        dialog_item *item = &found->items[index];
        if ((item->type & 0x7f) != ITEM_BUTTON || !item->view) continue;
        SEND1(item->view, "setKeyEquivalent:", carbon_string(index + 1 == number ? "\r" : ""));
    }
    found->default_item = number;
    return noErr;
}

OSErr carbon_SetDialogCancelItem(WindowRef dialog, int16_t number) CARBON_SYMBOL(SetDialogCancelItem);
OSErr carbon_SetDialogCancelItem(WindowRef dialog, int16_t number) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || number > found->count) return paramErr;
    dialog_item *item = &found->items[number - 1];
    if ((item->type & 0x7f) == ITEM_BUTTON && item->view) SEND1(item->view, "setKeyEquivalent:", carbon_string("\x1b"));
    found->cancel_item = number;
    return noErr;
}

/// void GetDialogItem(DialogRef, DialogItemIndex, DialogItemType *, Handle
/// *item, Rect *box): the item's handle is what GetDialogItemText and
/// SetDialogItemText take.
void carbon_GetDialogItem(WindowRef dialog, int16_t number, int16_t *type, Handle *item, Rect *box) CARBON_SYMBOL(GetDialogItem);
void carbon_GetDialogItem(WindowRef dialog, int16_t number, int16_t *type, Handle *item, Rect *box) {
    carbon_dialog *found = dialog_from(dialog);
    if (type) *type = 0;
    if (item) *item = NULL;
    if (box) *box = (Rect){0, 0, 0, 0};
    if (!found || number < 1 || number > found->count) return;
    dialog_item *entry = &found->items[number - 1];
    if (type) *type = entry->type;
    // Control items expose the same ControlRef as GetDialogItemAsControl.
    // Text items still need a handle for GetDialogItemText.
    if (item) {
        int kind = entry->type & 0x7f;
        if (kind == ITEM_USER) *item = entry->proc;
        else if (kind == ITEM_ICON || kind == ITEM_PICTURE) *item = entry->handle;
        else if (kind & ITEM_CONTROL) *item = (Handle)entry->control;
        else *item = (Handle)entry;
    }
    if (box) *box = entry->bounds;
}

OSErr carbon_GetDialogItemAsControl(WindowRef dialog, int16_t number, ControlRef *control) CARBON_SYMBOL(GetDialogItemAsControl);
OSErr carbon_GetDialogItemAsControl(WindowRef dialog, int16_t number, ControlRef *control) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || number > found->count || !control) return paramErr;
    *control = found->items[number - 1].control;
    return *control ? noErr : paramErr;
}

int16_t carbon_CountDITL(WindowRef dialog) CARBON_SYMBOL(CountDITL);
int16_t carbon_CountDITL(WindowRef dialog) {
    carbon_dialog *found = dialog_from(dialog);
    return found ? (int16_t)found->count : 0;
}

/// An item's text, as a Pascal string of Mac Roman: characters outside
/// ASCII are question marks.
void carbon_GetDialogItemText(Handle item, Str255 text) CARBON_SYMBOL(GetDialogItemText);
void carbon_GetDialogItemText(Handle item, Str255 text) {
    if (!text) return;
    text[0] = 0;
    dialog_item *entry = item_from(item);
    if (!entry || !entry->view) return;
    const char *utf8 = ((const char *(*)(id, SEL))objc_send)(SEND(entry->view, "stringValue"), SELECTOR("UTF8String"));
    size_t length = 0;
    for (const unsigned char *character = (const unsigned char *)(utf8 ? utf8 : ""); *character && length < 255; character++) {
        if (*character < 0x80) text[++length] = *character == '\n' ? '\r' : *character;
        else if ((*character & 0xc0) != 0x80) text[++length] = '?';
    }
    text[0] = (unsigned char)length;
}

void carbon_SetDialogItemText(Handle item, ConstStr255Param text) CARBON_SYMBOL(SetDialogItemText);
void carbon_SetDialogItemText(Handle item, ConstStr255Param text) {
    dialog_item *entry = item_from(item);
    if (!entry || !entry->view || !text) return;
    SEND1(entry->view, "setStringValue:", item_text(text + 1, text[0]));
}

/// Selects an edit text item's text: the item is given the keyboard.
void carbon_SelectDialogItemText(WindowRef dialog, int16_t number, int16_t start, int16_t end) CARBON_SYMBOL(SelectDialogItemText);
void carbon_SelectDialogItemText(WindowRef dialog, int16_t number, int16_t start, int16_t end) {
    (void)start; (void)end;
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || number > found->count) return;
    dialog_item *item = &found->items[number - 1];
    if ((item->type & 0x7f) == ITEM_EDIT_TEXT && item->view) SEND1(found->window->nswindow, "makeFirstResponder:", item->view);
}

/// The dialog's TextEdit record: one that holds nothing, as its fields are
/// AppKit's.
Handle carbon_GetDialogTextEditHandle(WindowRef dialog) CARBON_SYMBOL(GetDialogTextEditHandle);
Handle carbon_GetDialogTextEditHandle(WindowRef dialog) {
    (void)dialog;
    static char record[256];
    static char *pointer = record;
    return &pointer;
}

// A standard sheet's buttons send 'SHT' and which button: 1, 2 or 3.
#define SHEET_COMMAND 0x53485400u
static bool sheet_command(uint32_t command);

/// A dialog's button was pressed: ModalDialog's loop ends with its item.
bool carbon_dialog_command(uint32_t command) {
    if ((command & 0xffffff00u) == SHEET_COMMAND) return sheet_command(command);
    if ((command & 0xffffff00u) != DIALOG_COMMAND) return false;
    for (carbon_dialog *dialog = dialogs; dialog; dialog = dialog->next) {
        if (!dialog->running) continue;
        dialog->hit = (int16_t)(command & 0xff);
        // A checkbox or radio button is the program's to change: what
        // AppKit did to it at the click is undone.
        if (dialog->hit >= 1 && dialog->hit <= dialog->count) {
            dialog_item *item = &dialog->items[dialog->hit - 1];
            int kind = item->type & 0x7f;
            if (kind == ITEM_CHECKBOX || kind == ITEM_RADIO || kind == ITEM_RESOURCE_CONTROL) carbon_control_revert(item->control);
        }
        carbon_QuitAppModalLoopForWindow(dialog->window);
        break;
    }
    return true;
}

static void draw_items(carbon_dialog *dialog);
static void timeout_start(carbon_dialog *dialog);
uint32_t carbon_TickCount(void) CARBON_SYMBOL(TickCount);
Boolean carbon_InvokeModalFilterUPP(WindowRef, EventRecord *, int16_t *, void *) CARBON_SYMBOL(InvokeModalFilterUPP);
static void timeout_stop(carbon_dialog *dialog);

/// void ModalDialog(ModalFilterUPP, DialogItemIndex *itemHit): runs the
/// front dialog until one of its buttons is pressed.
void carbon_ModalDialog(void *filter, int16_t *hit) CARBON_SYMBOL(ModalDialog);
void carbon_ModalDialog(void *filter, int16_t *hit) {
    // The newest dialog is the front one.
    carbon_dialog *dialog = dialogs;
    if (hit) *hit = 0;
    if (!dialog) return;
    if (!dialog->window->visible) carbon_ShowWindow(dialog->window);
    carbon_SelectWindow(dialog->window);
    dialog->hit = 0;
    // Let the filter draw the initial update or handle it itself.
    if (filter && (dialog->event_mask & (1u << 6))) {
        EventRecord update = {.what = 6, .message = (uint32_t)(uintptr_t)dialog->window, .when = carbon_TickCount()};
        int16_t item = 0;
        if (carbon_InvokeModalFilterUPP(dialog->window, &update, &item, filter)) {
            if (hit) *hit = item;
            return;
        }
        if (dialogs != dialog) return;
    }
    dialog->running = true;
    draw_items(dialog);
    timeout_start(dialog);
    carbon_RunAppModalLoopForWindow(dialog->window);
    timeout_stop(dialog);
    dialog->running = false;
    CARBON_TRACE("dialog: item %d", dialog->hit);
    if (hit) *hit = dialog->hit;
}

// MARK: - Alerts

/// An alert from its 'ALRT' and the 'DITL' it names: the static text is
/// the alert's message and explanation, the buttons its buttons, the first
/// the default; the button pressed is its item's number.
static int16_t alert_stage, alert_last = -1;

static int16_t run_alert(int16_t identifier, unsigned long style) {
    // An alert shown again and again goes through its four stages.
    if (identifier == alert_last) { if (alert_stage < 3) alert_stage++; }
    else { alert_last = identifier; alert_stage = 0; }
    Handle resource = carbon_GetResource(FOUR('A', 'L', 'R', 'T'), identifier);
    if (!resource || !*resource || resource_size(resource) < 10) {
        CARBON_TRACE("alert %d: no ALRT", identifier);
        return -1;
    }
    parsed_item parsed[32];
    int count = parse_items(carbon_GetResource(FOUR('D', 'I', 'T', 'L'), word((const uint8_t *)*resource + 8)), parsed, 32);
    carbon_application();
    id alert = SEND(SEND(CLASS("NSAlert"), "alloc"), "init");
    ((void (*)(id, SEL, unsigned long))objc_send)(alert, SELECTOR("setAlertStyle:"), style);
    int16_t buttons[8];
    int button_count = 0, texts = 0;
    char explanation[4096] = "";
    const char *message = "";
    for (int index = 0; index < count; index++) {
        id text = item_text(parsed[index].data, parsed[index].length);
        int kind = parsed[index].type & 0x7f;
        if (kind == ITEM_BUTTON && button_count < 8) {
            SEND1(alert, "addButtonWithTitle:", text);
            buttons[button_count++] = (int16_t)(index + 1);
        } else if (kind == ITEM_STATIC_TEXT) {
            const char *utf8 = ((const char *(*)(id, SEL))objc_send)(text, SELECTOR("UTF8String"));
            if (texts++ == 0) {
                SEND1(alert, "setMessageText:", text);
                message = utf8 ? utf8 : "";
            } else {
                size_t length = strlen(explanation);
                snprintf(explanation + length, sizeof explanation - length, "%s%s", length ? "\n" : "", utf8 ? utf8 : "");
            }
        }
    }
    if (explanation[0]) SEND1(alert, "setInformativeText:", carbon_string(explanation));
    if (button_count == 0) {
        SEND1(alert, "addButtonWithTitle:", carbon_string("OK"));
        buttons[button_count++] = 1;
    }
    carbon_warn("alert: %s%s%s", message, explanation[0] ? " — " : "", explanation);
    long response = ((long (*)(id, SEL))objc_send)(alert, SELECTOR("runModal"));
    SEND(alert, "release");
    long index = response - 1000;   // NSAlertFirstButtonReturn
    return index >= 0 && index < button_count ? buttons[index] : buttons[0];
}

int16_t carbon_Alert(int16_t identifier, void *filter) CARBON_SYMBOL(Alert);
int16_t carbon_Alert(int16_t identifier, void *filter) { (void)filter; return run_alert(identifier, 1); }

int16_t carbon_StopAlert(int16_t identifier, void *filter) CARBON_SYMBOL(StopAlert);
int16_t carbon_StopAlert(int16_t identifier, void *filter) { (void)filter; return run_alert(identifier, 2); }

int16_t carbon_NoteAlert(int16_t identifier, void *filter) CARBON_SYMBOL(NoteAlert);
int16_t carbon_NoteAlert(int16_t identifier, void *filter) { (void)filter; return run_alert(identifier, 1); }

int16_t carbon_CautionAlert(int16_t identifier, void *filter) CARBON_SYMBOL(CautionAlert);
int16_t carbon_CautionAlert(int16_t identifier, void *filter) { (void)filter; return run_alert(identifier, 0); }


// On Mac OS X Navigation Services is provided by the framework and does
// not require an explicit preload.
OSErr carbon_NavLoad(void) CARBON_SYMBOL(NavLoad);
OSErr carbon_NavLoad(void) { return noErr; }

OSErr carbon_NavUnload(void) CARBON_SYMBOL(NavUnload);
OSErr carbon_NavUnload(void) { return noErr; }

// MARK: - The rest of the Dialog Manager

enum { dialogNoTimeoutErr = -5640 };

int16_t carbon_FindControl(Point point, WindowRef window, ControlRef *out) CARBON_SYMBOL(FindControl);
int16_t carbon_TrackControl(ControlRef control, Point start, void *action) CARBON_SYMBOL(TrackControl);
int16_t carbon_HandleControlKey(ControlRef control, int16_t keyCode, int16_t charCode, uint16_t modifiers) CARBON_SYMBOL(HandleControlKey);
OSStatus carbon_GetKeyboardFocus(WindowRef window, ControlRef *out) CARBON_SYMBOL(GetKeyboardFocus);
void carbon_ShowControl(ControlRef control) CARBON_SYMBOL(ShowControl);
void carbon_HideControl(ControlRef control) CARBON_SYMBOL(HideControl);
void carbon_DrawControls(WindowRef window) CARBON_SYMBOL(DrawControls);
void carbon_DrawPicture(Handle picture, const Rect *frame) CARBON_SYMBOL(DrawPicture);
void carbon_SizeWindow(WindowRef window, int16_t width, int16_t height, Boolean update) CARBON_SYMBOL(SizeWindow);
OSStatus carbon_HideSheetWindow(WindowRef sheet) CARBON_SYMBOL(HideSheetWindow);
OSStatus carbon_InstallEventLoopTimer(void *loop, double delay, double interval, void *procedure, void *userData, void **out)
    CARBON_SYMBOL(InstallEventLoopTimer);
OSStatus carbon_RemoveEventLoopTimer(void *timer) CARBON_SYMBOL(RemoveEventLoopTimer);
void *carbon_GetMainEventLoop(void) CARBON_SYMBOL(GetMainEventLoop);

static long handle_bytes(Handle handle) {
    long (*size)(Handle) = (long (*)(Handle))carbon_function(CORESERVICES, "_GetHandleSize");
    return handle && size ? size(handle) : 0;
}

static bool in_box(Point point, const Rect *rect) {
    return point.h >= rect->left && point.h < rect->right && point.v >= rect->top && point.v < rect->bottom;
}

/// Buttons know their item by its number: told again after items move.
static void renumber(carbon_dialog *dialog) {
    for (int index = 0; index < dialog->count; index++) {
        dialog_item *item = &dialog->items[index];
        int kind = item->type & 0x7f;
        uint32_t command = DIALOG_COMMAND | (uint32_t)(index + 1);
        if (kind == ITEM_BUTTON && item->view) carbon_action_register(item->view, command, dialog->window, NULL, 0);
        else if ((kind == ITEM_CHECKBOX || kind == ITEM_RADIO || kind == ITEM_RESOURCE_CONTROL) && item->control)
            carbon_SetControlCommandID(item->control, command);
    }
}

static void item_dispose(dialog_item *item) {
    if (item->control) carbon_DisposeControl(item->control);
    item->magic = 0;
    item->control = NULL;
    item->view = NULL;
}

/// Where an item's view goes for its rectangle: a field's frame is outside it.
static void item_place(dialog_item *item) {
    if (!item->control) return;
    Rect frame = item->bounds;
    if ((item->type & 0x7f) == ITEM_EDIT_TEXT) frame = (Rect){(int16_t)(frame.top - 3), (int16_t)(frame.left - 3), (int16_t)(frame.bottom + 3), (int16_t)(frame.right + 3)};
    carbon_SetControlBounds(item->control, &frame);
}

/// The items that aren't views: user items draw themselves, pictures are drawn.
static void draw_items(carbon_dialog *dialog) {
    CGrafPtr saved = carbon_current_port();
    carbon_SetPort(dialog->window->port);
    for (int index = 0; index < dialog->count; index++) {
        dialog_item *item = &dialog->items[index];
        if (item->hidden) continue;
        int kind = item->type & 0x7f;
        if (kind == ITEM_USER && item->proc) ((void (*)(WindowRef, int16_t))item->proc)(dialog->window, (int16_t)(index + 1));
        else if (kind == ITEM_PICTURE && item->handle) carbon_DrawPicture(item->handle, &item->bounds);
    }
    carbon_SetPort(saved);
    carbon_port_flush(dialog->window->port);
}

// MARK: Making dialogs

static WindowRef new_dialog(const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID, long refCon, Handle list) {
    if (!bounds) return NULL;
    carbon_application();
    WindowRef window = NULL;
    // A movable modal for the procIDs with a title bar (5 and the
    // document's), a plain modal for the rest.
    uint32_t windowClass = procID == 5 || procID == 0 || procID == 4 ? 4 : 3;
    if (carbon_CreateNewWindow(windowClass, 0, bounds, &window) != noErr || !window) return NULL;
    if (title) carbon_SetWindowTitleWithCFString(window, carbon_pascal_string(title));
    carbon_dialog *dialog = calloc(1, sizeof *dialog);
    dialog_item *items = calloc(ITEM_CAPACITY, sizeof *items);
    if (!dialog || !items) {
        free(dialog); free(items);
        carbon_DisposeWindow(window);
        return NULL;
    }
    window->refCon = refCon;
    dialog->window = window;
    dialog->items = items;
    dialog->default_item = 1;
    dialog->event_mask = 0x016A;
    dialog->next = dialogs;
    dialogs = dialog;
    parsed_item parsed[ITEM_CAPACITY];
    int count = parse_items(list, parsed, ITEM_CAPACITY);
    dialog->count = count;
    id first_field = NULL;
    for (int index = 0; index < count; index++) {
        make_item(dialog, index, parsed[index].type, &parsed[index].bounds, parsed[index].data, parsed[index].length);
        if ((items[index].type & 0x7f) == ITEM_EDIT_TEXT && !first_field) first_field = items[index].view;
    }
    if (first_field) SEND1(window->nswindow, "makeFirstResponder:", first_field);
    if (visible) carbon_ShowWindow(window);
    return window;
}

WindowRef carbon_NewDialog(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID, WindowRef behind,
                           Boolean goAway, long refCon, Handle items) CARBON_SYMBOL(NewDialog);
WindowRef carbon_NewDialog(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID, WindowRef behind,
                           Boolean goAway, long refCon, Handle items) {
    (void)storage; (void)behind; (void)goAway;
    return new_dialog(bounds, title, visible, procID, refCon, items);
}

WindowRef carbon_NewColorDialog(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID, WindowRef behind,
                                Boolean goAway, long refCon, Handle items) CARBON_SYMBOL(NewColorDialog);
WindowRef carbon_NewColorDialog(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID, WindowRef behind,
                                Boolean goAway, long refCon, Handle items) {
    (void)storage; (void)behind; (void)goAway;
    return new_dialog(bounds, title, visible, procID, refCon, items);
}

WindowRef carbon_NewFeaturesDialog(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID,
                                   WindowRef behind, Boolean goAway, long refCon, Handle items, uint32_t flags) CARBON_SYMBOL(NewFeaturesDialog);
WindowRef carbon_NewFeaturesDialog(void *storage, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t procID,
                                   WindowRef behind, Boolean goAway, long refCon, Handle items, uint32_t flags) {
    (void)storage; (void)behind; (void)goAway; (void)flags;
    return new_dialog(bounds, title, visible, procID, refCon, items);
}

WindowRef carbon_GetDialogFromWindow(WindowRef window) CARBON_SYMBOL(GetDialogFromWindow);
WindowRef carbon_GetDialogFromWindow(WindowRef window) { return dialog_from(window) ? window : NULL; }

CGrafPtr carbon_GetDialogPort(WindowRef dialog) CARBON_SYMBOL(GetDialogPort);
CGrafPtr carbon_GetDialogPort(WindowRef dialog) { return (dialog = carbon_window_from(dialog)) ? dialog->port : NULL; }

// MARK: Item lists

/// Adds a list's items to a dialog's: over the ones there (0), to their
/// right (1), below them (2), or right of or below the item whose number
/// is the method's negative. The dialog grows to hold what is added.
void carbon_AppendDITL(WindowRef dialog, Handle list, int16_t method) CARBON_SYMBOL(AppendDITL);
void carbon_AppendDITL(WindowRef dialog, Handle list, int16_t method) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || !list) return;
    parsed_item parsed[ITEM_CAPACITY];
    int count = parse_items(list, parsed, ITEM_CAPACITY - found->count);
    WindowRef window = found->window;
    int16_t width = (int16_t)(window->bounds.right - window->bounds.left), height = (int16_t)(window->bounds.bottom - window->bounds.top);
    int16_t dh = 0, dv = 0;
    if (method == 1) dh = width;
    else if (method == 2) dv = height;
    else if (method < 0 && -method <= found->count) {
        dh = found->items[-method - 1].bounds.left;
        dv = found->items[-method - 1].bounds.top;
    }
    int16_t right = width, bottom = height;
    for (int index = 0; index < count; index++) {
        Rect bounds = parsed[index].bounds;
        carbon_OffsetRect(&bounds, dh, dv);
        make_item(found, found->count, parsed[index].type, &bounds, parsed[index].data, parsed[index].length);
        found->count++;
        if (bounds.right > right) right = bounds.right;
        if (bounds.bottom > bottom) bottom = bounds.bottom;
    }
    // Mac OS 9.2.2 leaves five pixels under the lowest of them.
    if (method != 0 && (right > width || bottom > height))
        carbon_SizeWindow(window, right, (int16_t)(bottom > height ? bottom + 5 : bottom), 1);
    // The views are placed from the window's height: placed again, now it has grown.
    for (int index = 0; index < found->count; index++) item_place(&found->items[index]);
}

OSErr carbon_AppendDialogItemList(WindowRef dialog, int16_t identifier, int16_t method) CARBON_SYMBOL(AppendDialogItemList);
OSErr carbon_AppendDialogItemList(WindowRef dialog, int16_t identifier, int16_t method) {
    if (!dialog_from(dialog)) return paramErr;
    Handle list = carbon_GetResource(FOUR('D', 'I', 'T', 'L'), identifier);
    if (!list) return -192;   // resNotFound
    carbon_AppendDITL(dialog, list, method);
    return noErr;
}

void carbon_ShortenDITL(WindowRef dialog, int16_t number) CARBON_SYMBOL(ShortenDITL);
void carbon_ShortenDITL(WindowRef dialog, int16_t number) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return;
    for (; number > 0 && found->count > 0; number--) item_dispose(&found->items[--found->count]);
}

OSStatus carbon_RemoveDialogItems(WindowRef dialog, int16_t number, int16_t amount, Boolean dispose) CARBON_SYMBOL(RemoveDialogItems);
OSStatus carbon_RemoveDialogItems(WindowRef dialog, int16_t number, int16_t amount, Boolean dispose) {
    (void)dispose;   // an item's view is the dialog's own, and goes with it
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || amount < 0 || number + amount - 1 > found->count) return paramErr;
    for (int index = number - 1; index < number - 1 + amount; index++) item_dispose(&found->items[index]);
    memmove(&found->items[number - 1], &found->items[number - 1 + amount], (size_t)(found->count - (number - 1 + amount)) * sizeof *found->items);
    found->count -= amount;
    memset(&found->items[found->count], 0, (size_t)amount * sizeof *found->items);
    renumber(found);
    return noErr;
}

/// A new item after another: text items' handles hold their text, a
/// control item's is the control, a user item's its procedure.
OSStatus carbon_InsertDialogItem(WindowRef dialog, int16_t after, int16_t type, Handle handle, const Rect *box) CARBON_SYMBOL(InsertDialogItem);
OSStatus carbon_InsertDialogItem(WindowRef dialog, int16_t after, int16_t type, Handle handle, const Rect *box) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || !box || after < 0 || after > found->count) return paramErr;
    if (found->count >= ITEM_CAPACITY) return memFullErr;
    memmove(&found->items[after + 1], &found->items[after], (size_t)(found->count - after) * sizeof *found->items);
    found->count++;
    int kind = type & 0x7f;
    bool text = kind == ITEM_STATIC_TEXT || kind == ITEM_EDIT_TEXT || kind == ITEM_BUTTON || kind == ITEM_CHECKBOX || kind == ITEM_RADIO;
    long length = text && handle && *handle ? handle_bytes(handle) : 0;
    make_item(found, after, type, box, length ? (const uint8_t *)*handle : (const uint8_t *)"", (size_t)(length > 255 ? 255 : length));
    if (kind == ITEM_USER) found->items[after].proc = handle;
    else if (kind == ITEM_ICON || kind == ITEM_PICTURE) found->items[after].handle = handle;
    renumber(found);
    return noErr;
}

/// Changes an item's rectangle, and what it is for the kinds that aren't
/// views: a user item's procedure, an icon's or picture's handle.
void carbon_SetDialogItem(WindowRef dialog, int16_t number, int16_t type, Handle handle, const Rect *box) CARBON_SYMBOL(SetDialogItem);
void carbon_SetDialogItem(WindowRef dialog, int16_t number, int16_t type, Handle handle, const Rect *box) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || number > found->count) return;
    dialog_item *item = &found->items[number - 1];
    int kind = type & 0x7f;
    // Whether it is enabled may change; what kind of view it is doesn't.
    if (kind == (item->type & 0x7f)) item->type = type;
    else if (!item->view && !item->control) item->type = type;
    if (kind == ITEM_USER) item->proc = handle;
    else if (kind == ITEM_ICON || kind == ITEM_PICTURE) item->handle = handle;
    if (box) {
        item->bounds = *box;
        item_place(item);
    }
}

void carbon_HideDialogItem(WindowRef dialog, int16_t number) CARBON_SYMBOL(HideDialogItem);
void carbon_HideDialogItem(WindowRef dialog, int16_t number) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || number > found->count) return;
    dialog_item *item = &found->items[number - 1];
    if (item->hidden) return;
    item->hidden = true;
    // As the Dialog Manager hides one: far off to the right.
    item->bounds.left = (int16_t)(item->bounds.left + 16384);
    item->bounds.right = (int16_t)(item->bounds.right + 16384);
    if (item->control) carbon_HideControl(item->control);
}

void carbon_ShowDialogItem(WindowRef dialog, int16_t number) CARBON_SYMBOL(ShowDialogItem);
void carbon_ShowDialogItem(WindowRef dialog, int16_t number) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || number > found->count) return;
    dialog_item *item = &found->items[number - 1];
    if (!item->hidden) return;
    item->hidden = false;
    item->bounds.left = (int16_t)(item->bounds.left - 16384);
    item->bounds.right = (int16_t)(item->bounds.right - 16384);
    if (item->control) carbon_ShowControl(item->control);
}

OSErr carbon_MoveDialogItem(WindowRef dialog, int16_t number, int16_t h, int16_t v) CARBON_SYMBOL(MoveDialogItem);
OSErr carbon_MoveDialogItem(WindowRef dialog, int16_t number, int16_t h, int16_t v) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || number > found->count) return paramErr;
    dialog_item *item = &found->items[number - 1];
    carbon_OffsetRect(&item->bounds, (int16_t)(h - item->bounds.left), (int16_t)(v - item->bounds.top));
    if (!item->hidden) item_place(item);
    return noErr;
}

OSErr carbon_SizeDialogItem(WindowRef dialog, int16_t number, int16_t width, int16_t height) CARBON_SYMBOL(SizeDialogItem);
OSErr carbon_SizeDialogItem(WindowRef dialog, int16_t number, int16_t width, int16_t height) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || number < 1 || number > found->count) return paramErr;
    dialog_item *item = &found->items[number - 1];
    item->bounds.right = (int16_t)(item->bounds.left + width);
    item->bounds.bottom = (int16_t)(item->bounds.top + height);
    if (!item->hidden) item_place(item);
    return noErr;
}

/// The item a point in the dialog is in, counted from 0; -1 for none.
int16_t carbon_FindDialogItem(WindowRef dialog, Point point) CARBON_SYMBOL(FindDialogItem);
int16_t carbon_FindDialogItem(WindowRef dialog, Point point) {
    carbon_dialog *found = dialog_from(dialog);
    for (int index = 0; found && index < found->count; index++)
        if (in_box(point, &found->items[index].bounds)) return (int16_t)index;
    return -1;
}

/// Makes the static text tall enough for its words, moves what is under it
/// down, and the dialog's bottom with it.
OSErr carbon_AutoSizeDialog(WindowRef dialog) CARBON_SYMBOL(AutoSizeDialog);
OSErr carbon_AutoSizeDialog(WindowRef dialog) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return paramErr;
    int16_t grown = 0;
    for (int index = 0; index < found->count; index++) {
        dialog_item *item = &found->items[index];
        if ((item->type & 0x7f) != ITEM_STATIC_TEXT || !item->view || item->hidden) continue;
        long length = ((long (*)(id, SEL))objc_send)(SEND(item->view, "stringValue"), SELECTOR("length"));
        long width = item->bounds.right - item->bounds.left;
        if (width < 12) continue;
        // The small system font: a little over six pixels a character, fourteen a line.
        long lines = (length * 13 / 2 + width - 1) / width;
        if (lines < 1) lines = 1;
        int16_t need = (int16_t)(lines * 14), has = (int16_t)(item->bounds.bottom - item->bounds.top);
        if (need <= has) continue;
        int16_t delta = (int16_t)(need - has), under = item->bounds.bottom;
        item->bounds.bottom = (int16_t)(item->bounds.bottom + delta);
        for (int other = 0; other < found->count; other++)
            if (other != index && found->items[other].bounds.top >= under) carbon_OffsetRect(&found->items[other].bounds, 0, delta);
        grown = (int16_t)(grown + delta);
    }
    if (grown) {
        WindowRef window = found->window;
        carbon_SizeWindow(window, (int16_t)(window->bounds.right - window->bounds.left), (int16_t)(window->bounds.bottom - window->bounds.top + grown), 1);
        for (int index = 0; index < found->count; index++)
            if (!found->items[index].hidden) item_place(&found->items[index]);
    }
    return noErr;
}

// MARK: Drawing and editing

void carbon_DrawDialog(WindowRef dialog) CARBON_SYMBOL(DrawDialog);
void carbon_DrawDialog(WindowRef dialog) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return;
    carbon_DrawControls(found->window);
    draw_items(found);
}

void carbon_UpdateDialog(WindowRef dialog, RgnHandle region) CARBON_SYMBOL(UpdateDialog);
void carbon_UpdateDialog(WindowRef dialog, RgnHandle region) {
    (void)region;
    carbon_DrawDialog(dialog);
}

/// The editing commands go to the field that has the keyboard.
static void edit(WindowRef dialog, const char *name) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return;
    SEL command = objc_selector(name);
    id responder = SEND(found->window->nswindow, "firstResponder");
    if (responder && ((signed char (*)(id, SEL, SEL))objc_send)(responder, SELECTOR("respondsToSelector:"), command))
        ((id (*)(id, SEL, id))objc_send)(responder, command, NULL);
}

void carbon_DialogCut(WindowRef dialog) CARBON_SYMBOL(DialogCut);
void carbon_DialogCut(WindowRef dialog) { edit(dialog, "cut:"); }
void carbon_DialogCopy(WindowRef dialog) CARBON_SYMBOL(DialogCopy);
void carbon_DialogCopy(WindowRef dialog) { edit(dialog, "copy:"); }
void carbon_DialogPaste(WindowRef dialog) CARBON_SYMBOL(DialogPaste);
void carbon_DialogPaste(WindowRef dialog) { edit(dialog, "paste:"); }
void carbon_DialogDelete(WindowRef dialog) CARBON_SYMBOL(DialogDelete);
void carbon_DialogDelete(WindowRef dialog) { edit(dialog, "delete:"); }

int16_t carbon_GetDialogDefaultItem(WindowRef dialog) CARBON_SYMBOL(GetDialogDefaultItem);
int16_t carbon_GetDialogDefaultItem(WindowRef dialog) {
    carbon_dialog *found = dialog_from(dialog);
    return found ? found->default_item : 0;
}

int16_t carbon_GetDialogCancelItem(WindowRef dialog) CARBON_SYMBOL(GetDialogCancelItem);
int16_t carbon_GetDialogCancelItem(WindowRef dialog) {
    carbon_dialog *found = dialog_from(dialog);
    return found ? found->cancel_item : 0;
}

/// The edit text item that is typed into, 0 if none is.
int16_t carbon_GetDialogKeyboardFocusItem(WindowRef dialog) CARBON_SYMBOL(GetDialogKeyboardFocusItem);
int16_t carbon_GetDialogKeyboardFocusItem(WindowRef dialog) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return 0;
    ControlRef focus = NULL;
    carbon_GetKeyboardFocus(found->window, &focus);
    for (int index = 0; focus && index < found->count; index++)
        if (found->items[index].control == focus) return (int16_t)(index + 1);
    return 0;
}

void carbon_GetParamText(unsigned char *first, unsigned char *second, unsigned char *third, unsigned char *fourth) CARBON_SYMBOL(GetParamText);
void carbon_GetParamText(unsigned char *first, unsigned char *second, unsigned char *third, unsigned char *fourth) {
    unsigned char *out[4] = {first, second, third, fourth};
    for (int index = 0; index < 4; index++) {
        if (!out[index]) continue;
        size_t length = strlen(parameters[index]);
        if (length > 255) length = 255;
        out[index][0] = (unsigned char)length;
        memcpy(out[index] + 1, parameters[index], length);
    }
}

static int16_t dialog_font;

void carbon_SetDialogFont(int16_t font) CARBON_SYMBOL(SetDialogFont);
void carbon_SetDialogFont(int16_t font) { dialog_font = font; }

int16_t carbon_GetAlertStage(void) CARBON_SYMBOL(GetAlertStage);
int16_t carbon_GetAlertStage(void) { return alert_stage; }

void carbon_ResetAlertStage(void) CARBON_SYMBOL(ResetAlertStage);
void carbon_ResetAlertStage(void) {
    alert_stage = 0;
    alert_last = -1;
}

// MARK: Events

/// Whether an event is for a dialog: a click in one, or anything else
/// while a dialog is the front window.
Boolean carbon_IsDialogEvent(const EventRecord *event) CARBON_SYMBOL(IsDialogEvent);
Boolean carbon_IsDialogEvent(const EventRecord *event) {
    if (!event) return 0;
    if (event->what == 6 || event->what == 8) return dialog_from((WindowRef)(uintptr_t)event->message) != NULL;   // update, activate
    WindowRef front = carbon_front_window();
    if (!dialog_from(front)) return 0;
    if (event->what == 1) {
        Point local = {(int16_t)(event->where.v - front->bounds.top), (int16_t)(event->where.h - front->bounds.left)};
        Rect content = {0, 0, (int16_t)(front->bounds.bottom - front->bounds.top), (int16_t)(front->bounds.right - front->bounds.left)};
        return in_box(local, &content);
    }
    return 1;
}

/// A dialog's part in an event, for a dialog that isn't modal: a click in
/// an enabled item is followed, and a key goes to the field typed into.
/// True, with the dialog and the item, when an enabled item was hit.
Boolean carbon_DialogSelect(const EventRecord *event, WindowRef *dialog, int16_t *hit) CARBON_SYMBOL(DialogSelect);
Boolean carbon_DialogSelect(const EventRecord *event, WindowRef *dialog, int16_t *hit) {
    if (!event) return 0;
    WindowRef front = carbon_front_window();
    carbon_dialog *found = dialog_from(front);
    if (event->what == 6 || event->what == 8) {
        WindowRef window = (WindowRef)(uintptr_t)event->message;
        if (event->what == 6 && dialog_from(window)) carbon_DrawDialog(window);
        return 0;
    }
    if (!found) return 0;
    if (event->what == 1) {
        Point local = {(int16_t)(event->where.v - front->bounds.top), (int16_t)(event->where.h - front->bounds.left)};
        int16_t index = carbon_FindDialogItem(front, local);
        if (index < 0) return 0;
        dialog_item *item = &found->items[index];
        if (item->control && !carbon_TrackControl(item->control, local, NULL)) return 0;
        if (item->type & ITEM_DISABLED) return 0;
        if (dialog) *dialog = front;
        if (hit) *hit = (int16_t)(index + 1);
        return 1;
    }
    if (event->what == 3 || event->what == 5) {   // keyDown, autoKey
        if (event->modifiers & 0x0100) return 0;   // Command keys are the menus'
        int16_t focus = carbon_GetDialogKeyboardFocusItem(front);
        if (!focus) return 0;
        dialog_item *item = &found->items[focus - 1];
        carbon_HandleControlKey(item->control, (int16_t)((event->message >> 8) & 0xFF), (int16_t)(event->message & 0xFF), event->modifiers);
        if (item->type & ITEM_DISABLED) return 0;
        if (dialog) *dialog = front;
        if (hit) *hit = focus;
        return 1;
    }
    return 0;
}

/// The filter every modal dialog has: Return and Enter press the default
/// button, Escape and Command-period the cancel button.
Boolean carbon_StdFilterProc(WindowRef dialog, EventRecord *event, int16_t *hit) CARBON_SYMBOL(StdFilterProc);
Boolean carbon_StdFilterProc(WindowRef dialog, EventRecord *event, int16_t *hit) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || !event || event->what != 3) return 0;
    uint8_t character = (uint8_t)(event->message & 0xFF);
    int16_t item = 0;
    if (character == 13 || character == 3) item = found->default_item;
    else if (character == 27 || (character == '.' && (event->modifiers & 0x0100))) item = found->cancel_item;
    if (item < 1 || item > found->count) return 0;
    if (hit) *hit = item;
    return 1;
}

OSErr carbon_GetStdFilterProc(void **proc) CARBON_SYMBOL(GetStdFilterProc);
OSErr carbon_GetStdFilterProc(void **proc) {
    if (!proc) return paramErr;
    *proc = (void *)carbon_StdFilterProc;
    return noErr;
}

OSStatus carbon_SetModalDialogEventMask(WindowRef dialog, uint16_t mask) CARBON_SYMBOL(SetModalDialogEventMask);
OSStatus carbon_SetModalDialogEventMask(WindowRef dialog, uint16_t mask) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return paramErr;
    found->event_mask = mask;
    return noErr;
}

OSStatus carbon_GetModalDialogEventMask(WindowRef dialog, uint16_t *mask) CARBON_SYMBOL(GetModalDialogEventMask);
OSStatus carbon_GetModalDialogEventMask(WindowRef dialog, uint16_t *mask) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || !mask) return paramErr;
    *mask = found->event_mask;
    return noErr;
}

OSErr carbon_SetDialogTracksCursor(WindowRef dialog, Boolean tracks) CARBON_SYMBOL(SetDialogTracksCursor);
OSErr carbon_SetDialogTracksCursor(WindowRef dialog, Boolean tracks) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return paramErr;
    found->tracks_cursor = tracks != 0;   // AppKit's fields show the I-beam over themselves either way
    return noErr;
}

// MARK: Timeouts

static void timeout_fired(void *timer, void *context) {
    (void)timer;
    carbon_dialog *dialog = context;
    for (carbon_dialog *each = dialogs; each; each = each->next)
        if (each == dialog && each->running) {
            each->hit = each->timeout_item;
            carbon_QuitAppModalLoopForWindow(each->window);
        }
}

/// A modal dialog with a timeout presses its button when the time is up.
static void timeout_start(carbon_dialog *dialog) {
    if (!dialog->timeout_item) return;
    dialog->timeout_start = carbon_now();
    carbon_InstallEventLoopTimer(carbon_GetMainEventLoop(), (double)dialog->timeout_seconds, 0, (void *)timeout_fired, dialog, &dialog->timer);
}

static void timeout_stop(carbon_dialog *dialog) {
    if (dialog->timer) carbon_RemoveEventLoopTimer(dialog->timer);
    dialog->timer = NULL;
}

OSStatus carbon_SetDialogTimeout(WindowRef dialog, int16_t button, uint32_t seconds) CARBON_SYMBOL(SetDialogTimeout);
OSStatus carbon_SetDialogTimeout(WindowRef dialog, int16_t button, uint32_t seconds) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found || button < 0 || button > found->count) return paramErr;
    found->timeout_item = button;
    found->timeout_seconds = seconds;
    found->timeout_start = carbon_now();
    return noErr;
}

OSStatus carbon_GetDialogTimeout(WindowRef dialog, int16_t *button, uint32_t *seconds, uint32_t *remaining) CARBON_SYMBOL(GetDialogTimeout);
OSStatus carbon_GetDialogTimeout(WindowRef dialog, int16_t *button, uint32_t *seconds, uint32_t *remaining) {
    carbon_dialog *found = dialog_from(dialog);
    if (!found) return paramErr;
    if (!found->timeout_item) return dialogNoTimeoutErr;
    if (button) *button = found->timeout_item;
    if (seconds) *seconds = found->timeout_seconds;
    if (remaining) {
        double left = found->timeout_seconds - (carbon_now() - found->timeout_start);
        *remaining = !found->running ? found->timeout_seconds : left > 0 ? (uint32_t)(left + 0.5) : 0;
    }
    return noErr;
}

// MARK: Procedure pointers

void *carbon_NewModalFilterYDUPP(void *proc) CARBON_SYMBOL(NewModalFilterYDUPP);
void *carbon_NewModalFilterYDUPP(void *proc) { return proc; }
void carbon_DisposeModalFilterYDUPP(void *upp) CARBON_SYMBOL(DisposeModalFilterYDUPP);
void carbon_DisposeModalFilterYDUPP(void *upp) { (void)upp; }
void *carbon_NewUserItemUPP(void *proc) CARBON_SYMBOL(NewUserItemUPP);
void *carbon_NewUserItemUPP(void *proc) { return proc; }
void carbon_DisposeUserItemUPP(void *upp) CARBON_SYMBOL(DisposeUserItemUPP);
void carbon_DisposeUserItemUPP(void *upp) { (void)upp; }

Boolean carbon_InvokeModalFilterUPP(WindowRef dialog, EventRecord *event, int16_t *hit, void *upp) CARBON_SYMBOL(InvokeModalFilterUPP);
Boolean carbon_InvokeModalFilterUPP(WindowRef dialog, EventRecord *event, int16_t *hit, void *upp) {
    return upp ? ((Boolean (*)(WindowRef, EventRecord *, int16_t *))upp)(dialog, event, hit) : 0;
}

Boolean carbon_InvokeModalFilterYDUPP(WindowRef dialog, EventRecord *event, int16_t *hit, void *data, void *upp) CARBON_SYMBOL(InvokeModalFilterYDUPP);
Boolean carbon_InvokeModalFilterYDUPP(WindowRef dialog, EventRecord *event, int16_t *hit, void *data, void *upp) {
    return upp ? ((Boolean (*)(WindowRef, EventRecord *, int16_t *, void *))upp)(dialog, event, hit, data) : 0;
}

void carbon_InvokeUserItemUPP(WindowRef dialog, int16_t item, void *upp) CARBON_SYMBOL(InvokeUserItemUPP);
void carbon_InvokeUserItemUPP(WindowRef dialog, int16_t item, void *upp) {
    if (upp) ((void (*)(WindowRef, int16_t))upp)(dialog, item);
}

// MARK: Standard sheets

#pragma pack(push, 2)
typedef struct {
    uint32_t version;
    Boolean movable, helpButton;
    id defaultText, cancelText, otherText;
    int16_t defaultButton, cancelButton;
    uint16_t position;
    uint32_t flags;
} AlertStdCFStringAlertParamRec;
#pragma pack(pop)

/// A sheet with a message, an explanation and up to three buttons, laid
/// out as the standard alert is. The program shows it on its window; a
/// button closes it and sends its command to the target that was named.
OSStatus carbon_CreateStandardSheet(int16_t type, id message, id explanation, const AlertStdCFStringAlertParamRec *param, void *notify,
                                    WindowRef *out) CARBON_SYMBOL(CreateStandardSheet);
OSStatus carbon_CreateStandardSheet(int16_t type, id message, id explanation, const AlertStdCFStringAlertParamRec *param, void *notify,
                                    WindowRef *out) {
    (void)type;
    if (!out) return paramErr;
    *out = NULL;
    carbon_application();
    long length = explanation ? ((long (*)(id, SEL))objc_send)(explanation, SELECTOR("length")) : 0;
    int16_t lines = (int16_t)(length ? (length * 13 / 2 + 339) / 340 : 0);
    int16_t textBottom = (int16_t)(20 + 34 + (lines ? 8 + lines * 14 : 0));
    Rect bounds = {100, 100, (int16_t)(100 + textBottom + 20 + 20 + 16), 100 + 420};
    WindowRef window = NULL;
    OSStatus status = carbon_CreateNewWindow(11, 0, &bounds, &window);   // kSheetWindowClass
    if (status != noErr || !window) return status != noErr ? status : memFullErr;
    carbon_dialog *dialog = calloc(1, sizeof *dialog);
    dialog_item *items = calloc(ITEM_CAPACITY, sizeof *items);
    if (!dialog || !items) {
        free(dialog); free(items);
        carbon_DisposeWindow(window);
        return memFullErr;
    }
    dialog->window = window;
    dialog->items = items;
    dialog->sheet = true;
    dialog->notify = notify;
    dialog->event_mask = 0x016A;
    dialog->next = dialogs;
    dialogs = dialog;
    // kAlertDefaultOKText and its like are -1: the system's own words.
    id texts[3] = {param ? param->defaultText : (id)-1, param ? param->cancelText : NULL, param ? param->otherText : NULL};
    static const char *standard[3] = {"OK", "Cancel", "Don't Save"};
    static const uint32_t commands[3] = {0x6f6b2020, 0x6e6f7421, 0x6f746872};   // 'ok  ', 'not!', 'othr'
    if (!texts[0]) texts[0] = (id)-1;
    int16_t right = 400;
    for (int index = 0; index < 3; index++) {
        if (!texts[index]) continue;
        id title = texts[index] == (id)-1 ? carbon_string(standard[index]) : texts[index];
        long wide = ((long (*)(id, SEL))objc_send)(title, SELECTOR("length")) * 8 + 36;
        if (wide < 80) wide = 80;
        // The default at the right, Cancel beside it, the third at the left.
        Rect box = {(int16_t)(textBottom + 20), 0, (int16_t)(textBottom + 40), 0};
        if (index == 2) { box.left = 90; box.right = (int16_t)(90 + wide); }
        else { box.right = right; box.left = (int16_t)(right - wide); right = (int16_t)(box.left - 12); }
        dialog_item *item = &items[dialog->count];
        item->magic = DIALOG_ITEM_MAGIC;
        item->type = ITEM_BUTTON;
        item->bounds = box;
        item->view = carbon_button_view(title, SHEET_COMMAND | (uint32_t)(index + 1), window, index == 0 ? 1 : index == 1 ? 2 : 0);
        item->control = carbon_control_new(window, NULL, item->view, &box, FOUR('b', 'u', 't', 'n'));
        dialog->sheet_commands[index] = commands[index];
        dialog->count++;
    }
    dialog->default_item = 1;
    dialog->cancel_item = texts[1] ? 2 : 0;
    id words[2] = {message, explanation};
    for (int index = 0; index < 2; index++) {
        if (!words[index]) continue;
        Rect box = index == 0 ? (Rect){20, 90, 54, 400} : (Rect){62, 90, textBottom, 400};
        dialog_item *item = &items[dialog->count++];
        item->magic = DIALOG_ITEM_MAGIC;
        item->type = ITEM_STATIC_TEXT | ITEM_DISABLED;
        item->bounds = box;
        item->view = SEND(SEND1(CLASS("NSTextField"), "wrappingLabelWithString:", words[index]), "retain");
        id font = ((id (*)(id, SEL, CGFloat))objc_send)(CLASS("NSFont"), objc_selector(index == 0 ? "boldSystemFontOfSize:" : "systemFontOfSize:"),
                                                        (CGFloat)(index == 0 ? 13 : 11));
        if (font) SEND1(item->view, "setFont:", font);
        item->control = carbon_control_new(window, NULL, item->view, &box, FOUR('s', 't', 'x', 't'));
    }
    *out = window;
    return noErr;
}

/// Closes a sheet as if one of its buttons were pressed, or with no
/// command for 0: the sheet goes back into its window and is disposed of.
OSStatus carbon_CloseStandardSheet(WindowRef sheet, uint32_t command) CARBON_SYMBOL(CloseStandardSheet);
OSStatus carbon_CloseStandardSheet(WindowRef sheet, uint32_t command) {
    carbon_dialog *found = dialog_from(sheet);
    if (!found || !found->sheet) return paramErr;
    void *notify = found->notify;
    carbon_HideSheetWindow(sheet);
    carbon_DisposeDialog(sheet);
    if (command) carbon_process_command(command, NULL, NULL, 0, notify);
    return noErr;
}

static bool sheet_command(uint32_t command) {
    uint32_t button = command & 0xff;
    for (carbon_dialog *dialog = dialogs; dialog; dialog = dialog->next)
        if (dialog->sheet && dialog->window->visible && button >= 1 && button <= 3) {
            carbon_CloseStandardSheet(dialog->window, dialog->sheet_commands[button - 1]);
            break;
        }
    return true;
}
