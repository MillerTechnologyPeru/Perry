// libPerryicucore: the provider for /usr/lib/libicucore.A.dylib, over the
// system's ICU.
//
// Darwin's ICU is one library with plain names; Linux's is libicuuc and
// libicui18n with the version in each name (uregex_open_76). The C API's
// types are the same (UChar is 16 bits, UErrorCode an int), so each
// function here calls ICU's, found the first time it's needed. What Mac
// programs use: regular expressions (Xcode's build output parsing), error
// names, combining classes and characters' names.

#define _GNU_SOURCE
#include "PerryICUCore.h"

#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DARWIN_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

typedef uint16_t UChar;
typedef int UErrorCode;
typedef int8_t UBool;
typedef struct URegularExpression URegularExpression;
typedef struct UParseError UParseError;

// U_UNSUPPORTED_ERROR: what a call reports when there is no ICU.
enum { unsupported = 16 };

static void *uc, *i18n;
static int version;
static pthread_once_t once = PTHREAD_ONCE_INIT;

static void *open_library(const char *base) {
    char name[64];
    snprintf(name, sizeof name, "%s.so", base);
    void *handle = dlopen(name, RTLD_NOW | RTLD_GLOBAL);
    for (int number = 90; !handle && number >= 50; number--) {
        snprintf(name, sizeof name, "%s.so.%d", base, number);
        handle = dlopen(name, RTLD_NOW | RTLD_GLOBAL);
    }
    return handle;
}

// The libraries, and the version their names carry (0 for none).
static void load(void) {
    uc = open_library("libicuuc");
    i18n = open_library("libicui18n");
    if (!uc || dlsym(uc, "u_errorName")) return;
    char name[64];
    for (int number = 90; number >= 50; number--) {
        snprintf(name, sizeof name, "u_errorName_%d", number);
        if (dlsym(uc, name)) {
            version = number;
            return;
        }
    }
}

static void *function(const char *name) {
    pthread_once(&once, load);
    char versioned[96];
    if (version) {
        int length = snprintf(versioned, sizeof versioned, "%s_%d", name, version);
        if (length < 0 || (size_t)length >= sizeof versioned)
            return NULL;
        name = versioned;
    }
    void *found = i18n ? dlsym(i18n, name) : NULL;
    return found ? found : (uc ? dlsym(uc, name) : NULL);
}

// .NET loads ICU at runtime, looking up the unversioned Darwin names
// with dlsym. Only search the ICU C API families it uses, since dlsym
// on a library handle also searches that library's dependencies.
__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
    static const char *const prefixes[] = {
        "_u_", "_ubrk_", "_ucal_", "_ucol_", "_ucurr_", "_udat_", "_udatpg_", "_uenum_",
        "_uidna_", "_uldn_", "_uloc_", "_ulocdata_", "_unorm2_", "_unum_", "_ures_", "_usearch_"
    };
    if (name[0] != '_' || name[1] != 'u')
        return NULL;
    for (size_t i = 0; i < sizeof(prefixes) / sizeof(prefixes[0]); i++)
        if (strncmp(name, prefixes[i], strlen(prefixes[i])) == 0)
            return function(name + 1);
    return NULL;
}

#define RESOLVE(type, name) \
    static __typeof__(type) real; \
    if (!real) real = (__typeof__(type))function(#name)

const char *darwin_u_errorName(UErrorCode code) DARWIN_SYMBOL(u_errorName);
const char *darwin_u_errorName(UErrorCode code) {
    RESOLVE(const char *(*)(UErrorCode), u_errorName);
    return real ? real(code) : "U_UNSUPPORTED_ERROR";
}

URegularExpression *darwin_uregex_open(const UChar *pattern, int32_t length, uint32_t flags, UParseError *error,
                                       UErrorCode *status) DARWIN_SYMBOL(uregex_open);
URegularExpression *darwin_uregex_open(const UChar *pattern, int32_t length, uint32_t flags, UParseError *error,
                                       UErrorCode *status) {
    RESOLVE(URegularExpression *(*)(const UChar *, int32_t, uint32_t, UParseError *, UErrorCode *), uregex_open);
    if (!real) {
        if (status) *status = unsupported;
        return NULL;
    }
    return real(pattern, length, flags, error, status);
}

void darwin_uregex_close(URegularExpression *regex) DARWIN_SYMBOL(uregex_close);
void darwin_uregex_close(URegularExpression *regex) {
    RESOLVE(void (*)(URegularExpression *), uregex_close);
    if (real && regex) real(regex);
}

void darwin_uregex_setText(URegularExpression *regex, const UChar *text, int32_t length, UErrorCode *status)
    DARWIN_SYMBOL(uregex_setText);
void darwin_uregex_setText(URegularExpression *regex, const UChar *text, int32_t length, UErrorCode *status) {
    RESOLVE(void (*)(URegularExpression *, const UChar *, int32_t, UErrorCode *), uregex_setText);
    if (real) real(regex, text, length, status);
    else if (status) *status = unsupported;
}

void darwin_uregex_reset(URegularExpression *regex, int32_t index, UErrorCode *status) DARWIN_SYMBOL(uregex_reset);
void darwin_uregex_reset(URegularExpression *regex, int32_t index, UErrorCode *status) {
    RESOLVE(void (*)(URegularExpression *, int32_t, UErrorCode *), uregex_reset);
    if (real) real(regex, index, status);
    else if (status) *status = unsupported;
}

UBool darwin_uregex_find(URegularExpression *regex, int32_t start, UErrorCode *status) DARWIN_SYMBOL(uregex_find);
UBool darwin_uregex_find(URegularExpression *regex, int32_t start, UErrorCode *status) {
    RESOLVE(UBool (*)(URegularExpression *, int32_t, UErrorCode *), uregex_find);
    if (real) return real(regex, start, status);
    if (status) *status = unsupported;
    return 0;
}

int32_t darwin_uregex_groupCount(URegularExpression *regex, UErrorCode *status) DARWIN_SYMBOL(uregex_groupCount);
int32_t darwin_uregex_groupCount(URegularExpression *regex, UErrorCode *status) {
    RESOLVE(int32_t (*)(URegularExpression *, UErrorCode *), uregex_groupCount);
    if (real) return real(regex, status);
    if (status) *status = unsupported;
    return 0;
}

int32_t darwin_uregex_start(URegularExpression *regex, int32_t group, UErrorCode *status) DARWIN_SYMBOL(uregex_start);
int32_t darwin_uregex_start(URegularExpression *regex, int32_t group, UErrorCode *status) {
    RESOLVE(int32_t (*)(URegularExpression *, int32_t, UErrorCode *), uregex_start);
    if (real) return real(regex, group, status);
    if (status) *status = unsupported;
    return -1;
}

int32_t darwin_uregex_end(URegularExpression *regex, int32_t group, UErrorCode *status) DARWIN_SYMBOL(uregex_end);
int32_t darwin_uregex_end(URegularExpression *regex, int32_t group, UErrorCode *status) {
    RESOLVE(int32_t (*)(URegularExpression *, int32_t, UErrorCode *), uregex_end);
    if (real) return real(regex, group, status);
    if (status) *status = unsupported;
    return -1;
}

// Unicode bidirectional class, with left-to-right as the default.
int darwin_u_charDirection(int32_t c) DARWIN_SYMBOL(u_charDirection);
int darwin_u_charDirection(int32_t c) {
    RESOLVE(int (*)(int32_t), u_charDirection);
    return real ? real(c) : 0;
}

// A code point's canonical combining class (0 for none), which text editors
// read to keep accents with their base characters.
uint8_t darwin_u_getCombiningClass(int32_t c) DARWIN_SYMBOL(u_getCombiningClass);
uint8_t darwin_u_getCombiningClass(int32_t c) {
    RESOLVE(uint8_t (*)(int32_t), u_getCombiningClass);
    return real ? real(c) : 0;
}

// A code point's Unicode name, as BBEdit's character inspector shows it.
int32_t darwin_u_charName(int32_t c, int choice, char *buffer, int32_t length, UErrorCode *status) DARWIN_SYMBOL(u_charName);
int32_t darwin_u_charName(int32_t c, int choice, char *buffer, int32_t length, UErrorCode *status) {
    RESOLVE(int32_t (*)(int32_t, int, char *, int32_t, UErrorCode *), u_charName);
    if (real) return real(c, choice, buffer, length, status);
    if (status) *status = unsupported;
    if (buffer && length > 0) buffer[0] = 0;
    return 0;
}

UBool darwin_u_iscntrl(int32_t c) DARWIN_SYMBOL(u_iscntrl);
UBool darwin_u_iscntrl(int32_t c) {
    RESOLVE(UBool (*)(int32_t), u_iscntrl);
    return real ? real(c) : (c < 0x20 || (c >= 0x7F && c < 0xA0));
}

UBool darwin_u_isprint(int32_t c) DARWIN_SYMBOL(u_isprint);
UBool darwin_u_isprint(int32_t c) {
    RESOLVE(UBool (*)(int32_t), u_isprint);
    return real ? real(c) : (c >= 0x20 && c < 0x7f);
}

int32_t darwin_uidna_IDNToUnicode(const UChar *src, int32_t length, UChar *dest, int32_t capacity,
                                  int32_t options, UParseError *error, UErrorCode *status) DARWIN_SYMBOL(uidna_IDNToUnicode);
int32_t darwin_uidna_IDNToUnicode(const UChar *src, int32_t length, UChar *dest, int32_t capacity,
                                  int32_t options, UParseError *error, UErrorCode *status) {
    RESOLVE(int32_t (*)(const UChar *, int32_t, UChar *, int32_t, int32_t, UParseError *, UErrorCode *), uidna_IDNToUnicode);
    if (real) return real(src, length, dest, capacity, options, error, status);
    if (status) *status = unsupported;
    return 0;
}

typedef struct UBreakIterator UBreakIterator;

UBreakIterator *darwin_ubrk_open(int type, const char *locale, const UChar *text, int32_t length,
                                 UErrorCode *status) DARWIN_SYMBOL(ubrk_open);
UBreakIterator *darwin_ubrk_open(int type, const char *locale, const UChar *text, int32_t length,
                                 UErrorCode *status) {
    RESOLVE(UBreakIterator *(*)(int, const char *, const UChar *, int32_t, UErrorCode *), ubrk_open);
    if (real) return real(type, locale, text, length, status);
    if (status) *status = unsupported;
    return NULL;
}

void darwin_ubrk_close(UBreakIterator *iterator) DARWIN_SYMBOL(ubrk_close);
void darwin_ubrk_close(UBreakIterator *iterator) {
    RESOLVE(void (*)(UBreakIterator *), ubrk_close);
    if (real) real(iterator);
}

void darwin_ubrk_setText(UBreakIterator *iterator, const UChar *text, int32_t length, UErrorCode *status) DARWIN_SYMBOL(ubrk_setText);
void darwin_ubrk_setText(UBreakIterator *iterator, const UChar *text, int32_t length, UErrorCode *status) {
    RESOLVE(void (*)(UBreakIterator *, const UChar *, int32_t, UErrorCode *), ubrk_setText);
    if (real) real(iterator, text, length, status);
    else if (status) *status = unsupported;
}

int32_t darwin_ubrk_following(UBreakIterator *iterator, int32_t offset) DARWIN_SYMBOL(ubrk_following);
int32_t darwin_ubrk_following(UBreakIterator *iterator, int32_t offset) {
    RESOLVE(int32_t (*)(UBreakIterator *, int32_t), ubrk_following);
    return real ? real(iterator, offset) : -1;
}

int32_t darwin_ubrk_preceding(UBreakIterator *iterator, int32_t offset) DARWIN_SYMBOL(ubrk_preceding);
int32_t darwin_ubrk_preceding(UBreakIterator *iterator, int32_t offset) {
    RESOLVE(int32_t (*)(UBreakIterator *, int32_t), ubrk_preceding);
    return real ? real(iterator, offset) : -1;
}

UBool darwin_ubrk_isBoundary(UBreakIterator *iterator, int32_t offset) DARWIN_SYMBOL(ubrk_isBoundary);
UBool darwin_ubrk_isBoundary(UBreakIterator *iterator, int32_t offset) {
    RESOLVE(UBool (*)(UBreakIterator *, int32_t), ubrk_isBoundary);
    return real ? real(iterator, offset) : 0;
}

UBool darwin_u_isUWhiteSpace(int32_t c) DARWIN_SYMBOL(u_isUWhiteSpace);
UBool darwin_u_isUWhiteSpace(int32_t c) {
    RESOLVE(UBool (*)(int32_t), u_isUWhiteSpace);
    return real ? real(c) : (c == 0x20 || (c >= 9 && c <= 13));
}

UBool darwin_u_hasBinaryProperty(int32_t c, int property) DARWIN_SYMBOL(u_hasBinaryProperty);
UBool darwin_u_hasBinaryProperty(int32_t c, int property) {
    RESOLVE(UBool (*)(int32_t, int), u_hasBinaryProperty);
    return real ? real(c, property) : 0;
}

// Swift's Unicode.Scalar.Properties.
void darwin_u_charAge(int32_t c, uint8_t age[4]) DARWIN_SYMBOL(u_charAge);
void darwin_u_charAge(int32_t c, uint8_t age[4]) {
    RESOLVE(void (*)(int32_t, uint8_t *), u_charAge);
    if (real) real(c, age);
    else if (age) age[0] = age[1] = age[2] = age[3] = 0;
}

int32_t darwin_u_getIntPropertyValue(int32_t c, int property) DARWIN_SYMBOL(u_getIntPropertyValue);
int32_t darwin_u_getIntPropertyValue(int32_t c, int property) {
    RESOLVE(int32_t (*)(int32_t, int), u_getIntPropertyValue);
    return real ? real(c, property) : 0;
}

double darwin_u_getNumericValue(int32_t c) DARWIN_SYMBOL(u_getNumericValue);
double darwin_u_getNumericValue(int32_t c) {
    RESOLVE(double (*)(int32_t), u_getNumericValue);
    return real ? real(c) : -123456789.0; // U_NO_NUMERIC_VALUE
}

// Swift strings use ICU for case mapping, canonical comparison and
// grapheme boundaries in both UTF-8 and UTF-16 storage.
typedef struct UNormalizer2 UNormalizer2;
typedef struct UText UText;

#define ICU_RESULT(type, name, parameters, arguments, fallback) \
    type darwin_##name parameters DARWIN_SYMBOL(name); \
    type darwin_##name parameters { \
        RESOLVE(&darwin_##name, name); \
        if (real) return real arguments; \
        if (status) *status = unsupported; \
        return fallback; \
    }

ICU_RESULT(int32_t, u_strToLower,
           (UChar *dest, int32_t capacity, const UChar *src, int32_t length, const char *locale, UErrorCode *status),
           (dest, capacity, src, length, locale, status), 0)
ICU_RESULT(int32_t, u_strToUpper,
           (UChar *dest, int32_t capacity, const UChar *src, int32_t length, const char *locale, UErrorCode *status),
           (dest, capacity, src, length, locale, status), 0)
ICU_RESULT(int32_t, u_strToTitle,
           (UChar *dest, int32_t capacity, const UChar *src, int32_t length, UBreakIterator *iterator,
            const char *locale, UErrorCode *status),
           (dest, capacity, src, length, iterator, locale, status), 0)

ICU_RESULT(const UNormalizer2 *, unorm2_getNFCInstance, (UErrorCode *status), (status), NULL)
ICU_RESULT(int32_t, unorm2_normalize,
           (const UNormalizer2 *norm, const UChar *src, int32_t length, UChar *dest, int32_t capacity, UErrorCode *status),
           (norm, src, length, dest, capacity, status), 0)
ICU_RESULT(int32_t, unorm2_spanQuickCheckYes,
           (const UNormalizer2 *norm, const UChar *src, int32_t length, UErrorCode *status),
           (norm, src, length, status), 0)

UBool darwin_unorm2_hasBoundaryBefore(const UNormalizer2 *norm, int32_t c) DARWIN_SYMBOL(unorm2_hasBoundaryBefore);
UBool darwin_unorm2_hasBoundaryBefore(const UNormalizer2 *norm, int32_t c) {
    RESOLVE(UBool (*)(const UNormalizer2 *, int32_t), unorm2_hasBoundaryBefore);
    return real ? real(norm, c) : 0;
}

ICU_RESULT(UText *, utext_openUTF8, (UText *text, const char *src, int64_t length, UErrorCode *status),
           (text, src, length, status), NULL)
ICU_RESULT(UText *, utext_openUChars, (UText *text, const UChar *src, int64_t length, UErrorCode *status),
           (text, src, length, status), NULL)

void darwin_ubrk_setUText(UBreakIterator *iterator, UText *text, UErrorCode *status) DARWIN_SYMBOL(ubrk_setUText);
void darwin_ubrk_setUText(UBreakIterator *iterator, UText *text, UErrorCode *status) {
    RESOLVE(void (*)(UBreakIterator *, UText *, UErrorCode *), ubrk_setUText);
    if (real) real(iterator, text, status);
    else if (status) *status = unsupported;
}
