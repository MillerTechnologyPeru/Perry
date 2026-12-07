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
SEL (*objc_selector)(const char *);
id (*objc_class)(const char *);
void *(*carbon_lookup)(const char *library, const char *name);

__attribute__((visibility("default")))
void perry_provider_startup(const perry_startup_info *info) {
    if (info->version < 2 || !info->lookup_symbol) return;
    carbon_lookup = info->lookup_symbol;
    const char *objc = "/usr/lib/libobjc.A.dylib";
    objc_send = (id (*)(id, SEL, ...))info->lookup_symbol(objc, "_objc_msgSend");
    objc_send_stret = objc_send;
#if defined(__powerpc__) && !defined(__powerpc64__)
    // On 32-bit PowerPC, objc_msgSend takes Darwin's arguments, which
    // differ from this code's where they're floating point or structures
    // (an NSRect: four floats in f1-f4 there, a pointer to a copy here).
    // The loader's send takes Linux's and moves them by the method's types,
    // as the Swift providers' sends do.
    void *linux_send = dlsym(NULL, "perry_ppc_send");
    if (linux_send) objc_send = (id (*)(id, SEL, ...))linux_send;
    void *linux_send_stret = dlsym(NULL, "perry_ppc_send_stret");
    if (linux_send_stret) objc_send_stret = (id (*)(id, SEL, ...))linux_send_stret;
#endif
    objc_selector = (SEL (*)(const char *))info->lookup_symbol(objc, "_sel_registerName");
    objc_class = (id (*)(const char *))info->lookup_symbol(objc, "_objc_getClass");
    // AppKit's provider, for the windows and events Carbon's are.
    info->lookup_symbol(APPKIT, "_NSApplicationMain");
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

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these
// MARK: - Script Manager

// One script, Roman, with English and the United States' conventions.
enum {
    smScriptEnabled = 4, smScriptRight = 6, smScriptSysFond = 12, smScriptAppFond = 14,
    smScriptNumber = 16, smScriptDate = 18, smScriptEncoding = 26, smScriptLang = 28,
    smScriptMonoFondSize = 78, smScriptPrefFondSize = 80, smScriptSmallFondSize = 82,
    smScriptSysFondSize = 84, smScriptAppFondSize = 86, smScriptHelpFondSize = 88,
};

long carbon_GetScriptVariable(int16_t script, int16_t selector) CARBON_SYMBOL(GetScriptVariable);
long carbon_GetScriptVariable(int16_t script, int16_t selector) {
    if (script != 0) return 0;
    switch (selector) {
    case smScriptEnabled: return -1;
    case smScriptSysFond: return 0;        // the system font
    case smScriptAppFond: return 1;        // the application font
    case smScriptSysFondSize: case smScriptAppFondSize: return 12;
    case smScriptMonoFondSize: case smScriptPrefFondSize: return 0x0016000c;  // Monaco 12
    case smScriptSmallFondSize: case smScriptHelpFondSize: return 9;
    default: return 0;                    // left to right, langEnglish, MacRoman
    }
}

enum { smVersion = 0, smEnabled = 2, smSysScript = 18, smKeyScript = 22, smRegionCode = 40, smKeyCache = 64 };

long carbon_GetScriptManagerVariable(int16_t selector) CARBON_SYMBOL(GetScriptManagerVariable);
long carbon_GetScriptManagerVariable(int16_t selector) {
    switch (selector) {
    case smVersion: return 0x0710;
    case smEnabled: return 1;
    default: return 0;                    // smRoman, verUS
    }
}

int16_t carbon_IntlScript(void) CARBON_SYMBOL(IntlScript);
int16_t carbon_IntlScript(void) { return 0; }
#endif  // PERRY_CARBON_SWIFT

// MARK: - Dates and times

#pragma pack(push, 2)
typedef struct { uint16_t highSeconds; uint32_t lowSeconds; uint16_t fraction; } UTCDateTime;
typedef struct { uint16_t highSeconds; uint32_t lowSeconds; uint16_t fraction; } LocalDateTime;
#pragma pack(pop)

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these

// Seconds since the start of 1904, in local time, as the Mac's clock counts.
static uint32_t mac_seconds(time_t unix_time) {
    struct tm local;
    localtime_r(&unix_time, &local);
    return (uint32_t)((int64_t)unix_time + local.tm_gmtoff + 2082844800LL);
}

void carbon_GetDateTime(uint32_t *seconds) CARBON_SYMBOL(GetDateTime);
void carbon_GetDateTime(uint32_t *seconds) {
    if (seconds) *seconds = mac_seconds(time(NULL));
}

static void date_from(int64_t mac, DateTimeRec *date) {
    time_t unix_time = (time_t)(mac - 2082844800LL);
    struct tm parts;
    gmtime_r(&unix_time, &parts);
    date->year = (int16_t)(parts.tm_year + 1900);
    date->month = (int16_t)(parts.tm_mon + 1);
    date->day = (int16_t)parts.tm_mday;
    date->hour = (int16_t)parts.tm_hour;
    date->minute = (int16_t)parts.tm_min;
    date->second = (int16_t)parts.tm_sec;
    date->dayOfWeek = (int16_t)(parts.tm_wday + 1);
}

void carbon_SecondsToDate(uint32_t seconds, DateTimeRec *date) CARBON_SYMBOL(SecondsToDate);
void carbon_SecondsToDate(uint32_t seconds, DateTimeRec *date) {
    if (date) date_from(seconds, date);
}

/// The inverse of SecondsToDate, ignoring the day of the week.
void carbon_DateToSeconds(const DateTimeRec *date, uint32_t *seconds) CARBON_SYMBOL(DateToSeconds);
void carbon_DateToSeconds(const DateTimeRec *date, uint32_t *seconds) {
    if (!date || !seconds) return;
    struct tm parts = {
        .tm_year = date->year - 1900, .tm_mon = date->month - 1, .tm_mday = date->day,
        .tm_hour = date->hour, .tm_min = date->minute, .tm_sec = date->second,
    };
    *seconds = (uint32_t)((int64_t)timegm(&parts) + 2082844800LL);
}

/// Where the Mac is: its latitude and longitude, not known here, and its
/// offset from UTC in seconds in gmtDelta's low 24 bits, with daylight
/// saving's flag (0x80) in its high byte, from the time zone.
typedef struct {
    int32_t latitude;
    int32_t longitude;
    int32_t gmtDelta;
} MachineLocation;

void carbon_ReadLocation(MachineLocation *location) CARBON_SYMBOL(ReadLocation);
void carbon_ReadLocation(MachineLocation *location) {
    if (!location) return;
    time_t now = time(NULL);
    struct tm parts;
    localtime_r(&now, &parts);
    location->latitude = 0;
    location->longitude = 0;
    location->gmtDelta = (int32_t)((uint32_t)parts.tm_gmtoff & 0x00ffffff) | (parts.tm_isdst > 0 ? (int32_t)0x80000000 : 0);
}

// MARK: - SANE's decimal records

// A number as decimal digits: decimal is the sign, the exponent and up to
// 36 digits (sig, a Pascal string), the number being sig × 10^exp; decform
// asks for a number of significant digits (FLOATDECIMAL) or of digits after
// the point (FIXEDDECIMAL).
#pragma pack(push, 2)
typedef struct {
    int8_t style;
    int8_t unused;
    int16_t digits;
} decform;

typedef struct {
    int8_t sgn;
    int8_t unused;
    int16_t exp;
    struct {
        uint8_t length;
        uint8_t text[36];
        uint8_t unused;
    } sig;
} decimal;
#pragma pack(pop)

enum { FLOATDECIMAL = 0, FIXEDDECIMAL = 1, SIGDIGLEN = 36 };

void carbon_num2dec(const decform *form, double x, decimal *d) CARBON_SYMBOL(num2dec);
void carbon_num2dec(const decform *form, double x, decimal *d) {
    if (!d) return;
    memset(d, 0, sizeof *d);
    d->sgn = signbit(x) ? 1 : 0;
    double magnitude = fabs(x);
    if (isnan(magnitude) || isinf(magnitude)) {
        // SANE writes NaN as "N" and its code in hex, infinity as "I".
        d->sig.length = 1;
        d->sig.text[0] = isnan(magnitude) ? 'N' : 'I';
        return;
    }
    char text[512];
    int digits = form ? form->digits : 1;
    if (form && form->style == FIXEDDECIMAL) {
        if (digits < 0) digits = 0;
        if (digits > 80) digits = 80;
        snprintf(text, sizeof text, "%.*f", digits, magnitude);
        char *point = strchr(text, '.');
        if (point) memmove(point, point + 1, strlen(point));
        d->exp = (int16_t)-digits;
    } else {
        if (digits < 1) digits = 1;
        if (digits > SIGDIGLEN) digits = SIGDIGLEN;
        snprintf(text, sizeof text, "%.*e", digits - 1, magnitude);
        char *e = strchr(text, 'e');
        int exponent = e ? atoi(e + 1) : 0;
        if (e) *e = 0;
        char *point = strchr(text, '.');
        if (point) memmove(point, point + 1, strlen(point));
        d->exp = (int16_t)(exponent - (digits - 1));
    }
    // Leading zeros go, but a zero keeps its one digit.
    char *start = text;
    while (start[0] == '0' && start[1]) start++;
    size_t length = strlen(start);
    if (length > SIGDIGLEN) {
        // More digits than a record holds: the exponent takes the rest.
        d->exp = (int16_t)(d->exp + (int16_t)(length - SIGDIGLEN));
        length = SIGDIGLEN;
    }
    if (strcmp(start, "0") == 0) d->exp = 0;
    d->sig.length = (uint8_t)length;
    memcpy(d->sig.text, start, length);
}

/// The double a decimal record stands for.
double carbon_dec2num(const decimal *d) CARBON_SYMBOL(dec2num);
double carbon_dec2num(const decimal *d) {
    if (!d || d->sig.length == 0) return 0;
    if (d->sig.text[0] == 'I') return d->sgn ? -INFINITY : INFINITY;
    if (d->sig.text[0] == 'N') return NAN;
    char text[64];
    size_t length = d->sig.length > SIGDIGLEN ? SIGDIGLEN : d->sig.length;
    memcpy(text, d->sig.text, length);
    snprintf(text + length, sizeof text - length, "e%d", d->exp);
    double value = strtod(text, NULL);
    return d->sgn ? -value : value;
}

/// The date and time now, in local time.
void carbon_GetTime(DateTimeRec *date) CARBON_SYMBOL(GetTime);
void carbon_GetTime(DateTimeRec *date) {
    if (date) date_from(mac_seconds(time(NULL)), date);
}

#pragma pack(push, 2)
typedef struct {
    int16_t era, year, month, day, hour, minute, second, dayOfWeek, dayOfYear, weekOfYear, pm, res1, res2, res3;
} LongDateRec;
#pragma pack(pop)

void carbon_LongSecondsToDate(const int64_t *seconds, LongDateRec *date) CARBON_SYMBOL(LongSecondsToDate);
void carbon_LongSecondsToDate(const int64_t *seconds, LongDateRec *date) {
    if (!seconds || !date) return;
    memset(date, 0, sizeof *date);
    time_t unix_time = (time_t)(*seconds - 2082844800LL);
    struct tm parts;
    gmtime_r(&unix_time, &parts);
    date->year = (int16_t)(parts.tm_year + 1900);
    date->month = (int16_t)(parts.tm_mon + 1);
    date->day = (int16_t)parts.tm_mday;
    date->hour = (int16_t)parts.tm_hour;
    date->minute = (int16_t)parts.tm_min;
    date->second = (int16_t)parts.tm_sec;
    date->dayOfWeek = (int16_t)(parts.tm_wday + 1);
    date->dayOfYear = (int16_t)(parts.tm_yday + 1);
    date->weekOfYear = (int16_t)(parts.tm_yday / 7 + 1);
    date->pm = parts.tm_hour >= 12;
}

OSStatus carbon_ConvertUTCToLocalDateTime(const UTCDateTime *utc, LocalDateTime *local) CARBON_SYMBOL(ConvertUTCToLocalDateTime);
OSStatus carbon_ConvertUTCToLocalDateTime(const UTCDateTime *utc, LocalDateTime *local) {
    if (!utc || !local) return paramErr;
    int64_t seconds = ((int64_t)utc->highSeconds << 32) | utc->lowSeconds;
    time_t unix_time = (time_t)(seconds - 2082844800LL);
    struct tm parts;
    if (!localtime_r(&unix_time, &parts)) return paramErr;
    seconds += parts.tm_gmtoff;
    local->highSeconds = (uint16_t)(seconds >> 32);
    local->lowSeconds = (uint32_t)seconds;
    local->fraction = utc->fraction;
    return noErr;
}

OSStatus carbon_ConvertUTCToLocalTime(uint32_t utc, uint32_t *local) CARBON_SYMBOL(ConvertUTCToLocalTime);
OSStatus carbon_ConvertUTCToLocalTime(uint32_t utc, uint32_t *local) {
    if (!local) return paramErr;
    UTCDateTime source = {0, utc, 0};
    LocalDateTime destination;
    OSStatus status = carbon_ConvertUTCToLocalDateTime(&source, &destination);
    if (status == noErr) *local = destination.lowSeconds;
    return status;
}

/// Ticks, sixtieths of a second, since the system started.
/// The longest time between a double click's two clicks, in ticks: half a
/// second, the Mac's usual setting.
uint32_t carbon_GetDblTime(void) CARBON_SYMBOL(GetDblTime);
uint32_t carbon_GetDblTime(void) { return 30; }

/// The time between the caret's blinks, in ticks.
uint32_t carbon_GetCaretTime(void) CARBON_SYMBOL(GetCaretTime);
uint32_t carbon_GetCaretTime(void) { return 30; }

uint32_t carbon_TickCount(void) CARBON_SYMBOL(TickCount);
uint32_t carbon_TickCount(void) { return (uint32_t)(carbon_now() * 60.0); }

void carbon_Microseconds(UnsignedWide *microseconds) CARBON_SYMBOL(Microseconds);
void carbon_Microseconds(UnsignedWide *microseconds) {
    uint64_t now = (uint64_t)(carbon_now() * 1e6);
    microseconds->hi = (int32_t)(now >> 32);
    microseconds->lo = (int32_t)(uint32_t)now;
}
#endif  // PERRY_CARBON_SWIFT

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

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these
// Durations: positive milliseconds, negative microseconds. AbsoluteTime
// counts nanoseconds here, as mach_absolute_time does.
static int64_t duration_nanoseconds(int32_t duration) {
    return duration >= 0 ? (int64_t)duration * 1000000 : -(int64_t)duration * 1000;
}

uint64_t carbon_DurationToAbsolute(int32_t duration) CARBON_SYMBOL(DurationToAbsolute);
uint64_t carbon_DurationToAbsolute(int32_t duration) { return (uint64_t)duration_nanoseconds(duration); }

uint64_t carbon_AddDurationToAbsolute(int32_t duration, uint64_t absolute) CARBON_SYMBOL(AddDurationToAbsolute);
uint64_t carbon_AddDurationToAbsolute(int32_t duration, uint64_t absolute) {
    return absolute + (uint64_t)duration_nanoseconds(duration);
}

// MARK: - Atomic operations

Boolean carbon_CompareAndSwap(uint32_t old, uint32_t new, uint32_t *address) CARBON_SYMBOL(CompareAndSwap);
Boolean carbon_CompareAndSwap(uint32_t old, uint32_t new, uint32_t *address) {
    return __atomic_compare_exchange_n(address, &old, new, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}

/// The value before.
int32_t carbon_IncrementAtomic(int32_t *value) CARBON_SYMBOL(IncrementAtomic);
int32_t carbon_IncrementAtomic(int32_t *value) { return __atomic_fetch_add(value, 1, __ATOMIC_SEQ_CST); }

int32_t carbon_DecrementAtomic(int32_t *value) CARBON_SYMBOL(DecrementAtomic);
int32_t carbon_DecrementAtomic(int32_t *value) { return __atomic_fetch_sub(value, 1, __ATOMIC_SEQ_CST); }
#endif  // PERRY_CARBON_SWIFT

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these
// MARK: - Extended numbers

// SANE's 80-bit extended, as the Sound Manager's sample rates and AIFF
// files keep numbers: a sign and a 15-bit exponent, then a 64-bit
// mantissa with its leading one, the most significant word first.
#pragma pack(push, 2)
typedef struct {
    int16_t exp;
    uint16_t man[4];
} extended80;
#pragma pack(pop)

void carbon_dtox80(const double *value, extended80 *out) CARBON_SYMBOL(dtox80);
void carbon_dtox80(const double *value, extended80 *out) {
    if (!value || !out) return;
    uint64_t bits;
    memcpy(&bits, value, sizeof bits);
    uint16_t sign = (uint16_t)(bits >> 63 << 15);
    int exponent = (int)(bits >> 52 & 0x7ff);
    uint64_t fraction = bits & 0xfffffffffffffull, mantissa;
    if (exponent == 0 && fraction == 0) {
        exponent = 0;
        mantissa = 0;
    } else if (exponent == 0x7ff) {
        exponent = 0x7fff;
        mantissa = 1ull << 63 | fraction << 11;
    } else if (exponent == 0) {
        // A denormal: its leading one is moved up to the mantissa's top.
        mantissa = fraction << 11;
        exponent = 16383 - 1022;
        while (!(mantissa >> 63)) {
            mantissa <<= 1;
            exponent--;
        }
    } else {
        mantissa = 1ull << 63 | fraction << 11;
        exponent += 16383 - 1023;
    }
    out->exp = (int16_t)(sign | (uint16_t)exponent);
    for (int word = 0; word < 4; word++) out->man[word] = (uint16_t)(mantissa >> (48 - 16 * word));
}

double carbon_x80tod(const extended80 *value) CARBON_SYMBOL(x80tod);
double carbon_x80tod(const extended80 *value) {
    if (!value) return 0;
    uint64_t mantissa = 0;
    for (int word = 0; word < 4; word++) mantissa = mantissa << 16 | value->man[word];
    int exponent = value->exp & 0x7fff;
    double result = mantissa == 0 ? 0 : ldexp((double)mantissa, exponent - 16383 - 63);
    return value->exp & 0x8000 ? -result : result;
}
#endif  // PERRY_CARBON_SWIFT

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these
// MARK: - Multiprocessing Services

void *carbon_MPAllocateAligned(size_t size, uint8_t alignment, uint32_t options) CARBON_SYMBOL(MPAllocateAligned);
void *carbon_MPAllocateAligned(size_t size, uint8_t alignment, uint32_t options) {
    size_t bytes = (size_t)1 << (alignment < 4 ? 4 : alignment);
    void *memory = NULL;
    if (posix_memalign(&memory, bytes, size ? size : 1) != 0) return NULL;
    if (options & 0x4) memset(memory, 0, size);   // kMPAllocateClearMask
    return memory;
}

void carbon_MPFree(void *memory) CARBON_SYMBOL(MPFree);
void carbon_MPFree(void *memory) { free(memory); }

// Tasks, queues and events are in multiprocessing.c.

/// Waits until an AbsoluteTime, nanoseconds of the monotonic clock.
OSStatus carbon_MPDelayUntil(const uint64_t *deadline) CARBON_SYMBOL(MPDelayUntil);
OSStatus carbon_MPDelayUntil(const uint64_t *deadline) {
    if (!deadline) return paramErr;
    struct timespec until = { (time_t)(*deadline / 1000000000u), (long)(*deadline % 1000000000u) };
    while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &until, NULL) != 0) {}
    return noErr;
}
#endif  // PERRY_CARBON_SWIFT

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these
// MARK: - Strings

void carbon_c2pstrcpy(unsigned char *pascal, const char *c) CARBON_SYMBOL(c2pstrcpy);
void carbon_c2pstrcpy(unsigned char *pascal, const char *c) {
    size_t length = strlen(c);
    if (length > 255) length = 255;
    memmove(pascal + 1, c, length);
    pascal[0] = (unsigned char)length;
}

void carbon_p2cstrcpy(char *c, const unsigned char *pascal) CARBON_SYMBOL(p2cstrcpy);
void carbon_p2cstrcpy(char *c, const unsigned char *pascal) {
    size_t length = pascal[0];
    memmove(c, pascal + 1, length);
    c[length] = 0;
}

/// 0 when equal, ignoring case, as the Roman script compares.
int16_t carbon_IdenticalString(ConstStr255Param a, ConstStr255Param b, void *table) CARBON_SYMBOL(IdenticalString);
int16_t carbon_IdenticalString(ConstStr255Param a, ConstStr255Param b, void *table) {
    (void)table;
    if (a[0] != b[0]) return 1;
    for (int index = 1; index <= a[0]; index++)
        if (tolower(a[index]) != tolower(b[index])) return 1;
    return 0;
}

/// A 16.16 fixed-point number rounded to an integer.
/// A number's decimal digits, as a Pascal string.
void carbon_NumToString(long number, unsigned char *text) CARBON_SYMBOL(NumToString);
void carbon_NumToString(long number, unsigned char *text) {
    if (!text) return;
    text[0] = (unsigned char)snprintf((char *)text + 1, 255, "%ld", number);
}

/// A Pascal string's number: its sign and the digits that follow it.
void carbon_StringToNum(ConstStr255Param text, long *number) CARBON_SYMBOL(StringToNum);
void carbon_StringToNum(ConstStr255Param text, long *number) {
    if (!number) return;
    char digits[256] = "";
    if (text) {
        memcpy(digits, text + 1, text[0]);
        digits[text[0]] = 0;
    }
    *number = strtol(digits, NULL, 10);
}
#endif  // PERRY_CARBON_SWIFT

// MARK: - Memory

/// The Memory Manager's copies, which overlap as memmove's may.
void carbon_BlockMove(const void *source, void *destination, long size) CARBON_SYMBOL(BlockMove);
void carbon_BlockMove(const void *source, void *destination, long size) {
    if (source && destination && size > 0) memmove(destination, source, (size_t)size);
}

void carbon_BlockMoveData(const void *source, void *destination, long size) CARBON_SYMBOL(BlockMoveData);
void carbon_BlockMoveData(const void *source, void *destination, long size) { carbon_BlockMove(source, destination, size); }

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these
int32_t carbon_Fix2Long(int32_t value) CARBON_SYMBOL(Fix2Long);
int32_t carbon_Fix2Long(int32_t value) { return (value + 0x8000) >> 16; }
#endif  // PERRY_CARBON_SWIFT

// MARK: - UPPs

// A universal procedure pointer is the procedure itself.
#define UPP(name) \
    void *carbon_New##name##UPP(void *procedure) CARBON_SYMBOL(New##name##UPP); \
    void *carbon_New##name##UPP(void *procedure) { return procedure; } \
    void carbon_Dispose##name##UPP(void *procedure) CARBON_SYMBOL(Dispose##name##UPP); \
    void carbon_Dispose##name##UPP(void *procedure) { (void)procedure; }

UPP(EventHandler)
UPP(EventLoopTimer)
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


#ifndef PERRY_CARBON_SWIFT
Boolean carbon_FillParseTable(uint8_t *table, int16_t script) CARBON_SYMBOL(FillParseTable);
Boolean carbon_FillParseTable(uint8_t *table, int16_t script) {
    if (!table || script != 0) return 0;
    memset(table, 0, 256);
    return 1;
}
#endif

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
            library, "_CGImageCreate");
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

#ifndef PERRY_CARBON_SWIFT  // PerryCarbon's Swift exports these
static uint32_t random_seed = 1;

void carbon_SetQDGlobalsRandomSeed(int32_t seed) CARBON_SYMBOL(SetQDGlobalsRandomSeed);
void carbon_SetQDGlobalsRandomSeed(int32_t seed) { random_seed = (uint32_t)seed; }

int16_t carbon_Random(void) CARBON_SYMBOL(Random);
int16_t carbon_Random(void) {
    // QuickDraw's: the Park-Miller generator.
    random_seed = (uint32_t)(((uint64_t)random_seed * 16807u) % 0x7fffffffu);
    int16_t value = (int16_t)(random_seed & 0xffff);
    return value == -32768 ? 0 : value;
}
#endif  // PERRY_CARBON_SWIFT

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
