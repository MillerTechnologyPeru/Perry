// x86_64 macOS, link with libSystem. CoreCLR grows a shared view over a
// page that was already remapped and an adjacent private page.
typedef unsigned long word;
extern unsigned mach_task_self_;
extern int mach_vm_allocate(unsigned, word *, word, int);
extern int mach_vm_remap(unsigned, word *, word, word, int, unsigned, word, int, int *, int *, unsigned);
extern int mprotect(void *, word, int);

int main(void) {
    const word page = 4096;
    unsigned task = mach_task_self_;
    word base = 0, first = 0, both = 0, invalid = 0;
    int current, maximum;
    if (mach_vm_allocate(task, &base, 3 * page, 1)) return 1;
    volatile unsigned char *original = (void *)base;
    original[0] = 11;
    original[page] = 22;
    if (mprotect((void *)base, 2 * page, 1)) return 2;
    if (mach_vm_remap(task, &first, page, 0, 1, task, base, 0, &current, &maximum, 0)) return 3;
    if (mach_vm_remap(task, &both, 2 * page, 0, 1, task, base, 0, &current, &maximum, 0)) return 4;
    if (current != 1 || maximum != 1) return 5;
    if (mprotect((void *)both, 2 * page, 3)) return 6;
    volatile unsigned char *alias = (void *)both;
    if (alias[0] != 11 || alias[page] != 22) return 7;
    alias[0] = 33;
    alias[page] = 44;
    if (original[0] != 33 || original[page] != 44 || *(volatile unsigned char *)first != 33) return 8;
    // The third page is still writable. Do not merge differing protections.
    if (mach_vm_remap(task, &invalid, 3 * page, 0, 1, task, base, 0, &current, &maximum, 0) != 1) return 9;
    return 0;
}
