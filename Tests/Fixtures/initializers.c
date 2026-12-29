// Static initializers, rebased pointer tables and function pointers.
#include "darwin.h"

static const char *names[] = { "alpha", "beta", "gamma" };
static int counter;
static void bump(void) { counter += 10; }
static void (*hooks[])(void) = { bump, bump };
static const char **name_table = names;

__attribute__((constructor)) static void first(void) {
#if defined(__x86_64__)
    // Qt reads Darwin's CPU capabilities before main, including the
    // upper word containing the AVX-512 flags.
    volatile const unsigned long long *caps = (const void *)0x7fffffe00010ULL;
    volatile const unsigned *legacy = (const void *)0x7fffffe00020ULL;
    unsigned long long flags = *caps;
    if ((unsigned)flags != *legacy || !(flags & 4) || !(flags & 0xff0000))
        __builtin_trap();
#endif
    counter = 1;
    puts("constructor first");
}

__attribute__((constructor)) static void second(void) {
    counter += 1;
    puts("constructor second");
}

int main(void) {
    for (int i = 0; i < 2; i++)
        hooks[i]();
    printf("counter=%d names=%s,%s,%s\n", counter, name_table[0], name_table[1], name_table[2]);
    return 0;
}
