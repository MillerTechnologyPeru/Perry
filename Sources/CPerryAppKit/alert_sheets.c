// NSBeginAlertSheet and its informational and critical forms on x86_64,
// whose ten fixed arguments are more than variadic.S's x86_64 entry point
// takes (i386's are there). Darwin's x86_64 passes variadic arguments as
// Linux's does, so this function's va_list is Darwin's, and goes to the
// Swift side with the fixed arguments.

#if defined(__x86_64__) && defined(__ELF__)
#include <stdarg.h>

#define ALERT_SHEET(name, target)                                                                                   \
    void target(void *title, void *default_button, void *alternate_button, void *other_button, void *window,        \
                void *delegate, const void *did_end, const void *did_dismiss, void *context, void *format,          \
                const void *arguments);                                                                             \
    __attribute__((visibility("default"))) void perry_##name(void *title, void *default_button,                     \
                                                             void *alternate_button, void *other_button,            \
                                                             void *window, void *delegate, const void *did_end,     \
                                                             const void *did_dismiss, void *context, void *format,  \
                                                             ...) __asm__("_" #name);                                \
    void perry_##name(void *title, void *default_button, void *alternate_button, void *other_button, void *window,  \
                      void *delegate, const void *did_end, const void *did_dismiss, void *context, void *format,    \
                      ...) {                                                                                        \
        va_list arguments;                                                                                          \
        va_start(arguments, format);                                                                                \
        target(title, default_button, alternate_button, other_button, window, delegate, did_end, did_dismiss,       \
               context, format, (const void *)arguments);                                                           \
        va_end(arguments);                                                                                          \
    }

ALERT_SHEET(NSBeginAlertSheet, perry_appkit_begin_alert_sheet)
ALERT_SHEET(NSBeginInformationalAlertSheet, perry_appkit_begin_informational_alert_sheet)
ALERT_SHEET(NSBeginCriticalAlertSheet, perry_appkit_begin_critical_alert_sheet)
#endif
