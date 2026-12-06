// NSInvocation's call, for x86_64 and arm64 ELF.

#if defined(__x86_64__) && defined(__ELF__)

    .text

// void perry_foundation_invoke(const void *imp, const uint64_t gp[6],
//                              const uint64_t fp[8], const uint64_t *stack,
//                              size_t words, uint64_t out[4])
// Calls imp with those integer registers, vector registers and stack words,
// and keeps rax, rdx, xmm0 and xmm1 in `out`.
    .globl perry_foundation_invoke
    .hidden perry_foundation_invoke
    .type perry_foundation_invoke, @function
    .p2align 4
perry_foundation_invoke:
    .cfi_startproc
    pushq %rbp
    .cfi_def_cfa_offset 16
    .cfi_offset %rbp, -16
    movq %rsp, %rbp
    .cfi_def_cfa_register %rbp
    pushq %r12
    .cfi_offset %r12, -24
    subq $8, %rsp
    movq %r9, %r12
    movq %rdi, %r11
    movq %rsi, %r10
    leaq 1(%r8), %rax               // an even number of words, for alignment
    andq $-2, %rax
    shlq $3, %rax
    subq %rax, %rsp
    movq %rcx, %rsi
    movq %rsp, %rdi
    movq %r8, %rcx
    rep movsq
    movsd 0(%rdx), %xmm0
    movsd 8(%rdx), %xmm1
    movsd 16(%rdx), %xmm2
    movsd 24(%rdx), %xmm3
    movsd 32(%rdx), %xmm4
    movsd 40(%rdx), %xmm5
    movsd 48(%rdx), %xmm6
    movsd 56(%rdx), %xmm7
    movq 0(%r10), %rdi
    movq 8(%r10), %rsi
    movq 16(%r10), %rdx
    movq 24(%r10), %rcx
    movq 32(%r10), %r8
    movq 40(%r10), %r9
    movl $8, %eax
    call *%r11
    movq %rax, 0(%r12)
    movq %rdx, 8(%r12)
    movsd %xmm0, 16(%r12)
    movsd %xmm1, 24(%r12)
    movq -8(%rbp), %r12
    .cfi_restore %r12
    leave
    .cfi_def_cfa %rsp, 8
    .cfi_restore %rbp
    ret
    .cfi_endproc
    .size perry_foundation_invoke, . - perry_foundation_invoke

// The forward handlers the runtime jumps to with a message no method took,
// its arguments as sent: rdi-r9 and xmm0-xmm7 are kept and given, with the
// caller's stack arguments, to perry_foundation_forward_invocation, which
// sends -forwardInvocation:; what it leaves in its four words comes back in
// rax, rdx, xmm0 and xmm1. The _stret one is for a message whose result
// goes through memory, rdi naming it; it returns it in rax.
//
// Frame: 48 bytes of integer registers at 0, 64 of vector registers at 48,
// four words out at 112; 144 in all, which with the return address and rbp
// keeps the stack 16-byte aligned for the call.
.macro FORWARD name, stret
    .globl \name
    .hidden \name
    .type \name, @function
    .p2align 4
\name:
    .cfi_startproc
    pushq %rbp
    .cfi_def_cfa_offset 16
    .cfi_offset %rbp, -16
    movq %rsp, %rbp
    .cfi_def_cfa_register %rbp
    subq $144, %rsp
    movq %rdi, 0(%rsp)
    movq %rsi, 8(%rsp)
    movq %rdx, 16(%rsp)
    movq %rcx, 24(%rsp)
    movq %r8, 32(%rsp)
    movq %r9, 40(%rsp)
    movsd %xmm0, 48(%rsp)
    movsd %xmm1, 56(%rsp)
    movsd %xmm2, 64(%rsp)
    movsd %xmm3, 72(%rsp)
    movsd %xmm4, 80(%rsp)
    movsd %xmm5, 88(%rsp)
    movsd %xmm6, 96(%rsp)
    movsd %xmm7, 104(%rsp)
    movq %rsp, %rdi                 // the integer registers
    leaq 48(%rsp), %rsi             // the vector registers
    leaq 16(%rbp), %rdx             // the caller's stack arguments
    leaq 112(%rsp), %rcx            // the four words out
    movl $\stret, %r8d
    call perry_foundation_forward_invocation@PLT
    movq 112(%rsp), %rax
    movq 120(%rsp), %rdx
    movsd 128(%rsp), %xmm0
    movsd 136(%rsp), %xmm1
    leave
    .cfi_def_cfa %rsp, 8
    ret
    .cfi_endproc
    .size \name, . - \name
.endm

FORWARD perry_foundation_forward, 0
FORWARD perry_foundation_forward_stret, 1

#endif

#if defined(__aarch64__) && defined(__ELF__)

    .text

// void perry_foundation_invoke(const void *imp, const uint64_t gp[9],
//                              const uint64_t fp[8], const uint64_t *stack,
//                              size_t words, uint64_t out[6])
// Calls imp with x0-x7 and x8 (gp), d0-d7 (fp) and those stack words, and
// keeps x0, x1 and d0-d3 in `out`.
    .globl perry_foundation_invoke
    .hidden perry_foundation_invoke
    .type perry_foundation_invoke, @function
    .p2align 2
perry_foundation_invoke:
    .cfi_startproc
    stp x29, x30, [sp, #-32]!
    .cfi_def_cfa_offset 32
    .cfi_offset 29, -32
    .cfi_offset 30, -24
    str x19, [sp, #16]
    .cfi_offset 19, -16
    mov x29, sp
    .cfi_def_cfa_register 29
    mov x19, x5
    mov x16, x0
    mov x17, x1
    add x9, x4, #1                  // an even number of words, for alignment
    and x9, x9, #-2
    lsl x9, x9, #3
    sub sp, sp, x9
    mov x10, #0
1:  cmp x10, x4
    b.hs 2f
    ldr x11, [x3, x10, lsl #3]
    str x11, [sp, x10, lsl #3]
    add x10, x10, #1
    b 1b
2:  ldp d0, d1, [x2]
    ldp d2, d3, [x2, #16]
    ldp d4, d5, [x2, #32]
    ldp d6, d7, [x2, #48]
    ldp x0, x1, [x17]
    ldp x2, x3, [x17, #16]
    ldp x4, x5, [x17, #32]
    ldp x6, x7, [x17, #48]
    ldr x8, [x17, #64]
    blr x16
    stp x0, x1, [x19]
    stp d0, d1, [x19, #16]
    stp d2, d3, [x19, #32]
    mov sp, x29
    ldr x19, [sp, #16]
    ldp x29, x30, [sp], #32
    .cfi_def_cfa_offset 0
    .cfi_restore 19
    .cfi_restore 29
    .cfi_restore 30
    ret
    .cfi_endproc
    .size perry_foundation_invoke, . - perry_foundation_invoke

// The forward handler the runtime jumps to with a message no method took,
// its arguments as sent. Keeps x0-x8 and d0-d7, gives them and the caller's
// stack to perry_foundation_forward_invocation, which sends
// -forwardInvocation:, and returns what that left in the last six words:
// x0, x1 and d0-d3.
    .globl perry_foundation_forward
    .hidden perry_foundation_forward
    .type perry_foundation_forward, @function
    .p2align 2
perry_foundation_forward:
    .cfi_startproc
    stp x29, x30, [sp, #-208]!
    .cfi_def_cfa_offset 208
    .cfi_offset 29, -208
    .cfi_offset 30, -200
    mov x29, sp
    .cfi_def_cfa_register 29
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    stp x4, x5, [sp, #48]
    stp x6, x7, [sp, #64]
    str x8, [sp, #80]
    stp d0, d1, [sp, #96]
    stp d2, d3, [sp, #112]
    stp d4, d5, [sp, #128]
    stp d6, d7, [sp, #144]
    add x0, sp, #16
    add x1, sp, #96
    add x2, sp, #208
    add x3, sp, #160
    bl perry_foundation_forward_invocation
    ldp x0, x1, [sp, #160]
    ldp d0, d1, [sp, #176]
    ldp d2, d3, [sp, #192]
    ldp x29, x30, [sp], #208
    .cfi_def_cfa 31, 0
    .cfi_restore 29
    .cfi_restore 30
    ret
    .cfi_endproc
    .size perry_foundation_forward, . - perry_foundation_forward

#endif

.section .note.GNU-stack, "", %progbits


#if defined(__i386__) && defined(__ELF__)
    .text
    .hidden perry_foundation_forward_i386_invocation

// The original arguments start at 8(%ebp). Swift writes eax:edx and an
// optional x87 result to the last 16 bytes of the aligned local frame.
.macro FORWARD_I386 name, stret
    .globl \name
    .hidden \name
    .type \name, @function
\name:
    .cfi_startproc
    pushl %ebp
    .cfi_def_cfa_offset 8
    .cfi_offset %ebp, -8
    movl %esp, %ebp
    .cfi_def_cfa_register %ebp
    andl $-16, %esp
    subl $32, %esp
    leal 8(%ebp), %eax
    movl %eax, 0(%esp)
    leal 16(%esp), %eax
    movl %eax, 4(%esp)
    movl $\stret, 8(%esp)
    call perry_foundation_forward_i386_invocation
    testl %eax, %eax
    jz 1f
    fldl 24(%esp)
1:
    movl 16(%esp), %eax
    movl 20(%esp), %edx
    leave
    .cfi_def_cfa %esp, 4
    .cfi_restore %ebp
.if \stret
    ret $4
.else
    ret
.endif
    .cfi_endproc
    .size \name, . - \name
.endm

FORWARD_I386 perry_foundation_forward, 0
FORWARD_I386 perry_foundation_forward_stret, 1
#endif
