// x86_64 macOS, link with libSystem. Query a sparse shared mapping as
// Chromium does, without faulting in the untouched pages.
typedef unsigned long word;
extern unsigned mach_task_self_;
extern void *mmap(void *, word, int, int, int, long long);
extern int munmap(void *, word);
extern int mach_vm_region(unsigned, word *, word *, int, int *, unsigned *, unsigned *);
extern int vm_region_64(unsigned, word *, word *, int, int *, unsigned *, unsigned *);

int main(void) {
    enum { page = 4096, length = 16 * page, top = 12, basic = 9 };
    volatile char *data = mmap(0, length, 3, 0x1001, -1, 0); // MAP_ANON | MAP_SHARED
    if (data == (void *)-1) return 1;
    word address = (word)data + 37, size = 0;
    unsigned count = 4, object = 1;
    int info[10] = {0};
    info[5] = 123;
    if (mach_vm_region(mach_task_self_, &address, &size, top, info, &count, &object) != 4) return 2;
    if (address != (word)data + 37 || count != 4 || size || object != 1) return 3;
    count = 10;
    if (mach_vm_region(mach_task_self_, &address, &size, top, info, &count, &object)) return 4;
    if (address != (word)data || size != length || count != 5 || object || info[5] != 123) return 5;
    if (info[2] || info[3] || info[4] != 4) return 6; // SM_SHARED
    data[page] = 1;
    data[9 * page] = 2;
    if (vm_region_64(mach_task_self_, &address, &size, top, info, &count, 0)) return 7;
    if (info[2] + info[3] != 2 || count != 5) return 8;
    count = 10;
    if (mach_vm_region(mach_task_self_, &address, &size, basic, info, &count, 0)) return 9;
    if (count != 9 || info[0] != 3 || !info[3]) return 10;
    if (munmap((void *)data, length)) return 11;

    data = mmap(0, length, 3, 0x1002, -1, 0); // MAP_ANON | MAP_PRIVATE
    if (data == (void *)-1) return 12;
    data[page] = 1;
    address = (word)data + page;
    if (mach_vm_region(mach_task_self_, &address, &size, top, info, &count, 0)) return 13;
    if (info[4] != 2 || !info[2]) return 14; // SM_PRIVATE
    if (munmap((void *)data, length)) return 15;
    address = ~0UL;
    if (vm_region_64(mach_task_self_, &address, &size, top, info, &count, 0) != 1) return 16;
    return 0;
}
