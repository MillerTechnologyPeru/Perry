// Variadic AppKit functions and methods: the alert panels, whose message is
// a format after five fixed arguments (the title, the format and three
// button titles), and NSGradient's colors and locations after three (the
// gradient, the selector and the first color). Each entry point passes a
// Darwin va_list of the rest after its fixed arguments and goes to Swift,
// as CPerryFoundation's variadic.S does for Foundation.

#if defined(__x86_64__) && defined(__ELF__)

// The arguments are in registers, then on the stack: the entry point saves
// the registers and passes a pointer to a va_list over them in the register
// of the argument after the fixed ones.
.macro VARIADIC name, target, nfixed
    .globl \name
    .type \name, @function
    .p2align 4
\name:
    // Described to the unwinder, which an exception the Swift function
    // raises passes through on its way to the caller's @catch.
    .cfi_startproc
    pushq %rbp
    .cfi_def_cfa_offset 16
    .cfi_offset %rbp, -16
    movq %rsp, %rbp
    .cfi_def_cfa_register %rbp
    subq $208, %rsp
    movq %rdi, 0(%rsp)
    movq %rsi, 8(%rsp)
    movq %rdx, 16(%rsp)
    movq %rcx, 24(%rsp)
    movq %r8, 32(%rsp)
    movq %r9, 40(%rsp)
    movups %xmm0, 48(%rsp)
    movups %xmm1, 64(%rsp)
    movups %xmm2, 80(%rsp)
    movups %xmm3, 96(%rsp)
    movups %xmm4, 112(%rsp)
    movups %xmm5, 128(%rsp)
    movups %xmm6, 144(%rsp)
    movups %xmm7, 160(%rsp)
    movl $(\nfixed * 8), 176(%rsp)      // gp_offset: past the fixed arguments
    movl $48, 180(%rsp)                 // fp_offset
    leaq 16(%rbp), %rax
    movq %rax, 184(%rsp)                // overflow_arg_area
    movq %rsp, 192(%rsp)                // reg_save_area
    .if \nfixed == 3
    leaq 176(%rsp), %rcx
    .elseif \nfixed == 5
    leaq 176(%rsp), %r9
    .else
    .error "unexpected number of fixed arguments"
    .endif
    call \target@PLT
    leave
    .cfi_def_cfa %rsp, 8
    ret
    .cfi_endproc
    .size \name, . - \name
.endm

#elif defined(__aarch64__) && defined(__ELF__)

// Apple's arm64 ABI passes every variadic argument in a stack slot from the
// caller's sp, which is a Darwin va_list.
.macro VARIADIC name, target, nfixed
    .globl \name
    .type \name, %function
    .p2align 2
\name:
    mov x\nfixed, sp
    b \target
    .size \name, . - \name
.endm

#elif defined(__i386__) && defined(__ELF__)

// The arguments are on the stack in words, and a Darwin va_list is a pointer
// to the first variadic one: the entry point calls Swift with the fixed
// arguments again and that pointer after them.
    .hidden perry_i386_appkit_pc_ebx
    .type perry_i386_appkit_pc_ebx, @function
perry_i386_appkit_pc_ebx:
    movl (%esp), %ebx
    ret

.macro VARIADIC name, target, nfixed
    .globl \name
    .type \name, @function
    .p2align 4
\name:
    pushl %ebp
    movl %esp, %ebp
    pushl %ebx
    subl $52, %esp
    andl $-16, %esp
    .set index, 0
    .rept \nfixed
    movl (8 + 4 * index)(%ebp), %eax
    movl %eax, (4 * index)(%esp)
    .set index, index + 1
    .endr
    leal (8 + 4 * \nfixed)(%ebp), %eax
    movl %eax, (4 * \nfixed)(%esp)
    call perry_i386_appkit_pc_ebx
    addl $_GLOBAL_OFFSET_TABLE_, %ebx
    call \target@PLT
    movl -4(%ebp), %ebx
    leave
    ret
    .size \name, . - \name
.endm

#elif defined(__powerpc__) && !defined(__powerpc64__) && defined(__ELF__)

// Darwin's ppc convention: the caller reserves a word for each of r3-r10 at
// 24(r1), before its stack arguments, so storing the registers there makes
// the arguments one run of words, and a Darwin va_list is a pointer to the
// first variadic one, passed after the fixed arguments in the next register. Swift is
// reached through a word in .data.rel.ro rather than the PLT, whose stubs in
// a shared object need r30, the caller's here, and returns to the caller.
.macro VARIADIC name, target, nfixed
    .pushsection .data.rel.ro, "aw"
    .p2align 2
.Lslot_\name:
    .long \target
    .popsection
    .globl \name
    .type \name, @function
    .p2align 2
\name:
    stw %r3, 24(%r1)
    stw %r4, 28(%r1)
    stw %r5, 32(%r1)
    stw %r6, 36(%r1)
    stw %r7, 40(%r1)
    stw %r8, 44(%r1)
    stw %r9, 48(%r1)
    stw %r10, 52(%r1)
    .if \nfixed == 3
    addi %r6, %r1, 24 + 4 * 3               // the first variadic word
    .elseif \nfixed == 5
    addi %r8, %r1, 24 + 4 * 5
    .else
    .error "unexpected number of fixed arguments"
    .endif
    mflr %r0
    bcl 20, 31, 1f
1:  mflr %r12
    mtlr %r0
    addis %r12, %r12, (.Lslot_\name - 1b)@ha
    lwz %r12, (.Lslot_\name - 1b)@l(%r12)
    mtctr %r12
    bctr
    .size \name, . - \name
.endm

#endif

#if (defined(__aarch64__) || defined(__x86_64__) || defined(__i386__) || \
     (defined(__powerpc__) && !defined(__powerpc64__))) && defined(__ELF__)

    .text

// NSInteger NSRunAlertPanel(NSString *title, NSString *format, NSString *defaultButton,
//                           NSString *alternateButton, NSString *otherButton, ...)
VARIADIC _NSRunAlertPanel, perry_appkit_run_alert_panel, 5
VARIADIC _NSRunInformationalAlertPanel, perry_appkit_run_informational_alert_panel, 5
VARIADIC _NSRunCriticalAlertPanel, perry_appkit_run_critical_alert_panel, 5

#if defined(__i386__)
// The alert sheets: ten fixed arguments, which only the i386 entry point,
// that copies its fixed arguments on, takes. x86_64's are alert_sheets.c's.
VARIADIC _NSBeginAlertSheet, perry_appkit_begin_alert_sheet, 10
VARIADIC _NSBeginInformationalAlertSheet, perry_appkit_begin_informational_alert_sheet, 10
VARIADIC _NSBeginCriticalAlertSheet, perry_appkit_begin_critical_alert_sheet, 10
#endif

// - (instancetype)initWithColorsAndLocations:(NSColor *)firstColor, ...
    .hidden perry_imp_gradient_init_with_colors_and_locations
VARIADIC perry_imp_gradient_init_with_colors_and_locations, perry_appkit_gradient_init_with_colors_and_locations, 3

#endif

.section .note.GNU-stack, "", %progbits
