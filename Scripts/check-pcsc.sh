#!/bin/sh
# Check Darwin's 32-bit PC/SC outputs against a host library with native longs.
# No running daemon or card reader is required.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cc=${CC:-cc}

"$cc" -shared -fPIC -x c -o "$work/libpcsclite.so.1" - <<'C'
#include <string.h>
long SCardEstablishContext(unsigned long scope, const void *a, const void *b, long *ctx) {
    if (scope != 2 || a || b) return 0x8010001D;
    *ctx = 17;
    return 0;
}
long SCardIsValidContext(long ctx) { return ctx == 17 ? 0 : 0x80100003; }
long SCardReleaseContext(long ctx) { return SCardIsValidContext(ctx); }
long SCardListReaders(long ctx, const char *groups, char *names, unsigned long *length) {
    if (ctx != 17 || groups) return 0x80100004;
    unsigned long capacity = *length;
    *length = 6;
    if (!names) return 0;
    if (capacity < 6) return 0x80100008;
    memcpy(names, "Demo\0", 6);
    return 0;
}
C

"$cc" -I Sources/PerryPCSC/include Sources/PerryPCSC/provider.c -x c - -ldl -pthread -o "$work/check" <<'C'
#include "PerryPCSC.h"
#include <assert.h>
#include <string.h>
int main(void) {
    struct { int32_t ctx; uint32_t guard1, size, guard2; } state = { -1, 123, 0, 456 };
    assert((uint32_t)_SCardIsValidContext(0) == 0x80100003);
    assert((uint32_t)_SCardEstablishContext(0, NULL, NULL, &state.ctx) == 0x8010001D);
    assert(state.ctx == 0);
    assert(!_SCardEstablishContext(2, NULL, NULL, &state.ctx));
    assert(state.ctx == 17 && state.guard1 == 123 && !_SCardIsValidContext(state.ctx));
    assert(!_SCardListReaders(state.ctx, NULL, NULL, &state.size));
    assert(state.size == 6 && state.guard2 == 456);
    char names[6];
    state.size = 1;
    assert((uint32_t)_SCardListReaders(state.ctx, NULL, names, &state.size) == 0x80100008);
    assert(state.size == 6 && state.guard2 == 456);
    assert(!_SCardListReaders(state.ctx, NULL, names, &state.size));
    assert(!memcmp(names, "Demo\0", 6) && state.guard2 == 456);
    assert(!_SCardReleaseContext(state.ctx));
}
C
LD_LIBRARY_PATH="$work${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$work/check"
