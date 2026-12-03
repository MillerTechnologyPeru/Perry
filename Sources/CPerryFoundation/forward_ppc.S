// The forward handlers for 32-bit PowerPC ELF, Darwin's calling convention:
// objc_setForwardHandler's, which _objc_msgForward jumps to with the message
// as it was sent. They keep r3-r10 and f1-f13 and point at the caller's
// parameter area, at 24 in its frame, which has a word for each argument;
// perry_foundation_forward_invocation (Forwarding.swift) makes the
// NSInvocation for -forwardInvocation: from them and leaves r3, r4 and f1
// to return. The _stret one is for a message whose result goes through
// memory, whose address is in r3, before the receiver and selector.
//
// Calls into Foundation go through words in .data.rel.ro rather than the
// PLT, whose stubs in a shared object need r30, the caller's here.

#if defined(__powerpc__) && !defined(__powerpc64__) && defined(__ELF__)

    .text

// The frame: the back chain and the callee's lr word, r3-r10, f1-f13, then
// r3 and r4 to return and f1 to return.
FRAME = 176
GPRS = 8
FPRS = 40
OUT = 144
FLOATING_OUT = 152

.macro CALL_C slot
    bcl 20, 31, 1f
1:  mflr %r12
    addis %r12, %r12, (\slot - 1b)@ha
    lwz %r12, (\slot - 1b)@l(%r12)
    mtctr %r12
    bctrl
.endm

.macro FORWARD name, stret
    .globl \name
    .hidden \name
    .type \name, @function
    .p2align 4
\name:
    mflr %r0
    stw %r0, 8(%r1)                 // in the caller's frame, as Darwin keeps it
    stwu %r1, -FRAME(%r1)
    stw %r3, GPRS + 0(%r1)
    stw %r4, GPRS + 4(%r1)
    stw %r5, GPRS + 8(%r1)
    stw %r6, GPRS + 12(%r1)
    stw %r7, GPRS + 16(%r1)
    stw %r8, GPRS + 20(%r1)
    stw %r9, GPRS + 24(%r1)
    stw %r10, GPRS + 28(%r1)
    stfd %f1, FPRS + 0(%r1)
    stfd %f2, FPRS + 8(%r1)
    stfd %f3, FPRS + 16(%r1)
    stfd %f4, FPRS + 24(%r1)
    stfd %f5, FPRS + 32(%r1)
    stfd %f6, FPRS + 40(%r1)
    stfd %f7, FPRS + 48(%r1)
    stfd %f8, FPRS + 56(%r1)
    stfd %f9, FPRS + 64(%r1)
    stfd %f10, FPRS + 72(%r1)
    stfd %f11, FPRS + 80(%r1)
    stfd %f12, FPRS + 88(%r1)
    stfd %f13, FPRS + 96(%r1)
    addi %r3, %r1, GPRS
    addi %r4, %r1, FPRS
    addi %r5, %r1, FRAME + 24       // the caller's parameter area
    addi %r6, %r1, OUT
    addi %r7, %r1, FLOATING_OUT
    li %r8, \stret
    CALL_C .Lforward_invocation_slot
    lwz %r3, OUT(%r1)
    lwz %r4, OUT + 4(%r1)
    lfd %f1, FLOATING_OUT(%r1)
    addi %r1, %r1, FRAME
    lwz %r0, 8(%r1)
    mtlr %r0
    blr
    .size \name, . - \name
.endm

FORWARD perry_foundation_forward, 0
FORWARD perry_foundation_forward_stret, 1

    .section .data.rel.ro, "aw"
    .p2align 2
.Lforward_invocation_slot:
    .long perry_foundation_forward_invocation

#endif

    .section .note.GNU-stack, "", %progbits
