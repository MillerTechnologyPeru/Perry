// What Swift implements for the controls' C: the views behind them, in
// Views.swift and HIObjects.swift.

#ifndef CARBON_VIEWS_H
#define CARBON_VIEWS_H

#include "PerryCarbon.h"

/// Gives a new control its view.
void carbon_view_make(ControlRef control, bool visible);
/// Makes a window's root view, and its content view if it composites.
void carbon_window_views_make(WindowRef window);
/// The window has moved, has a new size, or was shown or hidden.
void carbon_window_views_update(WindowRef window);
/// The window goes away, and its views with it.
void carbon_window_views_close(WindowRef window);
/// What had to be drawn in a window has been.
void carbon_window_views_drawn(WindowRef window);

OSStatus carbon_view_add(ControlRef parent, ControlRef child);
/// Puts a control in another without moving it in the window.
OSStatus carbon_view_embed(ControlRef container, ControlRef control);
/// DisposeControl: out of its superview, less the superview's reference.
void carbon_view_dispose(ControlRef control);
/// The last release of a view that is in no other, and of another object.
void carbon_view_destroy(ControlRef control);
void carbon_object_destroy(carbon_object *object);
ControlRef carbon_view_find(ControlRef start, OSType signature, int32_t identifier);
/// What has to be drawn of a view, or no longer does: a region of its own
/// coordinates, or all of it.
void carbon_view_invalidate(ControlRef control, RgnHandle region, bool needs);
/// As GetControlBounds and SetControlBounds have them: in its superview if
/// its window composites.
void carbon_view_get_bounds(ControlRef control, Rect *bounds);
void carbon_view_set_bounds(ControlRef control, const Rect *bounds);
/// What has the contents of a window: its own content view, or a program's.
ControlRef carbon_window_content(WindowRef window);
void carbon_view_set_visible(ControlRef control, bool visible);
void carbon_view_set_enabled(ControlRef control, bool enabled);
void carbon_view_set_active(ControlRef control, bool active);
void carbon_view_set_hilite(ControlRef control, int16_t part);
int16_t carbon_view_hilite(ControlRef control);
void carbon_view_set_value(ControlRef control, int32_t value);
void carbon_view_set_minimum(ControlRef control, int32_t minimum);
void carbon_view_set_maximum(ControlRef control, int32_t maximum);
void carbon_view_set_size(ControlRef control, int32_t size);
void carbon_view_title_changed(ControlRef control);
/// A control's features, as GetControlFeatures has them.
uint32_t carbon_view_features(ControlRef control);
/// A user pane has been made, with the features its program gave.
void carbon_view_features_changed(ControlRef control);
OSStatus carbon_view_change_features(ControlRef control, uint32_t set, uint32_t clear);
bool carbon_view_allows_subviews(ControlRef control);
/// The part of a program's view at a point in its window's content.
int16_t carbon_view_part(ControlRef control, Point point);

int carbon_view_count(ControlRef control);
ControlRef carbon_view_at_index(ControlRef control, int index);
/// A window's controls front to back, each after those in it.
int carbon_window_view_order(WindowRef window, ControlRef *controls, int limit);

ControlRef carbon_window_focus(WindowRef window);
void carbon_window_clear_focus(WindowRef window);
OSStatus carbon_window_set_focus(WindowRef window, ControlRef control, int16_t part);
OSStatus carbon_window_advance_focus(WindowRef window, bool backward);

/// The targets of an object's delegates at a position.
int carbon_object_delegates(void *object, uint32_t position, carbon_target **targets, int limit);
/// A mouse event over a window: views are told of the mouse entering and
/// leaving the areas they track, and, for one that no handler took, whose
/// kind it is given, of a click in them.
void carbon_views_mouse(WindowRef window, void *event, uint32_t kind);

// MARK: - Standard controls, in StandardControls.swift

/// Whether a control's value and parts are StandardControls.swift's.
bool carbon_is_standard(ControlRef control);
/// The kind of a class of the Toolbox's, such as com.apple.HISlider, or 0.
OSType carbon_standard_kind(const char *identifier);
/// Shows a control's value in its view; false for one that isn't standard.
bool carbon_standard_show(ControlRef control);
void carbon_standard_set_title(ControlRef control, id title);
id carbon_standard_copy_title(ControlRef control);
/// Whether a click changes a control's value without the program doing it.
void carbon_standard_set_toggles(ControlRef control, bool toggles);
int16_t carbon_standard_part(ControlRef control, Point point);
/// The user chose something in a view of AppKit's: which part that is of its
/// control, and its command. False if its handlers aren't to be told.
bool carbon_standard_chosen(ControlRef control, int16_t *part, uint32_t *command);
/// A click the Control Manager followed was let go in a part.
void carbon_standard_tracked(ControlRef control, int16_t part);
/// GetControlData and SetControlData: eventNotHandledErr for what isn't here.
OSErr carbon_standard_get(ControlRef control, int16_t part, OSType tag, size_t size, void *data, size_t *actual);
OSErr carbon_standard_set(ControlRef control, int16_t part, OSType tag, size_t size, const void *data);

// MARK: - What C has for Swift

/// A control in a window's content, or in none, over a view.
ControlRef carbon_control_create(WindowRef window, const Rect *bounds, id view, OSType kind);
id carbon_choice_view(id title, bool radio);
id carbon_standard_view(OSType kind);
OSErr carbon_GetControlData(ControlRef control, int16_t part, OSType tag, size_t size, void *data, size_t *actual) CARBON_SYMBOL(GetControlData);
OSErr carbon_SetControlData(ControlRef control, int16_t part, OSType tag, size_t size, const void *data) CARBON_SYMBOL(SetControlData);
OSStatus carbon_SetControlFontStyle(ControlRef control, const void *style) CARBON_SYMBOL(SetControlFontStyle);
int16_t carbon_GetControlPopupMenuID(ControlRef control) CARBON_SYMBOL(GetControlPopupMenuID);
void carbon_InvokeControlActionUPP(ControlRef control, int16_t part, void *upp) CARBON_SYMBOL(InvokeControlActionUPP);
void carbon_SetControl32BitValue(ControlRef control, int32_t value) CARBON_SYMBOL(SetControl32BitValue);
/// Menus are plain pointers for Swift, which would make a MenuRef an object
/// of its own and count its references.
void carbon_menu_retain(void *menu);
void carbon_menu_release(void *menu);
void carbon_popup_set_menu(ControlRef control, void *menu);
void *carbon_popup_menu(ControlRef control);
ControlRef carbon_popup_make(WindowRef window, const Rect *bounds, void *menu, id title);

void carbon_tell(ControlRef control, const char *selector, id value);
void carbon_tell_number(ControlRef control, const char *selector, long value);
void carbon_tell_flag(ControlRef control, const char *selector, bool value);
void carbon_tell_double(ControlRef control, const char *selector, double value);
void carbon_tell_float(ControlRef control, const char *selector, double value);
long carbon_ask_number(ControlRef control, const char *selector);
double carbon_ask_double(ControlRef control, const char *selector);
double carbon_text_width(const char *text);
void *carbon_menu_numbered(int16_t identifier);
int carbon_menu_count(void *menu);
/// Has the user choose from a menu under a control: the item, or 0.
int carbon_control_choose(ControlRef control, void *menu, uint16_t item);
/// The checkbox or pop-up button in a group box's title.
void carbon_accessory_add(ControlRef control, id title, bool menu, int left);
ControlRef carbon_accessory_owner(id view);
void carbon_accessory_forget(ControlRef control);
void carbon_accessory_enable(ControlRef control, bool enabled);
void carbon_accessory_set_title(ControlRef control, id title);
void carbon_accessory_set_menu(ControlRef control, void *menu);
void carbon_accessory_set_value(ControlRef control, long value);
long carbon_accessory_value(ControlRef control);
void carbon_clock_show(ControlRef control, double time);
double carbon_clock_read(ControlRef control);
void carbon_items_remove_all(ControlRef control);
void carbon_items_add(ControlRef control, id text);
long carbon_array_count(id array);
id carbon_array_item(id array, long index);
void carbon_control_replace_view(ControlRef control, id view);
/// Text Textension edits, in a view of its own.
void *carbon_text_view_make(const Rect *bounds, uint32_t options, ControlRef *out);
void carbon_text_view_free(void *object);
void carbon_text_view_set_background(void *object, void *color);
void carbon_tell_segment(ControlRef control, const char *selector, id value, long index);
void carbon_tell_segment_flag(ControlRef control, const char *selector, bool value, long index);
void carbon_tell_segment_width(ControlRef control, double width, long index);
void carbon_image_view_show(ControlRef control, void *image);
id carbon_nsimage(void *image, bool isNSImage);
/// A new CGImage of an IconRef.
void *carbon_image_from_icon(void *icon, int size);

void carbon_tabs_add(ControlRef control, id label);
void carbon_tabs_remove_last(ControlRef control);
void carbon_tabs_set_label(ControlRef control, long index, id label);
void carbon_tabs_select(ControlRef control, long index);
long carbon_tabs_selected(ControlRef control);
long carbon_tabs_at(ControlRef control, double x, double y);
void carbon_tabs_content(ControlRef control, Rect *content);

OSStatus carbon_GetWindowBounds(WindowRef window, uint16_t region, Rect *bounds) CARBON_SYMBOL(GetWindowBounds);
void carbon_SetControlCommandID(ControlRef control, uint32_t command) CARBON_SYMBOL(SetControlCommandID);
OSStatus carbon_GetControlKind(ControlRef control, ControlKind *kind) CARBON_SYMBOL(GetControlKind);
int32_t carbon_GetControl32BitValue(ControlRef control) CARBON_SYMBOL(GetControl32BitValue);
void carbon_SetControl32BitValue(ControlRef control, int32_t value) CARBON_SYMBOL(SetControl32BitValue);
OSStatus carbon_HIViewSetNeedsDisplayInRegion(ControlRef control, RgnHandle region, Boolean needs) CARBON_SYMBOL(HIViewSetNeedsDisplayInRegion);
Boolean carbon_StillDown(void) CARBON_SYMBOL(StillDown);
OSStatus carbon_TrackMouseLocationWithOptions(CGrafPtr port, uint32_t options, double timeout, Point *point, uint32_t *modifiers,
                                              uint16_t *result) CARBON_SYMBOL(TrackMouseLocationWithOptions);

/// Draws an image the right way up in a context whose y goes down.
void carbon_image_draw(void *context, const carbon_hi_rect *bounds, void *image);
/// A context whose y goes down, to draw an image in; finishing with it gives
/// the image.
void *carbon_image_context(int width, int height);
void *carbon_image_finish(void *context);
void *carbon_image_transformed(void *image, bool disabled, bool selected);
/// What AppKit draws of a control.
void carbon_control_draw_image(ControlRef control, void *context, const Rect *bounds);

#endif
