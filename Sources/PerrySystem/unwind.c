// libunwind's local unwinding API, which programs walk their own stack with
// to report where an exception or error came from (Xojo apps do). Darwin's
// steps with compact unwind and DWARF information; here a cursor follows
// the frame-pointer chain, which Darwin x86_64 code keeps: from a frame's
// rbp, the caller's rbp is at [rbp] and the return address at [rbp + 8].
// Only x86_64 is covered; other architectures report no frames.

#include "PerrySystem.h"

#include <stdint.h>
#include <string.h>

enum { UNW_ESUCCESS = 0, UNW_EUNSPEC = -6540, UNW_EBADREG = -6542, UNW_EINVAL = -6547 };
enum { UNW_REG_IP = -1, UNW_REG_SP = -2 };

// The first 17 words hold the x86_64 context. The next word marks
// a cursor initialized by unw_init_local.
enum { CURSOR_BP = 6, CURSOR_SP = 7, CURSOR_IP = 16, CURSOR_MARK = 17 };
#define CURSOR_MAGIC 0x7065727279756e77ull

#if defined(__x86_64__)

// int unw_getcontext(unw_context_t *): the registers in Darwin's x86_64
// order (rax, rbx, rcx, rdx, rdi, rsi, rbp, rsp, r8-r15, rip), as the
// caller has them: rsp after the return, rip the return address.
__asm__(
    ".text\n"
    ".globl _unw_getcontext\n"
    ".type _unw_getcontext, @function\n"
    "_unw_getcontext:\n"
    "    movq %rax, 0(%rdi)\n"
    "    movq %rbx, 8(%rdi)\n"
    "    movq %rcx, 16(%rdi)\n"
    "    movq %rdx, 24(%rdi)\n"
    "    movq %rdi, 32(%rdi)\n"
    "    movq %rsi, 40(%rdi)\n"
    "    movq %rbp, 48(%rdi)\n"
    "    leaq 8(%rsp), %rax\n"
    "    movq %rax, 56(%rdi)\n"
    "    movq %r8, 64(%rdi)\n"
    "    movq %r9, 72(%rdi)\n"
    "    movq %r10, 80(%rdi)\n"
    "    movq %r11, 88(%rdi)\n"
    "    movq %r12, 96(%rdi)\n"
    "    movq %r13, 104(%rdi)\n"
    "    movq %r14, 112(%rdi)\n"
    "    movq %r15, 120(%rdi)\n"
    "    movq (%rsp), %rax\n"
    "    movq %rax, 128(%rdi)\n"
    "    xorl %eax, %eax\n"
    "    ret\n"
    ".size _unw_getcontext, . - _unw_getcontext\n");

// int unw_init_local(unw_cursor_t *, unw_context_t *): the cursor at the
// frame unw_getcontext was called from.
int darwin_unw_init_local(uint64_t *cursor, const uint64_t *context) DARWIN_SYMBOL(unw_init_local);
int darwin_unw_init_local(uint64_t *cursor, const uint64_t *context) {
    if (!cursor || !context)
        return UNW_EINVAL;
    memcpy(cursor, context, CURSOR_MARK * sizeof(*cursor));
    cursor[CURSOR_MARK] = CURSOR_MAGIC;
    return UNW_ESUCCESS;
}

// PerryLoaderCore's write_fde uses absolute 64-bit addresses. Only consume
// the simple RBP rules from rbp_frame_instructions, never a partial sequence
// from a function that changes its unwind rules as the PC advances.
struct dwarf_bases { uintptr_t text, data, function; };
extern const uint8_t *_Unwind_Find_FDE(void *, struct dwarf_bases *) __attribute__((weak));

static void restore_saved_registers(uint64_t *cursor, uintptr_t bp) {
    struct dwarf_bases bases;
    if (!_Unwind_Find_FDE || !cursor[CURSOR_IP])
        return;
    const uint8_t *fde = _Unwind_Find_FDE((void *)(cursor[CURSOR_IP] - 1), &bases);
    if (!fde)
        return;

    uint32_t length;
    memcpy(&length, fde, sizeof(length));
    // CIE offset, start, range, augmentation length, optional LSDA.
    if (length < 21 || length > 64 || (fde[24] != 0 && fde[24] != 8))
        return;
    uintptr_t start;
    memcpy(&start, fde + 8, sizeof(start));
    if (start != bases.function || length < 21u + fde[24])
        return;
    const uint8_t *end = fde + 4 + length;
    const uint8_t *p = fde + 25 + fde[24];
    // DW_CFA_def_cfa rbp, 16 and DW_CFA_offset rbp, 2.
    static const uint8_t header[] = { 0x0c, 6, 16, 0x86, 2 };
    if (end - p < sizeof(header) || memcmp(p, header, sizeof(header)))
        return;
    p += sizeof(header);
    const uint8_t *rules = p;
    while (p < end && *p) {
        if (end - p < 2 || (p[0] != 0x83 && (p[0] < 0x8c || p[0] > 0x8f)) ||
            p[1] < 3 || p[1] >= 128 || (p[1] - 2u) * 8 > bp - cursor[CURSOR_SP])
            return;
        p += 2;
    }
    for (const uint8_t *pad = p; pad < end; pad++)
        if (*pad)
            return;
    for (; rules < p; rules += 2) {
        unsigned reg = rules[0] & 63;
        cursor[reg == 3 ? 1 : reg] = *(const uint64_t *)(bp - (rules[1] - 2u) * 8);
    }
}

// int unw_step(unw_cursor_t *): 1 at the caller's frame, 0 at the end of
// the chain (a frame pointer that is null, unaligned or doesn't go up the
// stack), as at the outermost frame.
int darwin_unw_step(uint64_t *cursor) DARWIN_SYMBOL(unw_step);
int darwin_unw_step(uint64_t *cursor) {
    if (!cursor || cursor[CURSOR_MARK] != CURSOR_MAGIC)
        return UNW_EUNSPEC;
    uint64_t bp = cursor[CURSOR_BP];
    if (!bp || (bp & 7) || bp < cursor[CURSOR_SP] || bp - cursor[CURSOR_SP] > (64u << 20))
        return 0;
    const uint64_t *frame = (const uint64_t *)(uintptr_t)bp;
    uint64_t caller_bp = frame[0], return_address = frame[1];
    if (!return_address)
        return 0;
    restore_saved_registers(cursor, bp);
    cursor[CURSOR_IP] = return_address;
    cursor[CURSOR_SP] = bp + 16;
    cursor[CURSOR_BP] = caller_bp;
    return 1;
}

// Keep x86_64 register numbering in the cursor. Generic IP and SP
// names refer to the same slots as RIP and RSP. The public register
// numbers follow DWARF, while the context uses Darwin thread state order.
static int register_index(int reg) {
    if (reg == UNW_REG_IP)
        return CURSOR_IP;
    if (reg == UNW_REG_SP)
        return CURSOR_SP;
    static const int slots[] = { 0, 3, 2, 1, 5, 4 };
    return reg >= 0 && reg < 6 ? slots[reg] : reg;
}

int darwin_unw_get_reg(const uint64_t *cursor, int reg, uint64_t *value) DARWIN_SYMBOL(unw_get_reg);
int darwin_unw_get_reg(const uint64_t *cursor, int reg, uint64_t *value) {
    if (!cursor || !value || cursor[CURSOR_MARK] != CURSOR_MAGIC)
        return UNW_EUNSPEC;
    int index = register_index(reg);
    if (index < 0 || index >= CURSOR_MARK)
        return UNW_EBADREG;
    *value = cursor[index];
    return UNW_ESUCCESS;
}

int darwin_unw_set_reg(uint64_t *cursor, int reg, uint64_t value) DARWIN_SYMBOL(unw_set_reg);
int darwin_unw_set_reg(uint64_t *cursor, int reg, uint64_t value) {
    if (!cursor || cursor[CURSOR_MARK] != CURSOR_MAGIC)
        return UNW_EUNSPEC;
    int index = register_index(reg);
    if (index < 0 || index >= CURSOR_MARK)
        return UNW_EBADREG;
    cursor[index] = value;
    return UNW_ESUCCESS;
}

// This walker visits ordinary frame records only.
int darwin_unw_is_signal_frame(const uint64_t *cursor) DARWIN_SYMBOL(unw_is_signal_frame);
int darwin_unw_is_signal_frame(const uint64_t *cursor) {
    return cursor && cursor[CURSOR_MARK] == CURSOR_MAGIC ? 0 : UNW_EUNSPEC;
}

#endif
