// The Intel Swift overlay supplies String.Comparator but lacks the
// SortComparator.localizedStandard factory. Construct the resilient
// result with the guest initializer, so the guest owns its layout.
#if defined(__x86_64__) && defined(__clang__)
#include <stdint.h>

typedef void __attribute__((swiftcall)) (*initialize_comparator)(
    void *result __attribute__((swift_indirect_result)), uintptr_t options, uint8_t order);

extern initialize_comparator perry_string_comparator_initializer(void);

void __attribute__((swiftcall)) localized_standard_comparator(void *result __attribute__((swift_indirect_result)))
    __asm__("_$s10Foundation14SortComparatorPAASSAAE0C0VRszrlE17localizedStandardAEvgZ");

void __attribute__((swiftcall)) localized_standard_comparator(void *result __attribute__((swift_indirect_result))) {
    // The guest's options initializer uses the default locale behavior.
    enum { case_insensitive = 1, numeric = 64, width_insensitive = 256, forced_ordering = 512 };
    perry_string_comparator_initializer()(result, case_insensitive | numeric | width_insensitive | forced_ordering, 0);
}
#endif
