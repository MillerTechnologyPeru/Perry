// libPerryffi: the provider for /usr/lib/libffi.dylib, over Linux's libffi,
// opened when first needed. ffi_type and the calls are the same. Apple's
// ffi_cif on arm64 has one field more, and Apple's arm64 ABI passes variadic
// arguments on the stack, where Linux starts them in registers. So a variadic
// call is made with the registers that remain filled first.
//
// Darwin also packs the arguments after the eighth at their own sizes, where
// Linux gives each 8 bytes; calls and closures with more than eight integer
// or floating-point arguments, narrower than that, are not translated.

#define _GNU_SOURCE
#include "PerryFFI.h"

#include <dlfcn.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

#define DARWIN_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

enum { FFI_OK = 0, FFI_BAD_TYPEDEF = 1, FFI_BAD_ABI = 2 };

// The type codes both libraries use.
enum {
    TYPE_VOID = 0, TYPE_FLOAT = 2, TYPE_DOUBLE = 3, TYPE_UINT8 = 5, TYPE_SINT8 = 6, TYPE_UINT16 = 7,
    TYPE_SINT16 = 8, TYPE_UINT32 = 9, TYPE_SINT32 = 10, TYPE_UINT64 = 11, TYPE_SINT64 = 12,
    TYPE_STRUCT = 13, TYPE_POINTER = 14, TYPE_COMPLEX = 15,
};

typedef struct darwin_ffi_type {
    size_t size;
    unsigned short alignment;
    unsigned short type;
    struct darwin_ffi_type **elements;
} ffi_type;

// The fields both have.
typedef struct {
    unsigned abi, nargs;
    ffi_type **arg_types;
    ffi_type *rtype;
    unsigned bytes, flags;
} host_cif;

#define TYPE(name, size, alignment, code) \
    ffi_type darwin_type_##name DARWIN_SYMBOL(ffi_type_##name) = { size, alignment, code, NULL };
TYPE(void, 1, 1, TYPE_VOID)
TYPE(uint8, 1, 1, TYPE_UINT8)
TYPE(sint8, 1, 1, TYPE_SINT8)
TYPE(uint16, 2, 2, TYPE_UINT16)
TYPE(sint16, 2, 2, TYPE_SINT16)
TYPE(uint32, 4, 4, TYPE_UINT32)
TYPE(sint32, 4, 4, TYPE_SINT32)
TYPE(uint64, 8, 8, TYPE_UINT64)
TYPE(sint64, 8, 8, TYPE_SINT64)
TYPE(float, 4, 4, TYPE_FLOAT)
TYPE(double, 8, 8, TYPE_DOUBLE)
TYPE(pointer, sizeof(void *), sizeof(void *), TYPE_POINTER)
#if defined(__aarch64__)
// Darwin's long double on arm64 is double.
TYPE(longdouble, 8, 8, TYPE_DOUBLE)
#endif

static ffi_type *complex_float_elements[] = { &darwin_type_float, NULL };
static ffi_type *complex_double_elements[] = { &darwin_type_double, NULL };
ffi_type darwin_type_complex_float DARWIN_SYMBOL(ffi_type_complex_float) = { 8, 4, TYPE_COMPLEX, complex_float_elements };
ffi_type darwin_type_complex_double DARWIN_SYMBOL(ffi_type_complex_double) = { 16, 8, TYPE_COMPLEX, complex_double_elements };

static struct {
    int (*prep_cif)(void *, unsigned, unsigned, ffi_type *, ffi_type **);
    void (*call)(void *, void (*)(void), void *, void **);
    void *(*closure_alloc)(size_t, void **);
    void (*closure_free)(void *);
    int (*prep_closure_loc)(void *, void *, void (*)(void *, void *, void **, void *), void *, void *);
    int (*get_struct_offsets)(unsigned, ffi_type *, size_t *);
} host;

// 32-bit Darwin ABIs differ from Linux's, so there is nothing to call there.
__attribute__((constructor)) static void open_host(void) {
#if __LP64__
    void *library = dlopen("libffi.so.8", RTLD_NOW | RTLD_LOCAL);
    if (!library)
        library = dlopen("libffi.so.7", RTLD_NOW | RTLD_LOCAL);
    if (!library)
        return;
    host.prep_cif = dlsym(library, "ffi_prep_cif");
    host.call = dlsym(library, "ffi_call");
    host.closure_alloc = dlsym(library, "ffi_closure_alloc");
    host.closure_free = dlsym(library, "ffi_closure_free");
    host.prep_closure_loc = dlsym(library, "ffi_prep_closure_loc");
    host.get_struct_offsets = dlsym(library, "ffi_get_struct_offsets");
#endif
}

// How many fixed arguments a variadic cif has, plus one; 0 if it isn't. Kept
// in the field Apple's arm64 cif has after the shared ones.
static unsigned *variadic_mark(void *cif) {
#if defined(__aarch64__)
    return (unsigned *)((char *)cif + sizeof(host_cif));
#else
    (void)cif;
    return NULL;
#endif
}

int darwin_ffi_prep_cif(void *cif, unsigned abi, unsigned count, ffi_type *result, ffi_type **types)
    DARWIN_SYMBOL(ffi_prep_cif);
int darwin_ffi_prep_cif(void *cif, unsigned abi, unsigned count, ffi_type *result, ffi_type **types) {
    if (!host.prep_cif)
        return FFI_BAD_ABI;
    if (variadic_mark(cif))
        *variadic_mark(cif) = 0;
    return host.prep_cif(cif, abi, count, result, types);
}

int darwin_ffi_prep_cif_var(void *cif, unsigned abi, unsigned fixed, unsigned count, ffi_type *result, ffi_type **types)
    DARWIN_SYMBOL(ffi_prep_cif_var);
int darwin_ffi_prep_cif_var(void *cif, unsigned abi, unsigned fixed, unsigned count, ffi_type *result, ffi_type **types) {
    int status = darwin_ffi_prep_cif(cif, abi, count, result, types);
    if (status == FFI_OK && variadic_mark(cif))
        *variadic_mark(cif) = fixed + 1;
    return status;
}

#if defined(__aarch64__)
// The registers an argument takes under AAPCS64.
static void count_registers(const ffi_type *type, unsigned *integer, unsigned *floating) {
    if (type->type == TYPE_FLOAT || type->type == TYPE_DOUBLE) {
        ++*floating;
        return;
    }
    if (type->type != TYPE_STRUCT && type->type != TYPE_COMPLEX) {
        ++*integer;
        return;
    }
    // A homogeneous floating-point aggregate has up to four alike members.
    unsigned members = 0;
    unsigned short kind = 0;
    for (ffi_type **element = type->elements; element && *element; element++, members++) {
        if (members == 0)
            kind = (*element)->type;
        if ((*element)->type != kind)
            kind = 0;
    }
    if (type->type == TYPE_COMPLEX)
        members = 2;
    if ((kind == TYPE_FLOAT || kind == TYPE_DOUBLE) && members <= 4)
        *floating += members;
    else
        *integer += type->size > 16 ? 1 : (unsigned)((type->size + 7) / 8);
}

static void call_variadic(const host_cif *cif, unsigned fixed, void (*function)(void), void *result, void **values) {
    unsigned integer = 0, floating = 0;
    for (unsigned i = 0; i < fixed; i++)
        count_registers(cif->arg_types[i], &integer, &floating);
    unsigned integer_padding = integer < 8 ? 8 - integer : 0;
    unsigned floating_padding = floating < 8 ? 8 - floating : 0;
    unsigned total = cif->nargs + integer_padding + floating_padding;
    ffi_type **types = malloc(total * sizeof(*types));
    void **padded = malloc(total * sizeof(*padded));
    uint64_t zero = 0;
    double zero_floating = 0;
    unsigned n = 0;
    for (unsigned i = 0; i < fixed; i++, n++) {
        types[n] = cif->arg_types[i];
        padded[n] = values[i];
    }
    for (unsigned i = 0; i < integer_padding; i++, n++) {
        types[n] = &darwin_type_uint64;
        padded[n] = &zero;
    }
    for (unsigned i = 0; i < floating_padding; i++, n++) {
        types[n] = &darwin_type_double;
        padded[n] = &zero_floating;
    }
    for (unsigned i = fixed; i < cif->nargs; i++, n++) {
        types[n] = cif->arg_types[i];
        padded[n] = values[i];
    }
    _Alignas(16) unsigned char prepared[64];
    if (host.prep_cif(prepared, cif->abi, total, cif->rtype, types) == FFI_OK)
        host.call(prepared, function, result, padded);
    free(types);
    free(padded);
}
#endif

void darwin_ffi_call(void *cif, void (*function)(void), void *result, void **values) DARWIN_SYMBOL(ffi_call);
void darwin_ffi_call(void *cif, void (*function)(void), void *result, void **values) {
    if (!host.call)
        return;
#if defined(__aarch64__)
    if (*variadic_mark(cif)) {
        call_variadic(cif, *variadic_mark(cif) - 1, function, result, values);
        return;
    }
#endif
    host.call(cif, function, result, values);
}

// The program asks for Darwin's ffi_closure, which may be the smaller.
void *darwin_ffi_closure_alloc(size_t size, void **code) DARWIN_SYMBOL(ffi_closure_alloc);
void *darwin_ffi_closure_alloc(size_t size, void **code) {
    return host.closure_alloc ? host.closure_alloc(size < 128 ? 128 : size, code) : NULL;
}

void darwin_ffi_closure_free(void *closure) DARWIN_SYMBOL(ffi_closure_free);
void darwin_ffi_closure_free(void *closure) {
    if (host.closure_free)
        host.closure_free(closure);
}

int darwin_ffi_prep_closure_loc(void *closure, void *cif, void (*function)(void *, void *, void **, void *), void *data,
                                void *code) DARWIN_SYMBOL(ffi_prep_closure_loc);
int darwin_ffi_prep_closure_loc(void *closure, void *cif, void (*function)(void *, void *, void **, void *), void *data,
                                void *code) {
    return host.prep_closure_loc ? host.prep_closure_loc(closure, cif, function, data, code) : FFI_BAD_ABI;
}

int darwin_ffi_get_struct_offsets(unsigned abi, ffi_type *type, size_t *offsets) DARWIN_SYMBOL(ffi_get_struct_offsets);
int darwin_ffi_get_struct_offsets(unsigned abi, ffi_type *type, size_t *offsets) {
    return host.get_struct_offsets ? host.get_struct_offsets(abi, type, offsets) : FFI_BAD_ABI;
}
