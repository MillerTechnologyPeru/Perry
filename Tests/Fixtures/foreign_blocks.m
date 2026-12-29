// Foreign runtimes can supply only one of the two block helpers. PureGo
// uses a dispose callback to release its Go closure and has no copy helper.
#include "darwin.h"

extern void *_Block_copy(const void *);
extern void _Block_release(const void *);
extern void **protocol_copyPropertyList2(Protocol *, unsigned *, _Bool, _Bool);
extern void **protocol_copyPropertyList(Protocol *, unsigned *);
extern const char *property_getName(void *);

@protocol Surface
@property(readonly) int width;
@property(class, readonly) int count;
@end

struct descriptor {
    size_t reserved, size;
    void (*copy)(void *, const void *);
    void (*dispose)(const void *);
};

struct block {
    void *isa;
    int flags, reserved;
    void (*invoke)(void);
    struct descriptor *descriptor;
};

static int copies, disposals;
static void copied(void *dst, const void *src) { copies++; }
static void disposed(const void *src) { disposals++; }

static int matches(void **list, unsigned count, const char *name) {
    int ok = count == 1 && list && !list[1] && !strcmp(property_getName(list[0]), name);
    free(list);
    return ok;
}

int main(void) {
    unsigned count = 99;
    Protocol *proto = @protocol(Surface);
    void **list = protocol_copyPropertyList2(proto, &count, 1, 1);
    if (!matches(list, count, "width")) return 1;
    list = protocol_copyPropertyList2(proto, &count, 1, 0);
    if (!matches(list, count, "count")) return 2;
    if (protocol_copyPropertyList2(proto, &count, 0, 1) || count) return 3;
    list = protocol_copyPropertyList(proto, &count);
    if (!matches(list, count, "width")) return 4;
    if (protocol_copyPropertyList2((Protocol *)0, &count, 1, 1) || count) return 5;

    struct descriptor desc = {0, sizeof(struct block), NULL, disposed};
    struct block value = {NULL, 1 << 25, 0, NULL, &desc};
    _Block_release(_Block_copy(&value));
    if (copies || disposals != 1) return 6;
    desc.copy = copied;
    desc.dispose = NULL;
    _Block_release(_Block_copy(&value));
    if (copies != 1 || disposals != 1) return 7;
    puts("protocol properties and block helpers passed");
    return 0;
}
