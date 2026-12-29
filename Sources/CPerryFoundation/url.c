// Swift's URL is resilient. Let the program's Foundation overlay convert
// it to and from NSURL without assuming the value's size or layout.
#if defined(__x86_64__) && defined(__clang__)
#include <stdint.h>

typedef void *__attribute__((swiftcall)) (*to_url)(const void *value __attribute__((swift_context)));
typedef void __attribute__((swiftcall)) (*from_url)(void *result __attribute__((swift_indirect_result)), void *url);

static void *bridge_url(to_url bridge, const void *value) {
    return bridge(value);
}

static void initialize_url(from_url initialize, void *result, void *url) {
    initialize(result, url);
}

extern void perry_foundation_resolve_alias(void *result, const void *value, uintptr_t options,
                                           void *(*bridge)(to_url, const void *),
                                           void (*initialize)(from_url, void *, void *));

void __attribute__((swiftcall)) resolve_alias(void *result __attribute__((swift_indirect_result)), const void *value,
                                             uintptr_t options, void *type __attribute__((swift_context)),
                                             void **error __attribute__((swift_error_result)))
    __asm__("_$s10Foundation3URLV20resolvingAliasFileAt7optionsA2Ch_So30NSURLBookmarkResolutionOptionsVtKcfC");

void __attribute__((swiftcall)) resolve_alias(void *result __attribute__((swift_indirect_result)), const void *value,
                                             uintptr_t options, void *type __attribute__((swift_context)),
                                             void **error __attribute__((swift_error_result))) {
    (void)type;
    *error = 0;
    perry_foundation_resolve_alias(result, value, options, bridge_url, initialize_url);
}
#endif
