// PCSC.framework reader discovery. Darwin's LONG and DWORD are 32 bits
// even on 64-bit Macs. pcsc-lite uses the host's long and unsigned long.
#include "PerryPCSC.h"
#include <dlfcn.h>
#include <pthread.h>

#define SCARD_E_INVALID_HANDLE ((int32_t)0x80100003)
#define SCARD_E_INVALID_PARAMETER ((int32_t)0x80100004)
#define SCARD_E_INVALID_VALUE ((int32_t)0x80100011)
#define SCARD_E_NO_SERVICE ((int32_t)0x8010001D)
#define SCARD_E_UNSUPPORTED_FEATURE ((int32_t)0x8010001F)

static pthread_once_t once = PTHREAD_ONCE_INIT;
static long (*establish)(unsigned long, const void *, const void *, long *);
static long (*valid)(long);
static long (*release)(long);
static long (*list)(long, const char *, char *, unsigned long *);

static void load(void) {
    void *library = dlopen("libpcsclite.so.1", RTLD_LOCAL | RTLD_NOW);
    if (!library) return;
    establish = dlsym(library, "SCardEstablishContext");
    valid = dlsym(library, "SCardIsValidContext");
    release = dlsym(library, "SCardReleaseContext");
    list = dlsym(library, "SCardListReaders");
}

int32_t _SCardEstablishContext(uint32_t scope, const void *reserved1, const void *reserved2, int32_t *context) {
    if (!context || reserved1 || reserved2) return SCARD_E_INVALID_PARAMETER;
    *context = 0;
    pthread_once(&once, load);
    if (!establish || !release || !valid || !list) return SCARD_E_NO_SERVICE;
    long handle = 0;
    long status = establish(scope, NULL, NULL, &handle);
    if (status) return (int32_t)status;
    if (handle != (int32_t)handle) {
        release(handle);
        return SCARD_E_INVALID_VALUE;
    }
    *context = (int32_t)handle;
    return 0;
}

int32_t _SCardIsValidContext(int32_t context) {
    pthread_once(&once, load);
    return valid ? (int32_t)valid(context) : SCARD_E_INVALID_HANDLE;
}

int32_t _SCardReleaseContext(int32_t context) {
    pthread_once(&once, load);
    return release ? (int32_t)release(context) : SCARD_E_INVALID_HANDLE;
}

int32_t _SCardListReaders(int32_t context, const char *groups, char *readers, uint32_t *length) {
    if (!length) return SCARD_E_INVALID_PARAMETER;
    // Do not return an allocation owned by the host's smart-card library.
    if (readers && *length == UINT32_MAX) return SCARD_E_UNSUPPORTED_FEATURE;
    pthread_once(&once, load);
    if (!list) return SCARD_E_NO_SERVICE;
    unsigned long size = readers ? *length : 0;
    long status = list(context, groups, readers, &size);
    if (size > UINT32_MAX) return SCARD_E_INVALID_VALUE;
    *length = (uint32_t)size;
    return (int32_t)status;
}
