//
//  kdebug_Private.h
//  OpenSwiftUI_SPI
//
//  libSystem's kernel trace calls, which Signposts uses to mark intervals for
//  Instruments: only their declarations and the numbers that build a trace
//  code. A trace code is a class in its top byte, a subclass in the next, a
//  code in bits 2 to 15 and a function (begin or end) in the lowest two.

#ifndef kdebug_Private_h
#define kdebug_Private_h

#include "OpenSwiftUIBase.h"

#if OPENSWIFTUI_TARGET_OS_DARWIN

#include <stdint.h>
#include <stdbool.h>

#if OPENSWIFTUI_TARGET_OS_OSX
#include <sys/kdebug.h>
#else
// The iOS SDK has no sys/kdebug.h.
#define KDBG_CLASS_MASK      (0xff000000)
#define KDBG_CLASS_OFFSET    (24)
#define KDBG_CLASS_MAX       (0xff)
#define KDBG_SUBCLASS_MASK   (0x00ff0000)
#define KDBG_SUBCLASS_OFFSET (16)
#define KDBG_SUBCLASS_MAX    (0xff)
#define KDBG_CSC_MASK        (0xffff0000)
#define KDBG_CSC_OFFSET      (KDBG_SUBCLASS_OFFSET)
#define KDBG_CSC_MAX         (0xffff)
#define KDBG_CODE_MASK       (0x0000fffc)
#define KDBG_CODE_OFFSET     (2)
#define KDBG_CODE_MAX        (0x3fff)
#define KDBG_EVENTID_MASK    (0xfffffffc)
#define KDBG_FUNC_MASK       (0x00000003)

// The class and subclass Instruments reads signposts from.
#define DBG_MISC             20
#define DBG_MISC_INSTRUMENTS 0x11
#endif

/// Records an event with four arguments; -1 with errno set if it fails.
OPENSWIFTUI_EXPORT int kdebug_trace(uint32_t code, uint64_t arg1, uint64_t arg2, uint64_t arg3, uint64_t arg4);

/// Records a string and returns an ID for it, or replaces the string a
/// nonzero ID names (and with a NULL string, releases it).
OPENSWIFTUI_EXPORT uint64_t kdebug_trace_string(uint32_t debugid, uint64_t str_id, const char * _Nullable str);

/// Whether events with this code are being recorded.
OPENSWIFTUI_EXPORT bool kdebug_is_enabled(uint32_t code);

#endif

#endif /* kdebug_Private_h */
