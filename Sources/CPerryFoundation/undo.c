// Foundation's Swift overlay takes a class-bound target, a thick closure,
// the target type's metadata and the undo manager in Swift's self register.
#if defined(__x86_64__) && defined(__clang__)
typedef void __attribute__((swiftcall)) (*undo_handler)(void *target, void *context __attribute__((swift_context)));

static void invoke_undo(undo_handler handler, void *target, void *context) {
    handler(target, context);
}

extern void perry_foundation_register_undo(void *manager, void *target, undo_handler handler, void *context,
                                           void (*invoke)(undo_handler, void *, void *));

void __attribute__((swiftcall)) register_swift_undo(void *target, undo_handler handler, void *context, void *type,
                                                   void *manager __attribute__((swift_context)))
    __asm__("_$sSo13NSUndoManagerC10FoundationE12registerUndo10withTarget7handleryx_yxctRlzClF");

void __attribute__((swiftcall)) register_swift_undo(void *target, undo_handler handler, void *context, void *type,
                                                   void *manager __attribute__((swift_context))) {
    (void)type;
    perry_foundation_register_undo(manager, target, handler, context, invoke_undo);
}
#endif
