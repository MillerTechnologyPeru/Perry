// Intel macOS. A managed caller can keep live pointers in nonvolatile registers.
typedef unsigned long word;
extern int unw_getcontext(word *);
extern int unw_init_local(word *, word *);
extern int unw_get_reg(word *, int, word *);
extern int unw_step(word *);

__attribute__((noinline)) static int walk(void) {
    word context[64], cursor[128], value;
    __asm__ volatile("xor %%ebx, %%ebx\n"
                     "xor %%r12d, %%r12d\n"
                     "xor %%r15d, %%r15d" ::: "rbx", "r12", "r15");
    if (unw_getcontext(context) || unw_init_local(cursor, context)) return 1;
    if (unw_get_reg(cursor, 3, &value) || value) return 2;
    if (unw_step(cursor) != 1) return 3;
    if (unw_get_reg(cursor, 3, &value) || value != 31) return 4;
    if (unw_get_reg(cursor, 12, &value) || value != 121) return 5;
    if (unw_get_reg(cursor, 15, &value) || value != 151) return 6;
    return 0;
}

int main(void) {
    __asm__ volatile("mov $31, %%ebx\n"
                     "mov $121, %%r12d\n"
                     "mov $151, %%r15d" ::: "rbx", "r12", "r15");
    return walk();
}
