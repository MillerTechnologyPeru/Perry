// perry_ppc_call_imp: calls a method's IMP with self and _cmd from Swift
// on 32-bit PowerPC ELF, whether the IMP is Darwin code or Linux code, as
// the runtime calls +load.
//
// Darwin code built -mdynamic-no-pic finds its data from r12, which a call
// through ctr leaves holding the callee's address, and may use r2, Linux's
// thread pointer, as a scratch register. So ctr and r12 both get the IMP,
// and r2 is kept in the frame. The frame has room for both ABIs' callees:
// Linux's saves lr at 4(r1), Darwin's at 8(r1), and Darwin's may store its
// arguments in the parameter area at 24(r1).

#if defined(__powerpc__) && !defined(__powerpc64__) && defined(__ELF__)

    .text

FRAME = 80
SAVED_R2 = 64

// void *perry_ppc_call_imp(const void *imp, void *self, const void *selector)
    .globl perry_ppc_call_imp
    .hidden perry_ppc_call_imp
    .type perry_ppc_call_imp, @function
    .p2align 4
perry_ppc_call_imp:
    mflr %r0
    stw %r0, 4(%r1)
    stwu %r1, -FRAME(%r1)
    stw %r2, SAVED_R2(%r1)
    mtctr %r3
    mr %r12, %r3
    mr %r3, %r4
    mr %r4, %r5
    bctrl
    lwz %r2, SAVED_R2(%r1)
    addi %r1, %r1, FRAME
    lwz %r0, 4(%r1)
    mtlr %r0
    blr
    .size perry_ppc_call_imp, . - perry_ppc_call_imp

#endif

    .section .note.GNU-stack, "", %progbits
