#ifndef CPERRY_JAVASCRIPTENGINE_H
#define CPERRY_JAVASCRIPTENGINE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Jetpack's androidx.javascriptengine (a V8 isolate in a WebView sandbox process) over JNI, through
// dev.perry.app.PerryJavaScript (Android/App/PerryJavaScript.java). Every call blocks.

// Connects to the sandbox. False if the app has no Java side (not run in Perry's APK) or the device's
// WebView has no JavaScript sandbox; `reason` says which.
bool perry_js_start(char *reason, size_t size);

// A new isolate, or -1.
int perry_js_create(void);

// Evaluates a UTF-8 script in an isolate. Returns the string it evaluates to (UTF-8, malloc'd, its length
// in `length`), or NULL when the evaluation failed or the sandbox died, with the reason in `reason`.
uint8_t *perry_js_evaluate(int isolate, const uint8_t *source, size_t source_length, size_t *length, char *reason, size_t size);

void perry_js_close(int isolate);

#endif
