// Darwin x86_64. Run on a host with C.UTF-8 installed.
#include "darwin.h"

typedef void *locale_t;
locale_t newlocale(int, const char *, locale_t);
locale_t uselocale(locale_t);
void freelocale(locale_t);
const char *querylocale(int, locale_t);

static int named(int mask, locale_t locale, const char *name) {
    const char *actual = querylocale(mask, locale);
    return actual && !strcmp(actual, name);
}

int main(void) {
    const int ctype = 2, numeric = 16;
    locale_t base = newlocale(63, "C", NULL);
    if (!base) return 1;
    locale_t mixed = newlocale(ctype | numeric, "C.UTF-8", base);
    if (!mixed) return 2;
    for (int bit = 1; bit <= 32; bit <<= 1) {
        if (!named(bit, mixed, bit & (ctype | numeric) ? "C.UTF-8" : "C")) return 3;
    }
    if (!named(63, mixed, "C") || !named(62, mixed, "C.UTF-8")) return 4;
    locale_t previous = uselocale(mixed);
    if (!previous || !named(ctype, NULL, "C.UTF-8") || !named(4, NULL, "C")) return 5;
    uselocale(previous);
    freelocale(mixed);
    if (querylocale(0, NULL) || querylocale(64, NULL)) return 6;
    return 0;
}
