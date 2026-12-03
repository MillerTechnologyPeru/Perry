#ifndef CPERRY_OBJC_H
#define CPERRY_OBJC_H

// The parts of libPerryobjc that must be C or assembly: Apple's arm64 and
// armv7 Objective-C metadata layouts, the exported class storage and data symbols,
// and objc_msgSend. Layouts follow what clang and ld64 emit into Mach-O
// images; they are written here from the format, not from Apple's headers.

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// MARK: - Metadata emitted by the compiler

// objc_class. `cache` belongs to the runtime: Mach-O images point it at
// _objc_empty_cache, and realization replaces it with a perry_class_header.
typedef struct perry_objc_class {
    struct perry_objc_class *isa;
    struct perry_objc_class *superclass;
    void *cache;
    void *vtable;
    uintptr_t bits;                 // perry_class_ro * plus Swift flag bits
} perry_objc_class;

// `bits` holds the class_ro_t pointer, with Swift flags in the low bits.
// Apple masks it to 47 bits; the runtime clears only the flag bits, since
// classes it builds have their class_ro_t on the Linux heap above 2^47. On
// arm64 the flags are the low three bits, on armv7 the low two (FAST_DATA_MASK
// is 0xfffffffc).
#if defined(__LP64__)
#define PERRY_CLASS_BITS_FLAGS 7u
#else
#define PERRY_CLASS_BITS_FLAGS 3u
#endif

enum {
    PERRY_RO_META = 1 << 0,
    PERRY_RO_ROOT = 1 << 1,
    PERRY_RO_HAS_CXX_STRUCTORS = 1 << 2,
};

// class_ro_t
typedef struct perry_class_ro {
    uint32_t flags;
    uint32_t instance_start;
    uint32_t instance_size;
#if defined(__LP64__)
    uint32_t reserved;              // padding to the pointer that follows; armv7 has none
#endif
    const uint8_t *ivar_layout;
    const char *name;
    const void *base_methods;       // method list
    const void *base_protocols;     // protocol list
    const void *ivars;              // ivar list
    const uint8_t *weak_ivar_layout;
    const void *base_properties;
} perry_class_ro;

// Method lists: a header, then entries of `entsize` bytes.
typedef struct perry_list_header {
    uint32_t entsize_and_flags;
    uint32_t count;
} perry_list_header;

enum {
    PERRY_METHOD_LIST_RELATIVE = (int32_t)0x80000000,    // small entries of 32-bit offsets
    PERRY_METHOD_LIST_DIRECT_SELECTORS = 0x40000000,     // small names point at strings
    PERRY_LIST_ENTSIZE_MASK = 0x0000fffc,
};

// A full method entry. Also the runtime's Method.
typedef struct perry_method {
    const char *name;               // SEL
    const char *types;
    void *imp;
} perry_method;

// A small method entry: each field is an offset from itself. `name`
// points at a selector reference unless the list has direct selectors.
typedef struct perry_small_method {
    int32_t name;
    int32_t types;
    int32_t imp;
} perry_small_method;

// category_t
typedef struct perry_category {
    const char *name;
    perry_objc_class *cls;
    const void *instance_methods;
    const void *class_methods;
    const void *protocols;
    const void *instance_properties;
} perry_category;

// protocol_t
typedef struct perry_protocol {
    void *isa;
    const char *name;
    const void *protocols;          // protocol list: a pointer-sized count, then pointers
    const void *instance_methods;
    const void *class_methods;
    const void *optional_instance_methods;
    const void *optional_class_methods;
    const void *instance_properties;
    uint32_t size;
    uint32_t flags;
} perry_protocol;

// ivar_t. Ivar offset variables are 32 bits on arm64 and armv7.
typedef struct perry_ivar {
    int32_t *offset;
    const char *name;
    const char *type;
    uint32_t alignment_raw;
    uint32_t size;
} perry_ivar;

// objc_method_description and objc_property_attribute_t, returned and
// filled in by value.
typedef struct perry_method_description {
    const char *name;
    const char *types;
} perry_method_description;

typedef struct perry_property_attribute {
    const char *name;
    const char *value;
} perry_property_attribute;

// MARK: - Runtime state read by objc_msgSend

// What a realized class's `cache` points to. objc_msgSend loads `cache`
// and probes it: `mask` (one pointer), then `mask + 1` buckets of {sel, imp}.
// A bucket with a selector but no IMP yet is a miss.
typedef struct perry_class_header {
    void *cache;
    void *info;                     // the Swift ClassInfo, unretained
} perry_class_header;

typedef struct perry_cache_bucket {
    const void *sel;
    void *imp;
} perry_cache_bucket;

// Where the table's buckets start, from the table's address: after the mask,
// padded to the bucket's alignment. The assembly and ClassInfo.swift agree.
enum {
    PERRY_CACHE_BUCKETS_OFFSET = sizeof(void *),
    PERRY_CACHE_BUCKET_SIZE = 2 * sizeof(void *),
    PERRY_CLASS_CACHE_OFFSET = 2 * sizeof(void *),      // perry_objc_class.cache
    PERRY_CLASS_INFO_OFFSET = sizeof(void *),           // perry_class_header.info
};

// The cache every unrealized class starts with: one empty bucket.
void *perry_objc_empty_cache_table(void);

// The address of _objc_empty_cache, which Mach-O classes reference.
void *perry_objc_empty_cache(void);

static inline void perry_store_release(void **slot, void *value) {
    __atomic_store_n(slot, value, __ATOMIC_RELEASE);
}

/// Sets *slot to replacement if it is still expected; whether it was.
static inline _Bool perry_compare_and_swap(void **slot, void *expected, void *replacement) {
    return __atomic_compare_exchange_n(slot, &expected, replacement, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}

static inline void *perry_load_acquire(void *const *slot) {
    return __atomic_load_n(slot, __ATOMIC_ACQUIRE);
}

/// Marks a native Swift object as having weak references or associated
/// objects: clears its "pure Swift dealloc" bit, the low bit of its
/// reference count word, which Swift's
/// swift_deallocClassInstance reads to skip objc_destructInstance. That is
/// libobjc's job as it registers a weak reference or an association; without
/// it the weak slots are not cleared as the object is freed.
static inline void perry_swift_object_gains_objc_state(void *object) {
#if defined(__LP64__)
    uint64_t *word = (uint64_t *)((char *)object + 8);
    uint64_t bits = __atomic_load_n(word, __ATOMIC_RELAXED);
    // An object with a side table keeps its bits there; one whose word is
    // not a reference count at all (an instance made from Objective-C
    // before Swift's runtime sets one) is left as it is.
    if (bits >> 63)
        return;
    while (bits & 1) {
        if (__atomic_compare_exchange_n(word, &bits, bits & ~(uint64_t)1, 0, __ATOMIC_ACQ_REL, __ATOMIC_RELAXED))
            break;
    }
#else
    (void)object;
#endif
}

static inline void perry_release_fence(void) {
    __atomic_thread_fence(__ATOMIC_RELEASE);
}

/// The return addresses of the frames that called this function's caller,
/// nearest first, by the frame records arm64 and x86_64 code keeps (Darwin's
/// and Swift's alike): for the reference counting trace. None elsewhere.
static inline __attribute__((always_inline)) size_t perry_caller_frames(uintptr_t *out, size_t limit) {
#if defined(__aarch64__) || defined(__x86_64__) || defined(__i386__)
    uintptr_t frame = (uintptr_t)__builtin_frame_address(0), low = frame;
    size_t count = 0;
    while (count < limit && frame && (frame & (sizeof(uintptr_t) - 1)) == 0 && frame >= low && frame - low < (64u << 20)) {
        const uintptr_t *record = (const uintptr_t *)frame;
        if (!record[1]) break;
        out[count++] = record[1];
        low = frame;
        frame = record[0];
    }
    return count;
#else
    (void)out; (void)limit;
    return 0;
#endif
}

// MARK: - Exported class storage

perry_objc_class *perry_objc_nsobject_class(void);
perry_objc_class *perry_objc_nsobject_metaclass(void);
perry_objc_class *perry_objc_protocol_class(void);
perry_objc_class *perry_objc_protocol_metaclass(void);

// MARK: - Messaging (msgsend.S)

// Addresses of the assembly entry points, to call through a typed pointer.
const void *perry_objc_msgSend_address(void);
const void *perry_objc_msgSendSuper2_address(void);
#if defined(__arm__) || defined(__x86_64__) || defined(__i386__) || defined(__powerpc__)
// The sends of methods whose structures come back through a pointer in the
// first argument register (r0, rdi, r3: the _stret entry points), which moves
// self and _cmd up a register.
const void *perry_objc_msgSend_stret_address(void);
#if defined(__i386__)
const void *perry_objc_msgSend_fpret_address(void);
/// The answer to an unrecognized message returning through memory, which
/// pops the result pointer as a _stret method does.
const void *perry_objc_i386_unrecognized_stret_address(void);
#endif
const void *perry_objc_msgSendSuper2_stret_address(void);
#endif
const void *perry_objc_msgForward_address(void);
#if defined(__powerpc__) && !defined(__powerpc64__)
/// Calls an IMP with self and _cmd, Darwin code or Linux code (call_ppc.S).
void *perry_ppc_call_imp(const void *imp, void *self, const void *selector);
#endif
/// The forwarder for messages that return a structure through a pointer (armv7).
const void *perry_objc_msgForward_stret_address(void);

// objc_msgSend's slow path, implemented in Swift: the IMP for `sel` sent to
// `receiver`, whose class (or, for super sends, the starting class) is `cls`.
void *perry_objc_lookup_slow(void *receiver, const void *sel, perry_objc_class *cls);
/// For a message whose result is returned through a pointer in r0 (armv7).
void *perry_objc_lookup_slow_stret(void *receiver, const void *sel, perry_objc_class *cls);

// _objc_msgForward's decision, implemented in Swift: send to `target`
// instead, or jump to `handler` with the original arguments.
typedef struct perry_forward_result {
    void *target;
    void *handler;
} perry_forward_result;

perry_forward_result perry_objc_forward(void *receiver, const void *sel, const void *caller);
// The same for a message whose result comes back through memory.
perry_forward_result perry_objc_forward_stret(void *receiver, const void *sel);

// MARK: - Blocks runtime

// What _Block_use_RR2 takes: how blocks retain the objects they capture.
typedef struct perry_block_callbacks {
    size_t size;
    void (*retain)(const void *object);
    void (*release)(const void *object);
    void (*destruct_instance)(const void *object);
} perry_block_callbacks;

// Trampolines for imp_implementationWithBlock (trampolines.c): an IMP that
// calls `block` with the receiver and the method's arguments; the block a
// trampoline calls, or NULL for any other IMP; and giving one up for reuse.
void *perry_objc_trampoline_create(void *block);
void *perry_objc_trampoline_block(const void *imp);
void perry_objc_trampoline_remove(void *imp);

// MARK: - Exceptions on armv7

// armv7's exceptions (exceptions_arm.c), which unwind through the contexts
// Darwin's code registers with libSystem: libSystem's raise, found at
// startup, and where an exception no handler catches goes (Swift, which
// calls the uncaught exception handler and ends the process).
typedef int (*perry_objc_raise_function)(void *exception);
void perry_objc_set_unwinder(perry_objc_raise_function raise);
_Noreturn void perry_objc_uncaught_exception(void *object);
// The exception the preprocessor makes of a thrown one (Swift).
void *perry_objc_preprocess_exception(void *object);

#endif
