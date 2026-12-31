// Intel macOS report fixture. Link with -Wl,-undefined,dynamic_lookup.
// Both report formats should flag only _missingScene for the App.Body.
// No Swift runtime is needed. The entry point must not execute in report mode.
#if defined(__x86_64__)
__asm__(
    ".section __DATA,__test_slots\n"
    ".p2align 3\n"
    "_test_scene: .quad _missingScene\n"
    "_test_other: .quad _unrelatedView\n"
    "_test_known: .quad _getpid\n"
    ".section __TEXT,__swift5_typeref\n"
    "_test_app: .asciz \"$s7SwiftUI3AppP\"\n"
    "_test_view: .asciz \"$s7SwiftUI4ViewP\"\n"
    "_test_body: .asciz \"Body\"\n"
    "_test_content: .asciz \"Content\"\n"
    "_test_type: .byte 1\n"
    ".long 0\n" // Embedded zero bytes do not end the mangled string.
    ".byte 2\n"
    ".long _test_known - .\n"
    ".byte 2\n"
    ".long _test_scene - .\n"
    ".byte 0\n"
    "_test_unused: .byte 2\n"
    ".long _test_other - .\n"
    ".byte 0\n"
    ".section __TEXT,__swift5_assocty\n"
    ".p2align 2\n"
    "_test_descriptors:\n"
    ".long 0, _test_view - ., 1, 8\n"
    ".long _test_body - ., _test_unused - .\n"
    ".long 0, _test_app - ., 2, 12\n" // Extra word in each record.
    ".long _test_content - ., _test_unused - ., 0\n"
    ".long _test_body - ., _test_type - ., 0\n"
    ".long 0, _test_app - ., 1, 0\n" // Invalid stride: stop without looping.
    ".text\n");
#endif

int main(void) { return 1; }
