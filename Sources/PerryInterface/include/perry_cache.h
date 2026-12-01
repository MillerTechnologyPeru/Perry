#ifndef PERRY_CACHE_H
#define PERRY_CACHE_H

// Makes code just written to memory (stubs, trampolines, fixed-up pages)
// visible to instruction fetch.
//
// On ppc the instruction cache is not kept coherent with stores, and
// __builtin___clear_cache does not help there: GCC emits nothing for it, and
// clang calls libgcc's __clear_cache, which is empty on ppc Linux. A G4 then
// runs whatever the instruction cache held, and stubs fault with SIGILL on
// instructions that are right in memory. So on ppc the data cache lines are
// written back (dcbst) and the instruction cache lines dropped (icbi), at the
// G3's and G4's 32-byte line size, which covers larger lines too.

#include <stdint.h>

static inline void perry_clear_cache(const void *begin, const void *end) {
#if defined(__powerpc__)
    enum { LINE = 32 };
    uintptr_t start = (uintptr_t)begin & ~(uintptr_t)(LINE - 1);
    uintptr_t stop = (uintptr_t)end;
    for (uintptr_t line = start; line < stop; line += LINE)
        __asm__ volatile("dcbst 0, %0" : : "r"(line) : "memory");
    __asm__ volatile("sync" : : : "memory");
    for (uintptr_t line = start; line < stop; line += LINE)
        __asm__ volatile("icbi 0, %0" : : "r"(line) : "memory");
    __asm__ volatile("sync\n\tisync" : : : "memory");
#else
    __builtin___clear_cache((char *)begin, (char *)end);
#endif
}

#endif
