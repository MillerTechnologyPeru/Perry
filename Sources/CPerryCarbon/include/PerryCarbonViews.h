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

// MARK: - What C has for Swift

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
