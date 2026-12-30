// Darwin puts the context first in the callback. A nested sort must
// leave the outer sort's comparison function and context intact.
#include <stdlib.h>

struct order {
    int direction;
    int calls;
};

static int compare(void *context, const void *a, const void *b) {
    struct order *order = context;
    order->calls++;
    int x = *(const int *)a, y = *(const int *)b;
    return order->direction * ((x > y) - (x < y));
}

static int nested(void *context, const void *a, const void *b) {
    struct order ascending = { 1, 0 };
    int pair[] = { 7, 2 };
    qsort_r(pair, 2, sizeof(int), &ascending, compare);
    if (!ascending.calls || pair[0] != 2 || pair[1] != 7) abort();
    return compare(context, a, b);
}

int main(void) {
    struct order descending = { -1, 0 };
    int numbers[] = { 2, 1, 4, 3, 3 };
    qsort_r(numbers, 0, sizeof(int), &descending, nested);
    if (descending.calls) return 1;
    qsort_r(numbers, 5, sizeof(int), &descending, nested);
    if (descending.calls < 2) return 2;
    const int expected[] = { 4, 3, 3, 2, 1 };
    for (int i = 0; i < 5; i++)
        if (numbers[i] != expected[i]) return 3;
    return 0;
}
