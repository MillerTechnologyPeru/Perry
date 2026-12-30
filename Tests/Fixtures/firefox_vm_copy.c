// x86_64 macOS, link with libSystem. Exercise a Firefox-sized copy,
// overlapping ranges and kernel validation of both ends.
typedef unsigned long word;
extern int vm_copy(unsigned, word, word, word);
extern int vm_read_overwrite(unsigned, word, word, word, word *);
extern unsigned mach_task_self_;

static unsigned char source[1024 * 1024], target[sizeof(source)];
static const unsigned char readonly[4096] = { 1 };

int main(void) {
    unsigned task = mach_task_self_;
    word src = (word)source, dst = (word)target, count = 0;
    for (word i = 0; i < sizeof(source); i++) source[i] = (i + (i >> 12)) % 251;
    if (vm_copy(task, src, sizeof(source), dst)) return 1;
    for (word i = 0; i < sizeof(source); i++) if (target[i] != source[i]) return 2;
    if (vm_copy(task, dst, 8193, dst + 17)) return 3;
    for (word i = 0; i < 8193; i++) if (target[i + 17] != source[i]) return 4;
    if (vm_copy(task, 0, 1, dst) != 1 || vm_copy(task, src, 1, (word)readonly) != 1) return 5;
    if (vm_copy(task, 0, 0, 0) || vm_copy(task, ~0UL, 2, dst) != 1) return 6;
    if (vm_read_overwrite(task, 0, 8, dst, &count) != 1 || count) return 7;
    if (vm_read_overwrite(task, src + 3, 10001, dst, &count) || count != 10001) return 8;
    for (word i = 0; i < count; i++) if (target[i] != source[i + 3]) return 9;
    return 0;
}
