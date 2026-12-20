// The provider's startup, the Objective-C runtime it reaches AppKit
// through, and Carbon's small services: the Script Manager's answers for a
// Roman-script system, the Date and Time Utilities, Driver Services' clock
// and atomic operations, Multiprocessing Services' memory and delays,
// Pascal strings, UPPs (which on Mac OS X are the function pointers
// themselves), the cursor and the menu bar, and the Power Manager's and
// Open Transport's few calls games make.

#include "PerryCarbon.h"
#include "perry_interface.h"

#include <arpa/inet.h>
#include <ctype.h>
#include <dlfcn.h>
#include <errno.h>
#include <ifaddrs.h>
#include <math.h>
#include <net/if.h>
#include <netinet/in.h>
#include <sched.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

id (*objc_send)(id, SEL, ...);
id (*objc_send_stret)(id, SEL, ...);
id (*objc_send_rect)(id, SEL, ...);
SEL (*objc_selector)(const char *);
id (*objc_class)(const char *);
void *(*carbon_lookup)(const char *library, const char *name);

// HIObject.h's and MacTextEditor.h's constant strings, made when the provider
// starts. MLTE's keys are only compared with each other, in options a program
// makes with them, so their text needn't be a Mac's.
#define HI_STRINGS(STRING) \
    STRING(kHITextViewClassID, "com.apple.HITextView") \
    STRING(kTXNDataOptionDocumentTypeKey, "TXNDataOptionDocumentType") \
    STRING(kTXNDataOptionCharacterEncodingKey, "TXNDataOptionCharacterEncoding") \
    STRING(kTXNPlainTextDocumentType, "TXNPlainTextDocumentType") \
    STRING(kTXNMLTEDocumentType, "TXNMLTEDocumentType") \
    STRING(kTXNRTFDocumentType, "TXNRTFDocumentType") \
    STRING(kTXNQuickTimeDocumentType, "TXNQuickTimeDocumentType") \
    STRING(kHIObjectInitParamUserName, "username") \
    STRING(kHIObjectInitParamDescription, "description") \
    STRING(kHIObjectInitParamEventName, "eventname") \
    STRING(kHIObjectInitParamEventType, "type") \
    STRING(kHIObjectCustomDataParameterNamesKey, "com.apple.initparamnames") \
    STRING(kHIObjectCustomDataParameterTypesKey, "com.apple.initparamtypes") \
    STRING(kHIObjectCustomDataParameterValuesKey, "com.apple.initparamvalues") \
    STRING(kHIObjectCustomDataClassIDKey, "com.apple.classid") \
    STRING(kHIObjectCustomDataSuperClassIDKey, "com.apple.superclassid") \
    STRING(kHIObjectCustomDataCDEFProcIDKey, "com.apple.cdefprocid") \
    STRING(kHIObjectCustomDataDelegateGroupParametersKey, "com.apple.delegategroupparameters") \
    STRING(kHIDelegateBeforeKey, "HIDelegateBefore") \
    STRING(kHIDelegateAfterKey, "HIDelegateAfter")

#define DEFINE_STRING(name, text) id carbon_##name CARBON_SYMBOL(name);
#define MAKE_STRING(name, text) carbon_##name = carbon_copy_string(text);
HI_STRINGS(DEFINE_STRING)

__attribute__((visibility("default")))
void perry_provider_startup(const perry_startup_info *info) {
    if (info->version < 2 || !info->lookup_symbol) return;
    carbon_lookup = info->lookup_symbol;
    const char *objc = "/usr/lib/libobjc.A.dylib";
    objc_send = (id (*)(id, SEL, ...))info->lookup_symbol(objc, "_objc_msgSend");
    objc_send_stret = objc_send;
    objc_send_rect = (id (*)(id, SEL, ...))info->lookup_symbol(objc, "_objc_msgSend_stret");
#if defined(__aarch64__)
    objc_send_rect = objc_send;   // a rectangle is four registers, and there is no other send
#endif
#if defined(__powerpc__) && !defined(__powerpc64__)
    // On 32-bit PowerPC, objc_msgSend takes Darwin's arguments, which
    // differ from this code's where they're floating point or structures
    // (an NSRect: four floats in f1-f4 there, a pointer to a copy here).
    // The loader's send takes Linux's and moves them by the method's types,
    // as the Swift providers' sends do.
    void *linux_send = dlsym(NULL, "perry_ppc_send");
    if (linux_send) objc_send = (id (*)(id, SEL, ...))linux_send;
    void *linux_send_stret = dlsym(NULL, "perry_ppc_send_stret");
    if (linux_send_stret) objc_send_rect = objc_send_stret = (id (*)(id, SEL, ...))linux_send_stret;
#endif
    objc_selector = (SEL (*)(const char *))info->lookup_symbol(objc, "_sel_registerName");
    objc_class = (id (*)(const char *))info->lookup_symbol(objc, "_objc_getClass");
    // AppKit's provider, for the windows and events Carbon's are.
    info->lookup_symbol(APPKIT, "_NSApplicationMain");
    HI_STRINGS(MAKE_STRING)
}

void *carbon_function(const char *library, const char *name) {
    return carbon_lookup ? carbon_lookup(library, name) : NULL;
}

void *carbon_darwin_function(void *function) {
#if defined(__powerpc__) && !defined(__powerpc64__)
    static void *(*callable)(void *);
    if (!callable) callable = (void *(*)(void *))dlsym(RTLD_DEFAULT, "perry_ppc_linux_callable");
    if (callable) return callable(function);
#endif
    return function;
}

void carbon_warn(const char *format, ...) {
    char line[1024];
    va_list arguments;
    va_start(arguments, format);
    vsnprintf(line, sizeof line, format, arguments);
    va_end(arguments);
    fprintf(stderr, "perry: Carbon: %s\n", line);
}

bool carbon_trace_enabled(void) {
    static int enabled = -1;
    if (enabled < 0) enabled = getenv("PERRY_CARBON_TRACE") != NULL;
    return enabled;
}

id carbon_application(void) {
    static id application;
    if (!application) {
        application = SEND(CLASS("NSApplication"), "sharedApplication");
        SEND(application, "finishLaunching");
        // AppKit starts PERRY_APPKIT_CLICKS's scripted clicks and typing in
        // -run, which a Carbon program's own event loop never calls.
        if (getenv("PERRY_APPKIT_CLICKS"))
            ((void (*)(id, SEL, SEL, id, double))objc_send)(application, SELECTOR("performSelector:withObject:afterDelay:"),
                                                            SELECTOR("_perryScriptedClick"), NULL, 6.0);
    }
    return application;
}

id carbon_string(const char *utf8) {
    return ((id (*)(id, SEL, const char *))objc_send)(CLASS("NSString"), SELECTOR("stringWithUTF8String:"), utf8 ? utf8 : "");
}

void *carbon_copy_string(const char *utf8) { return (void *)SEND(carbon_string(utf8), "retain"); }

double carbon_now(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (double)now.tv_sec + (double)now.tv_nsec / 1e9;
}

// MARK: - Power Manager

/// Whether the system may sleep while the program runs, which games turn
/// off; the system here has no sleep of its own to turn off.
OSErr carbon_AutoSleepControl(Boolean enableSleep) CARBON_SYMBOL(AutoSleepControl);
OSErr carbon_AutoSleepControl(Boolean enableSleep) {
    (void)enableSleep;
    return noErr;
}

// MARK: - Open Transport

#pragma pack(push, 2)
typedef struct {
    uint32_t fAddress, fNetmask, fBroadcastAddr, fDefaultGatewayAddr, fDNSAddr;
    uint16_t fVersion, fHWAddrLen;
    uint8_t *fHWAddr;
    char fDomainName[256];
    uint32_t fIPSecondaryCount;
    uint8_t fReserved[252];
} InetInterfaceInfo;
#pragma pack(pop)

// The IPv4 address of /proc/net/route's default route for an interface, or
// of /etc/resolv.conf's first name server: 0 when there is none.
static uint32_t default_gateway(const char *interface) {
    FILE *routes = fopen("/proc/net/route", "r");
    if (!routes) return 0;
    char line[256], name[64];
    unsigned destination, gateway, flags;
    uint32_t found = 0;
    while (!found && fgets(line, sizeof line, routes))
        if (sscanf(line, "%63s %x %x %x", name, &destination, &gateway, &flags) == 4 &&
            destination == 0 && (flags & 2) && strcmp(name, interface) == 0)
            found = gateway;   // as it is in memory: network order
    fclose(routes);
    return found;
}

static uint32_t name_server(void) {
    FILE *resolv = fopen("/etc/resolv.conf", "r");
    if (!resolv) return 0;
    char line[256], address[64];
    struct in_addr found = { 0 };
    while (!found.s_addr && fgets(line, sizeof line, resolv))
        if (sscanf(line, " nameserver %63s", address) == 1) inet_pton(AF_INET, address, &found);
    fclose(resolv);
    return found.s_addr;
}

/// An IPv4 interface's addresses: the index'th that is up and not the
/// loopback, the first for kDefaultInetInterface (-1). Addresses are as
/// InetHost keeps them, in network order.
OSStatus carbon_OTInetGetInterfaceInfo(InetInterfaceInfo *info, int32_t index) CARBON_SYMBOL(OTInetGetInterfaceInfo);
OSStatus carbon_OTInetGetInterfaceInfo(InetInterfaceInfo *info, int32_t index) {
    enum { kOTNotFoundErr = -3201 };
    if (!info) return paramErr;
    struct ifaddrs *interfaces;
    if (getifaddrs(&interfaces) != 0) return kOTNotFoundErr;
    int32_t wanted = index < 0 ? 0 : index, seen = 0;
    OSStatus status = kOTNotFoundErr;
    for (struct ifaddrs *each = interfaces; each; each = each->ifa_next) {
        if (!each->ifa_addr || each->ifa_addr->sa_family != AF_INET || !(each->ifa_flags & IFF_UP) ||
            (each->ifa_flags & IFF_LOOPBACK) || seen++ != wanted)
            continue;
        memset(info, 0, sizeof *info);
        info->fAddress = ((struct sockaddr_in *)each->ifa_addr)->sin_addr.s_addr;
        if (each->ifa_netmask) info->fNetmask = ((struct sockaddr_in *)each->ifa_netmask)->sin_addr.s_addr;
        if ((each->ifa_flags & IFF_BROADCAST) && each->ifa_broadaddr)
            info->fBroadcastAddr = ((struct sockaddr_in *)each->ifa_broadaddr)->sin_addr.s_addr;
        info->fDefaultGatewayAddr = default_gateway(each->ifa_name);
        info->fDNSAddr = name_server();
        info->fVersion = 3;   // kInetInterfaceInfoVersion
        status = noErr;
        break;
    }
    freeifaddrs(interfaces);
    return status;
}

// MARK: - Dates and times

#pragma pack(push, 2)
typedef struct { uint16_t highSeconds; uint32_t lowSeconds; uint16_t fraction; } LocalDateTime;
#pragma pack(pop)

uint32_t carbon_TickCount(void) CARBON_SYMBOL(TickCount);

// Multiprocessing Services' task and synchronization providers are ready
// when Carbon loads, with no deferred initialization on the calling thread.
bool carbon_MPIsFullyInitialized(void) CARBON_SYMBOL(_MPIsFullyInitialized);
bool carbon_MPIsFullyInitialized(void) { return true; }

void carbon_Delay(uint32_t ticks, uint32_t *final_ticks) CARBON_SYMBOL(Delay);
void carbon_Delay(uint32_t ticks, uint32_t *final_ticks) {
    if (ticks) {
        struct timespec remaining = {
            .tv_sec = ticks / 60,
            .tv_nsec = (ticks % 60 * INT64_C(1000000000) + 59) / 60,
        };
        while (nanosleep(&remaining, &remaining) == -1 && errno == EINTR) {}
    }
    if (final_ticks)
        *final_ticks = carbon_TickCount();
}

OSStatus carbon_ConvertLocalTimeToUTC(uint32_t local, uint32_t *utc) CARBON_SYMBOL(ConvertLocalTimeToUTC);
OSStatus carbon_ConvertLocalTimeToUTC(uint32_t local, uint32_t *utc) {
    if (!utc) return paramErr;
    const int64_t seconds = (int64_t)local - 2082844800LL;
    time_t wall = (time_t)seconds;
    struct tm parts;
    if ((int64_t)wall != seconds || !gmtime_r(&wall, &parts)) return paramErr;
    parts.tm_isdst = -1;
    errno = 0;
    time_t absolute = mktime(&parts);
    if (absolute == (time_t)-1 && errno) return paramErr;
    *utc = (uint32_t)((int64_t)absolute + 2082844800LL);
    return noErr;
}

OSStatus carbon_GetUTCDateTime(UTCDateTime *utc, uint32_t options) CARBON_SYMBOL(GetUTCDateTime);
OSStatus carbon_GetUTCDateTime(UTCDateTime *utc, uint32_t options) {
    if (!utc || options) return paramErr;
    struct timespec now;
    if (clock_gettime(CLOCK_REALTIME, &now) != 0) return -36; // ioErr
    uint64_t seconds = (uint64_t)((int64_t)now.tv_sec + 2082844800LL);
    utc->highSeconds = (uint16_t)(seconds >> 32);
    utc->lowSeconds = (uint32_t)seconds;
    utc->fraction = (uint16_t)((uint64_t)now.tv_nsec * 65536 / 1000000000);
    return noErr;
}

// MARK: - Memory

/// The Memory Manager's copies, which overlap as memmove's may.
void carbon_BlockMove(const void *source, void *destination, long size) CARBON_SYMBOL(BlockMove);
void carbon_BlockMove(const void *source, void *destination, long size) {
    if (source && destination && size > 0) memmove(destination, source, (size_t)size);
}

void carbon_BlockMoveData(const void *source, void *destination, long size) CARBON_SYMBOL(BlockMoveData);
void carbon_BlockMoveData(const void *source, void *destination, long size) { carbon_BlockMove(source, destination, size); }

void carbon_BlockZero(void *destination, long size) CARBON_SYMBOL(BlockZero);
void carbon_BlockZero(void *destination, long size) {
    if (destination && size > 0) memset(destination, 0, (size_t)size);
}

// MARK: - UPPs

// A universal procedure pointer is the procedure itself.
#define UPP(name) \
    void *carbon_New##name##UPP(void *procedure) CARBON_SYMBOL(New##name##UPP); \
    void *carbon_New##name##UPP(void *procedure) { return procedure; } \
    void carbon_Dispose##name##UPP(void *procedure) CARBON_SYMBOL(Dispose##name##UPP); \
    void carbon_Dispose##name##UPP(void *procedure) { (void)procedure; }

UPP(EventHandler)
UPP(EventLoopTimer)
UPP(EventLoopIdleTimer)
UPP(DragTrackingHandler)
UPP(DragReceiveHandler)
UPP(AEEventHandler)
UPP(AEIdle)
UPP(AEFilter)
UPP(OSLAccessor)
UPP(OSLDisposeToken)
UPP(OSLCount)
UPP(OSLCompare)
UPP(SndCallBack)
UPP(DMDisplayModeListIterator)
UPP(EventComparator)
UPP(ControlAction)
UPP(ModalFilter)
UPP(NavEvent)
UPP(MovieProgress)
UPP(WindowPaint)
UPP(TXNScrollInfo)
UPP(GrowZone)
UPP(MenuDef)
UPP(ListDef)

static void *grow_zone;
void carbon_SetGrowZone(void *routine) CARBON_SYMBOL(SetGrowZone);
void carbon_SetGrowZone(void *routine) { grow_zone = routine; }
void *carbon_GetGrowZone(void) CARBON_SYMBOL(GetGrowZone);
void *carbon_GetGrowZone(void) { return grow_zone; }

int16_t carbon_GetApplicationScript(void) CARBON_SYMBOL(GetApplicationScript);
int16_t carbon_GetApplicationScript(void) { return 0; } // smRoman

uint32_t carbon_GetApplicationTextEncoding(void) CARBON_SYMBOL(GetApplicationTextEncoding);
uint32_t carbon_GetApplicationTextEncoding(void) { return 0; } // kTextEncodingMacRoman

int32_t carbon_FreeMem(void) CARBON_SYMBOL(FreeMem);
int32_t carbon_FreeMem(void) {
    long pages = sysconf(_SC_AVPHYS_PAGES);
    long page_size = sysconf(_SC_PAGESIZE);
    if (pages <= 0 || page_size <= 0) return 0;
    if (pages > INT32_MAX / page_size) return INT32_MAX;
    return (int32_t)(pages * page_size);
}

int16_t carbon_GetSysFont(void) CARBON_SYMBOL(GetSysFont);
int16_t carbon_GetSysFont(void) { return 0; }

int16_t carbon_FontScript(void) CARBON_SYMBOL(FontScript);
int16_t carbon_FontScript(void) { return 0; }

int16_t carbon_CharacterByteType(const void *text, int16_t offset, int16_t script) CARBON_SYMBOL(CharacterByteType);
int16_t carbon_CharacterByteType(const void *text, int16_t offset, int16_t script) {
    // MacRoman is the Script Manager's installed script. Every byte is
    // a complete character, including bytes above ASCII.
    return 0; // smSingleByte
}

OSErr carbon_AEManagerInfo(uint32_t keyword, long *result) CARBON_SYMBOL(AEManagerInfo);
OSErr carbon_AEManagerInfo(uint32_t keyword, long *result) {
    if (!result) return paramErr;
    if (keyword == 0x76657273) { *result = 0x01108000; return noErr; } // 'vers'
    if (keyword == 0x72656372) { *result = 0; return noErr; } // 'recr'
    return -1701; // errAEDescNotFound
}

#pragma pack(push, 2)
typedef struct {
    uint32_t font_id;
    int32_t point_size;
    uint32_t encoding;
    uint8_t style;
} CarbonTXNPreferredFont;
#pragma pack(pop)

static struct {
    CarbonTXNPreferredFont *fonts;
    unsigned long count;
    uint32_t options;
} textension;

void carbon_TXNTerminateTextension(void) CARBON_SYMBOL(TXNTerminateTextension);
void carbon_TXNTerminateTextension(void) {
    free(textension.fonts);
    textension.fonts = NULL;
    textension.count = 0;
    textension.options = 0;
}

OSStatus carbon_TXNInitTextension(const CarbonTXNPreferredFont *fonts, unsigned long count, uint32_t options)
    CARBON_SYMBOL(TXNInitTextension);
OSStatus carbon_TXNInitTextension(const CarbonTXNPreferredFont *fonts, unsigned long count, uint32_t options) {
    if ((count && !fonts) || count > SIZE_MAX / sizeof(*fonts)) return paramErr;
    CarbonTXNPreferredFont *copy = NULL;
    if (count) {
        copy = malloc(count * sizeof(*fonts));
        if (!copy) return memFullErr;
        memcpy(copy, fonts, count * sizeof(*fonts));
    }
    carbon_TXNTerminateTextension();
    textension.fonts = copy;
    textension.count = count;
    textension.options = options;
    return noErr;
}

typedef struct {
    uint32_t type;
    void *procedure;
} CarbonListDefinition;

static CarbonListDefinition list_definitions[UINT16_MAX + 1];

OSStatus carbon_RegisterListDefinition(int16_t resource, const CarbonListDefinition *definition)
    CARBON_SYMBOL(RegisterListDefinition);
OSStatus carbon_RegisterListDefinition(int16_t resource, const CarbonListDefinition *definition) {
    if (!definition || !definition->procedure) return paramErr;
    list_definitions[(uint16_t)resource] = *definition;
    return noErr;
}

// Master pointers are allocated individually by the host memory manager.
OSStatus carbon_MoreMasterPointers(uint32_t count) CARBON_SYMBOL(MoreMasterPointers);
OSStatus carbon_MoreMasterPointers(uint32_t count) { (void)count; return noErr; }

void carbon_DebugAssert(OSType component, uint32_t options, const char *assertion,
    const char *label, const char *error, const char *file, long line, void *value) CARBON_SYMBOL(DebugAssert);
void carbon_DebugAssert(OSType component, uint32_t options, const char *assertion,
    const char *label, const char *error, const char *file, long line, void *value) {
    (void)component;
    (void)options;
    fprintf(stderr, "perry: Carbon assertion at %s:%ld: %s %s %s (%p)\n", file ? file : "?", line,
            assertion ? assertion : "", label ? label : "", error ? error : "", value);
}

// MARK: - Cursor and menu bar

static int cursor_hidden;

void carbon_InitCursor(void) CARBON_SYMBOL(InitCursor);
void carbon_InitCursor(void) {
    SEND(SEND(CLASS("NSCursor"), "arrowCursor"), "set");
    while (cursor_hidden > 0) {
        SEND(CLASS("NSCursor"), "unhide");
        cursor_hidden--;
    }
}

void carbon_cursor_named(const char *name) { SEND(objc_send(CLASS("NSCursor"), objc_selector(name)), "set"); }

void carbon_HideCursor(void) CARBON_SYMBOL(HideCursor);
void carbon_HideCursor(void) {
    if (cursor_hidden++ == 0) SEND(CLASS("NSCursor"), "hide");
}

void carbon_ShowCursor(void) CARBON_SYMBOL(ShowCursor);
void carbon_ShowCursor(void) {
    if (cursor_hidden > 0 && --cursor_hidden == 0) SEND(CLASS("NSCursor"), "unhide");
}

// Cursors from 'CURS' resources are the arrow; the watch (4) too.
void *carbon_GetCursor(int16_t identifier) CARBON_SYMBOL(GetCursor);
void *carbon_GetCursor(int16_t identifier) {
    static void *cursor = &cursor;
    (void)identifier;
    return &cursor;
}

void carbon_SetCursor(const void *cursor) CARBON_SYMBOL(SetCursor);
void carbon_SetCursor(const void *cursor) {
    (void)cursor;
    SEND(SEND(CLASS("NSCursor"), "arrowCursor"), "set");
}

// Cursors a program makes of its own pixels and sets by name. The pixels
// are 32-bit ARGB, a world's pixel map; the mask, for displays that had no
// alpha, isn't needed.
static struct named_cursor { char name[128]; id cursor; } named_cursors[16];

static struct named_cursor *named_cursor(const char *name, bool make) {
    struct named_cursor *spare = NULL;
    if (!name) return NULL;
    for (size_t index = 0; index < sizeof named_cursors / sizeof named_cursors[0]; index++) {
        if (named_cursors[index].cursor && strncmp(named_cursors[index].name, name, 127) == 0) return &named_cursors[index];
        if (!named_cursors[index].cursor && !spare) spare = &named_cursors[index];
    }
    return make ? spare : NULL;
}

bool carbon_named_cursor_exists(const char *name) { return named_cursor(name, false) != NULL; }

OSStatus carbon_QDRegisterNamedPixMapCursor(PixMapHandle pixels, PixMapHandle mask, Point hotSpot, const char *name)
    CARBON_SYMBOL(QDRegisterNamedPixMapCursor);
OSStatus carbon_QDRegisterNamedPixMapCursor(PixMapHandle pixels, PixMapHandle mask, Point hotSpot, const char *name) {
    (void)mask;
    if (!pixels || !*pixels || !name || !name[0]) return paramErr;
    PixMap *pixmap = *pixels;
    int width = pixmap->bounds.right - pixmap->bounds.left, height = pixmap->bounds.bottom - pixmap->bounds.top;
    size_t stride = (size_t)(pixmap->rowBytes & 0x3fff);
    if (pixmap->pixelSize != 32 || width <= 0 || height <= 0 || !pixmap->baseAddr || stride < (size_t)width * 4) return paramErr;
    struct named_cursor *entry = named_cursor(name, true);
    if (!entry) return memFullErr;

    const char *library = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices";
    void *(*color_space)(void) = (void *(*)(void))carbon_function(library, "_CGColorSpaceCreateDeviceRGB");
    void *(*provider)(void *, const void *, size_t, void *) =
        (void *(*)(void *, const void *, size_t, void *))carbon_function(library, "_CGDataProviderCreateWithData");
    void *(*image)(size_t, size_t, size_t, size_t, size_t, void *, uint32_t, void *, const void *, bool, int) =
        (void *(*)(size_t, size_t, size_t, size_t, size_t, void *, uint32_t, void *, const void *, bool, int))carbon_function(
            library, "perry_native_CGImageCreate");
    void (*release_provider)(void *) = (void (*)(void *))carbon_function(library, "_CGDataProviderRelease");
    void (*release_image)(void *) = (void (*)(void *))carbon_function(library, "_CGImageRelease");
    if (!color_space || !provider || !image || !release_provider || !release_image) return paramErr;
    // A copy, which the image keeps: the program goes on to free its world.
    void *copy = malloc(stride * (size_t)height);
    if (!copy) return memFullErr;
    memcpy(copy, pixmap->baseAddr, stride * (size_t)height);
    void *data = provider(copy, copy, stride * (size_t)height, (void *)free);
    // kCGImageAlphaFirst, big-endian: ARGB as the bytes come.
    void *picture = image((size_t)width, (size_t)height, 8, 32, stride, color_space(), 4 | (4u << 12), data, NULL, false, 0);
    release_provider(data);
    if (!picture) return paramErr;
    NSSize size = {(CGFloat)width, (CGFloat)height};
    id made = ((id (*)(id, SEL, void *, NSSize))objc_send)(SEND(CLASS("NSImage"), "alloc"), SELECTOR("initWithCGImage:size:"), picture, size);
    release_image(picture);
    if (!made) return paramErr;
    NSPoint spot = {(CGFloat)hotSpot.h, (CGFloat)hotSpot.v};
    id cursor = ((id (*)(id, SEL, id, NSPoint))objc_send)(SEND(CLASS("NSCursor"), "alloc"), SELECTOR("initWithImage:hotSpot:"), made, spot);
    SEND(made, "release");
    if (!cursor) return paramErr;
    if (entry->cursor) SEND(entry->cursor, "release");
    strncpy(entry->name, name, sizeof entry->name - 1);
    entry->name[sizeof entry->name - 1] = 0;
    entry->cursor = cursor;
    return noErr;
}

OSStatus carbon_QDSetNamedPixMapCursor(const char *name) CARBON_SYMBOL(QDSetNamedPixMapCursor);
OSStatus carbon_QDSetNamedPixMapCursor(const char *name) {
    struct named_cursor *entry = named_cursor(name, false);
    if (!entry) return paramErr;
    SEND(entry->cursor, "set");
    return noErr;
}

OSStatus carbon_QDUnregisterNamedPixMapCursor(const char *name) CARBON_SYMBOL(QDUnregisterNamedPixMapCursor);
OSStatus carbon_QDUnregisterNamedPixMapCursor(const char *name) {
    struct named_cursor *entry = named_cursor(name, false);
    if (!entry) return paramErr;
    SEND(entry->cursor, "release");
    entry->cursor = NULL;
    return noErr;
}

/// The name it has in Carbon's own headers and library, misspelled.
OSStatus carbon_QDUnregisterNamedPixMapCursur(const char *name) CARBON_SYMBOL(QDUnregisterNamedPixMapCursur);
OSStatus carbon_QDUnregisterNamedPixMapCursur(const char *name) { return carbon_QDUnregisterNamedPixMapCursor(name); }

static uint32_t ui_mode, ui_options;

void carbon_HideMenuBar(void) CARBON_SYMBOL(HideMenuBar);
void carbon_HideMenuBar(void) { ui_mode = 3; }  // kUIModeAllHidden

void carbon_ShowMenuBar(void) CARBON_SYMBOL(ShowMenuBar);
void carbon_ShowMenuBar(void) { ui_mode = 0; }

bool ui_menu_bar_visible(void) { return ui_mode == 0; }

void carbon_GetSystemUIMode(uint32_t *mode, uint32_t *options) CARBON_SYMBOL(GetSystemUIMode);
void carbon_GetSystemUIMode(uint32_t *mode, uint32_t *options) {
    if (mode) *mode = ui_mode;
    if (options) *options = ui_options;
}

void carbon_SysBeep(int16_t duration) CARBON_SYMBOL(SysBeep);
void carbon_SysBeep(int16_t duration) {
    (void)duration;
    void (*beep)(void) = (void (*)(void))carbon_function(APPKIT, "_NSBeep");
    if (beep) beep();
}

// MARK: - QuickDraw globals

// The five patterns, eight rows of bits each.
#define PATTERN(name, a, b) \
    const uint8_t *carbon_GetQDGlobals##name(uint8_t *pattern) CARBON_SYMBOL(GetQDGlobals##name); \
    const uint8_t *carbon_GetQDGlobals##name(uint8_t *pattern) { \
        for (int row = 0; row < 8; row++) pattern[row] = row & 1 ? (b) : (a); \
        return pattern; \
    }

PATTERN(Black, 0xff, 0xff)
PATTERN(White, 0x00, 0x00)
PATTERN(Gray, 0xaa, 0x55)
PATTERN(LightGray, 0x88, 0x22)
PATTERN(DarkGray, 0x77, 0xdd)

// MARK: - Machine

id carbon_CSCopyUserName(Boolean shortName) CARBON_SYMBOL(CSCopyUserName);
id carbon_CSCopyUserName(Boolean shortName) {
    id process = SEND(CLASS("NSProcessInfo"), "processInfo");
    id name = shortName ? SEND(process, "userName") : SEND(process, "fullUserName");
    return name ? SEND(name, "retain") : NULL;
}

/// The computer's name, as the Sharing preferences give it: the host name.
void *carbon_CSCopyMachineName(void) CARBON_SYMBOL(CSCopyMachineName);
void *carbon_CSCopyMachineName(void) {
    char name[256] = "";
    gethostname(name, sizeof name - 1);
    char *dot = strchr(name, '.');
    if (dot) *dot = 0;
    return SEND(carbon_string(name), "retain");
}

int32_t carbon_U64Compare(uint64_t left, uint64_t right) CARBON_SYMBOL(U64Compare);
int32_t carbon_U64Compare(uint64_t left, uint64_t right) {
    return (left > right) - (left < right);
}

// Unicode Utilities uses UTF-16 offsets, as do ICU's boundary iterators.
enum {
    uc_char = 1 << 0, uc_cluster = 1 << 2, uc_word = 1 << 4,
    uc_line = 1 << 6, uc_paragraph = 1 << 8,
    uc_leading = 1 << 0, uc_backwards = 1 << 1, uc_iterate = 1 << 2,
    uc_missing_type = -25341,
};

OSStatus carbon_UCCreateTextBreakLocator(void *locale, uint32_t variant, uint32_t types, uint32_t **out)
    CARBON_SYMBOL(UCCreateTextBreakLocator);
OSStatus carbon_UCCreateTextBreakLocator(void *locale, uint32_t variant, uint32_t types, uint32_t **out) {
    (void)locale;
    (void)variant;
    if (!out) return paramErr;
    uint32_t *locator = malloc(sizeof *locator);
    *out = locator;
    if (!locator) return memFullErr;
    *locator = types;
    return noErr;
}

OSStatus carbon_UCDisposeTextBreakLocator(uint32_t **locator) CARBON_SYMBOL(UCDisposeTextBreakLocator);
OSStatus carbon_UCDisposeTextBreakLocator(uint32_t **locator) {
    if (!locator) return paramErr;
    free(*locator);
    *locator = NULL;
    return noErr;
}

OSStatus carbon_UCFindTextBreak(const uint32_t *locator, uint32_t type, uint32_t options, const uint16_t *text,
                               uint32_t length, uint32_t start, uint32_t *out) CARBON_SYMBOL(UCFindTextBreak);
OSStatus carbon_UCFindTextBreak(const uint32_t *locator, uint32_t type, uint32_t options, const uint16_t *text,
                               uint32_t length, uint32_t start, uint32_t *out) {
    if (!out || start > length || length > INT32_MAX || (length && !text)) return paramErr;
    if (type != uc_char && (!locator || !(*locator & type))) return uc_missing_type;
    if (length == 0) { *out = 0; return noErr; }

    bool backwards = (options & uc_backwards) != 0;
    bool include_start = (options & uc_iterate) == 0 && ((options & uc_leading) != 0) == backwards;
    int32_t position = (int32_t)start;
    if (include_start) position += backwards ? 1 : -1;
    if (type == uc_char || type == uc_paragraph) {
        while (true) {
            position += backwards ? -1 : 1;
            if (position <= 0 || position >= (int32_t)length) break;
            uint16_t previous = text[position - 1], next = text[position];
            if (previous == '\r' && next == '\n') continue;
            if (type == uc_char) {
                if (previous < 0xd800 || previous >= 0xdc00 || next < 0xdc00 || next >= 0xe000) break;
            } else if (previous == '\r' || previous == '\n' || previous == 0x2029) {
                break;
            }
        }
    } else {
        int32_t kind;
        switch (type) {
        case uc_cluster: kind = 0; break; // UBRK_CHARACTER
        case uc_word: kind = 1; break;    // UBRK_WORD
        case uc_line: kind = 2; break;    // UBRK_LINE
        default: return paramErr;
        }
        void *icu = dlopen("lib_FoundationICU.so", RTLD_LAZY | RTLD_LOCAL);
        if (!icu) return unimpErr;
        void *(*open_break)(int32_t, const char *, const uint16_t *, int32_t, int32_t *) = dlsym(icu, "swift_ubrk_open");
        int32_t (*find_break)(void *, int32_t) = dlsym(icu, backwards ? "swift_ubrk_preceding" : "swift_ubrk_following");
        void (*close_break)(void *) = dlsym(icu, "swift_ubrk_close");
        if (!open_break || !find_break || !close_break) { dlclose(icu); return unimpErr; }

        int32_t error = 0;
        void *iterator = open_break(kind, NULL, text, (int32_t)length, &error);
        if (iterator && error <= 0) {
            position = find_break(iterator, position);
            if (position < 0) position = backwards ? 0 : (int32_t)length;
        }
        if (iterator) close_break(iterator);
        dlclose(icu);
        if (!iterator || error > 0) return paramErr;
    }
    *out = position <= 0 ? 0 : (uint32_t)position < length ? (uint32_t)position : length;
    return noErr;
}


// The legacy Image Capture Manager has no device service in this provider.
// Return its communication error without producing an object or starting I/O.
enum { kICACommunicationErr = -9900 };

typedef void (*ICACompletion)(void *);

OSErr carbon_ICAGetDeviceList(void *parameters, ICACompletion completion) CARBON_SYMBOL(ICAGetDeviceList);
OSErr carbon_ICAGetDeviceList(void *parameters, ICACompletion completion) {
    (void)completion;
    return parameters ? kICACommunicationErr : paramErr;
}

OSErr carbon_ICARegisterEventNotification(void *parameters, ICACompletion completion)
    CARBON_SYMBOL(ICARegisterEventNotification);
OSErr carbon_ICARegisterEventNotification(void *parameters, ICACompletion completion) {
    (void)completion;
    return parameters ? kICACommunicationErr : paramErr;
}
