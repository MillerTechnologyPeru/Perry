#ifndef PERRY_SHADER_PREPARE_WINDOW_H
#define PERRY_SHADER_PREPARE_WINDOW_H

#include <stdbool.h>
#include <stddef.h>

typedef enum window_result {
    window_unavailable,  // no SDL or no display: nothing was shown
    window_finished,     // `poll` said the work is done
    window_skipped,      // Skip, Escape or the window's close button
} window_result;

/// Fills `status` with the line that says how far the work is and `fraction`
/// with how much is done (0 to 1, or negative when unknown); returns true
/// when the work is done.
typedef bool (*window_poll)(void *context, char *status, size_t size, double *fraction);

/// A window that says the app's shaders are being converted, shown until the
/// work is done or the user skips it. SDL3 is opened at run time, so a system
/// without it, or without a display, shows nothing.
window_result window_run(const char *app_name, window_poll poll, void *context);

#endif
