// Intel Swift ABI. Exercise the getter and read the opaque result with
// the guest's own accessors. All inputs fit in Swift's small strings.
extern int puts(const char *);
typedef struct { unsigned long first, second; } SwiftString;
#define SWIFT __attribute__((swiftcall))
#define CONTEXT __attribute__((swift_context))

extern void SWIFT standard(void * __attribute__((swift_indirect_result)))
    __asm__("_$s10Foundation14SortComparatorPAASSAAE0C0VRszrlE17localizedStandardAEvgZ");
extern SwiftString SWIFT string(id)
    __asm__("_$sSS10FoundationE36_unconditionallyBridgeFromObjectiveCySSSo8NSStringCSgFZ");
extern long SWIFT compare(SwiftString, SwiftString, void * CONTEXT)
    __asm__("_$sSS10FoundationE10ComparatorV7compareySo18NSComparisonResultVSS_SStF");
extern unsigned char SWIFT order(void * CONTEXT)
    __asm__("_$sSS10FoundationE10ComparatorV5orderAA9SortOrderOvg");
extern unsigned long SWIFT options(void * CONTEXT)
    __asm__("_$sSS10FoundationE10ComparatorV7optionsSo22NSStringCompareOptionsVvg");

int main(void) {
    unsigned long comparator[64];
    standard(comparator);
    if (order(comparator) != 0 || options(comparator) != (1 | 64 | 256 | 512)) return 1;
    puts("PASS forward order and comparison options");
    SwiftString two = string(@"file2"), ten = string(@"file10");
    if (compare(two, ten, comparator) >= 0) return 2;
    puts("PASS file2 before file10");
    if (compare(ten, two, comparator) <= 0) return 3;
    if (compare(two, two, comparator) != 0) return 4;
    if (compare(string(@"apple"), string(@"Banana"), comparator) >= 0) return 5;
    puts("PASS descending pair, equality and mixed case");
    return 0;
}
