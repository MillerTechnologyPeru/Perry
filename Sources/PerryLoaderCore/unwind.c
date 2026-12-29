// Exceptions through Mach-O code.
//
// A C++ exception thrown in a program's code is unwound by the host's
// unwinder (libgcc's, which libc++abi and libstdc++ raise exceptions with),
// which finds each frame's description, a DWARF FDE, in an ELF object's
// .eh_frame or among those registered with __register_frame. A Mach-O
// image describes its frames in __TEXT,__unwind_info instead: a compact
// encoding per function, which says how the frame is laid out, or that the
// function's FDE in __TEXT,__eh_frame does.
//
// So for each image an .eh_frame is written here and registered: an FDE
// for every function, made from its compact encoding, or carrying over the
// instructions of its own FDE, with the personality routine and LSDA the
// unwind info names. Pointers are written absolute, as the image is where
// it will stay. An image from before 10.6 has no __unwind_info: its
// __eh_frame, in __TEXT or __DATA, has an FDE for every function, and those
// are carried over the same way.
//
// i386's FDEs number esp and ebp the other way round from the host's
// unwinder (Darwin's eh_frame has ebp as 4 and esp as 5), so those carried
// over are renumbered.

#define _GNU_SOURCE
#include "image.h"
#include "log.h"

// armv7's code has no unwind tables: it unwinds with setjmp and longjmp,
// through contexts it registers with libSystem as it runs. ppc's
// Objective-C exceptions do the same (objc_exception_try_enter), and its
// images, from before 10.6, have no __unwind_info; C++ exceptions through
// their __eh_frame are not registered yet.
#if defined(__arm__) || defined(__powerpc__)
void perry_register_unwind_info(perry_image *image) { (void)image; }
#else

#include <dlfcn.h>
#include <stdint.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

// MARK: - Writing

typedef struct {
    uint8_t *bytes;
    size_t size, capacity;
} buffer;

static void put(buffer *b, const void *data, size_t count) {
    if (b->size + count > b->capacity) {
        b->capacity = (b->size + count) * 2 + 4096;
        b->bytes = realloc(b->bytes, b->capacity);
        if (!b->bytes)
            perry_fatal("out of memory for unwind information");
    }
    memcpy(b->bytes + b->size, data, count);
    b->size += count;
}

static void put8(buffer *b, uint8_t value) { put(b, &value, 1); }
static void put32(buffer *b, uint32_t value) { put(b, &value, 4); }
static void put_pointer(buffer *b, uintptr_t value) { put(b, &value, sizeof(value)); }

static void put_uleb(buffer *b, uint64_t value) {
    do {
        uint8_t byte = value & 0x7f;
        value >>= 7;
        put8(b, value ? byte | 0x80 : byte);
    } while (value);
}

static void put_sleb(buffer *b, int64_t value) {
    for (;;) {
        uint8_t byte = value & 0x7f;
        value >>= 7;
        bool done = (value == 0 && !(byte & 0x40)) || (value == -1 && (byte & 0x40));
        put8(b, done ? byte : byte | 0x80);
        if (done)
            return;
    }
}

/// Ends the entry begun at `start`: padded with DW_CFA_nop to 8 bytes, its
/// length filled in.
static void finish(buffer *b, size_t start) {
    while ((b->size - start) % 8)
        put8(b, 0);
    uint32_t length = (uint32_t)(b->size - start - 4);
    memcpy(b->bytes + start, &length, 4);
}

/// A CIE whose FDEs' pointers are absolute; with a personality routine,
/// each FDE carries an LSDA pointer. Its offset in the buffer.
static size_t write_cie(buffer *b, uint64_t code_align, int64_t data_align, uint8_t return_register, uintptr_t personality,
                        const uint8_t *initial, size_t initial_size) {
    size_t start = b->size;
    put32(b, 0);                // the length, filled in by finish
    put32(b, 0);                // a CIE
    put8(b, 1);                 // version
    if (personality)
        put(b, "zPLR", 5);
    else
        put(b, "zR", 3);
    put_uleb(b, code_align);
    put_sleb(b, data_align);
    put8(b, return_register);
    if (personality) {
        put_uleb(b, 3 + sizeof(uintptr_t));
        put8(b, 0x00);          // P: DW_EH_PE_absptr
        put_pointer(b, personality);
        put8(b, 0x00);          // L: DW_EH_PE_absptr
        put8(b, 0x00);          // R: DW_EH_PE_absptr
    } else {
        put_uleb(b, 1);
        put8(b, 0x00);          // R
    }
    put(b, initial, initial_size);
    finish(b, start);
    return start;
}

static void write_fde(buffer *b, size_t cie, bool has_personality, uintptr_t start_address, uintptr_t size, uintptr_t lsda,
                      const uint8_t *instructions, size_t instructions_size) {
    size_t start = b->size;
    put32(b, 0);
    put32(b, (uint32_t)(b->size - cie));    // back from this field to the CIE
    put_pointer(b, start_address);
    put_pointer(b, size);
    if (has_personality) {
        put_uleb(b, sizeof(uintptr_t));
        put_pointer(b, lsda);
    } else {
        put_uleb(b, 0);
    }
    put(b, instructions, instructions_size);
    finish(b, start);
}

// MARK: - Compact encodings

enum {
    UNWIND_HAS_LSDA = 0x40000000,
    UNWIND_PERSONALITY_SHIFT = 28,
    UNWIND_MODE_MASK = 0x0f000000,
#if defined(__x86_64__) || defined(__i386__)
    UNWIND_MODE_DWARF = 0x04000000,
#else
    UNWIND_MODE_DWARF = 0x03000000,
#endif
    UNWIND_ARM64_MODE_MASK = 0x0f000000,
    UNWIND_ARM64_MODE_FRAMELESS = 0x02000000,
    UNWIND_ARM64_MODE_DWARF = 0x03000000,
    UNWIND_ARM64_MODE_FRAME = 0x04000000,
};

#if defined(__aarch64__)
/// A frame with x29 and x30 pushed and x29 pointing at them: the CFA is
/// x29 + 16, and the pairs of callee-saved registers the encoding lists
/// are below x29, in its order.
static size_t frame_instructions(uint32_t encoding, uint8_t *out) {
    static const struct { uint32_t bit; uint8_t first; } pairs[] = {
        { 0x001, 19 }, { 0x002, 21 }, { 0x004, 23 }, { 0x008, 25 }, { 0x010, 27 },     // x19 to x28
        { 0x100, 72 }, { 0x200, 74 }, { 0x400, 76 }, { 0x800, 78 },                     // d8 to d15 (v8 is 72)
    };
    size_t n = 0;
    out[n++] = 0x0c; out[n++] = 29; out[n++] = 16;      // DW_CFA_def_cfa x29, 16
    out[n++] = 0x80 | 29; out[n++] = 2;                  // DW_CFA_offset x29, cfa - 16
    out[n++] = 0x80 | 30; out[n++] = 1;                  // DW_CFA_offset x30, cfa - 8
    uint8_t slot = 3;
    for (size_t i = 0; i < sizeof(pairs) / sizeof(pairs[0]); i++) {
        if (!(encoding & pairs[i].bit))
            continue;
        for (uint8_t reg = pairs[i].first; reg < pairs[i].first + 2; reg++) {
            if (reg < 64) {
                out[n++] = 0x80 | reg;                   // DW_CFA_offset
            } else {
                out[n++] = 0x05;                         // DW_CFA_offset_extended
                out[n++] = reg;
            }
            out[n++] = slot++;
        }
    }
    return n;
}
#endif

#if defined(__x86_64__) || defined(__i386__)
enum { UNWIND_X86_64_MODE_RBP_FRAME = 0x01000000, UNWIND_X86_64_MODE_STACK_IMMD = 0x02000000, UNWIND_X86_64_MODE_STACK_IND = 0x03000000 };

#if defined(__x86_64__)
/// DWARF's number for a register in a compact encoding: rbx, r12 to r15, rbp.
static const uint8_t x86_64_registers[7] = { 0, 3, 12, 13, 14, 15, 6 };
enum { WORD = 8, FRAME_REGISTER = 6 };
#else
/// DWARF's number for a register in a compact encoding: ebx, ecx, edx, edi,
/// esi, ebp.
static const uint8_t x86_64_registers[7] = { 0, 3, 1, 2, 7, 6, 5 };
enum { WORD = 4, FRAME_REGISTER = 5 };
#endif

/// Saves `reg` at `slots` words below the CFA.
static size_t saved_register(uint8_t *out, uint8_t reg, unsigned slots) {
    out[0] = 0x80 | reg;                // DW_CFA_offset, factored by -WORD
    out[1] = (uint8_t)slots;
    return 2;
}

/// A frame with rbp pushed and pointing at it: the CFA is rbp + 2 words,
/// and the registers the encoding lists are at the offset it gives below rbp.
static size_t rbp_frame_instructions(uint32_t encoding, uint8_t *out) {
    size_t n = 0;
    out[n++] = 0x0c; out[n++] = FRAME_REGISTER; out[n++] = 2 * WORD;    // DW_CFA_def_cfa rbp, 2 words
    n += saved_register(out + n, FRAME_REGISTER, 2);
    unsigned offset = (encoding >> 16) & 0xff, registers = encoding & 0x7fff;
    for (unsigned i = 0; i < 5; i++, registers >>= 3) {
        if ((registers & 7) && (registers & 7) < 6 && 2 + offset >= i)
            n += saved_register(out + n, x86_64_registers[registers & 7], 2 + offset - i);
    }
    return n;
}

/// A frame only rsp moved for: `size` bytes with the return address, the
/// registers in the order the permutation gives pushed just under it. An
/// indirect size is the immediate of the function's subq, at the encoding's
/// offset into it.
static size_t frameless_instructions(uint32_t encoding, const uint8_t *function, uint8_t *out) {
    uint32_t size = (encoding >> 16) & 0xff;
    uint32_t count = (encoding >> 10) & 7, permutation = encoding & 0x3ff;
    if ((encoding & UNWIND_MODE_MASK) == UNWIND_X86_64_MODE_STACK_IND) {
        uint32_t immediate;
        memcpy(&immediate, function + size, 4);
        size = immediate + WORD * ((encoding >> 13) & 7);
    } else {
        size *= WORD;
    }
    if (count > 6)
        count = 6;
    static const uint32_t divisors[7][5] = {
        { 0 }, { 0 }, { 5 }, { 20, 4 }, { 60, 12, 3 }, { 120, 24, 6, 2 }, { 120, 24, 6, 2 },
    };
    uint32_t numbers[6] = { 0 };
    for (uint32_t i = 0; i < count; i++) {
        uint32_t divisor = i < 5 ? divisors[count][i] : 0;
        numbers[i] = divisor ? permutation / divisor : permutation;
        if (divisor)
            permutation -= numbers[i] * divisor;
        else
            permutation = 0;
    }
    size_t n = 0;
    out[n++] = 0x0e;                    // DW_CFA_def_cfa_offset
    for (uint32_t rest = size;;) {
        uint8_t byte = rest & 0x7f;
        rest >>= 7;
        out[n++] = rest ? byte | 0x80 : byte;
        if (!rest)
            break;
    }
    bool used[7] = { false };
    for (uint32_t i = 0; i < count; i++) {
        uint32_t remaining = numbers[i];
        for (uint32_t reg = 1; reg < 7; reg++) {
            if (used[reg])
                continue;
            if (remaining--)
                continue;
            used[reg] = true;
            n += saved_register(out + n, x86_64_registers[reg], 1 + count - i);
            break;
        }
    }
    return n;
}
#endif

// MARK: - DWARF entries

static uint64_t read_uleb(const uint8_t **p, const uint8_t *end) {
    uint64_t value = 0;
    for (unsigned shift = 0; *p < end; shift += 7) {
        uint8_t byte = *(*p)++;
        if (shift < 64)
            value |= (uint64_t)(byte & 0x7f) << shift;
        if (!(byte & 0x80))
            break;
    }
    return value;
}

static int64_t read_sleb(const uint8_t **p, const uint8_t *end) {
    int64_t value = 0;
    unsigned shift = 0;
    uint8_t byte = 0;
    while (*p < end) {
        byte = *(*p)++;
        if (shift < 64)
            value |= (int64_t)(byte & 0x7f) << shift;
        shift += 7;
        if (!(byte & 0x80))
            break;
    }
    if (shift < 64 && (byte & 0x40))
        value |= -((int64_t)1 << shift);
    return value;
}

/// The bytes a pointer of that encoding takes; 0 for one of no fixed size.
static size_t encoded_size(uint8_t encoding) {
    switch (encoding & 0x0f) {
    case 0x00: return sizeof(uintptr_t);
    case 0x04: case 0x0c: return 8;
    case 0x03: case 0x0b: return 4;
    case 0x02: case 0x0a: return 2;
    default: return 0;
    }
}

/// A pointer of that encoding at *p, which is moved past it: relative to
/// where it is in the loaded image, where pcrel, and read through, where
/// indirect. `value_only` takes it as a number, as an FDE's length is.
static bool read_encoded(const uint8_t **p, const uint8_t *end, uint8_t encoding, bool value_only, uintptr_t *out) {
    const uint8_t *at = *p;
    size_t size = encoded_size(encoding);
    if (!size || at + size > end)
        return false;
    uintptr_t value;
    switch (encoding & 0x0f) {
    case 0x02: { uint16_t v; memcpy(&v, at, 2); value = v; break; }
    case 0x0a: { int16_t v; memcpy(&v, at, 2); value = (uintptr_t)(intptr_t)v; break; }
    case 0x03: { uint32_t v; memcpy(&v, at, 4); value = v; break; }
    case 0x0b: { int32_t v; memcpy(&v, at, 4); value = (uintptr_t)(intptr_t)v; break; }
    case 0x04: case 0x0c: { uint64_t v; memcpy(&v, at, 8); value = (uintptr_t)v; break; }
    default: memcpy(&value, at, sizeof(value)); break;
    }
    *p = at + size;
    if (!value_only) {
        switch (encoding & 0x70) {
        case 0x00: break;
        case 0x10: value += (uintptr_t)at; break;
        default: return false;
        }
        if ((encoding & 0x80) && value)
            memcpy(&value, (const void *)value, sizeof(value));
    }
    *out = value;
    return true;
}

typedef struct {
    const uint8_t *at;
    uint64_t code_align;
    int64_t data_align;
    uint8_t return_register, pointer_encoding, lsda_encoding;
    bool augmented;
    uintptr_t personality;      // the routine its 'P' names, if any
    const uint8_t *initial;
    size_t initial_size;
} source_cie;

static bool parse_cie(const uint8_t *cie, const uint8_t *limit, source_cie *out) {
    if (cie + 12 > limit)
        return false;
    uint32_t length, id;
    memcpy(&length, cie, 4);
    memcpy(&id, cie + 4, 4);
    const uint8_t *p = cie + 8, *end = cie + 4 + length;
    if (!length || length == 0xffffffff || id != 0 || end > limit)
        return false;
    uint8_t version = *p++;
    const char *augmentation = (const char *)p;
    size_t name = strnlen(augmentation, (size_t)(end - p));
    if (p + name >= end)
        return false;
    p += name + 1;
    out->at = cie;
    out->code_align = read_uleb(&p, end);
    out->data_align = read_sleb(&p, end);
    out->return_register = version == 1 ? *p++ : (uint8_t)read_uleb(&p, end);
    out->pointer_encoding = 0x00;
    out->lsda_encoding = 0xff;
    out->personality = 0;
    out->augmented = augmentation[0] == 'z';
    if (out->augmented) {
        uint64_t data = read_uleb(&p, end);
        const uint8_t *data_end = p + data;
        if (data_end > end)
            return false;
        for (const char *c = augmentation + 1; *c; c++) {
            switch (*c) {
            case 'P': {
                uint8_t encoding = *p++;
                if (!read_encoded(&p, data_end, encoding, false, &out->personality))
                    return false;
                break;
            }
            case 'L': out->lsda_encoding = *p++; break;
            case 'R': out->pointer_encoding = *p++; break;
            case 'S': case 'B': case 'G': break;
            default: return false;
            }
        }
        p = data_end;
    } else if (augmentation[0]) {
        return false;
    }
    out->initial = p;
    out->initial_size = (size_t)(end - p);
    return true;
}

/// The function an FDE describes, where it is loaded, and its LSDA.
typedef struct {
    uintptr_t start, size, lsda;
} source_function;

/// The call frame instructions of the FDE at `fde`, and its CIE; with
/// `function`, what the FDE says of its function too.
static bool parse_fde(const uint8_t *fde, const uint8_t *section, const uint8_t *limit, source_cie *cie,
                      const uint8_t **instructions, size_t *instructions_size, source_function *function) {
    if (fde + 12 > limit)
        return false;
    uint32_t length, back;
    memcpy(&length, fde, 4);
    memcpy(&back, fde + 4, 4);
    const uint8_t *p = fde + 8, *end = fde + 4 + length;
    if (!length || length == 0xffffffff || !back || end > limit || fde + 4 - back < section)
        return false;
    if (!parse_cie(fde + 4 - back, limit, cie))
        return false;
    size_t pointer = encoded_size(cie->pointer_encoding);
    if (!pointer || p + 2 * pointer > end)
        return false;
    if (function) {
        function->lsda = 0;
        if (!read_encoded(&p, end, cie->pointer_encoding, false, &function->start) ||
            !read_encoded(&p, end, cie->pointer_encoding, true, &function->size))
            return false;
    } else {
        p += 2 * pointer;       // where the function starts, and its length
    }
    if (cie->augmented) {
        uint64_t data = read_uleb(&p, end);
        if (p + data > end)
            return false;
        const uint8_t *data_end = p + data;
        if (function && data && cie->lsda_encoding != 0xff &&
            !read_encoded(&p, data_end, cie->lsda_encoding, false, &function->lsda))
            return false;
        p = data_end;
    }
    *instructions = p;
    *instructions_size = (size_t)(end - p);
    return true;
}

#if defined(__i386__)
/// Darwin's number for an i386 register in eh_frame, as the host's unwinder
/// numbers it: esp and ebp swapped.
static uint64_t host_register(uint64_t reg) { return reg == 4 ? 5 : reg == 5 ? 4 : reg; }

/// Copies call frame instructions to `out`, the same length, with their
/// registers renumbered. False for those it can't: an address in
/// DW_CFA_set_loc, or a DWARF expression, which may name registers too.
static bool renumber(const uint8_t *in, size_t size, uint8_t *out) {
    const uint8_t *p = in, *end = in + size;
    memcpy(out, in, size);
    // Rewrites the ULEB register at p, which has a single byte for these.
    #define REGISTER() do { \
        if (p >= end) return false; \
        if (!(*p & 0x80)) out[p - in] = (uint8_t)host_register(*p); \
        (void)read_uleb(&p, end); \
    } while (0)
    while (p < end) {
        uint8_t op = *p++;
        switch (op & 0xc0) {
        case 0x40: continue;                                            // DW_CFA_advance_loc
        case 0x80: out[p - 1 - in] = (uint8_t)(0x80 | host_register(op & 0x3f)); (void)read_uleb(&p, end); continue;
        case 0xc0: out[p - 1 - in] = (uint8_t)(0xc0 | host_register(op & 0x3f)); continue;
        }
        switch (op) {
        case 0x00: case 0x0a: case 0x0b: break;                         // nop, remember and restore_state
        case 0x02: p += 1; break;                                       // advance_loc1
        case 0x03: p += 2; break;                                       // advance_loc2
        case 0x04: p += 4; break;                                       // advance_loc4
        case 0x05: case 0x0c: case 0x14: case 0x2f:                     // offset_extended, def_cfa, val_offset, GNU_negative_offset_extended
            REGISTER(); (void)read_uleb(&p, end); break;
        case 0x11: case 0x12: case 0x15:                                // offset_extended_sf, def_cfa_sf, val_offset_sf
            REGISTER(); (void)read_sleb(&p, end); break;
        case 0x06: case 0x07: case 0x08: case 0x0d:                     // restore_extended, undefined, same_value, def_cfa_register
            REGISTER(); break;
        case 0x09: REGISTER(); REGISTER(); break;                       // register
        case 0x0e: case 0x2e: (void)read_uleb(&p, end); break;          // def_cfa_offset, GNU_args_size
        case 0x13: (void)read_sleb(&p, end); break;                     // def_cfa_offset_sf
        default: return false;
        }
    }
    #undef REGISTER
    return p == end;
}
#endif

// MARK: - An image's unwind info

typedef struct { uint32_t offset, encoding; } function_entry;

static uint32_t word(const uint8_t *base, size_t offset) {
    uint32_t value;
    memcpy(&value, base + offset, 4);
    return value;
}

static uint16_t half(const uint8_t *base, size_t offset) {
    uint16_t value;
    memcpy(&value, base + offset, 2);
    return value;
}

// Use the same unwinder as the process's C++ libraries.
static pthread_once_t unwinder_once = PTHREAD_ONCE_INIT;
static void (*register_frame)(void *);
static void (*deregister_frame)(void *);

static void load_unwinder(void) {
    void *unwinder = dlopen("libgcc_s.so.1", RTLD_NOW | RTLD_GLOBAL);
    if (unwinder) {
        register_frame = (void (*)(void *))dlsym(unwinder, "__register_frame");
        deregister_frame = (void (*)(void *))dlsym(unwinder, "__deregister_frame");
    }
}

#if defined(__x86_64__)

// Darwin registers a single FDE. libgcc expects a terminated list, so
// rewrite the entry and its CIE with absolute pointers as for an image.
// Keep the copy until its owner unregisters the original FDE.
typedef struct dynamic_frame {
    const uint8_t *fde;
    void *copy;
    struct dynamic_frame *next;
} dynamic_frame;

static dynamic_frame *frames;
static pthread_mutex_t frame_lock = PTHREAD_MUTEX_INITIALIZER;

void perry_register_frame(const uint8_t *fde) {
    pthread_once(&unwinder_once, load_unwinder);
    if (!fde || !register_frame || !deregister_frame)
        return;
    uint32_t length = word(fde, 0);
    if (length < 8 || length == UINT32_MAX)
        return;
    uint32_t back = word(fde, 4);
    source_cie cie;
    source_function function;
    const uint8_t *instructions;
    size_t size;
    if (back < 16 || !parse_fde(fde, fde + 4 - back, fde + 4 + length, &cie, &instructions, &size, &function) ||
        !function.start || !function.size)
        return;
    buffer out = { 0 };
    size_t offset = write_cie(&out, cie.code_align, cie.data_align, cie.return_register, cie.personality,
                              cie.initial, cie.initial_size);
    write_fde(&out, offset, cie.personality != 0, function.start, function.size, function.lsda, instructions, size);
    put32(&out, 0);
    dynamic_frame *frame = malloc(sizeof(*frame));
    if (!frame)
        perry_fatal("out of memory for dynamic unwind information");
    pthread_mutex_lock(&frame_lock);
    *frame = (dynamic_frame){ fde, out.bytes, frames };
    frames = frame;
    register_frame(frame->copy);
    pthread_mutex_unlock(&frame_lock);
}

void perry_deregister_frame(const uint8_t *fde) {
    pthread_mutex_lock(&frame_lock);
    for (dynamic_frame **link = &frames; *link; link = &(*link)->next) {
        dynamic_frame *frame = *link;
        if (frame->fde == fde) {
            *link = frame->next;
            deregister_frame(frame->copy);
            free(frame->copy);
            free(frame);
            break;
        }
    }
    pthread_mutex_unlock(&frame_lock);
}
#endif

/// An image with no __unwind_info: every FDE of its __eh_frame, with the
/// personality routine and LSDA it names, written with absolute pointers.
static void register_frames_alone(perry_image *image, void (*register_frame)(void *)) {
    const section_t *section = perry_image_section(image, "__TEXT", "__eh_frame");
    if (!section)
        section = perry_image_section(image, "__DATA", "__eh_frame");
    if (!section || section->size < 8)
        return;
    const uint8_t *frames = perry_image_vmaddr(image, section->addr), *limit = frames + section->size;
    buffer out = { 0 };
    struct { const uint8_t *source; size_t offset; } made[64];
    size_t made_count = 0, made_next = 0;
    uint32_t carried = 0, without = 0;
    for (const uint8_t *entry = frames; entry + 8 <= limit;) {
        uint32_t length, id;
        memcpy(&length, entry, 4);
        memcpy(&id, entry + 4, 4);
        if (!length || length == 0xffffffff || (uint64_t)length + 4 > (uint64_t)(limit - entry))
            break;
        const uint8_t *next = entry + 4 + length;
        if (id == 0) {          // a CIE, written with its first FDE
            entry = next;
            continue;
        }
        source_cie cie;
        source_function function;
        const uint8_t *instructions;
        size_t instructions_size;
        // A function the linker stripped keeps its FDE, at address 0.
        if (!parse_fde(entry, frames, limit, &cie, &instructions, &instructions_size, &function) || !function.start ||
            !function.size || function.start < (uintptr_t)image->base ||
            function.start - (uintptr_t)image->base + function.size > image->vm_size) {
            without++;
            entry = next;
            continue;
        }
#if defined(__i386__)
        uint8_t *renumbered = malloc(instructions_size + cie.initial_size + 1);
        if (!renumbered)
            perry_fatal("out of memory for unwind information");
        uint8_t *initial = renumbered + instructions_size;
        if (!renumber(instructions, instructions_size, renumbered) || !renumber(cie.initial, cie.initial_size, initial)) {
            free(renumbered);
            without++;
            entry = next;
            continue;
        }
        instructions = renumbered;
        cie.initial = initial;
#endif
        size_t found = made_count;
        for (size_t k = 0; k < made_count; k++)
            if (made[k].source == cie.at)
                found = k;
        if (found == made_count) {
            found = made_next++ % (sizeof(made) / sizeof(made[0]));
            if (made_count < sizeof(made) / sizeof(made[0]))
                made_count++;
            made[found].source = cie.at;
            made[found].offset = write_cie(&out, cie.code_align, cie.data_align, cie.return_register, cie.personality,
                                           cie.initial, cie.initial_size);
        }
        write_fde(&out, made[found].offset, cie.personality != 0, function.start, function.size, function.lsda,
                  instructions, instructions_size);
#if defined(__i386__)
        free(renumbered);
#endif
        carried++;
        entry = next;
    }
    if (!carried) {
        free(out.bytes);
        return;
    }
    put32(&out, 0);             // the end of the list
    register_frame(out.bytes);
    perry_trace(PERRY_TRACE_LOAD, "%s: unwind information for %u functions from __eh_frame alone, %u without",
                image->path, carried, without);
}

void perry_register_unwind_info(perry_image *image) {
    pthread_once(&unwinder_once, load_unwinder);
    if (!register_frame)
        return;
    const section_t *section = perry_image_section(image, "__TEXT", "__unwind_info");
    if (!section)
        return register_frames_alone(image, register_frame);
    if (section->size < 28)
        return;
    const uint8_t *info = perry_image_vmaddr(image, section->addr);
    size_t info_size = section->size;
    if (word(info, 0) != 1)
        return;
    uint32_t common_offset = word(info, 4), common_count = word(info, 8);
    uint32_t personality_offset = word(info, 12), personality_count = word(info, 16);
    uint32_t index_offset = word(info, 20), index_count = word(info, 24);
    if (index_count < 2 || (uint64_t)index_offset + 12ull * index_count > info_size ||
        (uint64_t)common_offset + 4ull * common_count > info_size ||
        (uint64_t)personality_offset + 4ull * personality_count > info_size)
        return;

    // Every function's offset from the image's header and its encoding,
    // in order, from the pages the first-level index lists.
    function_entry *functions = NULL;
    size_t count = 0, capacity = 0;
    for (uint32_t i = 0; i + 1 < index_count; i++) {
        uint32_t first = word(info, index_offset + 12 * i), page = word(info, index_offset + 12 * i + 4);
        if (!page || (uint64_t)page + 12 > info_size)
            continue;
        uint32_t kind = word(info, page);
        uint32_t entries_at = page + half(info, page + 4), entries = half(info, page + 6);
        if (count + entries > capacity) {
            capacity = (count + entries) * 2;
            functions = realloc(functions, capacity * sizeof(*functions));
            if (!functions)
                perry_fatal("out of memory for unwind information");
        }
        if (kind == 2 && (uint64_t)entries_at + 8ull * entries <= info_size) {
            for (uint32_t k = 0; k < entries; k++)
                functions[count++] = (function_entry){ word(info, entries_at + 8 * k), word(info, entries_at + 8 * k + 4) };
        } else if (kind == 3 && (uint64_t)entries_at + 4ull * entries <= info_size) {
            uint32_t local_at = page + half(info, page + 8), local_count = half(info, page + 10);
            for (uint32_t k = 0; k < entries; k++) {
                uint32_t entry = word(info, entries_at + 4 * k), which = entry >> 24, encoding = 0;
                if (which < common_count)
                    encoding = word(info, common_offset + 4 * which);
                else if (which - common_count < local_count && (uint64_t)local_at + 4ull * (which - common_count) + 4 <= info_size)
                    encoding = word(info, local_at + 4 * (which - common_count));
                functions[count++] = (function_entry){ first + (entry & 0xffffff), encoding };
            }
        }
    }
    if (!count) {
        free(functions);
        return;
    }
    uint32_t end_offset = word(info, index_offset + 12 * (index_count - 1));

    // The LSDAs, one array for the image, in the functions' order.
    uint32_t lsda_at = word(info, index_offset + 8), lsda_end = word(info, index_offset + 12 * (index_count - 1) + 8);
    if (lsda_end > info_size || lsda_at > lsda_end)
        lsda_at = lsda_end = 0;

    const section_t *frames_section = perry_image_section(image, "__TEXT", "__eh_frame");
    const uint8_t *frames = frames_section ? perry_image_vmaddr(image, frames_section->addr) : NULL;
    const uint8_t *frames_limit = frames ? frames + frames_section->size : NULL;

    // The personality routines: each named by where its pointer is, bound
    // by now. One that isn't here leaves its functions without handlers.
    uintptr_t personalities[4] = { 0 };
    for (uint32_t i = 0; i < personality_count && i < 3; i++) {
        uint32_t at = word(info, personality_offset + 4 * i);
        uintptr_t base = (uintptr_t)image->base;
        if (at > UINTPTR_MAX - base)
            continue;
        uintptr_t slot = base + at;
        // A split image can have an unmapped gap inside its reserved span.
        // Cache extractions can leave their shared GOT slots in those gaps.
        for (uint32_t j = 0; j < image->segment_count; j++) {
            const perry_segment *segment = &image->segments[j];
            if (!segment->mapped || segment->vmsize < sizeof(uintptr_t))
                continue;
            uintptr_t start = (uintptr_t)perry_image_vmaddr(image, segment->vmaddr);
            if (slot >= start && slot - start <= segment->vmsize - sizeof(uintptr_t)) {
                memcpy(&personalities[i + 1], (const void *)slot, sizeof(uintptr_t));
                break;
            }
        }
    }

    buffer out = { 0 };
    // CIEs for the frames made from compact encodings, one per personality:
    // the CFA starts as sp, the return address is x30's (on x86_64, the
    // return address is at the top of the stack on entry).
#if defined(__x86_64__)
    static const uint8_t compact_initial[] = { 0x0c, 7, 8, 0x80 | 16, 1 };
    enum { COMPACT_RETURN_REGISTER = 16 };
#elif defined(__i386__)
    static const uint8_t compact_initial[] = { 0x0c, 4, 4, 0x80 | 8, 1 };
    enum { COMPACT_RETURN_REGISTER = 8 };
#else
    static const uint8_t compact_initial[] = { 0x0c, 31, 0 };
    enum { COMPACT_RETURN_REGISTER = 30 };
#endif
    size_t compact_cies[4];
    bool compact_made[4] = { false };
    // CIEs for FDEs carried over, by the CIE they had and their personality.
    struct { const uint8_t *source; uint32_t personality; size_t offset; } carried[64];
    size_t carried_count = 0, carried_next = 0;
    uint32_t compact = 0, dwarf = 0, without = 0;

    for (size_t i = 0; i < count; i++) {
        uint32_t offset = functions[i].offset, encoding = functions[i].encoding;
        uint32_t next = i + 1 < count ? functions[i + 1].offset : end_offset;
        if (next <= offset || next > image->vm_size)
            continue;
        uint32_t which = (encoding >> UNWIND_PERSONALITY_SHIFT) & 3;
        uintptr_t personality = personalities[which];
        uintptr_t lsda = 0;
        if (encoding & UNWIND_HAS_LSDA) {
            while (lsda_at + 8 <= lsda_end && word(info, lsda_at) < offset)
                lsda_at += 8;
            if (lsda_at + 8 <= lsda_end && word(info, lsda_at) == offset)
                lsda = (uintptr_t)image->base + word(info, lsda_at + 4);
        }
        uintptr_t start = (uintptr_t)image->base + offset;
        uint8_t made[64];
        size_t made_size = 0;
        switch (encoding & UNWIND_MODE_MASK) {
#if defined(__x86_64__) || defined(__i386__)
        case UNWIND_X86_64_MODE_RBP_FRAME:
            made_size = rbp_frame_instructions(encoding, made);
            break;
        case UNWIND_X86_64_MODE_STACK_IMMD:
        case UNWIND_X86_64_MODE_STACK_IND:
            made_size = frameless_instructions(encoding, (const uint8_t *)start, made);
            break;
#else
        case UNWIND_ARM64_MODE_FRAME:
            made_size = frame_instructions(encoding, made);
            break;
        case UNWIND_ARM64_MODE_FRAMELESS: {
            // Only sp was moved; the return address is still in x30.
            uint32_t stack = ((encoding >> 12) & 0xfff) * 16;
            if (stack) {
                made[made_size++] = 0x0e;       // DW_CFA_def_cfa_offset
                for (uint32_t rest = stack;;) {
                    uint8_t byte = rest & 0x7f;
                    rest >>= 7;
                    made[made_size++] = rest ? byte | 0x80 : byte;
                    if (!rest)
                        break;
                }
            }
            break;
        }
#endif
        case UNWIND_MODE_DWARF: {
            source_cie cie;
            const uint8_t *instructions;
            size_t instructions_size;
            if (!frames || !parse_fde(frames + (encoding & 0xffffff), frames, frames_limit, &cie, &instructions, &instructions_size, NULL)) {
                without++;
                continue;
            }
#if defined(__i386__)
            uint8_t *renumbered = malloc(instructions_size + cie.initial_size + 1);
            if (!renumbered)
                perry_fatal("out of memory for unwind information");
            uint8_t *initial = renumbered + instructions_size;
            if (!renumber(instructions, instructions_size, renumbered) || !renumber(cie.initial, cie.initial_size, initial)) {
                free(renumbered);
                without++;
                continue;
            }
            instructions = renumbered;
            cie.initial = initial;
#endif
            size_t found = carried_count;
            for (size_t k = 0; k < carried_count; k++)
                if (carried[k].source == cie.at && carried[k].personality == which)
                    found = k;
            if (found == carried_count) {
                // Remembered while there is room, then in place of the
                // oldest: an image has a CIE for each file it was made of,
                // and functions that share one are together.
                found = carried_next++ % (sizeof(carried) / sizeof(carried[0]));
                if (carried_count < sizeof(carried) / sizeof(carried[0]))
                    carried_count++;
                carried[found].source = cie.at;
                carried[found].personality = which;
                carried[found].offset = write_cie(&out, cie.code_align, cie.data_align, cie.return_register, personality,
                                                  cie.initial, cie.initial_size);
            }
            write_fde(&out, carried[found].offset, personality != 0, start, next - offset, lsda, instructions, instructions_size);
#if defined(__i386__)
            free(renumbered);
#endif
            dwarf++;
            continue;
        }
        default:
            // No unwind information: nothing unwinds through it.
            without++;
            continue;
        }
        if (!compact_made[which]) {
            compact_cies[which] = write_cie(&out, 1, -(int64_t)sizeof(uintptr_t), COMPACT_RETURN_REGISTER, personality, compact_initial, sizeof(compact_initial));
            compact_made[which] = true;
        }
        write_fde(&out, compact_cies[which], personality != 0, start, next - offset, lsda, made, made_size);
        compact++;
    }
    free(functions);
    if (!compact && !dwarf) {
        free(out.bytes);
        return;
    }
    put32(&out, 0);             // the end of the list
    // Kept for as long as the image is, which is the life of the process.
    register_frame(out.bytes);
    perry_trace(PERRY_TRACE_LOAD, "%s: unwind information for %u functions (%u with their own DWARF), %u without",
                image->path, compact + dwarf, dwarf, without);
}
#endif
