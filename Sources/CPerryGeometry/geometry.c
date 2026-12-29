#include "CPerryGeometry.h"

// +[CIFilter filterWithName:keysAndValues:] takes a fixed first key and
// alternating values and keys up to a nil key. Keep the va_list in C.
// Darwin arm64 starts the variable arguments on the stack. Consume the
// remaining argument registers so the host's va_start does the same.
#include <stdarg.h>
static void *(*perry_ci_make_filter)(void *, void *);
static void (*perry_ci_set_input)(void *, void *, void *);

static void *perry_ci_filter_inputs(void *cls, void *cmd, void *name, void *key,
#if defined(__aarch64__) && !defined(__APPLE__)
                                     void *x4, void *x5, void *x6, void *x7,
#endif
                                     ...) {
    void *filter = perry_ci_make_filter(cls, name);
    if (!filter) return 0;
    va_list args;
#if defined(__aarch64__) && !defined(__APPLE__)
    va_start(args, x7);
#else
    va_start(args, key);
#endif
    while (key) {
        void *value = va_arg(args, void *);
        perry_ci_set_input(filter, key, value);
        key = va_arg(args, void *);
    }
    va_end(args);
    return filter;
}

void *perry_ci_filter_method(void *(*make)(void *, void *),
                             void (*set)(void *, void *, void *)) {
    perry_ci_make_filter = make;
    perry_ci_set_input = set;
    return (void *)perry_ci_filter_inputs;
}
