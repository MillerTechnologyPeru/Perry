// Flat functions a game links against, for which the app's own
// libsteam_api.dylib can't be opened yet when the imports are bound.
//
// Each stub names its slot in perry_steam_flat_targets. Until the slot has
// the function's address, the stub keeps the arguments, asks
// perry_steam_flat_resolve for it, and goes on to it with the registers and
// the stack as the caller left them.

#if (defined(__aarch64__) || defined(__x86_64__)) && defined(__ELF__)

    .weak perry_steam_flat_resolve      // the provider's

    .bss
    .p2align 3
    .globl perry_steam_flat_targets
    .hidden perry_steam_flat_targets
    .type perry_steam_flat_targets, %object
perry_steam_flat_targets:
    .zero 8 * 1024
    .size perry_steam_flat_targets, . - perry_steam_flat_targets

#endif

#if defined(__aarch64__) && defined(__ELF__)

    .text

    .p2align 2
    .type perry_steam_flat_entry, %function
perry_steam_flat_entry:
    adrp x17, perry_steam_flat_targets
    add x17, x17, :lo12:perry_steam_flat_targets
    ldr x17, [x17, x16, lsl #3]
    cbz x17, 1f
    br x17
1:  sub sp, sp, #208
    stp x0, x1, [sp, #0]
    stp x2, x3, [sp, #16]
    stp x4, x5, [sp, #32]
    stp x6, x7, [sp, #48]
    stp x8, x30, [sp, #64]
    stp q0, q1, [sp, #80]
    stp q2, q3, [sp, #112]
    stp q4, q5, [sp, #144]
    stp q6, q7, [sp, #176]
    mov x0, x16
    bl perry_steam_flat_resolve
    mov x17, x0
    ldp x0, x1, [sp, #0]
    ldp x2, x3, [sp, #16]
    ldp x4, x5, [sp, #32]
    ldp x6, x7, [sp, #48]
    ldp x8, x30, [sp, #64]
    ldp q0, q1, [sp, #80]
    ldp q2, q3, [sp, #112]
    ldp q4, q5, [sp, #144]
    ldp q6, q7, [sp, #176]
    add sp, sp, #208
    br x17
    .size perry_steam_flat_entry, . - perry_steam_flat_entry

// 1024 stubs of 16 bytes: slot i is perry_steam_flat_stubs + 16 * i.
    .p2align 4
    .globl perry_steam_flat_stubs
    .hidden perry_steam_flat_stubs
    .type perry_steam_flat_stubs, %function
perry_steam_flat_stubs:
    .set slot, 0
    .rept 1024
    .p2align 4
    mov x16, #slot
    b perry_steam_flat_entry
    .set slot, slot + 1
    .endr
    .size perry_steam_flat_stubs, . - perry_steam_flat_stubs

#elif defined(__x86_64__) && defined(__ELF__)

    .text

    .p2align 4
    .type perry_steam_flat_entry, @function
perry_steam_flat_entry:
    leaq perry_steam_flat_targets(%rip), %r11
    movq (%r11, %r10, 8), %r11
    testq %r11, %r11
    jz 1f
    jmp *%r11
1:  pushq %rdi
    pushq %rsi
    pushq %rdx
    pushq %rcx
    pushq %r8
    pushq %r9
    subq $136, %rsp             // the stack aligned to 16 bytes again
    movups %xmm0, 0(%rsp)
    movups %xmm1, 16(%rsp)
    movups %xmm2, 32(%rsp)
    movups %xmm3, 48(%rsp)
    movups %xmm4, 64(%rsp)
    movups %xmm5, 80(%rsp)
    movups %xmm6, 96(%rsp)
    movups %xmm7, 112(%rsp)
    movq %r10, %rdi
    call perry_steam_flat_resolve
    movq %rax, %r11
    movups 0(%rsp), %xmm0
    movups 16(%rsp), %xmm1
    movups 32(%rsp), %xmm2
    movups 48(%rsp), %xmm3
    movups 64(%rsp), %xmm4
    movups 80(%rsp), %xmm5
    movups 96(%rsp), %xmm6
    movups 112(%rsp), %xmm7
    addq $136, %rsp
    popq %r9
    popq %r8
    popq %rcx
    popq %rdx
    popq %rsi
    popq %rdi
    jmp *%r11
    .size perry_steam_flat_entry, . - perry_steam_flat_entry

    .p2align 4
    .globl perry_steam_flat_stubs
    .hidden perry_steam_flat_stubs
    .type perry_steam_flat_stubs, @function
perry_steam_flat_stubs:
    .set slot, 0
    .rept 1024
    .p2align 4
    movl $slot, %r10d
    jmp perry_steam_flat_entry
    .set slot, slot + 1
    .endr
    .size perry_steam_flat_stubs, . - perry_steam_flat_stubs

#endif

    .section .note.GNU-stack, "", %progbits
