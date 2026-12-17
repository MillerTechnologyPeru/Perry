#ifndef PERRY_OPENGL_H
#define PERRY_OPENGL_H

void *perry_provider_symbol(const char *name);

/// Whether the current NSOpenGLContext was made with a core profile pixel
/// format (cgl.c).
int perry_cgl_current_is_core(void);

/// libGL's function of a Mac's name ("_glClear"), for the provider's own
/// drawing (provider.c).
void *perry_opengl_function(const char *name);

/// Auxiliary color buffers (auxiliary.c): the functions that replace libGL's,
/// what glGetIntegerv answers, and the copy to the window around a swap,
/// scaled from `width` by `height` where the program draws at that size and
/// the window is another (zeros where it is the window's).
void *perry_aux_symbol(const char *name);
void perry_aux_integer(unsigned int name, int *values);
void perry_aux_before_swap(int width, int height);
void perry_aux_after_swap(void);

/// The current context's window's back buffer, for AppKit to show in a view
/// that is only part of a window: rows from the bottom, four bytes a pixel,
/// blue first.
void perry_opengl_read_window(void *pixels, int width, int height);

/// Textures bound to IOSurfaces (cgl.c): the surfaces' memory takes what is
/// drawn to them as a flush or a finish goes by, and a deleted texture is
/// let go of.
void perry_iosurface_sync(void);
void perry_iosurface_forget(int count, const unsigned *textures);

#endif
