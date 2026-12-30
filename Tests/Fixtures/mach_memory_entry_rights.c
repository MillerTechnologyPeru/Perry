// Intel macOS. A shared region can outlive the port that created it.
typedef unsigned port_t;
typedef unsigned long long addr_t;
extern port_t mach_task_self_;
int mach_make_memory_entry_64(port_t, addr_t *, addr_t, int, port_t *, port_t);
int mach_vm_map(port_t, addr_t *, addr_t, addr_t, int, port_t, addr_t, int, int, int, int);
int mach_vm_deallocate(port_t, addr_t, addr_t);
int mach_port_extract_right(port_t, port_t, unsigned, port_t *, unsigned *);
int mach_port_mod_refs(port_t, port_t, int, int);
int mach_port_deallocate(port_t, port_t);
int mach_port_allocate(port_t, int, port_t *);
int mach_port_destroy(port_t, port_t);
int mach_msg(unsigned *, int, unsigned, unsigned, port_t, unsigned, port_t);

enum { named_create = 0x20000, read_write = 3, anywhere = 1, copy_send = 19, make_send = 20 };

static int map(port_t entry, addr_t *address) {
    return mach_vm_map(mach_task_self_, address, 4096, 0, anywhere, entry, 0, 0, read_write, read_write, 1);
}

int main(void) {
    port_t task = mach_task_self_, entry, child, queue;
    addr_t size = 4096, first = 0, second = 0, stale = 0;
    if (mach_make_memory_entry_64(task, &size, 0, named_create | read_write, &entry, 0)) return 1;
    if (mach_port_mod_refs(task, entry, 0, 1) || mach_port_deallocate(task, entry)) return 2;
    if (map(entry, &first)) return 3;
    if (mach_make_memory_entry_64(task, &size, 0, read_write, &child, entry)) return 4;
    if (mach_port_deallocate(task, entry) || !map(entry, &stale)) return 5;

    // Drop the sender's reference before receiving a local copy.
    if (mach_port_allocate(task, 1, &queue)) return 6;
    unsigned msg[32] = {0x80000000u | make_send, 40, queue, 0, 0, 1,
                        1, child, 0, copy_send << 16};
    if (mach_msg(msg, 1, 40, 0, 0, 0, 0) || mach_port_deallocate(task, child)) return 7;
    if (mach_msg(msg, 2, 0, sizeof(msg), queue, 0, 0) || msg[7] != child) return 8;
    if (map(child, &second) || mach_port_deallocate(task, child) || !map(child, &stale)) return 9;
    *(volatile unsigned *)first = 42;
    if (*(volatile unsigned *)second != 42) return 10;
    if (mach_vm_deallocate(task, first, size) || mach_vm_deallocate(task, second, size)) return 11;
    // Destroying a queue must release a copy that was never received.
    port_t copy;
    unsigned type;
    if (mach_make_memory_entry_64(task, &size, 0, named_create | read_write, &entry, 0)) return 12;
    if (mach_port_extract_right(task, entry, copy_send, &copy, &type) || type != 17) return 13;
    if (mach_port_deallocate(task, entry)) return 14;
    unsigned queued[10] = {0x80000000u | make_send, 40, queue, 0, 0, 2,
                           1, copy, 0, copy_send << 16};
    if (mach_msg(queued, 1, 40, 0, 0, 0, 0) || mach_port_deallocate(task, copy)) return 15;
    if (mach_port_destroy(task, queue) || !map(copy, &stale)) return 16;

    // More than the runtime's port table can hold at once.
    for (int i = 0; i < 20000; i++) {
        if (mach_make_memory_entry_64(task, &size, 0, named_create | read_write, &entry, 0)) return 17;
        if (mach_port_deallocate(task, entry)) return 18;
    }
    return 0;
}
