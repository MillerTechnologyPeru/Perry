// What armv6 and armv7 programs, and i386 and ppc ones, take from the
// compiler's runtime (libgcc_s) and, built with GCC, from libstdc++.
//
// armv6 has no integer division, and code built for it calls libgcc's
// routines for that and, compiled as Thumb (which cannot use VFP on armv6),
// for floating-point arithmetic: the *vfp routines, which take and return
// floats and doubles in core registers and do the arithmetic with VFP.
// Darwin names 64-bit division as GCC does (__divdi3), where Linux's armhf
// has the EABI's __aeabi_ldivmod.
//
// Programs that use no more of libstdc++ than the operators new and delete
// bind those here.

#include "PerrySystem.h"

#if defined(__arm__)

#include <stdlib.h>
#include <unistd.h>

#define LIBGCC(name) __asm__("_" #name) __attribute__((visibility("default"), used)) DARWIN_FLOAT_ABI

double perry_adddf3vfp(double a, double b) LIBGCC(__adddf3vfp);
double perry_adddf3vfp(double a, double b) { return a + b; }
double perry_subdf3vfp(double a, double b) LIBGCC(__subdf3vfp);
double perry_subdf3vfp(double a, double b) { return a - b; }
double perry_muldf3vfp(double a, double b) LIBGCC(__muldf3vfp);
double perry_muldf3vfp(double a, double b) { return a * b; }
double perry_divdf3vfp(double a, double b) LIBGCC(__divdf3vfp);
double perry_divdf3vfp(double a, double b) { return a / b; }
float perry_addsf3vfp(float a, float b) LIBGCC(__addsf3vfp);
float perry_addsf3vfp(float a, float b) { return a + b; }
float perry_subsf3vfp(float a, float b) LIBGCC(__subsf3vfp);
float perry_subsf3vfp(float a, float b) { return a - b; }
float perry_mulsf3vfp(float a, float b) LIBGCC(__mulsf3vfp);
float perry_mulsf3vfp(float a, float b) { return a * b; }
float perry_divsf3vfp(float a, float b) LIBGCC(__divsf3vfp);
float perry_divsf3vfp(float a, float b) { return a / b; }

// Comparisons give 1 or 0; with a NaN only "ne" and "unord" hold.
#define COMPARE(suffix, type, name, expression) \
    int perry_##name##suffix(type a, type b) LIBGCC(__##name##suffix); \
    int perry_##name##suffix(type a, type b) { return expression; }
COMPARE(df2vfp, double, eq, a == b) COMPARE(df2vfp, double, ne, a != b) COMPARE(df2vfp, double, lt, a < b)
COMPARE(df2vfp, double, le, a <= b) COMPARE(df2vfp, double, gt, a > b) COMPARE(df2vfp, double, ge, a >= b)
COMPARE(df2vfp, double, unord, a != a || b != b)
COMPARE(sf2vfp, float, eq, a == b) COMPARE(sf2vfp, float, ne, a != b) COMPARE(sf2vfp, float, lt, a < b)
COMPARE(sf2vfp, float, le, a <= b) COMPARE(sf2vfp, float, gt, a > b) COMPARE(sf2vfp, float, ge, a >= b)
COMPARE(sf2vfp, float, unord, a != a || b != b)

double perry_extendsfdf2vfp(float a) LIBGCC(__extendsfdf2vfp);
double perry_extendsfdf2vfp(float a) { return a; }
float perry_truncdfsf2vfp(double a) LIBGCC(__truncdfsf2vfp);
float perry_truncdfsf2vfp(double a) { return (float)a; }
int perry_fixdfsivfp(double a) LIBGCC(__fixdfsivfp);
int perry_fixdfsivfp(double a) { return (int)a; }
int perry_fixsfsivfp(float a) LIBGCC(__fixsfsivfp);
int perry_fixsfsivfp(float a) { return (int)a; }
unsigned perry_fixunsdfsivfp(double a) LIBGCC(__fixunsdfsivfp);
unsigned perry_fixunsdfsivfp(double a) { return (unsigned)a; }
unsigned perry_fixunssfsivfp(float a) LIBGCC(__fixunssfsivfp);
unsigned perry_fixunssfsivfp(float a) { return (unsigned)a; }
double perry_floatsidfvfp(int a) LIBGCC(__floatsidfvfp);
double perry_floatsidfvfp(int a) { return a; }
float perry_floatsisfvfp(int a) LIBGCC(__floatsisfvfp);
float perry_floatsisfvfp(int a) { return (float)a; }
double perry_floatunssidfvfp(unsigned a) LIBGCC(__floatunssidfvfp);
double perry_floatunssidfvfp(unsigned a) { return a; }
float perry_floatunssisfvfp(unsigned a) LIBGCC(__floatunssisfvfp);
float perry_floatunssisfvfp(unsigned a) { return (float)a; }

// Conversions with 64-bit integers, in core registers too.
long long perry_fixdfdi(double a) LIBGCC(__fixdfdi);
long long perry_fixdfdi(double a) { return (long long)a; }
long long perry_fixsfdi(float a) LIBGCC(__fixsfdi);
long long perry_fixsfdi(float a) { return (long long)a; }
unsigned long long perry_fixunsdfdi(double a) LIBGCC(__fixunsdfdi);
unsigned long long perry_fixunsdfdi(double a) { return (unsigned long long)a; }
unsigned long long perry_fixunssfdi(float a) LIBGCC(__fixunssfdi);
unsigned long long perry_fixunssfdi(float a) { return (unsigned long long)a; }
double perry_floatdidf(long long a) LIBGCC(__floatdidf);
double perry_floatdidf(long long a) { return (double)a; }
float perry_floatdisf(long long a) LIBGCC(__floatdisf);
float perry_floatdisf(long long a) { return (float)a; }
double perry_floatundidf(unsigned long long a) LIBGCC(__floatundidf);
double perry_floatundidf(unsigned long long a) { return (double)a; }
float perry_floatundisf(unsigned long long a) LIBGCC(__floatundisf);
float perry_floatundisf(unsigned long long a) { return (float)a; }

// Integer division. Dividing by zero gives zero, as libgcc's does on ARM.
int perry_divsi3(int a, int b) LIBGCC(__divsi3);
int perry_divsi3(int a, int b) { return b ? (a == (-2147483647 - 1) && b == -1 ? a : a / b) : 0; }
int perry_modsi3(int a, int b) LIBGCC(__modsi3);
int perry_modsi3(int a, int b) { return b ? (b == -1 ? 0 : a % b) : a; }
unsigned perry_udivsi3(unsigned a, unsigned b) LIBGCC(__udivsi3);
unsigned perry_udivsi3(unsigned a, unsigned b) { return b ? a / b : 0; }
unsigned perry_umodsi3(unsigned a, unsigned b) LIBGCC(__umodsi3);
unsigned perry_umodsi3(unsigned a, unsigned b) { return b ? a % b : a; }
long long perry_divdi3(long long a, long long b) LIBGCC(__divdi3);
long long perry_divdi3(long long a, long long b) { return b ? (b == -1 ? (long long)(0 - (unsigned long long)a) : a / b) : 0; }
long long perry_moddi3(long long a, long long b) LIBGCC(__moddi3);
long long perry_moddi3(long long a, long long b) { return b ? (b == -1 ? 0 : a % b) : a; }
long long perry_muldi3(long long a, long long b) LIBGCC(__muldi3);
long long perry_muldi3(long long a, long long b) { return (long long)((unsigned long long)a * (unsigned long long)b); }
unsigned long long perry_udivdi3(unsigned long long a, unsigned long long b) LIBGCC(__udivdi3);
unsigned long long perry_udivdi3(unsigned long long a, unsigned long long b) { return b ? a / b : 0; }
unsigned long long perry_umoddi3(unsigned long long a, unsigned long long b) LIBGCC(__umoddi3);
unsigned long long perry_umoddi3(unsigned long long a, unsigned long long b) { return b ? a % b : a; }

// Division that also gives the remainder, through a pointer.
int perry_divmodsi4(int a, int b, int *remainder) LIBGCC(__divmodsi4);
int perry_divmodsi4(int a, int b, int *remainder) {
    if (remainder)
        *remainder = perry_modsi3(a, b);
    return perry_divsi3(a, b);
}
unsigned perry_udivmodsi4(unsigned a, unsigned b, unsigned *remainder) LIBGCC(__udivmodsi4);
unsigned perry_udivmodsi4(unsigned a, unsigned b, unsigned *remainder) {
    if (remainder)
        *remainder = perry_umodsi3(a, b);
    return perry_udivsi3(a, b);
}
long long perry_divmoddi4(long long a, long long b, long long *remainder) LIBGCC(__divmoddi4);
long long perry_divmoddi4(long long a, long long b, long long *remainder) {
    if (remainder)
        *remainder = perry_moddi3(a, b);
    return perry_divdi3(a, b);
}
unsigned long long perry_udivmoddi4(unsigned long long a, unsigned long long b, unsigned long long *remainder)
    LIBGCC(__udivmoddi4);
unsigned long long perry_udivmoddi4(unsigned long long a, unsigned long long b, unsigned long long *remainder) {
    if (remainder)
        *remainder = perry_umoddi3(a, b);
    return perry_udivdi3(a, b);
}

// operator new, new[], delete and delete[], mangled with Darwin's 32-bit
// size_t (unsigned long). A failed allocation ends the program, as an
// exception nothing catches would.
void *perry_operator_new(size_t size) __asm__("__Znwm") __attribute__((visibility("default"), used));
void *perry_operator_new(size_t size) {
    void *block = malloc(size ? size : 1);
    if (!block)
        abort();
    return block;
}
void *perry_operator_new_array(size_t size) __asm__("__Znam") __attribute__((visibility("default"), used));
void *perry_operator_new_array(size_t size) { return perry_operator_new(size); }
void perry_operator_delete(void *block) __asm__("__ZdlPv") __attribute__((visibility("default"), used));
void perry_operator_delete(void *block) { free(block); }
void perry_operator_delete_array(void *block) __asm__("__ZdaPv") __attribute__((visibility("default"), used));
void perry_operator_delete_array(void *block) { free(block); }

// The rest of what C++ code built with GCC takes from libstdc++ when it
// neither throws nor casts dynamically: the function a pure virtual
// function's place in a vtable calls, the vtables its classes' type
// information is made with, which only those would read, and the
// personality routine its cleanups name, which only an exception would
// call.
void perry_cxa_pure_virtual(void) __asm__("___cxa_pure_virtual") __attribute__((visibility("default"), used));
void perry_cxa_pure_virtual(void) {
    static const char message[] = "pure virtual method called\n";
    if (write(2, message, sizeof(message) - 1) < 0) { }
    abort();
}
void *const perry_class_type_info_vtable[16] __asm__("__ZTVN10__cxxabiv117__class_type_infoE")
    __attribute__((visibility("default"), used)) = { 0 };
void *const perry_si_class_type_info_vtable[16] __asm__("__ZTVN10__cxxabiv120__si_class_type_infoE")
    __attribute__((visibility("default"), used)) = { 0 };
void *const perry_vmi_class_type_info_vtable[16] __asm__("__ZTVN10__cxxabiv121__vmi_class_type_infoE")
    __attribute__((visibility("default"), used)) = { 0 };
int perry_gxx_personality_sj0(int version, int actions, unsigned long long exception_class, void *exception, void *context)
    __asm__("___gxx_personality_sj0") __attribute__((visibility("default"), used));
int perry_gxx_personality_sj0(int version, int actions, unsigned long long exception_class, void *exception, void *context) {
    (void)version, (void)actions, (void)exception_class, (void)exception, (void)context;
    return 8;   // _URC_CONTINUE_UNWIND: nothing here catches
}


// The soft-float routines, by their plain names, which code built without
// the VFP variants calls (Embedded Swift's runtime among it): the same
// arithmetic, with floats and doubles in core registers.
#define SOFT2(type, name, expression) \
    type perry_##name(type a, type b) LIBGCC(__##name); \
    type perry_##name(type a, type b) { return expression; }
SOFT2(double, adddf3, a + b)
SOFT2(double, subdf3, a - b)
SOFT2(double, muldf3, a * b)
SOFT2(double, divdf3, a / b)
SOFT2(float, addsf3, a + b)
SOFT2(float, subsf3, a - b)
SOFT2(float, mulsf3, a * b)
SOFT2(float, divsf3, a / b)

double perry_extendsfdf2(float a) LIBGCC(__extendsfdf2);
double perry_extendsfdf2(float a) { return a; }
float perry_truncdfsf2(double a) LIBGCC(__truncdfsf2);
float perry_truncdfsf2(double a) { return (float)a; }
int perry_fixdfsi(double a) LIBGCC(__fixdfsi);
int perry_fixdfsi(double a) { return (int)a; }
int perry_fixsfsi(float a) LIBGCC(__fixsfsi);
int perry_fixsfsi(float a) { return (int)a; }
unsigned perry_fixunsdfsi(double a) LIBGCC(__fixunsdfsi);
unsigned perry_fixunsdfsi(double a) { return (unsigned)a; }
unsigned perry_fixunssfsi(float a) LIBGCC(__fixunssfsi);
unsigned perry_fixunssfsi(float a) { return (unsigned)a; }
double perry_floatsidf(int a) LIBGCC(__floatsidf);
double perry_floatsidf(int a) { return a; }
float perry_floatsisf(int a) LIBGCC(__floatsisf);
float perry_floatsisf(int a) { return (float)a; }
double perry_floatunsidf(unsigned a) LIBGCC(__floatunsidf);
double perry_floatunsidf(unsigned a) { return a; }
float perry_floatunsisf(unsigned a) LIBGCC(__floatunsisf);
float perry_floatunsisf(unsigned a) { return (float)a; }

// Comparisons, as libgcc answers them: eq and ne give 0 for equal; lt and
// le give a negative number, 0 or a positive one, and 1 for unordered; gt
// and ge the same, and -1 for unordered.
#define SOFT_COMPARE(type, suffix) \
    int perry_eq##suffix(type a, type b) LIBGCC(__eq##suffix); \
    int perry_eq##suffix(type a, type b) { return a == b ? 0 : 1; } \
    int perry_ne##suffix(type a, type b) LIBGCC(__ne##suffix); \
    int perry_ne##suffix(type a, type b) { return a == b ? 0 : 1; } \
    int perry_lt##suffix(type a, type b) LIBGCC(__lt##suffix); \
    int perry_lt##suffix(type a, type b) { return a < b ? -1 : a == b ? 0 : 1; } \
    int perry_le##suffix(type a, type b) LIBGCC(__le##suffix); \
    int perry_le##suffix(type a, type b) { return a < b ? -1 : a == b ? 0 : 1; } \
    int perry_gt##suffix(type a, type b) LIBGCC(__gt##suffix); \
    int perry_gt##suffix(type a, type b) { return a > b ? 1 : a == b ? 0 : -1; } \
    int perry_ge##suffix(type a, type b) LIBGCC(__ge##suffix); \
    int perry_ge##suffix(type a, type b) { return a > b ? 1 : a == b ? 0 : -1; } \
    int perry_unord##suffix(type a, type b) LIBGCC(__unord##suffix); \
    int perry_unord##suffix(type a, type b) { return a != a || b != b; }
SOFT_COMPARE(double, df2)
SOFT_COMPARE(float, sf2)

// 64-bit shifts, which armv7 code calls for a count not known when it was
// compiled.
long long perry_ashldi3(long long a, int count) LIBGCC(__ashldi3);
long long perry_ashldi3(long long a, int count) { return (long long)((unsigned long long)a << (count & 63)); }
long long perry_ashrdi3(long long a, int count) LIBGCC(__ashrdi3);
long long perry_ashrdi3(long long a, int count) { return a >> (count & 63); }
unsigned long long perry_lshrdi3(unsigned long long a, int count) LIBGCC(__lshrdi3);
unsigned long long perry_lshrdi3(unsigned long long a, int count) { return a >> (count & 63); }

#endif

#if defined(__i386__)
// Darwin's names for 64-bit division, which libgcc on Linux has privately.
#define I386_LIBGCC(name) __asm__("_" #name) __attribute__((visibility("default"), used))

long long perry_i386_divdi3(long long a, long long b) I386_LIBGCC(__divdi3);
long long perry_i386_divdi3(long long a, long long b) { return a / b; }
long long perry_i386_moddi3(long long a, long long b) I386_LIBGCC(__moddi3);
long long perry_i386_moddi3(long long a, long long b) { return a % b; }
unsigned long long perry_i386_udivdi3(unsigned long long a, unsigned long long b) I386_LIBGCC(__udivdi3);
unsigned long long perry_i386_udivdi3(unsigned long long a, unsigned long long b) { return a / b; }
unsigned long long perry_i386_umoddi3(unsigned long long a, unsigned long long b) I386_LIBGCC(__umoddi3);
unsigned long long perry_i386_umoddi3(unsigned long long a, unsigned long long b) { return a % b; }

// And for conversions between 64-bit integers and floating point, which
// i386 has no instructions for when unsigned. Both systems pass these on
// the stack and return them in edx:eax or st(0); each conversion here is
// compiled to a call to libgcc's own.
long long perry_i386_fixdfdi(double a) I386_LIBGCC(__fixdfdi);
long long perry_i386_fixdfdi(double a) { return (long long)a; }
long long perry_i386_fixsfdi(float a) I386_LIBGCC(__fixsfdi);
long long perry_i386_fixsfdi(float a) { return (long long)a; }
long long perry_i386_fixxfdi(long double a) I386_LIBGCC(__fixxfdi);
long long perry_i386_fixxfdi(long double a) { return (long long)a; }
unsigned long long perry_i386_fixunsdfdi(double a) I386_LIBGCC(__fixunsdfdi);
unsigned long long perry_i386_fixunsdfdi(double a) { return (unsigned long long)a; }
unsigned long long perry_i386_fixunssfdi(float a) I386_LIBGCC(__fixunssfdi);
unsigned long long perry_i386_fixunssfdi(float a) { return (unsigned long long)a; }
unsigned long long perry_i386_fixunsxfdi(long double a) I386_LIBGCC(__fixunsxfdi);
unsigned long long perry_i386_fixunsxfdi(long double a) { return (unsigned long long)a; }
double perry_i386_floatdidf(long long a) I386_LIBGCC(__floatdidf);
double perry_i386_floatdidf(long long a) { return (double)a; }
float perry_i386_floatdisf(long long a) I386_LIBGCC(__floatdisf);
float perry_i386_floatdisf(long long a) { return (float)a; }
long double perry_i386_floatdixf(long long a) I386_LIBGCC(__floatdixf);
long double perry_i386_floatdixf(long long a) { return (long double)a; }
double perry_i386_floatundidf(unsigned long long a) I386_LIBGCC(__floatundidf);
double perry_i386_floatundidf(unsigned long long a) { return (double)a; }
float perry_i386_floatundisf(unsigned long long a) I386_LIBGCC(__floatundisf);
float perry_i386_floatundisf(unsigned long long a) { return (float)a; }
long double perry_i386_floatundixf(unsigned long long a) I386_LIBGCC(__floatundixf);
long double perry_i386_floatundixf(unsigned long long a) { return (long double)a; }

// Bit counts, which GCC's code calls libgcc for on i386
// (Xcode 3's cc1, for one). As libgcc's, a count of trailing or leading
// zeros of zero is undefined.
int perry_i386_ctzdi2(unsigned long long a) I386_LIBGCC(__ctzdi2);
int perry_i386_ctzdi2(unsigned long long a) { return __builtin_ctzll(a); }
int perry_i386_clzdi2(unsigned long long a) I386_LIBGCC(__clzdi2);
int perry_i386_clzdi2(unsigned long long a) { return __builtin_clzll(a); }
int perry_i386_ffsdi2(long long a) I386_LIBGCC(__ffsdi2);
int perry_i386_ffsdi2(long long a) { return __builtin_ffsll(a); }
int perry_i386_paritydi2(unsigned long long a) I386_LIBGCC(__paritydi2);
int perry_i386_paritydi2(unsigned long long a) { return __builtin_parityll(a); }
int perry_i386_popcountsi2(unsigned a) I386_LIBGCC(__popcountsi2);
int perry_i386_popcountsi2(unsigned a) { return __builtin_popcount(a); }
int perry_i386_paritysi2(unsigned a) I386_LIBGCC(__paritysi2);
int perry_i386_paritysi2(unsigned a) { return __builtin_parity(a); }
#endif

#if defined(__powerpc__) && !defined(__powerpc64__)
// Darwin's names for libgcc's 64-bit arithmetic, which GCC's ppc code calls:
// 64-bit integers in r3:r4 and r5:r6 and a double in f1 on both systems.
#define PPC_LIBGCC(name) __asm__("_" #name) __attribute__((visibility("default"), used))

long long perry_ppc_divdi3(long long a, long long b) PPC_LIBGCC(__divdi3);
long long perry_ppc_divdi3(long long a, long long b) { return a / b; }
long long perry_ppc_moddi3(long long a, long long b) PPC_LIBGCC(__moddi3);
long long perry_ppc_moddi3(long long a, long long b) { return a % b; }
unsigned long long perry_ppc_udivdi3(unsigned long long a, unsigned long long b) PPC_LIBGCC(__udivdi3);
unsigned long long perry_ppc_udivdi3(unsigned long long a, unsigned long long b) { return a / b; }
unsigned long long perry_ppc_umoddi3(unsigned long long a, unsigned long long b) PPC_LIBGCC(__umoddi3);
unsigned long long perry_ppc_umoddi3(unsigned long long a, unsigned long long b) { return a % b; }
// 0, 1 or 2 as a is less than, equal to or greater than b.
int perry_ppc_cmpdi2(long long a, long long b) PPC_LIBGCC(__cmpdi2);
int perry_ppc_cmpdi2(long long a, long long b) { return a < b ? 0 : a > b ? 2 : 1; }
int perry_ppc_ucmpdi2(unsigned long long a, unsigned long long b) PPC_LIBGCC(__ucmpdi2);
int perry_ppc_ucmpdi2(unsigned long long a, unsigned long long b) { return a < b ? 0 : a > b ? 2 : 1; }

long long perry_ppc_fixdfdi(double a) PPC_LIBGCC(__fixdfdi);
long long perry_ppc_fixdfdi(double a) { return (long long)a; }
long long perry_ppc_fixsfdi(float a) PPC_LIBGCC(__fixsfdi);
long long perry_ppc_fixsfdi(float a) { return (long long)a; }
unsigned long long perry_ppc_fixunsdfdi(double a) PPC_LIBGCC(__fixunsdfdi);
unsigned long long perry_ppc_fixunsdfdi(double a) { return (unsigned long long)a; }
unsigned long long perry_ppc_fixunssfdi(float a) PPC_LIBGCC(__fixunssfdi);
unsigned long long perry_ppc_fixunssfdi(float a) { return (unsigned long long)a; }
double perry_ppc_floatdidf(long long a) PPC_LIBGCC(__floatdidf);
double perry_ppc_floatdidf(long long a) { return (double)a; }
float perry_ppc_floatdisf(long long a) PPC_LIBGCC(__floatdisf);
float perry_ppc_floatdisf(long long a) { return (float)a; }
double perry_ppc_floatundidf(unsigned long long a) PPC_LIBGCC(__floatundidf);
double perry_ppc_floatundidf(unsigned long long a) { return (double)a; }
float perry_ppc_floatundisf(unsigned long long a) PPC_LIBGCC(__floatundisf);
float perry_ppc_floatundisf(unsigned long long a) { return (float)a; }
#endif
