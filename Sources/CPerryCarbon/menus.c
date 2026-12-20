// The Menu Manager over AppKit's menus: a Carbon menu is an NSMenu, its
// items NSMenuItems whose action sends their command as Carbon does. The
// menu bar is the application's main menu; the application menu
// (_NSAppleMenu) gets Quit at its end, as Carbon's does.

#include "PerryCarbon.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

typedef struct menu_property {
    struct menu_property *next;
    OSType creator, tag;
    uint32_t attributes;
    size_t size;
    uint8_t data[];
} menu_property;

typedef struct menu_item {
    id item;
    uint32_t command;
    bool enabled;
    // What the rest of the Menu Manager keeps for an item.
    uint32_t attributes, indent, encoding;
    uint16_t mark, key;
    uint8_t style, modifiers, iconType;
    bool virtualKey, iconDisabled, invalid;
    int16_t icon, glyph, fontID, hierID;
    struct carbon_menu *submenu;
    Handle iconHandle;
    unsigned long refCon;
    id font, attributed, viewClass;
    menu_property *properties;
} menu_item;

typedef struct carbon_menu {
    uint32_t magic;
    id menu;
    int16_t identifier;
    menu_item *items;
    size_t count;
    bool plain;   // a pop-up button's: its items choose, they don't send commands
    struct carbon_menu *next;
    int retains;
    uint32_t attributes, titleIconType, definitionType;
    int16_t width, height, fontID;
    uint16_t fontSize;
    bool sized, excludesMark, hierarchical;
    bool removed;   // DeleteMenu took it from the menu list
    bool apple;     // the Apple menu, whose title is the apple
    id quit;        // the application menu's Quit, after the program's items
    void *titleIcon, *definition;
} carbon_menu;

#define CARBON_MENU_MAGIC 0x4d454e55u   // 'MENU'

static MenuRef menus;

static MenuRef menu_from(void *pointer) {
    MenuRef menu = pointer;
    return menu && menu->magic == CARBON_MENU_MAGIC ? menu : NULL;
}

MenuRef carbon_menu_new(int16_t identifier, id title) {
    MenuRef menu = calloc(1, sizeof *menu);
    if (!menu) return NULL;
    menu->magic = CARBON_MENU_MAGIC;
    menu->identifier = identifier;
    menu->retains = 1;
    menu->menu = SEND1(SEND(CLASS("NSMenu"), "alloc"), "initWithTitle:", title ? title : carbon_string(""));
    // Carbon's items are enabled and disabled by the application, not by
    // asking their targets: a pop-up button's have no action to ask about.
    ((void (*)(id, SEL, signed char))objc_send)(menu->menu, SELECTOR("setAutoenablesItems:"), 0);
    menu->next = menus;
    menus = menu;
    return menu;
}

/// An item: its title, its command and its key, with Command unless the
/// modifiers say kMenuNoCommandModifier (8).
id carbon_menu_add(MenuRef menu, id title, uint32_t command, const char *key, uint32_t modifiers) {
    if (!(menu = menu_from(menu))) return NULL;
    menu_item *grown = realloc(menu->items, (menu->count + 1) * sizeof *grown);
    if (!grown) return NULL;
    menu->items = grown;
    bool separator = !title;
    id item;
    if (separator) {
        item = SEND(CLASS("NSMenuItem"), "separatorItem");
    } else {
        item = SEND(CLASS("NSMenuItem"), "alloc");
        item = ((id (*)(id, SEL, id, SEL, id))objc_send)(item, SELECTOR("initWithTitle:action:keyEquivalent:"), title,
                                                         menu->plain ? NULL : SELECTOR("perryCarbonPerform:"),
                                                         carbon_string(key && !(modifiers & 8) ? key : ""));
        if (!menu->plain) SEND1(item, "setTarget:", carbon_action_target());
        unsigned long mask = 1ul << 20;   // NSEventModifierFlagCommand
        if (modifiers & 1) mask |= 1ul << 17;   // kMenuShiftModifier
        if (modifiers & 2) mask |= 1ul << 19;   // kMenuOptionModifier
        if (modifiers & 4) mask |= 1ul << 18;   // kMenuControlModifier
        ((void (*)(id, SEL, unsigned long))objc_send)(item, SELECTOR("setKeyEquivalentModifierMask:"), mask);
    }
    long end = ((long (*)(id, SEL))objc_send)(menu->menu, SELECTOR("numberOfItems"));
    if (menu->quit && end > (long)menu->count) end = (long)menu->count;   // before Quit and its separator
    ((void (*)(id, SEL, id, long))objc_send)(menu->menu, SELECTOR("insertItem:atIndex:"), item, end);
    menu->items[menu->count] = (menu_item){item, command, true};
    menu->count++;
    if (!separator && !menu->plain) carbon_action_register(item, command, NULL, menu, (uint16_t)menu->count);
    return item;
}

void carbon_menu_set_plain(MenuRef menu) { if ((menu = menu_from(menu))) menu->plain = true; }

void carbon_menu_set_submenu(MenuRef menu, id item, MenuRef submenu) {
    if (!(menu = menu_from(menu)) || !(submenu = menu_from(submenu)) || !item) return;
    SEND1(item, "setSubmenu:", submenu->menu);
}

id carbon_menu_object(MenuRef menu) { return (menu = menu_from(menu)) ? menu->menu : NULL; }

static MenuRef menu_bar;

/// The menu bar: each of its items' submenus a menu of the bar.
void carbon_menu_bar_set(MenuRef bar) {
    if (!(bar = menu_from(bar))) return;
    menu_bar = bar;
    SEND1(carbon_application(), "setMainMenu:", bar->menu);
}

MenuRef carbon_GetMenuHandle(int16_t identifier) CARBON_SYMBOL(GetMenuHandle);
MenuRef carbon_GetMenuHandle(int16_t identifier) {
    for (MenuRef menu = menus; menu; menu = menu->next)
        if (menu->identifier == identifier && !menu->removed) return menu;
    return NULL;
}

// The system Help menu has no built-in items in this host. Applications
// may insert their own beginning at the first menu item.
OSStatus carbon_HMGetHelpMenu(MenuRef *out, uint16_t *first) CARBON_SYMBOL(HMGetHelpMenu);
OSStatus carbon_HMGetHelpMenu(MenuRef *out, uint16_t *first) {
    if (!out) return paramErr;
    const int16_t helpID = -16490;
    *out = carbon_GetMenuHandle(helpID);
    if (!*out) *out = carbon_menu_new(helpID, carbon_string("Help"));
    if (!*out) return memFullErr;
    if (first) *first = 1;
    return noErr;
}

MenuRef carbon_GetMenuRef(int16_t identifier) CARBON_SYMBOL(GetMenuRef);
MenuRef carbon_GetMenuRef(int16_t identifier) { return carbon_GetMenuHandle(identifier); }

/// A menu's event target. Menus have none of their own here: their events
/// go to the application's, as a menu's go on to it on a Mac; no menu, none.
void *carbon_GetMenuEventTarget(MenuRef menu) CARBON_SYMBOL(GetMenuEventTarget);
void *carbon_GetMenuEventTarget(MenuRef menu) { return menu_from(menu) ? carbon_application_target() : NULL; }

int16_t carbon_GetMenuID(MenuRef menu) CARBON_SYMBOL(GetMenuID);
int16_t carbon_GetMenuID(MenuRef menu) { return (menu = menu_from(menu)) ? menu->identifier : 0; }

/// The item with a command, in a menu and its submenus, or in every menu
/// for none.
static menu_item *find_command(MenuRef menu, uint32_t command) {
    for (MenuRef each = menu ? menu : menus; each; each = menu ? NULL : each->next)
        for (size_t index = 0; index < each->count; index++)
            if (each->items[index].command == command) return &each->items[index];
    return NULL;
}

static void enable(MenuRef menu, uint32_t command, bool enabled) {
    menu = menu_from(menu);
    for (MenuRef each = menu ? menu : menus; each; each = menu ? NULL : each->next)
        for (size_t index = 0; index < each->count; index++)
            if (each->items[index].command == command) {
                each->items[index].enabled = enabled;
                ((void (*)(id, SEL, signed char))objc_send)(each->items[index].item, SELECTOR("setEnabled:"), enabled ? 1 : 0);
            }
}

void carbon_EnableMenuCommand(MenuRef menu, uint32_t command) CARBON_SYMBOL(EnableMenuCommand);
void carbon_EnableMenuCommand(MenuRef menu, uint32_t command) { enable(menu, command, true); }

void carbon_DisableMenuCommand(MenuRef menu, uint32_t command) CARBON_SYMBOL(DisableMenuCommand);
void carbon_DisableMenuCommand(MenuRef menu, uint32_t command) { enable(menu, command, false); }

Boolean carbon_IsMenuCommandEnabled(MenuRef menu, uint32_t command) CARBON_SYMBOL(IsMenuCommandEnabled);
Boolean carbon_IsMenuCommandEnabled(MenuRef menu, uint32_t command) {
    menu_item *item = find_command(menu_from(menu), command);
    return item && item->enabled;
}

OSStatus carbon_GetMenuItemCommandID(MenuRef menu, uint16_t index, uint32_t *command) CARBON_SYMBOL(GetMenuItemCommandID);
OSStatus carbon_GetMenuItemCommandID(MenuRef menu, uint16_t index, uint32_t *command) {
    if (!(menu = menu_from(menu)) || !command || index == 0 || index > menu->count) return -5622;   // menuItemNotFoundErr
    *command = menu->items[index - 1].command;
    return noErr;
}

OSStatus carbon_SetMenuItemCommandID(MenuRef menu, uint16_t index, uint32_t command) CARBON_SYMBOL(SetMenuItemCommandID);
OSStatus carbon_SetMenuItemCommandID(MenuRef menu, uint16_t index, uint32_t command) {
    if (!(menu = menu_from(menu)) || index == 0 || index > menu->count) return -5622;
    menu->items[index - 1].command = command;
    carbon_action_register(menu->items[index - 1].item, command, NULL, menu, index);
    return noErr;
}

OSStatus carbon_GetIndMenuItemWithCommandID(MenuRef menu, uint32_t command, uint32_t instance, MenuRef *out, uint16_t *index)
    CARBON_SYMBOL(GetIndMenuItemWithCommandID);
OSStatus carbon_GetIndMenuItemWithCommandID(MenuRef menu, uint32_t command, uint32_t instance, MenuRef *out, uint16_t *index) {
    menu = menu_from(menu);
    uint32_t seen = 0;
    for (MenuRef each = menu ? menu : menus; each; each = menu ? NULL : each->next)
        for (size_t at = 0; at < each->count; at++)
            if (each->items[at].command == command && ++seen == (instance ? instance : 1)) {
                if (out) *out = each;
                if (index) *index = (uint16_t)(at + 1);
                return noErr;
            }
    return -5622;
}

OSStatus carbon_CreateNewMenu(int16_t identifier, uint32_t attributes, MenuRef *out) CARBON_SYMBOL(CreateNewMenu);
OSStatus carbon_CreateNewMenu(int16_t identifier, uint32_t attributes, MenuRef *out) {
    if (!out) return paramErr;
    *out = carbon_menu_new(identifier, NULL);
    if (*out) (*out)->attributes = attributes;
    return *out ? noErr : memFullErr;
}

/// The original way to make a menu, with a Pascal string for its title;
/// the Apple menu's (the apple, character 0x14) is AppKit's application
/// menu's here, so it is left untitled.
MenuRef carbon_NewMenu(int16_t identifier, ConstStr255Param title) CARBON_SYMBOL(NewMenu);
MenuRef carbon_NewMenu(int16_t identifier, ConstStr255Param title) {
    char text[256] = "";
    bool apple = title && title[0] == 1 && title[1] == 0x14;
    if (title && !apple) {
        memcpy(text, title + 1, title[0]);
        text[title[0]] = 0;
    }
    MenuRef menu = carbon_menu_new(identifier, carbon_string(text));
    if (menu) menu->apple = apple;
    return menu;
}

OSStatus carbon_SetMenuTitleWithCFString(MenuRef menu, id title) CARBON_SYMBOL(SetMenuTitleWithCFString);
OSStatus carbon_SetMenuTitleWithCFString(MenuRef menu, id title) {
    if (!(menu = menu_from(menu))) return paramErr;
    SEND1(menu->menu, "setTitle:", title);
    return noErr;
}

OSStatus carbon_AppendMenuItemTextWithCFString(MenuRef menu, id title, uint32_t attributes, uint32_t command, uint16_t *index)
    CARBON_SYMBOL(AppendMenuItemTextWithCFString);
OSStatus carbon_AppendMenuItemTextWithCFString(MenuRef menu, id title, uint32_t attributes, uint32_t command, uint16_t *index) {
    if (!(menu = menu_from(menu))) return paramErr;
    carbon_menu_add(menu, (attributes & 0x40) ? NULL : title, command, NULL, 0);   // kMenuItemAttrSeparator
    if (index) *index = (uint16_t)menu->count;
    return noErr;
}

static void renumber(MenuRef menu);
OSStatus carbon_DeleteMenuItems(MenuRef menu, uint16_t first, uint32_t count) CARBON_SYMBOL(DeleteMenuItems);

/// Where a menu is in the menu bar, from 1, or 0 if it isn't.
static uint16_t bar_index(MenuRef menu) {
    if (!menu_bar || !menu) return 0;
    for (size_t index = 0; index < menu_bar->count; index++)
        if (SEND(menu_bar->items[index].item, "submenu") == menu->menu) return (uint16_t)(index + 1);
    return 0;
}

static void move_item(MenuRef menu, size_t from, size_t to);

/// The Apple menu ends with Quit, as the application menu does on Mac OS X.
/// It isn't one of the program's items, which the Menu Manager counts.
static void add_quit(MenuRef menu) {
    if (!menu->apple || menu->quit) return;
    id info = SEND(SEND(CLASS("NSBundle"), "mainBundle"), "infoDictionary");
    id name = info ? SEND1(info, "objectForKey:", carbon_string("CFBundleName")) : NULL;
    const char *utf8 = name ? ((const char *(*)(id, SEL))objc_send)(name, SELECTOR("UTF8String")) : NULL;
    char title[256];
    snprintf(title, sizeof title, "Quit%s%s", utf8 && *utf8 ? " " : "", utf8 ? utf8 : "");
    id item = ((id (*)(id, SEL, id, SEL, id))objc_send)(SEND(CLASS("NSMenuItem"), "alloc"), SELECTOR("initWithTitle:action:keyEquivalent:"),
                                                        carbon_string(title), SELECTOR("perryCarbonPerform:"), carbon_string("q"));
    if (!item) return;
    SEND1(item, "setTarget:", carbon_action_target());
    ((void (*)(id, SEL, unsigned long))objc_send)(item, SELECTOR("setKeyEquivalentModifierMask:"), 1ul << 20);   // Command
    id last = menu->count ? menu->items[menu->count - 1].item : NULL;
    if (last && !((signed char (*)(id, SEL))objc_send)(last, SELECTOR("isSeparatorItem")))
        SEND1(menu->menu, "addItem:", SEND(CLASS("NSMenuItem"), "separatorItem"));
    SEND1(menu->menu, "addItem:", item);
    carbon_action_register(item, FOUR('q', 'u', 'i', 't'), NULL, NULL, 0);
    menu->quit = item;
}

/// Adds a menu to the menu bar, before the menu with an ID or at the end
/// for 0; -1 (hierMenu) adds a submenu or pop-up, which isn't in the bar.
void carbon_InsertMenu(MenuRef menu, int16_t before) CARBON_SYMBOL(InsertMenu);
void carbon_InsertMenu(MenuRef menu, int16_t before) {
    if (!(menu = menu_from(menu))) return;
    menu->removed = false;
    if (before == -1) {
        menu->hierarchical = true;
        // Items waiting for a submenu of this ID have it now.
        for (MenuRef each = menus; each; each = each->next)
            for (size_t index = 0; index < each->count; index++)
                if (each->items[index].hierID == menu->identifier && !each->items[index].submenu) {
                    each->items[index].submenu = menu;
                    SEND1(each->items[index].item, "setSubmenu:", menu->menu);
                }
        return;
    }
    if (!menu_bar) {
        menu_bar = carbon_menu_new(0, NULL);
        carbon_menu_bar_set(menu_bar);
    }
    if (bar_index(menu)) return;   // a menu is in the bar once
    add_quit(menu);
    id title = SEND(menu->menu, "title");
    id item = carbon_menu_add(menu_bar, title, 0, NULL, 0);
    carbon_menu_set_submenu(menu_bar, item, menu);
    uint16_t place = before ? bar_index(carbon_GetMenuHandle(before)) : 0;
    if (place) move_item(menu_bar, menu_bar->count - 1, place - 1u);
}

static void bar_remove(MenuRef menu) {
    uint16_t index = bar_index(menu);
    if (!index) return;
    SEND1(menu_bar->items[index - 1].item, "setSubmenu:", NULL);
    carbon_DeleteMenuItems(menu_bar, index, 1);
}

void carbon_DeleteMenu(int16_t identifier) CARBON_SYMBOL(DeleteMenu);
void carbon_DeleteMenu(int16_t identifier) {
    MenuRef menu = carbon_GetMenuHandle(identifier);
    if (!menu) return;
    menu->hierarchical = false;
    bar_remove(menu);
    menu->removed = true;
}

int16_t carbon_GetMBarHeight(void) CARBON_SYMBOL(GetMBarHeight);
int16_t carbon_GetMBarHeight(void) { return 22; }

void carbon_DrawMenuBar(void) CARBON_SYMBOL(DrawMenuBar);
void carbon_DrawMenuBar(void) {}

void carbon_InvalMenuBar(void) CARBON_SYMBOL(InvalMenuBar);
void carbon_InvalMenuBar(void) {}

void carbon_ClearMenuBar(void) CARBON_SYMBOL(ClearMenuBar);
void carbon_ClearMenuBar(void) {
    while (menu_bar && menu_bar->count) {
        SEND1(menu_bar->items[menu_bar->count - 1].item, "setSubmenu:", NULL);
        carbon_DeleteMenuItems(menu_bar, (uint16_t)menu_bar->count, 1);
    }
    for (MenuRef menu = menus; menu; menu = menu->next) menu->hierarchical = false;
}

int32_t carbon_MenuEvent(const EventRecord *event) CARBON_SYMBOL(MenuEvent);
int32_t carbon_MenuEvent(const EventRecord *event) {
    (void)event;
    return 0;
}

static int16_t the_menu;

/// AppKit hilites its own menu titles; which one a program hilited is kept
/// for it to ask about (TheMenu).
void carbon_HiliteMenu(int16_t identifier) CARBON_SYMBOL(HiliteMenu);
void carbon_HiliteMenu(int16_t identifier) { the_menu = identifier; }

// MARK: - Items by number

/// A Pascal string's text, in Mac OS Roman.
id carbon_pascal_string(const unsigned char *text) {
    char utf8[768];
    size_t out = 0;
    for (size_t index = 1; text && index <= text[0] && out + 4 < sizeof utf8; index++) {
        unsigned char c = text[index];
        uint16_t unit = c < 0x80 ? c : carbon_mac_roman[c - 0x80];
        if (unit < 0x80) utf8[out++] = (char)unit;
        else if (unit < 0x800) {
            utf8[out++] = (char)(0xC0 | unit >> 6);
            utf8[out++] = (char)(0x80 | (unit & 0x3F));
        } else {
            utf8[out++] = (char)(0xE0 | unit >> 12);
            utf8[out++] = (char)(0x80 | (unit >> 6 & 0x3F));
            utf8[out++] = (char)(0x80 | (unit & 0x3F));
        }
    }
    utf8[out] = 0;
    return carbon_string(utf8);
}

uint16_t carbon_CountMenuItems(MenuRef menu) CARBON_SYMBOL(CountMenuItems);
uint16_t carbon_CountMenuItems(MenuRef menu) { return (menu = menu_from(menu)) ? (uint16_t)menu->count : 0; }

uint16_t carbon_CountMItems(MenuRef menu) CARBON_SYMBOL(CountMItems);
uint16_t carbon_CountMItems(MenuRef menu) { return carbon_CountMenuItems(menu); }

static void item_forget(menu_item *item) {
    for (menu_property *property = item->properties, *next; property; property = next) {
        next = property->next;
        free(property);
    }
    item->properties = NULL;
    if (item->font) SEND(item->font, "release");
    if (item->attributed) SEND(item->attributed, "release");
    if (item->viewClass) SEND(item->viewClass, "release");
    item->font = item->attributed = item->viewClass = NULL;
}

/// The items' numbers as their actions know them, after items move.
static void renumber(MenuRef menu) {
    if (menu->plain) return;
    for (size_t index = 0; index < menu->count; index++)
        if (!((signed char (*)(id, SEL))objc_send)(menu->items[index].item, SELECTOR("isSeparatorItem")))
            carbon_action_register(menu->items[index].item, menu->items[index].command, NULL, menu, (uint16_t)(index + 1));
}

/// Moves an item from one place among its menu's to another.
static void move_item(MenuRef menu, size_t from, size_t to) {
    if (from == to || from >= menu->count || to >= menu->count) return;
    menu_item moved = menu->items[from];
    SEND(moved.item, "retain");
    ((void (*)(id, SEL, long))objc_send)(menu->menu, SELECTOR("removeItemAtIndex:"), (long)from);
    if (from < to) memmove(menu->items + from, menu->items + from + 1, (to - from) * sizeof moved);
    else memmove(menu->items + to + 1, menu->items + to, (from - to) * sizeof moved);
    menu->items[to] = moved;
    ((void (*)(id, SEL, id, long))objc_send)(menu->menu, SELECTOR("insertItem:atIndex:"), moved.item, (long)to);
    SEND(moved.item, "release");
    renumber(menu);
}

/// Removes `count` items from the 1-based `first` on.
OSStatus carbon_DeleteMenuItems(MenuRef menu, uint16_t first, uint32_t count) CARBON_SYMBOL(DeleteMenuItems);
OSStatus carbon_DeleteMenuItems(MenuRef menu, uint16_t first, uint32_t count) {
    if (!(menu = menu_from(menu))) return paramErr;
    if (first == 0 || first > menu->count) return count ? -5622 : noErr;   // menuItemNotFoundErr
    size_t start = first - 1u, end = start + count > menu->count ? menu->count : start + count;
    for (size_t index = end; index-- > start;) {
        item_forget(&menu->items[index]);
        ((void (*)(id, SEL, long))objc_send)(menu->menu, SELECTOR("removeItemAtIndex:"), (long)index);
    }
    memmove(menu->items + start, menu->items + end, (menu->count - end) * sizeof *menu->items);
    menu->count -= end - start;
    menu->sized = false;
    renumber(menu);
    return noErr;
}

void carbon_DeleteMenuItem(MenuRef menu, uint16_t item) CARBON_SYMBOL(DeleteMenuItem);
void carbon_DeleteMenuItem(MenuRef menu, uint16_t item) { carbon_DeleteMenuItems(menu, item, 1); }

/// The Menu Manager's first way to add items: `data` holds items parted by
/// ';' or return, each with its metacharacters: '(' before disables it,
/// "-" alone is a separator, "/x" is its Command key, and '^', '!' and '<'
/// give it an icon, a mark and a style, each with the character after.
void carbon_AppendMenu(MenuRef menu, ConstStr255Param data) CARBON_SYMBOL(AppendMenu);
void carbon_AppendMenu(MenuRef menu, ConstStr255Param data) {
    if (!(menu = menu_from(menu)) || !data) return;
    size_t length = data[0], start = 1;
    while (start <= length) {
        size_t end = start;
        while (end <= length && data[end] != ';' && data[end] != '\r') end++;
        unsigned char title[256] = {0};
        char key[2] = {0, 0};
        bool disabled = false;
        uint8_t mark = 0, style = 0, icon = 0;
        for (size_t index = start; index < end; index++) {
            unsigned char c = data[index];
            if (c == '(' && title[0] == 0) disabled = true;
            else if ((c == '/' || c == '^' || c == '!' || c == '<') && index + 1 < end) {
                unsigned char after = data[++index];
                if (c == '/') key[0] = (char)(after | 0x20);
                else if (c == '!') mark = after;
                else if (c == '^') icon = (uint8_t)(after - '0');
                else style |= after == 'B' ? 1 : after == 'I' ? 2 : after == 'U' ? 4 : after == 'O' ? 8 : after == 'S' ? 16 : 0;
            } else title[++title[0]] = c;
        }
        bool separator = title[0] == 1 && title[1] == '-';
        id item = carbon_menu_add(menu, separator ? NULL : carbon_pascal_string(title), 0, key[0] ? key : NULL, 0);
        if (item) {
            menu_item *made = &menu->items[menu->count - 1];
            made->style = style;
            made->icon = icon;
            if (mark) {
                made->mark = mark;
                ((void (*)(id, SEL, long))objc_send)(item, SELECTOR("setState:"), 1);
            }
            // A separator is a line of its own, which Mac OS 9.2.2 has as a disabled "-".
            if (disabled || separator) {
                made->enabled = false;
                if (!separator) ((void (*)(id, SEL, signed char))objc_send)(item, SELECTOR("setEnabled:"), 0);
            }
        }
        start = end + 1;
    }
}

/// An item of the text, metacharacters and all.
void carbon_AppendMenuItemText(MenuRef menu, ConstStr255Param text) CARBON_SYMBOL(AppendMenuItemText);
void carbon_AppendMenuItemText(MenuRef menu, ConstStr255Param text) {
    if ((menu = menu_from(menu)) && text) carbon_menu_add(menu, carbon_pascal_string(text), 0, NULL, 0);
}

void carbon_GetMenuItemText(MenuRef menu, uint16_t item, unsigned char *text) CARBON_SYMBOL(GetMenuItemText);
void carbon_GetMenuItemText(MenuRef menu, uint16_t item, unsigned char *text) {
    if (!text) return;
    text[0] = 0;
    if (!(menu = menu_from(menu)) || item == 0 || item > menu->count) return;
    if (((signed char (*)(id, SEL))objc_send)(menu->items[item - 1].item, SELECTOR("isSeparatorItem"))) {
        text[0] = 1;
        text[1] = '-';
        return;
    }
    const char *utf8 = ((const char *(*)(id, SEL))objc_send)(SEND(menu->items[item - 1].item, "title"), SELECTOR("UTF8String"));
    for (size_t index = 0; utf8 && utf8[index] && text[0] < 255; index++) text[++text[0]] = (unsigned char)utf8[index];
}

void carbon_SetMenuItemText(MenuRef menu, uint16_t item, ConstStr255Param text) CARBON_SYMBOL(SetMenuItemText);
void carbon_SetMenuItemText(MenuRef menu, uint16_t item, ConstStr255Param text) {
    if (!(menu = menu_from(menu)) || item == 0 || item > menu->count || !text) return;
    SEND1(menu->items[item - 1].item, "setTitle:", carbon_pascal_string(text));
}

OSStatus carbon_SetMenuItemTextWithCFString(MenuRef menu, uint16_t item, id text) CARBON_SYMBOL(SetMenuItemTextWithCFString);
OSStatus carbon_SetMenuItemTextWithCFString(MenuRef menu, uint16_t item, id text) {
    if (!(menu = menu_from(menu)) || !text) return paramErr;
    if (item == 0 || item > menu->count) return -5622;   // menuItemNotFoundErr
    SEND1(menu->items[item - 1].item, "setTitle:", text);
    return noErr;
}

OSStatus carbon_CopyMenuItemTextAsCFString(MenuRef menu, uint16_t item, id *text) CARBON_SYMBOL(CopyMenuItemTextAsCFString);
OSStatus carbon_CopyMenuItemTextAsCFString(MenuRef menu, uint16_t item, id *text) {
    if (!(menu = menu_from(menu)) || !text) return paramErr;
    if (item == 0 || item > menu->count) return -5622;   // menuItemNotFoundErr
    *text = SEND(SEND(menu->items[item - 1].item, "title"), "copy");
    return noErr;
}

// MARK: - Items by their number

/// Enables or disables the 1-based item, or every item for 0, as a
/// disabled menu's are.
static void enable_item(MenuRef menu, uint16_t item, bool enabled) {
    if (!(menu = menu_from(menu)) || item > menu->count) return;
    for (size_t index = item ? item - 1u : 0; index < (item ? item : menu->count); index++) {
        menu->items[index].enabled = enabled;
        ((void (*)(id, SEL, signed char))objc_send)(menu->items[index].item, SELECTOR("setEnabled:"), enabled ? 1 : 0);
    }
}

void carbon_EnableMenuItem(MenuRef menu, uint16_t item) CARBON_SYMBOL(EnableMenuItem);
void carbon_EnableMenuItem(MenuRef menu, uint16_t item) { enable_item(menu, item, true); }

void carbon_DisableMenuItem(MenuRef menu, uint16_t item) CARBON_SYMBOL(DisableMenuItem);
void carbon_DisableMenuItem(MenuRef menu, uint16_t item) { enable_item(menu, item, false); }

Boolean carbon_IsMenuItemEnabled(MenuRef menu, uint16_t item) CARBON_SYMBOL(IsMenuItemEnabled);
Boolean carbon_IsMenuItemEnabled(MenuRef menu, uint16_t item) {
    if (!(menu = menu_from(menu)) || item > menu->count) return false;
    if (item) return menu->items[item - 1].enabled;
    for (size_t index = 0; index < menu->count; index++)
        if (menu->items[index].enabled) return true;
    return menu->count == 0;
}

/// The item's check mark.
void carbon_CheckMenuItem(MenuRef menu, uint16_t item, Boolean checked) CARBON_SYMBOL(CheckMenuItem);
void carbon_CheckMenuItem(MenuRef menu, uint16_t item, Boolean checked) {
    if (!(menu = menu_from(menu)) || item == 0 || item > menu->count) return;
    ((void (*)(id, SEL, long))objc_send)(menu->items[item - 1].item, SELECTOR("setState:"), checked ? 1 : 0);
}

void carbon_MacCheckMenuItem(MenuRef menu, uint16_t item, Boolean checked) CARBON_SYMBOL(MacCheckMenuItem);
void carbon_MacCheckMenuItem(MenuRef menu, uint16_t item, Boolean checked) { carbon_CheckMenuItem(menu, item, checked); }

/// The item's mark: a character, the check mark's (18) among them, or 0
/// for none.
void carbon_SetItemMark(MenuRef menu, uint16_t item, uint16_t mark) CARBON_SYMBOL(SetItemMark);
void carbon_SetItemMark(MenuRef menu, uint16_t item, uint16_t mark) {
    if (!(menu = menu_from(menu)) || item == 0 || item > menu->count) return;
    menu->items[item - 1].mark = mark;
    carbon_CheckMenuItem(menu, item, mark != 0);
}

void carbon_GetItemMark(MenuRef menu, uint16_t item, uint16_t *mark) CARBON_SYMBOL(GetItemMark);
void carbon_GetItemMark(MenuRef menu, uint16_t item, uint16_t *mark) {
    if (!mark) return;
    *mark = 0;
    if (!(menu = menu_from(menu)) || item == 0 || item > menu->count) return;
    if (((long (*)(id, SEL))objc_send)(menu->items[item - 1].item, SELECTOR("state")))
        *mark = menu->items[item - 1].mark ? menu->items[item - 1].mark : 18;   // checkMark
}

// MARK: - The rest of the Menu Manager

enum {
    menuPropertyInvalidErr = -5603, menuPropertyNotFoundErr = -5604, menuNotFoundErr = -5620,
    menuUsesSystemDefErr = -5621, menuItemNotFoundErr = -5622, menuInvalidErr = -5623,
    resNotFoundErr = -192,
};

Handle carbon_GetResource(OSType type, int16_t identifier) __asm__("_GetResource");
int16_t carbon_CountResources(OSType type) __asm__("_CountResources");
Handle carbon_GetIndResource(OSType type, int16_t index) __asm__("_GetIndResource");
void carbon_GetResInfo(Handle resource, int16_t *identifier, OSType *type, unsigned char *name) __asm__("_GetResInfo");
void carbon_GetFNum(const unsigned char *name, int16_t *family) __asm__("_GetFNum");
OSStatus carbon_GetEventParameter(void *event, OSType name, OSType type, OSType *actualType, uint32_t size, uint32_t *actualSize, void *data)
    __asm__("_GetEventParameter");
uint32_t carbon_GetEventClass(void *event) __asm__("_GetEventClass");
uint32_t carbon_GetEventKind(void *event) __asm__("_GetEventKind");

static Handle handle_new(long size) {
    Handle (*make)(long) = (Handle (*)(long))carbon_function(CORESERVICES, "_NewHandleClear");
    return make ? make(size) : NULL;
}

static long handle_size(Handle handle) {
    long (*size)(Handle) = (long (*)(Handle))carbon_function(CORESERVICES, "_GetHandleSize");
    return handle && size ? size(handle) : 0;
}

static void handle_dispose(Handle handle) {
    void (*dispose)(Handle) = (void (*)(Handle))carbon_function(CORESERVICES, "_DisposeHandle");
    if (handle && dispose) dispose(handle);
}

static menu_item *item_at(MenuRef menu, uint16_t item) {
    return (menu = menu_from(menu)) && item >= 1 && item <= menu->count ? &menu->items[item - 1] : NULL;
}

static bool is_separator(menu_item *item) {
    return ((signed char (*)(id, SEL))objc_send)(item->item, SELECTOR("isSeparatorItem")) != 0;
}

static void pascal_from(id string, unsigned char *out) {
    const char *utf8 = string ? ((const char *(*)(id, SEL))objc_send)(string, SELECTOR("UTF8String")) : NULL;
    size_t length = utf8 ? strlen(utf8) : 0;
    if (length > 255) length = 255;
    out[0] = (unsigned char)length;
    if (length) memcpy(out + 1, utf8, length);
}

// MARK: Lifetime

Boolean carbon_IsValidMenu(MenuRef menu) CARBON_SYMBOL(IsValidMenu);
Boolean carbon_IsValidMenu(MenuRef menu) {
    for (MenuRef each = menus; each; each = each->next)
        if (each == menu) return 1;
    return 0;
}

OSStatus carbon_RetainMenu(MenuRef menu) CARBON_SYMBOL(RetainMenu);
OSStatus carbon_RetainMenu(MenuRef menu) {
    if (!carbon_IsValidMenu(menu)) return menuInvalidErr;
    menu->retains++;
    return noErr;
}

unsigned long carbon_GetMenuRetainCount(MenuRef menu) CARBON_SYMBOL(GetMenuRetainCount);
unsigned long carbon_GetMenuRetainCount(MenuRef menu) { return carbon_IsValidMenu(menu) ? (unsigned long)menu->retains : 0; }

static void menu_free(MenuRef menu) {
    bar_remove(menu);
    // No item keeps it as its submenu.
    for (MenuRef each = menus; each; each = each->next)
        for (size_t index = 0; index < each->count; index++)
            if (each->items[index].submenu == menu) {
                each->items[index].submenu = NULL;
                SEND1(each->items[index].item, "setSubmenu:", NULL);
            }
    for (size_t index = 0; index < menu->count; index++) item_forget(&menu->items[index]);
    for (MenuRef *link = &menus; *link; link = &(*link)->next)
        if (*link == menu) { *link = menu->next; break; }
    if (menu == menu_bar) menu_bar = NULL;
    SEND(menu->menu, "release");
    free(menu->items);
    menu->magic = 0;
    free(menu);
}

OSStatus carbon_ReleaseMenu(MenuRef menu) CARBON_SYMBOL(ReleaseMenu);
OSStatus carbon_ReleaseMenu(MenuRef menu) {
    if (!carbon_IsValidMenu(menu)) return menuInvalidErr;
    if (--menu->retains <= 0) menu_free(menu);
    return noErr;
}

void carbon_DisposeMenu(MenuRef menu) CARBON_SYMBOL(DisposeMenu);
void carbon_DisposeMenu(MenuRef menu) { carbon_ReleaseMenu(menu); }

// MARK: Menus' own state

void carbon_SetMenuID(MenuRef menu, int16_t identifier) CARBON_SYMBOL(SetMenuID);
void carbon_SetMenuID(MenuRef menu, int16_t identifier) { if ((menu = menu_from(menu))) menu->identifier = identifier; }

OSStatus carbon_GetMenuAttributes(MenuRef menu, uint32_t *attributes) CARBON_SYMBOL(GetMenuAttributes);
OSStatus carbon_GetMenuAttributes(MenuRef menu, uint32_t *attributes) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (!attributes) return paramErr;
    *attributes = menu->attributes;
    return noErr;
}

OSStatus carbon_ChangeMenuAttributes(MenuRef menu, uint32_t set, uint32_t clear) CARBON_SYMBOL(ChangeMenuAttributes);
OSStatus carbon_ChangeMenuAttributes(MenuRef menu, uint32_t set, uint32_t clear) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    menu->attributes = (menu->attributes | set) & ~clear;
    // kMenuAttrHidden: a menu in the bar that isn't shown.
    uint16_t index = bar_index(menu);
    if (index) ((void (*)(id, SEL, signed char))objc_send)(menu_bar->items[index - 1].item, SELECTOR("setHidden:"), (menu->attributes & 2) != 0);
    return noErr;
}

unsigned char *carbon_GetMenuTitle(MenuRef menu, unsigned char *title) CARBON_SYMBOL(GetMenuTitle);
unsigned char *carbon_GetMenuTitle(MenuRef menu, unsigned char *title) {
    if (!title) return NULL;
    title[0] = 0;
    if ((menu = menu_from(menu))) pascal_from(SEND(menu->menu, "title"), title);
    return title;
}

static void retitle(MenuRef menu, id title) {
    SEND1(menu->menu, "setTitle:", title);
    uint16_t index = bar_index(menu);
    if (index) SEND1(menu_bar->items[index - 1].item, "setTitle:", title);
}

OSStatus carbon_SetMenuTitle(MenuRef menu, ConstStr255Param title) CARBON_SYMBOL(SetMenuTitle);
OSStatus carbon_SetMenuTitle(MenuRef menu, ConstStr255Param title) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (!title) return paramErr;
    retitle(menu, carbon_pascal_string(title));
    return noErr;
}

OSStatus carbon_CopyMenuTitleAsCFString(MenuRef menu, id *title) CARBON_SYMBOL(CopyMenuTitleAsCFString);
OSStatus carbon_CopyMenuTitleAsCFString(MenuRef menu, id *title) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (!title) return paramErr;
    *title = SEND(SEND(menu->menu, "title"), "copy");
    return noErr;
}

OSStatus carbon_SetMenuTitleIcon(MenuRef menu, uint32_t type, void *icon) CARBON_SYMBOL(SetMenuTitleIcon);
OSStatus carbon_SetMenuTitleIcon(MenuRef menu, uint32_t type, void *icon) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    menu->titleIconType = icon ? type : 0;
    menu->titleIcon = icon;
    return noErr;
}

OSStatus carbon_GetMenuTitleIcon(MenuRef menu, uint32_t *type, void **icon) CARBON_SYMBOL(GetMenuTitleIcon);
OSStatus carbon_GetMenuTitleIcon(MenuRef menu, uint32_t *type, void **icon) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (type) *type = menu->titleIconType;
    if (icon) *icon = menu->titleIcon;
    return noErr;
}

/// A menu's size as it would be drawn: its widest item's text at the menu
/// font's width, a row for each item and a shorter one for a separator.
void carbon_CalcMenuSize(MenuRef menu) CARBON_SYMBOL(CalcMenuSize);
void carbon_CalcMenuSize(MenuRef menu) {
    if (!(menu = menu_from(menu))) return;
    long width = 0, height = 0;
    for (size_t index = 0; index < menu->count; index++) {
        menu_item *item = &menu->items[index];
        if (is_separator(item)) { height += 12; continue; }
        height += 18;
        long length = ((long (*)(id, SEL))objc_send)(SEND(item->item, "title"), SELECTOR("length"));
        long wide = 21 + length * 7 + item->indent * 12 + (item->key ? 40 : 0) + (item->submenu ? 16 : 0) + 15;
        if (menu->excludesMark) wide -= 12;
        if (wide > width) width = wide;
    }
    menu->width = (int16_t)(width > 32767 ? 32767 : width);
    menu->height = (int16_t)(height > 32767 ? 32767 : height);
    menu->sized = true;
}

int16_t carbon_GetMenuWidth(MenuRef menu) CARBON_SYMBOL(GetMenuWidth);
int16_t carbon_GetMenuWidth(MenuRef menu) {
    if (!(menu = menu_from(menu))) return 0;
    if (!menu->sized) carbon_CalcMenuSize(menu);
    return menu->width;
}

int16_t carbon_GetMenuHeight(MenuRef menu) CARBON_SYMBOL(GetMenuHeight);
int16_t carbon_GetMenuHeight(MenuRef menu) {
    if (!(menu = menu_from(menu))) return 0;
    if (!menu->sized) carbon_CalcMenuSize(menu);
    return menu->height;
}

void carbon_SetMenuWidth(MenuRef menu, int16_t width) CARBON_SYMBOL(SetMenuWidth);
void carbon_SetMenuWidth(MenuRef menu, int16_t width) {
    if (!(menu = menu_from(menu))) return;
    if (!menu->sized) carbon_CalcMenuSize(menu);
    menu->width = width;
}

void carbon_SetMenuHeight(MenuRef menu, int16_t height) CARBON_SYMBOL(SetMenuHeight);
void carbon_SetMenuHeight(MenuRef menu, int16_t height) {
    if (!(menu = menu_from(menu))) return;
    if (!menu->sized) carbon_CalcMenuSize(menu);
    menu->height = height;
}

OSStatus carbon_InvalidateMenuSize(MenuRef menu) CARBON_SYMBOL(InvalidateMenuSize);
OSStatus carbon_InvalidateMenuSize(MenuRef menu) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    menu->sized = false;
    return noErr;
}

Boolean carbon_IsMenuSizeInvalid(MenuRef menu) CARBON_SYMBOL(IsMenuSizeInvalid);
Boolean carbon_IsMenuSizeInvalid(MenuRef menu) { return (menu = menu_from(menu)) && !menu->sized; }

OSStatus carbon_SetMenuFont(MenuRef menu, int16_t fontID, uint16_t size) CARBON_SYMBOL(SetMenuFont);
OSStatus carbon_SetMenuFont(MenuRef menu, int16_t fontID, uint16_t size) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    menu->fontID = fontID;
    menu->fontSize = size;
    menu->sized = false;
    return noErr;
}

OSStatus carbon_GetMenuFont(MenuRef menu, int16_t *fontID, uint16_t *size) CARBON_SYMBOL(GetMenuFont);
OSStatus carbon_GetMenuFont(MenuRef menu, int16_t *fontID, uint16_t *size) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (fontID) *fontID = menu->fontID;
    if (size) *size = menu->fontSize;
    return noErr;
}

OSStatus carbon_SetMenuExcludesMarkColumn(MenuRef menu, Boolean excludes) CARBON_SYMBOL(SetMenuExcludesMarkColumn);
OSStatus carbon_SetMenuExcludesMarkColumn(MenuRef menu, Boolean excludes) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    menu->excludesMark = excludes != 0;
    menu->sized = false;
    return noErr;
}

Boolean carbon_GetMenuExcludesMarkColumn(MenuRef menu) CARBON_SYMBOL(GetMenuExcludesMarkColumn);
Boolean carbon_GetMenuExcludesMarkColumn(MenuRef menu) { return (menu = menu_from(menu)) && menu->excludesMark; }

/// What a menu is being shown as, which is nothing outside tracking:
/// AppKit tracks its menus and tells nobody.
OSStatus carbon_GetMenuType(MenuRef menu, uint16_t *type) CARBON_SYMBOL(GetMenuType);
OSStatus carbon_GetMenuType(MenuRef menu, uint16_t *type) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (!type) return paramErr;
    *type = bar_index(menu) ? 0 : menu->hierarchical ? 3 : 1;   // pull-down, hierarchical, pop-up
    return noErr;
}

OSStatus carbon_GetMenuTrackingData(MenuRef menu, void *data) CARBON_SYMBOL(GetMenuTrackingData);
OSStatus carbon_GetMenuTrackingData(MenuRef menu, void *data) {
    (void)data;
    return menu && !menu_from(menu) ? menuInvalidErr : menuNotFoundErr;   // no menu is open
}

OSStatus carbon_CancelMenuTracking(MenuRef root, Boolean immediate, uint32_t reason) CARBON_SYMBOL(CancelMenuTracking);
OSStatus carbon_CancelMenuTracking(MenuRef root, Boolean immediate, uint32_t reason) {
    (void)immediate; (void)reason;
    if (!(root = menu_from(root))) return menuInvalidErr;
    SEND(root->menu, "cancelTracking");
    return noErr;
}

typedef struct { uint32_t type; void *definition; } MenuDefSpec;

OSStatus carbon_SetMenuDefinition(MenuRef menu, const MenuDefSpec *spec) CARBON_SYMBOL(SetMenuDefinition);
OSStatus carbon_SetMenuDefinition(MenuRef menu, const MenuDefSpec *spec) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (!spec) return paramErr;
    menu->definitionType = spec->type;
    menu->definition = spec->definition;
    return noErr;
}

OSStatus carbon_GetMenuDefinition(MenuRef menu, MenuDefSpec *spec) CARBON_SYMBOL(GetMenuDefinition);
OSStatus carbon_GetMenuDefinition(MenuRef menu, MenuDefSpec *spec) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (!spec) return paramErr;
    if (!menu->definition) return menuUsesSystemDefErr;
    spec->type = menu->definitionType;
    spec->definition = menu->definition;
    return noErr;
}

/// A menu drawn by the program's own definition: AppKit draws every menu,
/// so the definition is kept and the menu is a standard one.
OSStatus carbon_CreateCustomMenu(const MenuDefSpec *spec, int16_t identifier, uint32_t attributes, MenuRef *out) CARBON_SYMBOL(CreateCustomMenu);
OSStatus carbon_CreateCustomMenu(const MenuDefSpec *spec, int16_t identifier, uint32_t attributes, MenuRef *out) {
    if (!spec || !out) return paramErr;
    OSStatus status = carbon_CreateNewMenu(identifier, attributes, out);
    if (status == noErr) carbon_SetMenuDefinition(*out, spec);
    return status;
}

static struct { int16_t identifier; MenuDefSpec spec; } definitions[64];
static int definition_count;

OSStatus carbon_RegisterMenuDefinition(int16_t identifier, const MenuDefSpec *spec) CARBON_SYMBOL(RegisterMenuDefinition);
OSStatus carbon_RegisterMenuDefinition(int16_t identifier, const MenuDefSpec *spec) {
    if (!spec) return paramErr;
    for (int index = 0; index < definition_count; index++)
        if (definitions[index].identifier == identifier) { definitions[index].spec = *spec; return noErr; }
    if (definition_count == 64) return memFullErr;
    definitions[definition_count].identifier = identifier;
    definitions[definition_count++].spec = *spec;
    return noErr;
}

void carbon_InvokeMenuDefUPP(int16_t message, MenuRef menu, Rect *rect, Point hit, int16_t *item, void *upp) CARBON_SYMBOL(InvokeMenuDefUPP);
void carbon_InvokeMenuDefUPP(int16_t message, MenuRef menu, Rect *rect, Point hit, int16_t *item, void *upp) {
    if (upp) ((void (*)(int16_t, MenuRef, Rect *, Point, int16_t *))upp)(message, menu, rect, hit, item);
}

// Drawing a menu's background and scrolling its image are for definitions
// that draw: nothing here draws a menu but AppKit.
OSStatus carbon_EraseMenuBackground(MenuRef menu, const Rect *rect, void *context) CARBON_SYMBOL(EraseMenuBackground);
OSStatus carbon_EraseMenuBackground(MenuRef menu, const Rect *rect, void *context) {
    (void)rect; (void)context;
    return menu_from(menu) ? noErr : menuInvalidErr;
}

OSStatus carbon_ScrollMenuImage(MenuRef menu, const Rect *rect, int h, int v, void *context) CARBON_SYMBOL(ScrollMenuImage);
OSStatus carbon_ScrollMenuImage(MenuRef menu, const Rect *rect, int h, int v, void *context) {
    (void)rect; (void)h; (void)v; (void)context;
    return menu_from(menu) ? noErr : menuInvalidErr;
}

// MARK: Adding items

/// Puts the item last added after the 1-based `after` (0: first).
static uint16_t place_last(MenuRef menu, uint16_t after) {
    size_t to = after >= menu->count ? menu->count - 1 : after;
    move_item(menu, menu->count - 1, to);
    menu->sized = false;
    return (uint16_t)(to + 1);
}

OSStatus carbon_InsertMenuItemTextWithCFString(MenuRef menu, id text, uint16_t after, uint32_t attributes, uint32_t command)
    CARBON_SYMBOL(InsertMenuItemTextWithCFString);
OSStatus carbon_InsertMenuItemTextWithCFString(MenuRef menu, id text, uint16_t after, uint32_t attributes, uint32_t command) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    size_t before = menu->count;
    carbon_menu_add(menu, (attributes & 0x40) ? NULL : (text ? text : carbon_string("")), command, NULL, 0);
    if (menu->count == before) return memFullErr;
    menu->items[menu->count - 1].attributes = attributes;
    if (attributes & 1) {   // kMenuItemAttrDisabled
        menu->items[menu->count - 1].enabled = false;
        ((void (*)(id, SEL, signed char))objc_send)(menu->items[menu->count - 1].item, SELECTOR("setEnabled:"), 0);
    }
    if (attributes & 0x80) ((void (*)(id, SEL, signed char))objc_send)(menu->items[menu->count - 1].item, SELECTOR("setHidden:"), 1);
    place_last(menu, after);
    return noErr;
}

/// An item of the text, taken as it is.
OSStatus carbon_InsertMenuItemText(MenuRef menu, ConstStr255Param text, uint16_t after) CARBON_SYMBOL(InsertMenuItemText);
OSStatus carbon_InsertMenuItemText(MenuRef menu, ConstStr255Param text, uint16_t after) {
    if (!text) return paramErr;
    return carbon_InsertMenuItemTextWithCFString(menu, carbon_pascal_string(text), after, 0, 0);
}

/// Items from text with its metacharacters, as AppendMenu reads them.
void carbon_InsertMenuItem(MenuRef menu, ConstStr255Param text, uint16_t after) CARBON_SYMBOL(InsertMenuItem);
void carbon_InsertMenuItem(MenuRef menu, ConstStr255Param text, uint16_t after) {
    if (!(menu = menu_from(menu)) || !text) return;
    size_t before = menu->count;
    carbon_AppendMenu(menu, text);
    for (size_t added = menu->count - before; added > 0 && after < menu->count - 1; added--) move_item(menu, menu->count - 1, after);
    menu->sized = false;
}

static id font_families(void) {
    return SEND(SEND(CLASS("NSFontManager"), "sharedFontManager"), "availableFontFamilies");
}

/// The names of the resources of a type, each an item: the fonts for
/// 'FONT' and 'FOND', which are the system's, and nothing for 'DRVR',
/// there being no desk accessories.
static void resource_menu(MenuRef menu, OSType type, uint16_t after, bool append) {
    if (!(menu = menu_from(menu))) return;
    if (type == FOUR('D', 'R', 'V', 'R')) return;
    if (type == FOUR('F', 'O', 'N', 'T') || type == FOUR('F', 'O', 'N', 'D')) {
        id families = font_families();
        long count = families ? ((long (*)(id, SEL))objc_send)(families, SELECTOR("count")) : 0;
        for (long index = 0; index < count; index++) {
            id name = ((id (*)(id, SEL, long))objc_send)(families, SELECTOR("objectAtIndex:"), index);
            carbon_menu_add(menu, name, 0, NULL, 0);
            if (!append) after = place_last(menu, after);
        }
        return;
    }
    int16_t count = carbon_CountResources(type);
    for (int16_t index = 1; index <= count; index++) {
        Handle resource = carbon_GetIndResource(type, index);
        if (!resource) continue;
        int16_t identifier = 0;
        OSType found = 0;
        unsigned char name[256] = {0};
        carbon_GetResInfo(resource, &identifier, &found, name);
        if (!name[0] || name[1] == '.' || name[1] == '%') continue;   // unnamed, or hidden by its name
        carbon_menu_add(menu, carbon_pascal_string(name), 0, NULL, 0);
        if (!append) after = place_last(menu, after);
    }
}

void carbon_AppendResMenu(MenuRef menu, OSType type) CARBON_SYMBOL(AppendResMenu);
void carbon_AppendResMenu(MenuRef menu, OSType type) { resource_menu(menu, type, 0, true); }

void carbon_InsertResMenu(MenuRef menu, OSType type, uint16_t after) CARBON_SYMBOL(InsertResMenu);
void carbon_InsertResMenu(MenuRef menu, OSType type, uint16_t after) { resource_menu(menu, type, after, false); }

void carbon_InsertFontResMenu(MenuRef menu, uint16_t after, int16_t script) CARBON_SYMBOL(InsertFontResMenu);
void carbon_InsertFontResMenu(MenuRef menu, uint16_t after, int16_t script) {
    (void)script;
    resource_menu(menu, FOUR('F', 'O', 'N', 'D'), after, false);
}

void carbon_InsertIntlResMenu(MenuRef menu, OSType type, uint16_t after, int16_t script) CARBON_SYMBOL(InsertIntlResMenu);
void carbon_InsertIntlResMenu(MenuRef menu, OSType type, uint16_t after, int16_t script) {
    (void)script;
    resource_menu(menu, type, after, false);
}

static struct { MenuRef menu; uint16_t first, count; } font_menus[16];
static int font_menu_count;

OSStatus carbon_CreateStandardFontMenu(MenuRef menu, uint16_t after, int16_t firstHierID, uint32_t options, unsigned long *hierCount)
    CARBON_SYMBOL(CreateStandardFontMenu);
OSStatus carbon_CreateStandardFontMenu(MenuRef menu, uint16_t after, int16_t firstHierID, uint32_t options, unsigned long *hierCount) {
    (void)firstHierID; (void)options;
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    size_t before = menu->count;
    resource_menu(menu, FOUR('F', 'O', 'N', 'D'), after, false);
    if (hierCount) *hierCount = 0;   // the families' styles aren't given submenus
    int slot = 0;
    while (slot < font_menu_count && font_menus[slot].menu != menu) slot++;
    if (slot == font_menu_count && font_menu_count < 16) font_menu_count++;
    if (slot < 16) {
        font_menus[slot].menu = menu;
        font_menus[slot].first = (uint16_t)(after + 1);
        font_menus[slot].count = (uint16_t)(menu->count - before);
    }
    return noErr;
}

OSStatus carbon_UpdateStandardFontMenu(MenuRef menu, unsigned long *hierCount) CARBON_SYMBOL(UpdateStandardFontMenu);
OSStatus carbon_UpdateStandardFontMenu(MenuRef menu, unsigned long *hierCount) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    for (int slot = 0; slot < font_menu_count; slot++)
        if (font_menus[slot].menu == menu) {
            uint16_t first = font_menus[slot].first;
            carbon_DeleteMenuItems(menu, first, font_menus[slot].count);
            return carbon_CreateStandardFontMenu(menu, (uint16_t)(first - 1), 0, 0, hierCount);
        }
    return paramErr;   // not a menu the fonts were put in
}

OSStatus carbon_GetFontFamilyFromMenuSelection(MenuRef menu, uint16_t item, int16_t *family, int16_t *style) CARBON_SYMBOL(GetFontFamilyFromMenuSelection);
OSStatus carbon_GetFontFamilyFromMenuSelection(MenuRef menu, uint16_t item, int16_t *family, int16_t *style) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    unsigned char name[256];
    pascal_from(SEND(found->item, "title"), name);
    int16_t identifier = 0;
    carbon_GetFNum(name, &identifier);
    if (!identifier && !(name[0] == 6 && !memcmp(name + 1, "System", 6))) return menuItemNotFoundErr;
    if (family) *family = identifier;
    if (style) *style = 0;
    return noErr;
}

OSStatus carbon_CopyMenuItems(MenuRef source, uint16_t first, unsigned long count, MenuRef destination, uint16_t after) CARBON_SYMBOL(CopyMenuItems);
OSStatus carbon_CopyMenuItems(MenuRef source, uint16_t first, unsigned long count, MenuRef destination, uint16_t after) {
    if (!(source = menu_from(source)) || !(destination = menu_from(destination))) return menuInvalidErr;
    if (first < 1 || first + count - 1 > source->count) return menuItemNotFoundErr;
    for (unsigned long offset = 0; offset < count; offset++) {
        // Read by number each time: adding to the same menu moves its items.
        size_t at = first - 1 + offset + (source == destination && after < first ? offset : 0);
        menu_item from = source->items[at];
        bool separator = is_separator(&from);
        size_t before = destination->count;
        carbon_menu_add(destination, separator ? NULL : SEND(from.item, "title"), from.command, NULL, 0);
        if (destination->count == before) return memFullErr;
        menu_item *made = &destination->items[destination->count - 1];
        id object = made->item;
        *made = from;
        made->item = object;
        made->properties = NULL;
        made->font = made->attributed = made->viewClass = NULL;
        for (menu_property *property = from.properties; property; property = property->next) {
            menu_property *copy = malloc(sizeof *copy + property->size);
            if (!copy) break;
            memcpy(copy, property, sizeof *copy + property->size);
            copy->next = made->properties;
            made->properties = copy;
        }
        if (from.font) made->font = SEND(from.font, "retain");
        if (!separator) {
            ((void (*)(id, SEL, signed char))objc_send)(object, SELECTOR("setEnabled:"), from.enabled ? 1 : 0);
            ((void (*)(id, SEL, long))objc_send)(object, SELECTOR("setState:"), ((long (*)(id, SEL))objc_send)(from.item, SELECTOR("state")));
            SEND1(object, "setKeyEquivalent:", SEND(from.item, "keyEquivalent"));
            ((void (*)(id, SEL, unsigned long))objc_send)(object, SELECTOR("setKeyEquivalentModifierMask:"),
                ((unsigned long (*)(id, SEL))objc_send)(from.item, SELECTOR("keyEquivalentModifierMask")));
            if (from.submenu) SEND1(object, "setSubmenu:", NULL), made->submenu = NULL, made->hierID = 0;   // a menu has one parent
        }
        after = place_last(destination, after);
    }
    return noErr;
}

OSStatus carbon_DuplicateMenu(MenuRef source, MenuRef *out) CARBON_SYMBOL(DuplicateMenu);
OSStatus carbon_DuplicateMenu(MenuRef source, MenuRef *out) {
    if (!(source = menu_from(source))) return menuInvalidErr;
    if (!out) return paramErr;
    MenuRef copy = carbon_menu_new(source->identifier, SEND(source->menu, "title"));
    if (!copy) return memFullErr;
    copy->plain = source->plain;
    copy->attributes = source->attributes;
    copy->fontID = source->fontID;
    copy->fontSize = source->fontSize;
    copy->excludesMark = source->excludesMark;
    copy->definition = source->definition;
    copy->definitionType = source->definitionType;
    OSStatus status = source->count ? carbon_CopyMenuItems(source, 1, source->count, copy, 0) : noErr;
    if (status != noErr) { menu_free(copy); return status; }
    *out = copy;
    return noErr;
}

// MARK: Items' state

void carbon_EnableAllMenuItems(MenuRef menu) CARBON_SYMBOL(EnableAllMenuItems);
void carbon_EnableAllMenuItems(MenuRef menu) { enable_item(menu, 0, true); }

void carbon_DisableAllMenuItems(MenuRef menu) CARBON_SYMBOL(DisableAllMenuItems);
void carbon_DisableAllMenuItems(MenuRef menu) { enable_item(menu, 0, false); }

Boolean carbon_MenuHasEnabledItems(MenuRef menu) CARBON_SYMBOL(MenuHasEnabledItems);
Boolean carbon_MenuHasEnabledItems(MenuRef menu) {
    if (!(menu = menu_from(menu))) return 0;
    for (size_t index = 0; index < menu->count; index++)
        if (menu->items[index].enabled && !is_separator(&menu->items[index])) return 1;
    return 0;
}

OSStatus carbon_GetMenuItemAttributes(MenuRef menu, uint16_t item, uint32_t *attributes) CARBON_SYMBOL(GetMenuItemAttributes);
OSStatus carbon_GetMenuItemAttributes(MenuRef menu, uint16_t item, uint32_t *attributes) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    if (!attributes) return paramErr;
    *attributes = (found->attributes & ~0x41u) | (found->enabled ? 0 : 1) | (is_separator(found) ? 0x40 : 0);
    return noErr;
}

OSStatus carbon_ChangeMenuItemAttributes(MenuRef menu, uint16_t item, uint32_t set, uint32_t clear) CARBON_SYMBOL(ChangeMenuItemAttributes);
OSStatus carbon_ChangeMenuItemAttributes(MenuRef menu, uint16_t item, uint32_t set, uint32_t clear) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    found->attributes = (found->attributes | set) & ~clear;
    if ((set | clear) & 1) enable_item(menu, item, !(found->attributes & 1));
    if ((set | clear) & 0x80) ((void (*)(id, SEL, signed char))objc_send)(found->item, SELECTOR("setHidden:"), (found->attributes & 0x80) != 0);
    return noErr;
}

void carbon_SetItemStyle(MenuRef menu, uint16_t item, int16_t style) CARBON_SYMBOL(SetItemStyle);
void carbon_SetItemStyle(MenuRef menu, uint16_t item, int16_t style) {
    menu_item *found = item_at(menu, item);
    if (found) found->style = (uint8_t)style;
}

void carbon_GetItemStyle(MenuRef menu, uint16_t item, uint8_t *style) CARBON_SYMBOL(GetItemStyle);
void carbon_GetItemStyle(MenuRef menu, uint16_t item, uint8_t *style) {
    menu_item *found = item_at(menu, item);
    if (style) *style = found ? found->style : 0;
}

void carbon_SetItemIcon(MenuRef menu, uint16_t item, int16_t icon) CARBON_SYMBOL(SetItemIcon);
void carbon_SetItemIcon(MenuRef menu, uint16_t item, int16_t icon) {
    menu_item *found = item_at(menu, item);
    if (found) found->icon = icon;
}

void carbon_GetItemIcon(MenuRef menu, uint16_t item, int16_t *icon) CARBON_SYMBOL(GetItemIcon);
void carbon_GetItemIcon(MenuRef menu, uint16_t item, int16_t *icon) {
    menu_item *found = item_at(menu, item);
    if (icon) *icon = found ? found->icon : 0;
}

static unsigned long modifier_mask(uint8_t modifiers) {
    unsigned long mask = modifiers & 8 ? 0 : 1ul << 20;   // kMenuNoCommandModifier
    if (modifiers & 1) mask |= 1ul << 17;
    if (modifiers & 2) mask |= 1ul << 19;
    if (modifiers & 4) mask |= 1ul << 18;
    return mask;
}

static void set_key(menu_item *item, uint16_t key, bool isVirtual) {
    item->key = key;
    item->virtualKey = isVirtual;
    char text[2] = {0, 0};
    // A letter is typed without Shift: AppKit takes a capital to ask for it.
    if (!isVirtual && key >= 0x20 && key < 0x7F) text[0] = (char)(key >= 'A' && key <= 'Z' ? key | 0x20 : key);
    SEND1(item->item, "setKeyEquivalent:", carbon_string(text));
    ((void (*)(id, SEL, unsigned long))objc_send)(item->item, SELECTOR("setKeyEquivalentModifierMask:"), modifier_mask(item->modifiers));
}

/// An item's Command key; 0x1B (hMenuCmd) says it has a submenu instead,
/// whose ID is its mark.
void carbon_SetItemCmd(MenuRef menu, uint16_t item, int16_t character) CARBON_SYMBOL(SetItemCmd);
void carbon_SetItemCmd(MenuRef menu, uint16_t item, int16_t character) {
    menu_item *found = item_at(menu, item);
    if (!found) return;
    if ((character & 0xFF) == 0x1B) { found->key = 0x1B; return; }
    set_key(found, (uint16_t)(character & 0xFF), false);
}

void carbon_GetItemCmd(MenuRef menu, uint16_t item, uint16_t *character) CARBON_SYMBOL(GetItemCmd);
void carbon_GetItemCmd(MenuRef menu, uint16_t item, uint16_t *character) {
    if (!character) return;
    *character = 0;
    menu_item *found = item_at(menu, item);
    if (!found) return;
    if (found->key) { *character = found->submenu ? 0x1B : found->key; return; }
    if (found->submenu) { *character = 0x1B; return; }
    // A key the item was made with is AppKit's to tell.
    const char *utf8 = ((const char *(*)(id, SEL))objc_send)(SEND(found->item, "keyEquivalent"), SELECTOR("UTF8String"));
    if (utf8 && utf8[0] && !utf8[1]) *character = (uint16_t)(utf8[0] >= 'a' && utf8[0] <= 'z' ? utf8[0] & ~0x20 : utf8[0]);
}

OSStatus carbon_SetMenuItemCommandKey(MenuRef menu, uint16_t item, Boolean isVirtual, uint16_t key) CARBON_SYMBOL(SetMenuItemCommandKey);
OSStatus carbon_SetMenuItemCommandKey(MenuRef menu, uint16_t item, Boolean isVirtual, uint16_t key) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    set_key(found, key, isVirtual != 0);
    return noErr;
}

OSStatus carbon_GetMenuItemCommandKey(MenuRef menu, uint16_t item, Boolean isVirtual, uint16_t *key) CARBON_SYMBOL(GetMenuItemCommandKey);
OSStatus carbon_GetMenuItemCommandKey(MenuRef menu, uint16_t item, Boolean isVirtual, uint16_t *key) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    if (!key) return paramErr;
    *key = 0;
    if (found->key && found->key != 0x1B) {
        if (found->virtualKey == (isVirtual != 0)) *key = found->key;
    } else if (!isVirtual) carbon_GetItemCmd(menu, item, key);
    if (*key == 0x1B) *key = 0;
    return noErr;
}

int16_t carbon_SetMenuItemModifiers(MenuRef menu, uint16_t item, uint8_t modifiers) CARBON_SYMBOL(SetMenuItemModifiers);
int16_t carbon_SetMenuItemModifiers(MenuRef menu, uint16_t item, uint8_t modifiers) {
    menu_item *found = item_at(menu, item);
    if (!found) return paramErr;
    found->modifiers = modifiers;
    ((void (*)(id, SEL, unsigned long))objc_send)(found->item, SELECTOR("setKeyEquivalentModifierMask:"), modifier_mask(modifiers));
    return noErr;
}

int16_t carbon_GetMenuItemModifiers(MenuRef menu, uint16_t item, uint8_t *modifiers) CARBON_SYMBOL(GetMenuItemModifiers);
int16_t carbon_GetMenuItemModifiers(MenuRef menu, uint16_t item, uint8_t *modifiers) {
    menu_item *found = item_at(menu, item);
    if (!found || !modifiers) return paramErr;
    unsigned long mask = ((unsigned long (*)(id, SEL))objc_send)(found->item, SELECTOR("keyEquivalentModifierMask"));
    *modifiers = (uint8_t)((mask & (1ul << 17) ? 1 : 0) | (mask & (1ul << 19) ? 2 : 0) | (mask & (1ul << 18) ? 4 : 0) | (found->modifiers & 8));
    return noErr;
}

#define ITEM_FIELD(Name, field, type)                                                                    \
    int16_t carbon_SetMenuItem##Name(MenuRef menu, uint16_t item, type value) CARBON_SYMBOL(SetMenuItem##Name); \
    int16_t carbon_SetMenuItem##Name(MenuRef menu, uint16_t item, type value) {                                 \
        menu_item *found = item_at(menu, item);                                                          \
        if (!found) return paramErr;                                                                     \
        found->field = value;                                                                            \
        return noErr;                                                                                    \
    }                                                                                                    \
    int16_t carbon_GetMenuItem##Name(MenuRef menu, uint16_t item, type *value) CARBON_SYMBOL(GetMenuItem##Name); \
    int16_t carbon_GetMenuItem##Name(MenuRef menu, uint16_t item, type *value) {                                \
        menu_item *found = item_at(menu, item);                                                          \
        if (!found || !value) return paramErr;                                                           \
        *value = found->field;                                                                           \
        return noErr;                                                                                    \
    }

ITEM_FIELD(KeyGlyph, glyph, int16_t)
ITEM_FIELD(FontID, fontID, int16_t)
ITEM_FIELD(RefCon, refCon, unsigned long)
ITEM_FIELD(TextEncoding, encoding, uint32_t)

OSStatus carbon_SetMenuItemIndent(MenuRef menu, uint16_t item, uint32_t indent) CARBON_SYMBOL(SetMenuItemIndent);
OSStatus carbon_SetMenuItemIndent(MenuRef menu, uint16_t item, uint32_t indent) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    found->indent = indent;
    ((void (*)(id, SEL, long))objc_send)(found->item, SELECTOR("setIndentationLevel:"), (long)(indent > 15 ? 15 : indent));
    return noErr;
}

OSStatus carbon_GetMenuItemIndent(MenuRef menu, uint16_t item, uint32_t *indent) CARBON_SYMBOL(GetMenuItemIndent);
OSStatus carbon_GetMenuItemIndent(MenuRef menu, uint16_t item, uint32_t *indent) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    if (!indent) return paramErr;
    *indent = found->indent;
    return noErr;
}

int16_t carbon_SetMenuItemIconHandle(MenuRef menu, uint16_t item, uint8_t type, Handle icon) CARBON_SYMBOL(SetMenuItemIconHandle);
int16_t carbon_SetMenuItemIconHandle(MenuRef menu, uint16_t item, uint8_t type, Handle icon) {
    menu_item *found = item_at(menu, item);
    if (!found) return paramErr;
    found->iconType = icon ? type : 0;
    found->iconHandle = icon;
    return noErr;
}

int16_t carbon_GetMenuItemIconHandle(MenuRef menu, uint16_t item, uint8_t *type, Handle *icon) CARBON_SYMBOL(GetMenuItemIconHandle);
int16_t carbon_GetMenuItemIconHandle(MenuRef menu, uint16_t item, uint8_t *type, Handle *icon) {
    menu_item *found = item_at(menu, item);
    if (!found) return paramErr;
    if (type) *type = found->iconType;
    if (icon) *icon = found->iconHandle;
    return noErr;
}

void carbon_EnableMenuItemIcon(MenuRef menu, uint16_t item) CARBON_SYMBOL(EnableMenuItemIcon);
void carbon_EnableMenuItemIcon(MenuRef menu, uint16_t item) {
    menu_item *found = item_at(menu, item);
    if (found) found->iconDisabled = false;
}

void carbon_DisableMenuItemIcon(MenuRef menu, uint16_t item) CARBON_SYMBOL(DisableMenuItemIcon);
void carbon_DisableMenuItemIcon(MenuRef menu, uint16_t item) {
    menu_item *found = item_at(menu, item);
    if (found) found->iconDisabled = true;
}

Boolean carbon_IsMenuItemIconEnabled(MenuRef menu, uint16_t item) CARBON_SYMBOL(IsMenuItemIconEnabled);
Boolean carbon_IsMenuItemIconEnabled(MenuRef menu, uint16_t item) {
    menu_item *found = item_at(menu, item);
    return found && !found->iconDisabled;
}

// MARK: Submenus

OSStatus carbon_SetMenuItemHierarchicalMenu(MenuRef menu, uint16_t item, MenuRef submenu) CARBON_SYMBOL(SetMenuItemHierarchicalMenu);
OSStatus carbon_SetMenuItemHierarchicalMenu(MenuRef menu, uint16_t item, MenuRef submenu) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    if (submenu && !(submenu = menu_from(submenu))) return menuInvalidErr;
    found->submenu = submenu;
    found->hierID = 0;
    SEND1(found->item, "setSubmenu:", submenu ? submenu->menu : NULL);
    return noErr;
}

OSStatus carbon_GetMenuItemHierarchicalMenu(MenuRef menu, uint16_t item, MenuRef *submenu) CARBON_SYMBOL(GetMenuItemHierarchicalMenu);
OSStatus carbon_GetMenuItemHierarchicalMenu(MenuRef menu, uint16_t item, MenuRef *submenu) {
    menu_item *found = item_at(menu, item);
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr;
    if (!submenu) return paramErr;
    *submenu = found->submenu;
    // One made elsewhere (a nib's) is found by AppKit's menu.
    id object = found->submenu ? NULL : SEND(found->item, "submenu");
    for (MenuRef each = object ? menus : NULL; each; each = each->next)
        if (each->menu == object) *submenu = each;
    return noErr;
}

/// A submenu by its ID: the menu with it that was inserted as a submenu,
/// now or when it is.
int16_t carbon_SetMenuItemHierarchicalID(MenuRef menu, uint16_t item, int16_t identifier) CARBON_SYMBOL(SetMenuItemHierarchicalID);
int16_t carbon_SetMenuItemHierarchicalID(MenuRef menu, uint16_t item, int16_t identifier) {
    menu_item *found = item_at(menu, item);
    if (!found) return paramErr;
    found->hierID = identifier;
    found->submenu = NULL;
    for (MenuRef each = identifier ? menus : NULL; each; each = each->next)
        if (each->identifier == identifier && each->hierarchical) found->submenu = each;
    SEND1(found->item, "setSubmenu:", found->submenu ? found->submenu->menu : NULL);
    return noErr;
}

int16_t carbon_GetMenuItemHierarchicalID(MenuRef menu, uint16_t item, int16_t *identifier) CARBON_SYMBOL(GetMenuItemHierarchicalID);
int16_t carbon_GetMenuItemHierarchicalID(MenuRef menu, uint16_t item, int16_t *identifier) {
    menu_item *found = item_at(menu, item);
    if (!found || !identifier) return paramErr;
    *identifier = found->hierID ? found->hierID : found->submenu ? found->submenu->identifier : 0;
    return noErr;
}

OSStatus carbon_HIMenuCopyParents(MenuRef menu, void **parents) CARBON_SYMBOL(HIMenuCopyParents);
OSStatus carbon_HIMenuCopyParents(MenuRef menu, void **parents) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (!parents) return paramErr;
    void *(*create)(void *, const void **, long, const void *) = (void *(*)(void *, const void **, long, const void *))carbon_function(
        "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", "_CFArrayCreate");
    const void *found[64];
    long count = 0;
    for (MenuRef each = menus; each && count < 64; each = each->next)
        for (size_t index = 0; index < each->count; index++)
            if (each->items[index].submenu == menu || (each != menu && SEND(each->items[index].item, "submenu") == menu->menu)) {
                found[count++] = each;
                break;
            }
    *parents = create && count ? create(NULL, found, count, NULL) : NULL;   // no parents is no array
    return noErr;
}

// MARK: Properties

static menu_property **property_link(menu_item *item, OSType creator, OSType tag) {
    menu_property **link = &item->properties;
    while (*link && ((*link)->creator != creator || (*link)->tag != tag)) link = &(*link)->next;
    return link;
}

static OSStatus property_set(menu_item *item, OSType creator, OSType tag, uint32_t size, const void *data) {
    if (!data && size) return paramErr;
    if (creator == FOUR('m', 'a', 'c', 's')) return menuPropertyInvalidErr;
    menu_property **link = property_link(item, creator, tag);
    menu_property *property = malloc(sizeof *property + size);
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

static OSStatus property_get(menu_item *item, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer) {
    menu_property *property = *property_link(item, creator, tag);
    if (!property) return menuPropertyNotFoundErr;
    if (actual) *actual = (uint32_t)property->size;
    if (buffer) memcpy(buffer, property->data, size < property->size ? size : property->size);
    return noErr;
}

static OSStatus property_remove(menu_item *item, OSType creator, OSType tag) {
    menu_property **link = property_link(item, creator, tag), *property = *link;
    if (!property) return menuPropertyNotFoundErr;
    *link = property->next;
    free(property);
    return noErr;
}

#define ITEM_OR_FAIL(found, menu, item)                                               \
    menu_item *found = item_at(menu, item);                                           \
    if (!found) return menu_from(menu) ? menuItemNotFoundErr : menuInvalidErr

OSStatus carbon_SetMenuItemProperty(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t size, const void *data) CARBON_SYMBOL(SetMenuItemProperty);
OSStatus carbon_SetMenuItemProperty(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t size, const void *data) {
    ITEM_OR_FAIL(found, menu, item);
    return property_set(found, creator, tag, size, data);
}

OSStatus carbon_GetMenuItemProperty(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer)
    CARBON_SYMBOL(GetMenuItemProperty);
OSStatus carbon_GetMenuItemProperty(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer) {
    ITEM_OR_FAIL(found, menu, item);
    return property_get(found, creator, tag, size, actual, buffer);
}

OSStatus carbon_GetMenuItemPropertySize(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t *size) CARBON_SYMBOL(GetMenuItemPropertySize);
OSStatus carbon_GetMenuItemPropertySize(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t *size) {
    ITEM_OR_FAIL(found, menu, item);
    return property_get(found, creator, tag, 0, size, NULL);
}

OSStatus carbon_RemoveMenuItemProperty(MenuRef menu, uint16_t item, OSType creator, OSType tag) CARBON_SYMBOL(RemoveMenuItemProperty);
OSStatus carbon_RemoveMenuItemProperty(MenuRef menu, uint16_t item, OSType creator, OSType tag) {
    ITEM_OR_FAIL(found, menu, item);
    return property_remove(found, creator, tag);
}

OSStatus carbon_GetMenuItemPropertyAttributes(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t *attributes) CARBON_SYMBOL(GetMenuItemPropertyAttributes);
OSStatus carbon_GetMenuItemPropertyAttributes(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t *attributes) {
    ITEM_OR_FAIL(found, menu, item);
    menu_property *property = *property_link(found, creator, tag);
    if (!property) return menuPropertyNotFoundErr;
    if (attributes) *attributes = property->attributes;
    return noErr;
}

OSStatus carbon_ChangeMenuItemPropertyAttributes(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t set, uint32_t clear)
    CARBON_SYMBOL(ChangeMenuItemPropertyAttributes);
OSStatus carbon_ChangeMenuItemPropertyAttributes(MenuRef menu, uint16_t item, OSType creator, OSType tag, uint32_t set, uint32_t clear) {
    ITEM_OR_FAIL(found, menu, item);
    menu_property *property = *property_link(found, creator, tag);
    if (!property) return menuPropertyNotFoundErr;
    property->attributes = (property->attributes | set) & ~clear;
    return noErr;
}

// MARK: Items by command

/// The first item with a command, in a menu and the menus under it, or
/// anywhere for no menu.
static menu_item *command_item(MenuRef menu, uint32_t command, MenuRef *owner, uint16_t *number) {
    MenuRef in = NULL;
    uint16_t at = 0;
    if (carbon_GetIndMenuItemWithCommandID(menu, command, 1, &in, &at) != noErr) {
        // Not in the menu itself: in one of its submenus.
        for (size_t index = 0; (menu = menu_from(menu)) && index < menu->count; index++) {
            menu_item *found = menu->items[index].submenu ? command_item(menu->items[index].submenu, command, owner, number) : NULL;
            if (found) return found;
        }
        return NULL;
    }
    if (owner) *owner = in;
    if (number) *number = at;
    return &in->items[at - 1];
}

unsigned long carbon_CountMenuItemsWithCommandID(MenuRef menu, uint32_t command) CARBON_SYMBOL(CountMenuItemsWithCommandID);
unsigned long carbon_CountMenuItemsWithCommandID(MenuRef menu, uint32_t command) {
    unsigned long count = 0;
    menu = menu_from(menu);
    for (MenuRef each = menu ? menu : menus; each; each = menu ? NULL : each->next)
        for (size_t index = 0; index < each->count; index++) {
            if (each->items[index].command == command) count++;
            if (menu && each->items[index].submenu) count += carbon_CountMenuItemsWithCommandID(each->items[index].submenu, command);
        }
    return count;
}

OSStatus carbon_SetMenuCommandMark(MenuRef menu, uint32_t command, uint16_t mark) CARBON_SYMBOL(SetMenuCommandMark);
OSStatus carbon_SetMenuCommandMark(MenuRef menu, uint32_t command, uint16_t mark) {
    MenuRef owner = NULL;
    uint16_t number = 0;
    menu_item *found = command_item(menu, command, &owner, &number);
    if (!found) return menuItemNotFoundErr;
    found->mark = mark;
    carbon_SetItemMark(owner, number, mark);
    return noErr;
}

OSStatus carbon_GetMenuCommandMark(MenuRef menu, uint32_t command, uint16_t *mark) CARBON_SYMBOL(GetMenuCommandMark);
OSStatus carbon_GetMenuCommandMark(MenuRef menu, uint32_t command, uint16_t *mark) {
    MenuRef owner = NULL;
    uint16_t number = 0;
    menu_item *found = command_item(menu, command, &owner, &number);
    if (!found) return menuItemNotFoundErr;
    if (!mark) return paramErr;
    carbon_GetItemMark(owner, number, mark);
    if (*mark && found->mark) *mark = found->mark;
    return noErr;
}

OSStatus carbon_SetMenuCommandProperty(MenuRef menu, uint32_t command, OSType creator, OSType tag, uint32_t size, const void *data) CARBON_SYMBOL(SetMenuCommandProperty);
OSStatus carbon_SetMenuCommandProperty(MenuRef menu, uint32_t command, OSType creator, OSType tag, uint32_t size, const void *data) {
    menu_item *found = command_item(menu, command, NULL, NULL);
    return found ? property_set(found, creator, tag, size, data) : menuItemNotFoundErr;
}

OSStatus carbon_GetMenuCommandProperty(MenuRef menu, uint32_t command, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer)
    CARBON_SYMBOL(GetMenuCommandProperty);
OSStatus carbon_GetMenuCommandProperty(MenuRef menu, uint32_t command, OSType creator, OSType tag, uint32_t size, uint32_t *actual, void *buffer) {
    menu_item *found = command_item(menu, command, NULL, NULL);
    return found ? property_get(found, creator, tag, size, actual, buffer) : menuItemNotFoundErr;
}

OSStatus carbon_GetMenuCommandPropertySize(MenuRef menu, uint32_t command, OSType creator, OSType tag, uint32_t *size) CARBON_SYMBOL(GetMenuCommandPropertySize);
OSStatus carbon_GetMenuCommandPropertySize(MenuRef menu, uint32_t command, OSType creator, OSType tag, uint32_t *size) {
    menu_item *found = command_item(menu, command, NULL, NULL);
    return found ? property_get(found, creator, tag, 0, size, NULL) : menuItemNotFoundErr;
}

OSStatus carbon_RemoveMenuCommandProperty(MenuRef menu, uint32_t command, OSType creator, OSType tag) CARBON_SYMBOL(RemoveMenuCommandProperty);
OSStatus carbon_RemoveMenuCommandProperty(MenuRef menu, uint32_t command, OSType creator, OSType tag) {
    menu_item *found = command_item(menu, command, NULL, NULL);
    return found ? property_remove(found, creator, tag) : menuItemNotFoundErr;
}

// MARK: All of an item at once

typedef struct __attribute__((packed, aligned(2))) {
    uint32_t whichData;
    unsigned char *text;
    uint16_t mark, cmdKey;
    uint32_t cmdKeyGlyph, cmdKeyModifiers;
    uint8_t style;
    Boolean enabled, iconEnabled, filler1;
    int32_t iconID;
    uint32_t iconType;
    Handle iconHandle;
    uint32_t cmdID, encoding;
    int16_t submenuID;
    MenuRef submenuHandle;
    int16_t fontID;
    unsigned long refcon;
    uint32_t attr;
    id cfText;
    void *properties;
    uint32_t indent;
    uint16_t cmdVirtualKey;
    uint32_t allRefCons[2];   // refcons, not read here
} MenuItemDataRec;

static OSStatus data_item(MenuRef menu, uint32_t item, Boolean isCommand, MenuRef *owner, uint16_t *number) {
    if (isCommand) return command_item(menu, item, owner, number) ? noErr : menuItemNotFoundErr;
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (item > menu->count) return menuItemNotFoundErr;   // 0 is the menu's own title
    *owner = menu;
    *number = (uint16_t)item;
    return noErr;
}

OSStatus carbon_CopyMenuItemData(MenuRef menu, uint32_t item, Boolean isCommand, MenuItemDataRec *data) CARBON_SYMBOL(CopyMenuItemData);
OSStatus carbon_CopyMenuItemData(MenuRef menu, uint32_t item, Boolean isCommand, MenuItemDataRec *data) {
    if (!data) return paramErr;
    MenuRef owner = NULL;
    uint16_t number = 0;
    OSStatus status = data_item(menu, item, isCommand, &owner, &number);
    if (status != noErr) return status;
    uint32_t which = data->whichData;
    if (!number) {   // the title
        if ((which & 1) && data->text) carbon_GetMenuTitle(owner, data->text);
        if (which & (1u << 17)) data->cfText = SEND(SEND(owner->menu, "title"), "copy");
        if (which & (1u << 5)) data->enabled = carbon_IsMenuItemEnabled(owner, 0);
        if (which & (1u << 16)) data->attr = owner->attributes;
        return noErr;
    }
    menu_item *found = &owner->items[number - 1];
    if ((which & 1) && data->text) carbon_GetMenuItemText(owner, number, data->text);
    if (which & (1u << 1)) carbon_GetItemMark(owner, number, &data->mark);
    if (which & (1u << 2)) carbon_GetMenuItemCommandKey(owner, number, 0, &data->cmdKey);
    if (which & (1u << 3)) data->cmdKeyGlyph = (uint32_t)found->glyph;
    if (which & (1u << 4)) { uint8_t modifiers = 0; carbon_GetMenuItemModifiers(owner, number, &modifiers); data->cmdKeyModifiers = modifiers; }
    if (which & (1u << 5)) data->style = found->style;
    if (which & (1u << 6)) data->enabled = found->enabled;
    if (which & (1u << 7)) data->iconEnabled = !found->iconDisabled;
    if (which & (1u << 8)) data->iconID = found->icon;
    if (which & (1u << 9)) { data->iconType = found->iconType; data->iconHandle = found->iconHandle; }
    if (which & (1u << 10)) data->cmdID = found->command;
    if (which & (1u << 11)) data->encoding = found->encoding;
    if (which & (1u << 12)) carbon_GetMenuItemHierarchicalID(owner, number, &data->submenuID);
    if (which & (1u << 13)) carbon_GetMenuItemHierarchicalMenu(owner, number, &data->submenuHandle);
    if (which & (1u << 14)) data->fontID = found->fontID;
    if (which & (1u << 15)) data->refcon = found->refCon;
    if (which & (1u << 16)) carbon_GetMenuItemAttributes(owner, number, &data->attr);
    if (which & (1u << 17)) data->cfText = SEND(SEND(found->item, "title"), "copy");
    if (which & (1u << 19)) data->indent = found->indent;
    if (which & (1u << 20)) carbon_GetMenuItemCommandKey(owner, number, 1, &data->cmdVirtualKey);
    return noErr;
}

OSStatus carbon_SetMenuItemData(MenuRef menu, uint32_t item, Boolean isCommand, const MenuItemDataRec *data) CARBON_SYMBOL(SetMenuItemData);
OSStatus carbon_SetMenuItemData(MenuRef menu, uint32_t item, Boolean isCommand, const MenuItemDataRec *data) {
    if (!data) return paramErr;
    MenuRef owner = NULL;
    uint16_t number = 0;
    OSStatus status = data_item(menu, item, isCommand, &owner, &number);
    if (status != noErr) return status;
    uint32_t which = data->whichData;
    if (!number) {
        if ((which & 1) && data->text) carbon_SetMenuTitle(owner, data->text);
        if ((which & (1u << 17)) && data->cfText) retitle(owner, data->cfText);
        if (which & (1u << 6)) enable_item(owner, 0, data->enabled != 0);
        if (which & (1u << 16)) carbon_ChangeMenuAttributes(owner, data->attr, ~data->attr);
        return noErr;
    }
    menu_item *found = &owner->items[number - 1];
    if ((which & 1) && data->text) carbon_SetMenuItemText(owner, number, data->text);
    if (which & (1u << 1)) { found->mark = data->mark; carbon_SetItemMark(owner, number, data->mark); }
    if (which & (1u << 4)) carbon_SetMenuItemModifiers(owner, number, (uint8_t)data->cmdKeyModifiers);
    if (which & (1u << 2)) set_key(found, data->cmdKey, false);
    if (which & (1u << 20)) set_key(found, data->cmdVirtualKey, true);
    if (which & (1u << 3)) found->glyph = (int16_t)data->cmdKeyGlyph;
    if (which & (1u << 5)) found->style = data->style;
    if (which & (1u << 6)) enable_item(owner, number, data->enabled != 0);
    if (which & (1u << 7)) found->iconDisabled = !data->iconEnabled;
    if (which & (1u << 8)) found->icon = (int16_t)data->iconID;
    if (which & (1u << 9)) { found->iconType = (uint8_t)data->iconType; found->iconHandle = data->iconHandle; }
    if (which & (1u << 10)) carbon_SetMenuItemCommandID(owner, number, data->cmdID);
    if (which & (1u << 11)) found->encoding = data->encoding;
    if (which & (1u << 12)) carbon_SetMenuItemHierarchicalID(owner, number, data->submenuID);
    if (which & (1u << 13)) carbon_SetMenuItemHierarchicalMenu(owner, number, data->submenuHandle);
    if (which & (1u << 14)) found->fontID = data->fontID;
    if (which & (1u << 15)) found->refCon = data->refcon;
    if (which & (1u << 16)) carbon_ChangeMenuItemAttributes(owner, number, data->attr, ~data->attr);
    if ((which & (1u << 17)) && data->cfText) SEND1(found->item, "setTitle:", data->cfText);
    if (which & (1u << 19)) carbon_SetMenuItemIndent(owner, number, data->indent);
    owner->sized = false;
    return noErr;
}

// MARK: Fonts, attributed text and views

OSStatus carbon_HIMenuSetFont(MenuRef menu, uint16_t item, id font) CARBON_SYMBOL(HIMenuSetFont);
OSStatus carbon_HIMenuSetFont(MenuRef menu, uint16_t item, id font) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (item > menu->count) return menuItemNotFoundErr;
    // 0 is every item: the font is the menu's.
    for (size_t index = item ? item - 1u : 0; index < (item ? item : menu->count); index++) {
        menu_item *found = &menu->items[index];
        if (font) SEND(font, "retain");
        if (found->font) SEND(found->font, "release");
        found->font = font;
    }
    if (!item) SEND1(menu->menu, "setFont:", font);
    menu->sized = false;
    return noErr;
}

OSStatus carbon_HIMenuCopyFont(MenuRef menu, uint16_t item, id *font) CARBON_SYMBOL(HIMenuCopyFont);
OSStatus carbon_HIMenuCopyFont(MenuRef menu, uint16_t item, id *font) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (!font) return paramErr;
    if (item > menu->count) return menuItemNotFoundErr;
    id found = item ? menu->items[item - 1].font : NULL;
    if (!found) found = SEND(menu->menu, "font");
    *font = found ? SEND(found, "retain") : NULL;
    return noErr;
}

OSStatus carbon_HIMenuSetAttributedItemText(MenuRef menu, uint16_t item, id text) CARBON_SYMBOL(HIMenuSetAttributedItemText);
OSStatus carbon_HIMenuSetAttributedItemText(MenuRef menu, uint16_t item, id text) {
    ITEM_OR_FAIL(found, menu, item);
    id copy = text ? SEND(text, "copy") : NULL;
    if (found->attributed) SEND(found->attributed, "release");
    found->attributed = copy;
    SEND1(found->item, "setAttributedTitle:", copy);
    return noErr;
}

OSStatus carbon_HIMenuCopyAttributedItemText(MenuRef menu, uint16_t item, id *text) CARBON_SYMBOL(HIMenuCopyAttributedItemText);
OSStatus carbon_HIMenuCopyAttributedItemText(MenuRef menu, uint16_t item, id *text) {
    ITEM_OR_FAIL(found, menu, item);
    if (!text) return paramErr;
    *text = found->attributed ? SEND(found->attributed, "copy") : NULL;
    return noErr;
}

// An item drawn by a view of the program's: the class is kept, but menus
// are AppKit's, which makes no HIView for a menu or its items.
OSStatus carbon_HIMenuSetItemViewClass(MenuRef menu, uint16_t item, id classID, void *event) CARBON_SYMBOL(HIMenuSetItemViewClass);
OSStatus carbon_HIMenuSetItemViewClass(MenuRef menu, uint16_t item, id classID, void *event) {
    (void)event;
    ITEM_OR_FAIL(found, menu, item);
    id copy = classID ? SEND(classID, "copy") : NULL;
    if (found->viewClass) SEND(found->viewClass, "release");
    found->viewClass = copy;
    return noErr;
}

OSStatus carbon_HIMenuCopyItemViewClass(MenuRef menu, uint16_t item, id *classID, void **event) CARBON_SYMBOL(HIMenuCopyItemViewClass);
OSStatus carbon_HIMenuCopyItemViewClass(MenuRef menu, uint16_t item, id *classID, void **event) {
    ITEM_OR_FAIL(found, menu, item);
    if (classID) *classID = found->viewClass ? SEND(found->viewClass, "copy") : NULL;
    if (event) *event = NULL;
    return noErr;
}

OSStatus carbon_HIMenuGetContentView(MenuRef menu, uint16_t type, void **view) CARBON_SYMBOL(HIMenuGetContentView);
OSStatus carbon_HIMenuGetContentView(MenuRef menu, uint16_t type, void **view) {
    (void)type;
    if (view) *view = NULL;
    return menu_from(menu) ? menuNotFoundErr : menuInvalidErr;   // as for a menu that isn't open
}

OSStatus carbon_HIMenuGetItemView(MenuRef menu, uint16_t item, uint16_t type, void **view) CARBON_SYMBOL(HIMenuGetItemView);
OSStatus carbon_HIMenuGetItemView(MenuRef menu, uint16_t item, uint16_t type, void **view) {
    (void)type;
    if (view) *view = NULL;
    ITEM_OR_FAIL(found, menu, item);
    (void)found;
    return menuNotFoundErr;
}

Boolean carbon_HIMenuItemViewGetEnclosingMenuItem(void *view, MenuRef *menu, uint16_t *item) CARBON_SYMBOL(HIMenuItemViewGetEnclosingMenuItem);
Boolean carbon_HIMenuItemViewGetEnclosingMenuItem(void *view, MenuRef *menu, uint16_t *item) {
    (void)view;
    if (menu) *menu = NULL;
    if (item) *item = 0;
    return 0;
}

OSStatus carbon_HIMenuItemViewCancelMenuTracking(void *view, Boolean immediate, uint32_t reason) CARBON_SYMBOL(HIMenuItemViewCancelMenuTracking);
OSStatus carbon_HIMenuItemViewCancelMenuTracking(void *view, Boolean immediate, uint32_t reason) {
    (void)view; (void)immediate; (void)reason;
    return paramErr;   // no view is a menu item's
}

OSStatus carbon_HIMenuSetSelection(MenuRef menu, uint16_t type, uint16_t item) CARBON_SYMBOL(HIMenuSetSelection);
OSStatus carbon_HIMenuSetSelection(MenuRef menu, uint16_t type, uint16_t item) {
    (void)type;
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (item > menu->count) return menuItemNotFoundErr;
    return menuNotFoundErr;   // the menu isn't open
}

// MARK: Updating

OSStatus carbon_InvalidateMenuItems(MenuRef menu, uint16_t first, unsigned long count) CARBON_SYMBOL(InvalidateMenuItems);
OSStatus carbon_InvalidateMenuItems(MenuRef menu, uint16_t first, unsigned long count) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    if (first < 1 || first + count - 1 > menu->count) return menuItemNotFoundErr;
    for (unsigned long index = 0; index < count; index++) menu->items[first - 1 + index].invalid = true;
    return noErr;
}

Boolean carbon_IsMenuItemInvalid(MenuRef menu, uint16_t item) CARBON_SYMBOL(IsMenuItemInvalid);
Boolean carbon_IsMenuItemInvalid(MenuRef menu, uint16_t item) {
    menu_item *found = item_at(menu, item);
    return found && found->invalid;
}

OSStatus carbon_UpdateInvalidMenuItems(MenuRef menu) CARBON_SYMBOL(UpdateInvalidMenuItems);
OSStatus carbon_UpdateInvalidMenuItems(MenuRef menu) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    for (size_t index = 0; index < menu->count; index++) menu->items[index].invalid = false;
    SEND(menu->menu, "update");
    return noErr;
}

OSStatus carbon_InvalidateMenuEnabling(MenuRef menu) CARBON_SYMBOL(InvalidateMenuEnabling);
OSStatus carbon_InvalidateMenuEnabling(MenuRef menu) {
    return !menu || menu_from(menu) ? noErr : menuInvalidErr;   // items are enabled as they are set
}

// MARK: The menu bar

MenuRef carbon_AcquireRootMenu(void) CARBON_SYMBOL(AcquireRootMenu);
MenuRef carbon_AcquireRootMenu(void) {
    if (!menu_bar) {
        menu_bar = carbon_menu_new(0, NULL);
        carbon_menu_bar_set(menu_bar);
    }
    if (menu_bar) menu_bar->retains++;
    return menu_bar;
}

OSStatus carbon_SetRootMenu(MenuRef menu) CARBON_SYMBOL(SetRootMenu);
OSStatus carbon_SetRootMenu(MenuRef menu) {
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    carbon_menu_bar_set(menu);
    return noErr;
}

/// The menu bar as a handle: how many menus, and their IDs in order.
Handle carbon_GetMenuBar(void) CARBON_SYMBOL(GetMenuBar);
Handle carbon_GetMenuBar(void) {
    size_t count = menu_bar ? menu_bar->count : 0;
    Handle bar = handle_new((long)(2 + 2 * count));
    if (!bar) return NULL;
    int16_t *list = (int16_t *)*bar;
    list[0] = (int16_t)count;
    for (size_t index = 0; index < count; index++) {
        id object = SEND(menu_bar->items[index].item, "submenu");
        list[index + 1] = 0;
        for (MenuRef each = menus; each; each = each->next)
            if (each->menu == object) list[index + 1] = each->identifier;
    }
    return bar;
}

void carbon_SetMenuBar(Handle bar) CARBON_SYMBOL(SetMenuBar);
void carbon_SetMenuBar(Handle bar) {
    if (!bar || !*bar || handle_size(bar) < 2) return;
    const int16_t *list = (const int16_t *)*bar;
    int16_t count = list[0];
    if (handle_size(bar) < 2 + 2 * (long)count) return;
    // Read before clearing: the IDs are found among the menus that exist.
    MenuRef found[256];
    int total = 0;
    for (int16_t index = 0; index < count && total < 256; index++) {
        MenuRef menu = carbon_GetMenuHandle(list[index + 1]);
        if (menu) found[total++] = menu;
    }
    carbon_ClearMenuBar();
    for (int index = 0; index < total; index++) carbon_InsertMenu(found[index], 0);
}

OSStatus carbon_DuplicateMenuBar(Handle bar, Handle *out) CARBON_SYMBOL(DuplicateMenuBar);
OSStatus carbon_DuplicateMenuBar(Handle bar, Handle *out) {
    if (!bar || !*bar || !out) return paramErr;
    long size = handle_size(bar);
    *out = handle_new(size);
    if (!*out) return memFullErr;
    memcpy(**out, *bar, (size_t)size);
    return noErr;
}

OSStatus carbon_DisposeMenuBar(Handle bar) CARBON_SYMBOL(DisposeMenuBar);
OSStatus carbon_DisposeMenuBar(Handle bar) {
    if (!bar) return paramErr;
    handle_dispose(bar);
    return noErr;
}

static uint16_t be16(const uint8_t *data) { return (uint16_t)(data[0] << 8 | data[1]); }

/// A menu from a 'MENU' resource: its ID, its title, which items are
/// enabled, and each item's text, icon, key, mark and style. A key of
/// 0x1B says the mark is a submenu's ID.
MenuRef carbon_GetMenu(int16_t identifier) CARBON_SYMBOL(GetMenu);
MenuRef carbon_GetMenu(int16_t identifier) {
    Handle resource = carbon_GetResource(FOUR('M', 'E', 'N', 'U'), identifier);
    long size = handle_size(resource);
    if (!resource || !*resource || size < 15) return NULL;
    const uint8_t *data = (const uint8_t *)*resource, *end = data + size;
    uint32_t enabled = (uint32_t)be16(data + 10) << 16 | be16(data + 12);
    MenuRef menu = carbon_NewMenu((int16_t)be16(data), data + 14);
    if (!menu) return NULL;
    const uint8_t *at = data + 15 + data[14];
    for (unsigned number = 1; at < end && *at && at + *at + 5 <= end; number++) {
        const unsigned char *text = at;
        const uint8_t *fields = at + 1 + *at;
        at = fields + 4;
        bool separator = text[0] >= 1 && text[1] == '-';
        if (!carbon_menu_add(menu, separator ? NULL : carbon_pascal_string(text), 0, NULL, 0)) break;
        menu_item *item = &menu->items[menu->count - 1];
        item->icon = fields[0];
        item->style = fields[3];
        if (fields[1] == 0x1B) carbon_SetMenuItemHierarchicalID(menu, (uint16_t)menu->count, fields[2]);
        else {
            if (fields[1]) set_key(item, fields[1], false);
            if (fields[2] && !separator) { item->mark = fields[2]; carbon_SetItemMark(menu, (uint16_t)menu->count, fields[2]); }
        }
        // Bit 0 is the menu, bits 1 to 31 its first items; the rest are enabled.
        if (!separator && number <= 31 && !(enabled >> number & 1)) enable_item(menu, (uint16_t)menu->count, false);
    }
    if (!(enabled & 1)) enable_item(menu, 0, false);
    return menu;
}

/// A menu bar from an 'MBAR' resource: the IDs of its menus, each read
/// from its 'MENU' and put in the bar.
Handle carbon_GetNewMBar(int16_t identifier) CARBON_SYMBOL(GetNewMBar);
Handle carbon_GetNewMBar(int16_t identifier) {
    Handle resource = carbon_GetResource(FOUR('M', 'B', 'A', 'R'), identifier);
    long size = handle_size(resource);
    if (!resource || !*resource || size < 2) return NULL;
    const int16_t *data = (const int16_t *)*resource;
    uint16_t count = (uint16_t)data[0];
    if (size < 2 + 2 * (long)count) return NULL;
    Handle saved = carbon_GetMenuBar();
    carbon_ClearMenuBar();
    for (uint16_t index = 0; index < count; index++) {
        int16_t each = data[index + 1];
        MenuRef menu = carbon_GetMenuHandle(each);
        if (!menu) menu = carbon_GetMenu(each);
        if (menu) carbon_InsertMenu(menu, 0);
    }
    // The new bar is given back, and the bar there was is put back.
    Handle made = carbon_GetMenuBar();
    if (saved) { carbon_SetMenuBar(saved); handle_dispose(saved); }
    return made;
}

Boolean carbon_IsMenuBarVisible(void) CARBON_SYMBOL(IsMenuBarVisible);
Boolean carbon_IsMenuBarVisible(void) { return ui_menu_bar_visible(); }

Boolean carbon_IsMenuBarInvalid(MenuRef root) CARBON_SYMBOL(IsMenuBarInvalid);
Boolean carbon_IsMenuBarInvalid(MenuRef root) { (void)root; return 0; }   // AppKit draws the bar as it changes

static int16_t flash_count = 3;

void carbon_SetMenuFlashCount(int16_t count) CARBON_SYMBOL(SetMenuFlashCount);
void carbon_SetMenuFlashCount(int16_t count) { flash_count = count; }

void carbon_FlashMenuBar(int16_t identifier) CARBON_SYMBOL(FlashMenuBar);
void carbon_FlashMenuBar(int16_t identifier) {
    // Inverting a title, or the bar, toggles which menu is hilited.
    the_menu = the_menu == identifier ? 0 : identifier;
}

int16_t carbon_LMGetTheMenu(void) CARBON_SYMBOL(LMGetTheMenu);
int16_t carbon_LMGetTheMenu(void) { return the_menu; }

// MARK: Choosing

static MenuRef chosen_menu;
static uint16_t chosen_item;
static int32_t last_choice;

void carbon_menu_chosen(void *menu, uint16_t item) {
    chosen_menu = menu_from(menu);
    chosen_item = item;
    last_choice = chosen_menu ? (int32_t)((uint32_t)(uint16_t)chosen_menu->identifier << 16 | item) : 0;
}

static bool command_taken;

void carbon_menu_command_sent(OSStatus status) { command_taken = status == noErr; }

/// The classic way to track a menu, from a mouse down in the menu bar. AppKit
/// tracks its menus itself and sends the command of the item chosen; one no
/// handler took is the program's to carry out, from the menu's ID and the
/// item's number.
int32_t carbon_MenuSelect(Point point) CARBON_SYMBOL(MenuSelect);
int32_t carbon_MenuSelect(Point point) {
    (void)point;
    chosen_menu = NULL;
    chosen_item = 0;
    command_taken = false;
    if (!carbon_menu_bar_track() || !chosen_menu || command_taken) return 0;
    the_menu = chosen_menu->identifier;
    return last_choice;
}

/// What the user last tried to choose that wasn't chosen: a disabled item.
/// AppKit doesn't say when one is pointed at, so it is the last item that was.
int32_t carbon_MenuChoice(void) CARBON_SYMBOL(MenuChoice);
int32_t carbon_MenuChoice(void) { return last_choice; }

/// The item a Command key stands for, among the menus in the bar and
/// their submenus: the menu's ID over the item's number.
static int32_t key_item(MenuRef menu, uint16_t character, uint8_t modifiers, bool anyModifiers, MenuRef *outMenu, uint16_t *outItem) {
    for (size_t index = 0; menu && index < menu->count; index++) {
        menu_item *item = &menu->items[index];
        MenuRef submenu = NULL;
        carbon_GetMenuItemHierarchicalMenu(menu, (uint16_t)(index + 1), &submenu);
        if (submenu && submenu != menu) {
            int32_t found = key_item(submenu, character, modifiers, anyModifiers, outMenu, outItem);
            if (found) return found;
            continue;
        }
        if (!item->enabled) continue;
        uint16_t key = 0;
        carbon_GetItemCmd(menu, (uint16_t)(index + 1), &key);
        if (!key || key != character) continue;
        uint8_t has = 0;
        carbon_GetMenuItemModifiers(menu, (uint16_t)(index + 1), &has);
        if (!anyModifiers && (has & 7) != (modifiers & 7)) continue;
        if (outMenu) *outMenu = menu;
        if (outItem) *outItem = (uint16_t)(index + 1);
        return (int32_t)((uint32_t)(uint16_t)menu->identifier << 16 | (index + 1));
    }
    return 0;
}

int32_t carbon_MenuKey(int16_t character) CARBON_SYMBOL(MenuKey);
int32_t carbon_MenuKey(int16_t character) {
    uint16_t key = (uint16_t)(character & 0xFF);
    if (key >= 'a' && key <= 'z') key &= ~0x20u;
    int32_t found = key_item(menu_bar, key, 0, true, NULL, NULL);
    if (found) the_menu = (int16_t)(found >> 16);
    // The application menu's Quit, for a program with none of its own.
    for (MenuRef menu = menus; !found && key == 'Q' && menu; menu = menu->next)
        if (menu->quit && bar_index(menu)) {
            carbon_process_command(FOUR('q', 'u', 'i', 't'), NULL, NULL, 0, NULL);
            break;
        }
    return found;
}

Boolean carbon_IsMenuKeyEvent(MenuRef start, void *event, uint32_t options, MenuRef *outMenu, uint16_t *outItem) CARBON_SYMBOL(IsMenuKeyEvent);
Boolean carbon_IsMenuKeyEvent(MenuRef start, void *event, uint32_t options, MenuRef *outMenu, uint16_t *outItem) {
    (void)options;
    if (outMenu) *outMenu = NULL;
    if (outItem) *outItem = 0;
    if (!event || carbon_GetEventClass(event) != FOUR('k', 'e', 'y', 'b')) return 0;
    uint32_t kind = carbon_GetEventKind(event);
    if (kind != 1 && kind != 2) return 0;   // a key down or its repeat
    char character = 0;
    uint32_t modifiers = 0;
    if (carbon_GetEventParameter(event, FOUR('k', 'c', 'h', 'r'), FOUR('T', 'E', 'X', 'T'), NULL, 1, NULL, &character) != noErr) return 0;
    carbon_GetEventParameter(event, FOUR('k', 'm', 'o', 'd'), FOUR('m', 'a', 'g', 'n'), NULL, sizeof modifiers, NULL, &modifiers);
    if (!(modifiers & 0x0100)) return 0;   // cmdKey
    uint16_t key = (uint8_t)character;
    if (key >= 'a' && key <= 'z') key &= ~0x20u;
    uint8_t has = (uint8_t)((modifiers & 0x0200 ? 1 : 0) | (modifiers & 0x0800 ? 2 : 0) | (modifiers & 0x1000 ? 4 : 0));
    start = menu_from(start);
    return key_item(start ? start : menu_bar, key, has, false, outMenu, outItem) != 0;
}

/// Shows a menu at a place on the screen and waits for a choice.
static int32_t pop_up(MenuRef menu, Point where, uint16_t item) {
    chosen_menu = NULL;
    chosen_item = 0;
    id positioning = item >= 1 && item <= menu->count ? menu->items[item - 1].item : NULL;
    NSPoint location = {where.h, (*carbon_main_device())->gdRect.bottom - where.v};
    ((signed char (*)(id, SEL, id, NSPoint, id))objc_send)(menu->menu, SELECTOR("popUpMenuPositioningItem:atLocation:inView:"),
                                                           positioning, location, NULL);
    if (!chosen_menu && menu->plain) {
        // A pop-up button's items send nothing: the one left hilited was chosen.
        id hilited = SEND(menu->menu, "highlightedItem");
        for (size_t index = 0; hilited && index < menu->count; index++)
            if (menu->items[index].item == hilited) carbon_menu_chosen(menu, (uint16_t)(index + 1));
    }
    return chosen_menu ? (int32_t)((uint32_t)(uint16_t)chosen_menu->identifier << 16 | chosen_item) : 0;
}

int32_t carbon_PopUpMenuSelect(MenuRef menu, int16_t top, int16_t left, uint16_t item) CARBON_SYMBOL(PopUpMenuSelect);
int32_t carbon_PopUpMenuSelect(MenuRef menu, int16_t top, int16_t left, uint16_t item) {
    if (!(menu = menu_from(menu))) return 0;
    return pop_up(menu, (Point){top, left}, item);
}

OSStatus carbon_InitContextualMenus(void) CARBON_SYMBOL(InitContextualMenus);
OSStatus carbon_InitContextualMenus(void) { return noErr; }

Boolean carbon_ProcessIsContextualMenuClient(void *process) CARBON_SYMBOL(ProcessIsContextualMenuClient);
Boolean carbon_ProcessIsContextualMenuClient(void *process) { (void)process; return 1; }

/// A click that asks for a contextual menu: one with Control held.
Boolean carbon_IsShowContextualMenuClick(const EventRecord *event) CARBON_SYMBOL(IsShowContextualMenuClick);
Boolean carbon_IsShowContextualMenuClick(const EventRecord *event) {
    return event && event->what == 1 && (event->modifiers & 0x1000) != 0;
}

/// The same of a Carbon event: the second mouse button, or the first with
/// Control.
Boolean carbon_IsShowContextualMenuEvent(void *event) CARBON_SYMBOL(IsShowContextualMenuEvent);
Boolean carbon_IsShowContextualMenuEvent(void *event) {
    if (!event || carbon_GetEventClass(event) != FOUR('m', 'o', 'u', 's') || carbon_GetEventKind(event) != 1) return 0;
    uint16_t button = 1;
    uint32_t modifiers = 0;
    carbon_GetEventParameter(event, FOUR('m', 'b', 't', 'n'), FOUR('m', 'b', 't', 'n'), NULL, sizeof button, NULL, &button);
    carbon_GetEventParameter(event, FOUR('k', 'm', 'o', 'd'), FOUR('m', 'a', 'g', 'n'), NULL, sizeof modifiers, NULL, &modifiers);
    return button == 2 || (button == 1 && (modifiers & 0x1000));
}

/// The contextual menu: the program's menu shown at the click. The plug-ins
/// that added their own items, and Help's item, aren't here to add any.
OSStatus carbon_ContextualMenuSelect(MenuRef menu, Point where, Boolean reserved, uint32_t helpType, ConstStr255Param helpText,
                                     const void *selection, uint32_t *selectionType, int16_t *menuID, uint16_t *item) CARBON_SYMBOL(ContextualMenuSelect);
OSStatus carbon_ContextualMenuSelect(MenuRef menu, Point where, Boolean reserved, uint32_t helpType, ConstStr255Param helpText,
                                     const void *selection, uint32_t *selectionType, int16_t *menuID, uint16_t *item) {
    (void)reserved; (void)helpType; (void)helpText; (void)selection;
    if (selectionType) *selectionType = 0;   // kCMNothingSelected
    if (menuID) *menuID = 0;
    if (item) *item = 0;
    if (!(menu = menu_from(menu))) return menuInvalidErr;
    int32_t chosen = pop_up(menu, where, 0);
    if (!chosen) return -128;   // userCanceledErr
    if (selectionType) *selectionType = 1;   // kCMMenuItemSelected
    if (menuID) *menuID = (int16_t)(chosen >> 16);
    if (item) *item = (uint16_t)chosen;
    return noErr;
}

// MARK: Menu colors

/// The menu color table: an entry for the bar (ID 0, item 0), a menu's
/// title (item 0) or an item, each four colors. AppKit colors its menus
/// itself; the table is kept for the programs that read it back.
typedef struct __attribute__((packed, aligned(2))) {
    int16_t mctID, mctItem;
    RGBColor mctRGB1, mctRGB2, mctRGB3, mctRGB4;
    int16_t mctReserved;
} MCEntry;

static MCEntry *colors;
static size_t color_count;

static MCEntry *color_entry(int16_t identifier, int16_t item) {
    for (size_t index = 0; index < color_count; index++)
        if (colors[index].mctID == identifier && colors[index].mctItem == item) return &colors[index];
    return NULL;
}

MCEntry *carbon_GetMCEntry(int16_t identifier, int16_t item) CARBON_SYMBOL(GetMCEntry);
MCEntry *carbon_GetMCEntry(int16_t identifier, int16_t item) { return color_entry(identifier, item); }

void carbon_SetMCEntries(int16_t count, const MCEntry *entries) CARBON_SYMBOL(SetMCEntries);
void carbon_SetMCEntries(int16_t count, const MCEntry *entries) {
    for (int16_t index = 0; entries && index < count; index++) {
        if (entries[index].mctID == -99) break;   // the table's end
        MCEntry *existing = color_entry(entries[index].mctID, entries[index].mctItem);
        if (!existing) {
            MCEntry *grown = realloc(colors, (color_count + 1) * sizeof *grown);
            if (!grown) return;
            colors = grown;
            existing = &colors[color_count++];
        }
        *existing = entries[index];
    }
}

/// Removes an item's entry, or all of a menu's for item -98 (mctAllItems).
void carbon_DeleteMCEntries(int16_t identifier, int16_t item) CARBON_SYMBOL(DeleteMCEntries);
void carbon_DeleteMCEntries(int16_t identifier, int16_t item) {
    size_t kept = 0;
    for (size_t index = 0; index < color_count; index++)
        if (!(colors[index].mctID == identifier && (item == -98 || colors[index].mctItem == item))) colors[kept++] = colors[index];
    color_count = kept;
}

/// A copy of the table, ended by an entry whose ID is -99.
Handle carbon_GetMCInfo(void) CARBON_SYMBOL(GetMCInfo);
Handle carbon_GetMCInfo(void) {
    Handle table = handle_new((long)((color_count + 1) * sizeof(MCEntry)));
    if (!table) return NULL;
    MCEntry *entries = (MCEntry *)*table;
    if (color_count) memcpy(entries, colors, color_count * sizeof *entries);
    entries[color_count].mctID = -99;
    return table;
}

void carbon_SetMCInfo(Handle table) CARBON_SYMBOL(SetMCInfo);
void carbon_SetMCInfo(Handle table) {
    if (!table || !*table) return;
    size_t count = (size_t)handle_size(table) / sizeof(MCEntry);
    color_count = 0;
    carbon_SetMCEntries((int16_t)(count > 32767 ? 32767 : count), (const MCEntry *)*table);
}

void carbon_DisposeMCInfo(Handle table) CARBON_SYMBOL(DisposeMCInfo);
void carbon_DisposeMCInfo(Handle table) { handle_dispose(table); }
