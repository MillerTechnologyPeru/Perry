// The Mach calls runtimes such as Mono make: task and thread ports,
// semaphores, clocks, memory, and suspending threads to read and set their
// registers, which garbage collectors do. A thread's port is its Linux
// thread ID. Suspending a thread sends it a signal whose handler records
// the interrupted context and waits until the thread is resumed; its
// registers are read from and written to that context, in Darwin's
// layouts. Also dlopen and dlsym, which find symbols as the loader does,
// and the Mach-O section lookup.

#define _GNU_SOURCE
#include "PerrySystem.h"
#include "perry_cache.h"
#include "PerryContext.h"
#include "MachO.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/futex.h>
#include <pthread.h>
#include <sched.h>
#include <semaphore.h>
#include <signal.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/uio.h>
#include <sys/syscall.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>

#ifdef __ANDROID__
int getloadavg(double loads[], int count); // bionic.c: Bionic has none before API 29
#endif

typedef uint32_t mach_port_t;
typedef int kern_return_t;

enum {
    KERN_SUCCESS = 0,
    KERN_INVALID_ADDRESS = 1,
    KERN_NO_SPACE = 3,
    KERN_INVALID_ARGUMENT = 4,
    KERN_FAILURE = 5,
    KERN_RESOURCE_SHORTAGE = 6,
    KERN_ABORTED = 14,
    KERN_OPERATION_TIMED_OUT = 49,
    TASK_PORT = 0x103,
    HOST_PORT = 0x203,
};

static pid_t thread_id(void) { return (pid_t)syscall(SYS_gettid); }

// MARK: - Ports

mach_port_t darwin_mach_task_self DARWIN_SYMBOL(mach_task_self_) = TASK_PORT;

mach_port_t darwin_mach_thread_self(void) DARWIN_SYMBOL(mach_thread_self);
mach_port_t darwin_mach_thread_self(void) { return (mach_port_t)thread_id(); }

mach_port_t darwin_mach_host_self(void) DARWIN_SYMBOL(mach_host_self);
mach_port_t darwin_mach_host_self(void) { return HOST_PORT; }

static pid_t created_thread_port(pthread_t thread);

mach_port_t darwin_pthread_mach_thread_np(pthread_t thread) DARWIN_SYMBOL(pthread_mach_thread_np);
mach_port_t darwin_pthread_mach_thread_np(pthread_t thread) {
    // glibc keeps the kernel thread ID in its thread descriptor, which isn't
    // read here: the calling thread's is known, and so is the port of each
    // thread pthread_create_suspended_np made.
    thread = perry_pthread_to_linux(thread);
    return pthread_equal(thread, pthread_self()) ? (mach_port_t)thread_id() : (mach_port_t)created_thread_port(thread);
}

static void add_send_rights(mach_port_t name, int delta);

kern_return_t darwin_mach_port_deallocate(mach_port_t task, mach_port_t port) DARWIN_SYMBOL(mach_port_deallocate);
kern_return_t darwin_mach_port_deallocate(mach_port_t task, mach_port_t port) {
    (void)task;
    add_send_rights(port, -1);
    return KERN_SUCCESS;
}

kern_return_t darwin_task_for_pid(mach_port_t task, int pid, mach_port_t *target) DARWIN_SYMBOL(task_for_pid);
kern_return_t darwin_task_for_pid(mach_port_t task, int pid, mach_port_t *target) {
    (void)task;
    if (pid != getpid())
        return KERN_FAILURE;
    *target = TASK_PORT;
    return KERN_SUCCESS;
}

// Only the caller's own task is available by PID. A name lookup for
// another process must fail rather than reporting our own audit token.
kern_return_t darwin_task_name_for_pid(mach_port_t task, int pid, mach_port_t *target) DARWIN_SYMBOL(task_name_for_pid);
kern_return_t darwin_task_name_for_pid(mach_port_t task, int pid, mach_port_t *target) {
    if (!target || task != TASK_PORT)
        return KERN_INVALID_ARGUMENT;
    *target = 0;
    return darwin_task_for_pid(task, pid, target);
}

// The target is a scheduling hint. Linux can yield to another runnable
// thread but cannot select it or temporarily depress our priority.
kern_return_t darwin_thread_switch(mach_port_t hint, int option, uint32_t milliseconds) DARWIN_SYMBOL(thread_switch);
kern_return_t darwin_thread_switch(mach_port_t hint, int option, uint32_t milliseconds) {
    (void)hint;
    switch (option) {
    case 0: // SWITCH_OPTION_NONE
    case 1: // SWITCH_OPTION_DEPRESS
        return sched_yield() == 0 ? KERN_SUCCESS : KERN_FAILURE;
    case 2: { // SWITCH_OPTION_WAIT
        struct timespec delay = {milliseconds / 1000, (milliseconds % 1000) * 1000000L};
        return nanosleep(&delay, NULL) == 0 ? KERN_SUCCESS : KERN_ABORTED;
    }
    default:
        return KERN_INVALID_ARGUMENT;
    }
}

// The task's own port, as mach_task_self_ holds it.
mach_port_t darwin_task_self_trap(void) DARWIN_SYMBOL(task_self_trap);
mach_port_t darwin_task_self_trap(void) { return TASK_PORT; }

// MARK: - Memory

kern_return_t darwin_vm_allocate(mach_port_t task, uintptr_t *address, size_t size, int flags) DARWIN_SYMBOL(vm_allocate);
kern_return_t darwin_vm_allocate(mach_port_t task, uintptr_t *address, size_t size, int flags) {
    (void)task;
    // VM_FLAGS_ANYWHERE is 1; otherwise at the address given.
    void *hint = (flags & 1) ? NULL : (void *)*address;
    void *memory = hint ? mmap(hint, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0)
                        : perry_map_pages(size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (memory == MAP_FAILED)
        return KERN_RESOURCE_SHORTAGE;
    *address = (uintptr_t)memory;
    return KERN_SUCCESS;
}

kern_return_t darwin_vm_deallocate(mach_port_t task, uintptr_t address, size_t size) DARWIN_SYMBOL(vm_deallocate);
kern_return_t darwin_vm_deallocate(mach_port_t task, uintptr_t address, size_t size) {
    (void)task;
    if (size && munmap((void *)address, size) != 0)
        return KERN_INVALID_ADDRESS;
    return KERN_SUCCESS;
}

// map_fd (<mach/mach_traps.h>), mmap before there was one: `size` bytes of
// the file from `offset`, a private copy to read and write, at an address
// it chooses (`find_space`) or at `*address`; zeros past the file's end.
// vm_deallocate unmaps it. Xcode 2.5 reads source files to index with it.
kern_return_t darwin_map_fd(int fd, uintptr_t offset, uintptr_t *address, int find_space, size_t size) DARWIN_SYMBOL(map_fd);
kern_return_t darwin_map_fd(int fd, uintptr_t offset, uintptr_t *address, int find_space, size_t size) {
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
    struct stat info;
    if (!address || offset % page || (!find_space && *address % page) || fstat(fd, &info) != 0)
        return KERN_INVALID_ARGUMENT;
    if (!size) {
        if (find_space) *address = 0;
        return KERN_SUCCESS;
    }
    void *memory = find_space
        ? perry_map_pages(size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0)
        : mmap((void *)*address, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
    if (memory == MAP_FAILED)
        return KERN_RESOURCE_SHORTAGE;
    // The file over the zeros, as far as it goes: touching a page of a
    // mapping that is wholly past the end of a file faults.
    size_t length = info.st_size > (off_t)offset ? (size_t)(info.st_size - (off_t)offset) : 0;
    if (length > size) length = size;
    if (length && mmap(memory, length, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_FIXED, fd, (off_t)offset) == MAP_FAILED) {
        munmap(memory, size);
        return KERN_INVALID_ARGUMENT;
    }
    *address = (uintptr_t)memory;
    return KERN_SUCCESS;
}

// A private copy keeps the source mapping's protection.
static kern_return_t remap_copy(uintptr_t *address, size_t size, int flags, uintptr_t source_address,
                                int protection, int *current, int *maximum) {
    void *hint = (flags & 1) ? NULL : (void *)*address;
    void *memory = hint ? mmap(hint, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0)
                        : perry_map_pages(size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (memory == MAP_FAILED)
        return KERN_RESOURCE_SHORTAGE;
    memcpy(memory, (const void *)source_address, size);
    if (mprotect(memory, size, protection) != 0) {
        munmap(memory, size);
        return KERN_FAILURE;
    }
    if (protection & PROT_EXEC)
        perry_clear_cache(memory, (char *)memory + size);
    *address = (uintptr_t)memory;
    // VM_PROT_READ 1, VM_PROT_WRITE 2, VM_PROT_EXECUTE 4, as Linux's.
    if (current)
        *current = protection;
    if (maximum)
        *maximum = protection;
    return KERN_SUCCESS;
}

// Return the protection and limit *size to the first Linux mapping.
static int mapping_at(uintptr_t address, size_t *size, int *shared) {
    int protection = -1;
    FILE *maps = fopen("/proc/self/maps", "r");
    if (!maps)
        return protection;
    char line[512];
    while (fgets(line, sizeof(line), maps)) {
        unsigned long start, end;
        char perms[5];
        if (sscanf(line, "%lx-%lx %4s", &start, &end, perms) == 3 && address >= start && address < end) {
            if (*size > end - address)
                *size = end - address;
            protection = (perms[0] == 'r' ? PROT_READ : 0) | (perms[1] == 'w' ? PROT_WRITE : 0) | (perms[2] == 'x' ? PROT_EXEC : 0);
            *shared = perms[3] == 's';
            break;
        }
    }
    fclose(maps);
    return protection;
}

// Map one Linux region into a reserved destination. Keep existing shared
// backing so any previous aliases continue to observe writes.
static kern_return_t remap_region(void *place, uintptr_t source_address, size_t size, int protection, int shared) {
    void *origin = (void *)(uintptr_t)source_address;
    if (!shared) {
        int fd = (int)syscall(SYS_memfd_create, "perry-remap", 1U /* MFD_CLOEXEC */);
        if (fd < 0 || ftruncate(fd, (off_t)size) != 0 || pwrite(fd, origin, size, 0) != (ssize_t)size
            || mmap(origin, size, protection, MAP_SHARED | MAP_FIXED, fd, 0) == MAP_FAILED) {
            if (fd >= 0)
                close(fd);
            return KERN_RESOURCE_SHORTAGE;
        }
        close(fd);
    }
    // An old size of 0 maps a shared mapping's pages a second time.
    if (mremap(origin, 0, size, MREMAP_MAYMOVE | MREMAP_FIXED, place) == MAP_FAILED)
        return KERN_RESOURCE_SHORTAGE;
    return KERN_SUCCESS;
}

// Both remap entry points need shared pages when copy is false. Even
// read-only executable pages may have a writable second view (CoreCLR).
// Convert private pages to shared backing without changing protection.
kern_return_t darwin_vm_remap(mach_port_t target, uintptr_t *address, size_t size, uintptr_t mask, int flags, mach_port_t source,
                              uintptr_t source_address, int copy, int *current, int *maximum, unsigned inheritance)
    DARWIN_SYMBOL(vm_remap);
kern_return_t darwin_vm_remap(mach_port_t target, uintptr_t *address, size_t size, uintptr_t mask, int flags, mach_port_t source,
                              uintptr_t source_address, int copy, int *current, int *maximum, unsigned inheritance) {
    (void)target; (void)mask; (void)source; (void)inheritance;
    int shared = 0;
    // Do not replace a partial page or span adjacent mappings with
    // different protections when converting to shared backing.
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
    if (!address || !size || size > SIZE_MAX - (page - 1) || source_address % page)
        return KERN_INVALID_ARGUMENT;
    size = (size + page - 1) & ~(page - 1);
    if (source_address > UINTPTR_MAX - size)
        return KERN_INVALID_ADDRESS;
    size_t length = size;
    int protection = mapping_at(source_address, &length, &shared);
    if (protection < 0 || (length < size && (copy || !(flags & 1))))
        return KERN_INVALID_ADDRESS;
    if (!(protection & PROT_READ) && (copy || !shared))
        return 2; // KERN_PROTECTION_FAILURE
    if (copy)
        return remap_copy(address, size, flags, source_address, protection, current, maximum);
    // Validate the entire source before changing any backing or reserving
    // a destination that might otherwise fill a gap in the source.
    for (size_t offset = length; offset < size;) {
        size_t span = size - offset;
        int is_shared;
        if (mapping_at(source_address + offset, &span, &is_shared) != protection)
            return KERN_INVALID_ADDRESS;
        if (!(protection & PROT_READ) && !is_shared)
            return 2; // KERN_PROTECTION_FAILURE
        offset += span;
    }
    void *place = (flags & 1) ? NULL : (void *)*address;
    if (flags & 1) {
        // A Darwin page to move to.
        place = perry_map_pages(size, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (place == MAP_FAILED)
            return KERN_RESOURCE_SHORTAGE;
    }
    // CoreCLR can grow a writable view from one page to two, crossing
    // from a previously shared page into a private one. Linux mremap
    // needs a separate call for each region. Only split a new reservation,
    // which we can discard entirely on a gap or a protection change.
    size_t offset = 0;
    while (offset < size) {
        kern_return_t result = KERN_INVALID_ADDRESS;
        if (offset == 0 || mapping_at(source_address + offset, &length, &shared) == protection) {
            if (!(protection & PROT_READ) && !shared)
                result = 2; // KERN_PROTECTION_FAILURE
            else
                result = remap_region((char *)place + offset, source_address + offset, length, protection, shared);
        }
        if (result != KERN_SUCCESS) {
            if (flags & 1)
                munmap(place, size);
            return result;
        }
        offset += length;
        length = size - offset;
    }
    *address = (uintptr_t)place;
    if (current)
        *current = protection;
    if (maximum)
        *maximum = protection;
    return KERN_SUCCESS;
}

kern_return_t darwin_mach_vm_remap(mach_port_t target, uint64_t *address, uint64_t size, uint64_t mask, int flags, mach_port_t source,
                                   uint64_t source_address, int copy, int *current, int *maximum, unsigned inheritance)
    DARWIN_SYMBOL(mach_vm_remap);
kern_return_t darwin_mach_vm_remap(mach_port_t target, uint64_t *address, uint64_t size, uint64_t mask, int flags, mach_port_t source,
                                   uint64_t source_address, int copy, int *current, int *maximum, unsigned inheritance) {
    if (!address || size > SIZE_MAX || source_address > UINTPTR_MAX)
        return KERN_INVALID_ARGUMENT;
    uintptr_t destination = (flags & 1) ? 0 : (uintptr_t)*address;
    kern_return_t result = darwin_vm_remap(target, &destination, size, mask, flags, source,
                                           source_address, copy, current, maximum, inheritance);
    if (result == KERN_SUCCESS)
        *address = destination;
    return result;
}

kern_return_t darwin_mach_vm_allocate(mach_port_t task, uintptr_t *address, size_t size, int flags) DARWIN_SYMBOL(mach_vm_allocate);
kern_return_t darwin_mach_vm_allocate(mach_port_t task, uintptr_t *address, size_t size, int flags) {
    return darwin_vm_allocate(task, address, size, flags);
}

kern_return_t darwin_mach_vm_deallocate(mach_port_t task, uintptr_t address, size_t size) DARWIN_SYMBOL(mach_vm_deallocate);
kern_return_t darwin_mach_vm_deallocate(mach_port_t task, uintptr_t address, size_t size) {
    return darwin_vm_deallocate(task, address, size);
}

// vm_map and mach_vm_map, for anonymous memory (no memory object): at
// *address, or anywhere with VM_FLAGS_ANYWHERE (1), there at an address
// whose bits in `mask` are zero. A fixed address must be free, unless
// VM_FLAGS_OVERWRITE (0x4000) replaces what is there; KERN_NO_SPACE when it
// isn't. The current protection is the mapping's (VM_PROT_* are PROT_*);
// the maximum, inheritance, copy and the VM tag in the flags' top byte have
// nothing to change here. A memory object is a memory entry made by
// mach_make_memory_entry_64, mapped from its offset, shared unless `copy`.
static kern_return_t map_entry(uint64_t *address, uint64_t size, int flags, mach_port_t object, uint64_t offset, int copy,
                               int protection, int maximum);

static kern_return_t map_anonymous(uint64_t *address, uint64_t size, uint64_t mask, int flags, mach_port_t object,
                                   uint64_t offset, int copy, int protection, int maximum) {
    if (!address || size == 0 || size > SIZE_MAX)
        return KERN_INVALID_ARGUMENT;
    if (object != 0)
        return map_entry(address, size, flags, object, offset, copy, protection, maximum);
    int linux_protection = protection & (PROT_READ | PROT_WRITE | PROT_EXEC);
    if (!(flags & 1)) {
        if (*address > UINTPTR_MAX - size)
            return KERN_INVALID_ADDRESS;
        void *hint = (void *)(uintptr_t)*address;
        int fixed = (flags & 0x4000) ? MAP_FIXED : MAP_FIXED_NOREPLACE;
        void *memory = mmap(hint, (size_t)size, linux_protection, MAP_PRIVATE | MAP_ANONYMOUS | fixed, -1, 0);
        if (memory == MAP_FAILED)
            return errno == EEXIST ? KERN_NO_SPACE : errno == EINVAL ? KERN_INVALID_ARGUMENT : KERN_RESOURCE_SHORTAGE;
        // A kernel before MAP_FIXED_NOREPLACE takes the address as a hint.
        if (memory != hint) {
            munmap(memory, (size_t)size);
            return KERN_NO_SPACE;
        }
        return KERN_SUCCESS;
    }
    // An alignment: the mask's bits, and every bit below its highest.
    for (int shift = 1; shift < 64; shift *= 2)
        mask |= mask >> shift;
    if (mask <= PERRY_PAGE_SIZE - 1) {
        void *memory = perry_map_pages((size_t)size, linux_protection, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (memory == MAP_FAILED)
            return KERN_NO_SPACE;
        *address = (uintptr_t)memory;
        return KERN_SUCCESS;
    }
    // Mapped with the alignment to spare, then cut to start on it.
    uintptr_t page = (uintptr_t)sysconf(_SC_PAGESIZE);
    uintptr_t length = ((uintptr_t)size + page - 1) & ~(page - 1);
    if (mask > UINTPTR_MAX - length)
        return KERN_NO_SPACE;
    uintptr_t whole = length + (uintptr_t)mask;
    uint8_t *start = mmap(NULL, whole, linux_protection, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (start == MAP_FAILED)
        return KERN_NO_SPACE;
    uintptr_t aligned = ((uintptr_t)start + (uintptr_t)mask) & ~(uintptr_t)mask;
    if (aligned > (uintptr_t)start)
        munmap(start, aligned - (uintptr_t)start);
    if ((uintptr_t)start + whole > aligned + length)
        munmap((void *)(aligned + length), (uintptr_t)start + whole - (aligned + length));
    *address = aligned;
    return KERN_SUCCESS;
}

// mach_vm_map and vm_map take 11 arguments, the last three, the current and
// maximum protections and the inheritance, on the stack. Darwin's arm64
// packs 4-byte arguments there, and Linux's gives each an 8-byte slot, so
// there they are read as two words: the protections in the first, the
// inheritance in the second.
#if defined(__aarch64__)
#define MAP_STACK_ARGUMENTS uint64_t protections, uint64_t inheritance_word
#define MAP_UNPACK_STACK int current = (int)(uint32_t)protections, maximum = (int)(uint32_t)(protections >> 32); (void)inheritance_word
#else
#define MAP_STACK_ARGUMENTS int current, int maximum, unsigned inheritance
#define MAP_UNPACK_STACK (void)inheritance
#endif

kern_return_t darwin_mach_vm_map(mach_port_t task, uint64_t *address, uint64_t size, uint64_t mask, int flags,
                                 mach_port_t object, uint64_t offset, int copy, MAP_STACK_ARGUMENTS)
    DARWIN_SYMBOL(mach_vm_map);
kern_return_t darwin_mach_vm_map(mach_port_t task, uint64_t *address, uint64_t size, uint64_t mask, int flags,
                                 mach_port_t object, uint64_t offset, int copy, MAP_STACK_ARGUMENTS) {
    (void)task;
    MAP_UNPACK_STACK;
    return map_anonymous(address, size, mask, flags, object, offset, copy, current, maximum);
}

// vm_map: the same with addresses, sizes and offsets of the task's word size.
kern_return_t darwin_vm_map(mach_port_t task, uintptr_t *address, uintptr_t size, uintptr_t mask, int flags,
                            mach_port_t object, uintptr_t offset, int copy, MAP_STACK_ARGUMENTS)
    DARWIN_SYMBOL(vm_map);
kern_return_t darwin_vm_map(mach_port_t task, uintptr_t *address, uintptr_t size, uintptr_t mask, int flags,
                            mach_port_t object, uintptr_t offset, int copy, MAP_STACK_ARGUMENTS) {
    (void)task;
    MAP_UNPACK_STACK;
    if (!address)
        return KERN_INVALID_ARGUMENT;
    uint64_t where = *address;
    kern_return_t result = map_anonymous(&where, size, mask, flags, object, offset, copy, current, maximum);
    if (result == KERN_SUCCESS)
        *address = (uintptr_t)where;
    return result;
}

// On hosts without process_vm_readv/writev, let the kernel check both
// addresses through a private pipe. A failed read can leave data behind,
// so never share the pipe with another copy. Each write fits an empty pipe.
static bool copy_through_pipe(uintptr_t to, uintptr_t from, uintptr_t size) {
    int ends[2];
    if (pipe2(ends, O_CLOEXEC | O_NONBLOCK) < 0)
        return false;
    while (size) {
        size_t chunk = size < PIPE_BUF ? size : PIPE_BUF;
        ssize_t sent, received;
        do {
            sent = write(ends[1], (const void *)from, chunk);
        } while (sent < 0 && errno == EINTR);
        if (sent != (ssize_t)chunk)
            break;
        do {
            received = read(ends[0], (void *)to, chunk);
        } while (received < 0 && errno == EINTR);
        if (received != sent)
            break;
        from += chunk;
        to += chunk;
        size -= chunk;
    }
    close(ends[0]);
    close(ends[1]);
    return size == 0;
}

// vm_copy: copies `size` bytes from one address of the task to another, as
// if through a buffer (the ranges may overlap). Where either isn't mapped,
// or the destination isn't writable, it fails (KERN_INVALID_ADDRESS) where
// a plain copy would fault: process_vm_readv and process_vm_writev check.
static bool copy_within(uintptr_t to, uintptr_t from, uintptr_t size, bool write_side) {
    while (size > 0) {
        struct iovec local = { (void *)(write_side ? from : to), size }, remote = { (void *)(write_side ? to : from), size };
        ssize_t copied = syscall(write_side ? SYS_process_vm_writev : SYS_process_vm_readv, getpid(), &local, 1UL,
                                 &remote, 1UL, 0UL);
        if (copied < 0 && errno == ENOSYS)
            return copy_through_pipe(to, from, size);
        if (copied <= 0)
            return false;
        to += (uintptr_t)copied;
        from += (uintptr_t)copied;
        size -= (uintptr_t)copied;
    }
    return true;
}

kern_return_t darwin_vm_copy(mach_port_t task, uintptr_t source, uintptr_t size, uintptr_t destination) DARWIN_SYMBOL(vm_copy);
kern_return_t darwin_vm_copy(mach_port_t task, uintptr_t source, uintptr_t size, uintptr_t destination) {
    (void)task;
    if (size == 0)
        return KERN_SUCCESS;
    if (source > UINTPTR_MAX - size || destination > UINTPTR_MAX - size)
        return KERN_INVALID_ADDRESS;
    if (destination + size <= source || source + size <= destination)
        return copy_within(destination, source, size, false) ? KERN_SUCCESS : KERN_INVALID_ADDRESS;
    // Overlapping: through a buffer of the source's bytes.
    uint8_t *buffer = malloc(size);
    if (!buffer)
        return KERN_RESOURCE_SHORTAGE;
    bool copied = copy_within((uintptr_t)buffer, source, size, false) &&
                  copy_within(destination, (uintptr_t)buffer, size, true);
    free(buffer);
    return copied ? KERN_SUCCESS : KERN_INVALID_ADDRESS;
}

// VM_PROT_READ 1, VM_PROT_WRITE 2, VM_PROT_EXECUTE 4, as Linux's PROT_*.
// Setting the maximum protection has nothing to change here.
kern_return_t darwin_vm_protect(mach_port_t task, uintptr_t address, size_t size, int set_maximum, int protection)
    DARWIN_SYMBOL(vm_protect);
kern_return_t darwin_vm_protect(mach_port_t task, uintptr_t address, size_t size, int set_maximum, int protection) {
    (void)task;
    if (set_maximum)
        return KERN_SUCCESS;
    uintptr_t page = (uintptr_t)sysconf(_SC_PAGESIZE);
    uintptr_t start = address & ~(page - 1);
    if (mprotect((void *)start, size + (address - start), protection & 7) != 0)
        return errno == ENOMEM ? KERN_INVALID_ADDRESS : KERN_FAILURE;
    return KERN_SUCCESS;
}

// vm_region_basic_info_64, packed to 4 bytes as Darwin's.
#pragma pack(push, 4)
typedef struct {
    int protection;
    int max_protection;
    unsigned inheritance;
    unsigned shared;
    unsigned reserved;
    uint64_t offset;
    int behavior;
    unsigned short user_wired_count;
} darwin_vm_region_basic_info_64;
#pragma pack(pop)

typedef struct {
    uint32_t object_id, ref_count, private_pages_resident, shared_pages_resident;
    uint8_t share_mode;
    uint8_t padding[3];
} darwin_vm_region_top_info;

enum {
    SM_PRIVATE = 2,
    SM_SHARED = 4,
    VM_REGION_TOP_INFO = 12,
    VM_REGION_TOP_INFO_COUNT = sizeof(darwin_vm_region_top_info) / sizeof(int),
    VM_REGION_BASIC_INFO_64 = 9,
    VM_REGION_BASIC_INFO_COUNT_64 = sizeof(darwin_vm_region_basic_info_64) / sizeof(int),
    VM_INHERIT_COPY = 1,
};

// The selected smaps entry reports resident memory in KiB. Linux counts
// singly mapped pages as private even in a shared mapping. Chromium uses
// the sum of both counts for shared memory. Mach object identity and
// reference counts are unavailable and remain zero.
static kern_return_t region_top_info(FILE *maps, int shared, int *info) {
    char line[512];
    unsigned long long value, private_kb = 0, shared_kb = 0;
    unsigned fields = 0;
    while (fgets(line, sizeof(line), maps)) {
        if (sscanf(line, "Private_Clean: %llu", &value) == 1 ||
            sscanf(line, "Private_Dirty: %llu", &value) == 1)
            private_kb += value;
        else if (sscanf(line, "Shared_Clean: %llu", &value) == 1 ||
                 sscanf(line, "Shared_Dirty: %llu", &value) == 1)
            shared_kb += value;
        else if (strncmp(line, "VmFlags:", 8) == 0)
            break;
        else
            continue;
        if (++fields == 4) {
            const unsigned page_kb = PERRY_PAGE_SIZE / 1024;
            darwin_vm_region_top_info top = {
                .private_pages_resident = private_kb / page_kb,
                .shared_pages_resident = shared_kb / page_kb,
                .share_mode = shared ? SM_SHARED : SM_PRIVATE,
            };
            memcpy(info, &top, sizeof(top));
            return KERN_SUCCESS;
        }
    }
    return KERN_FAILURE;
}

// The region that holds *address, or else the first one above it.
// Keep basic queries on maps to avoid walking page tables.
// Linux splits a region where Darwin might not, which callers walking the
// address space don't mind.
kern_return_t darwin_vm_region_64(mach_port_t task, uintptr_t *address, size_t *size, int flavor, int *info,
                                  uint32_t *count, mach_port_t *object_name) DARWIN_SYMBOL(vm_region_64);
kern_return_t darwin_vm_region_64(mach_port_t task, uintptr_t *address, size_t *size, int flavor, int *info,
                                  uint32_t *count, mach_port_t *object_name) {
    (void)task;
    int top = flavor == VM_REGION_TOP_INFO;
    uint32_t words = top ? VM_REGION_TOP_INFO_COUNT : VM_REGION_BASIC_INFO_COUNT_64;
    if ((!top && flavor != VM_REGION_BASIC_INFO_64) || !address || !size || !info || !count || *count < words)
        return KERN_INVALID_ARGUMENT;
    FILE *maps = fopen(top ? "/proc/self/smaps" : "/proc/self/maps", "r");
    if (!maps)
        return KERN_FAILURE;
    kern_return_t result = KERN_INVALID_ADDRESS;
    char line[512];
    while (fgets(line, sizeof(line), maps)) {
        unsigned long start, end, offset;
        char perms[5];
        if (sscanf(line, "%lx-%lx %4s %lx", &start, &end, perms, &offset) != 4 || end <= *address)
            continue;
        int protection = (perms[0] == 'r' ? 1 : 0) | (perms[1] == 'w' ? 2 : 0) | (perms[2] == 'x' ? 4 : 0);
        darwin_vm_region_basic_info_64 basic = {
            .protection = protection,
            // A segment of code can't be made writable.
            .max_protection = (protection & 6) == 4 ? 5 : 7,
            .inheritance = VM_INHERIT_COPY,
            .shared = perms[3] == 's',
            .offset = offset,
        };
        if (top) {
            result = region_top_info(maps, basic.shared, info);
            if (result != KERN_SUCCESS) break;
        } else {
            memcpy(info, &basic, sizeof(basic));
        }
        *count = words;
        *address = start;
        *size = end - start;
        if (object_name)
            *object_name = 0;
        result = KERN_SUCCESS;
        break;
    }
    fclose(maps);
    return result;
}

// vm_region_submap_info_64, packed to 4 bytes as Darwin's: 16 words in its
// first form, 17 with pages_reusable, 19 with object_id_full.
#pragma pack(push, 4)
typedef struct {
    int protection;
    int max_protection;
    unsigned inheritance;
    uint64_t offset;
    unsigned user_tag;
    unsigned pages_resident;
    unsigned pages_shared_now_private;
    unsigned pages_swapped_out;
    unsigned pages_dirtied;
    unsigned ref_count;
    unsigned short shadow_depth;
    unsigned char external_pager;
    unsigned char share_mode;
    unsigned is_submap;
    int behavior;
    unsigned object_id;
    unsigned short user_wired_count;
    unsigned pages_reusable;
    uint64_t object_id_full;
} darwin_vm_region_submap_info_64;
#pragma pack(pop)

enum {
    VM_REGION_SUBMAP_INFO_V0_COUNT_64 = 16,
    VM_REGION_SUBMAP_INFO_COUNT_64 = sizeof(darwin_vm_region_submap_info_64) / sizeof(int),
};
_Static_assert(VM_REGION_SUBMAP_INFO_COUNT_64 == 19, "vm_region_submap_info_64 is 19 words");

// The region that holds *address, or else the first one above it, as
// vm_region_64 finds it, described as a region of the task's own map: no
// region is a submap, so the depth asked for is 0 whatever it was.
kern_return_t darwin_vm_region_recurse_64(mach_port_t task, uintptr_t *address, size_t *size, uint32_t *depth, int *info,
                                          uint32_t *count) DARWIN_SYMBOL(vm_region_recurse_64);
kern_return_t darwin_vm_region_recurse_64(mach_port_t task, uintptr_t *address, size_t *size, uint32_t *depth, int *info,
                                          uint32_t *count) {
    if (!address || !size || !info || !count || *count < VM_REGION_SUBMAP_INFO_V0_COUNT_64)
        return KERN_INVALID_ARGUMENT;
    darwin_vm_region_basic_info_64 basic;
    uint32_t basic_count = VM_REGION_BASIC_INFO_COUNT_64;
    kern_return_t result = darwin_vm_region_64(task, address, size, VM_REGION_BASIC_INFO_64, (int *)&basic, &basic_count, NULL);
    if (result != KERN_SUCCESS)
        return result;
    uintptr_t page = (uintptr_t)sysconf(_SC_PAGESIZE);
    darwin_vm_region_submap_info_64 submap = {
        .protection = basic.protection,
        .max_protection = basic.max_protection,
        .inheritance = basic.inheritance,
        .offset = basic.offset,
        .pages_resident = basic.protection ? (unsigned)(*size / page) : 0,
        .ref_count = 1,
        .share_mode = basic.shared ? SM_SHARED : SM_PRIVATE,
    };
    uint32_t words = *count < VM_REGION_SUBMAP_INFO_COUNT_64 ? *count : VM_REGION_SUBMAP_INFO_COUNT_64;
    memcpy(info, &submap, words * sizeof(int));
    *count = words;
    if (depth)
        *depth = 0;
    return KERN_SUCCESS;
}

// mach_vm_address_t and mach_vm_size_t are 64 bits, as vm_address_t is on arm64.
kern_return_t darwin_mach_vm_region(mach_port_t task, uintptr_t *address, size_t *size, int flavor, int *info,
                                    uint32_t *count, mach_port_t *object_name) DARWIN_SYMBOL(mach_vm_region);
kern_return_t darwin_mach_vm_region(mach_port_t task, uintptr_t *address, size_t *size, int flavor, int *info,
                                    uint32_t *count, mach_port_t *object_name) {
    return darwin_vm_region_64(task, address, size, flavor, info, count, object_name);
}

// mach_vm_region_recurse: vm_region_recurse_64, whose addresses and sizes
// are 64 bits here too.
kern_return_t darwin_mach_vm_region_recurse(mach_port_t task, uintptr_t *address, size_t *size, uint32_t *depth, int *info,
                                            uint32_t *count) DARWIN_SYMBOL(mach_vm_region_recurse);
kern_return_t darwin_mach_vm_region_recurse(mach_port_t task, uintptr_t *address, size_t *size, uint32_t *depth, int *info,
                                            uint32_t *count) {
    return darwin_vm_region_recurse_64(task, address, size, depth, info, count);
}

void darwin_sys_icache_invalidate(void *start, size_t length) DARWIN_SYMBOL(sys_icache_invalidate);
void darwin_sys_icache_invalidate(void *start, size_t length) {
    perry_clear_cache(start, (char *)start + length);
}

// MARK: - Clocks

typedef struct { uint32_t tv_sec; int32_t tv_nsec; } mach_timespec;

kern_return_t darwin_host_get_clock_service(mach_port_t host, int clock, mach_port_t *service) DARWIN_SYMBOL(host_get_clock_service);
kern_return_t darwin_host_get_clock_service(mach_port_t host, int clock, mach_port_t *service) {
    (void)host;
    // SYSTEM_CLOCK 0 counts from boot; CALENDAR_CLOCK 1 is the time of day.
    *service = (mach_port_t)clock + 1;
    return KERN_SUCCESS;
}

kern_return_t darwin_clock_get_time(mach_port_t service, mach_timespec *time) DARWIN_SYMBOL(clock_get_time);
kern_return_t darwin_clock_get_time(mach_port_t service, mach_timespec *time) {
    struct timespec now;
    clock_gettime(service == 2 ? CLOCK_REALTIME : CLOCK_MONOTONIC, &now);
    time->tv_sec = (uint32_t)now.tv_sec;
    time->tv_nsec = (int32_t)now.tv_nsec;
    return KERN_SUCCESS;
}

// TIME_ABSOLUTE 0 sleeps until a time of the clock; TIME_RELATIVE 1 for a while.
kern_return_t darwin_clock_sleep(mach_port_t service, int type, mach_timespec time, mach_timespec *remaining) DARWIN_SYMBOL(clock_sleep);
kern_return_t darwin_clock_sleep(mach_port_t service, int type, mach_timespec time, mach_timespec *remaining) {
    struct timespec request = { time.tv_sec, time.tv_nsec };
    int result = type == 0 ? clock_nanosleep(service == 2 ? CLOCK_REALTIME : CLOCK_MONOTONIC, TIMER_ABSTIME, &request, NULL)
                           : nanosleep(&request, NULL);
    if (remaining)
        darwin_clock_get_time(service, remaining);
    return result == 0 ? KERN_SUCCESS : KERN_ABORTED;
}

// MARK: - Host statistics

// The host's memory is counted in iOS's 16 KB pages, read from Linux's
// /proc/meminfo, and its processor time from /proc/stat.
#if defined(__x86_64__) || defined(__i386__)
enum { HOST_PAGE_SIZE = 0x1000 };     // an Intel Mac's
#else
enum { HOST_PAGE_SIZE = 0x4000 };
#endif

kern_return_t darwin_host_page_size(mach_port_t host, uintptr_t *size) DARWIN_SYMBOL(host_page_size);
kern_return_t darwin_host_page_size(mach_port_t host, uintptr_t *size) {
    (void)host;
    *size = HOST_PAGE_SIZE;
    return KERN_SUCCESS;
}

// A /proc/meminfo field, in host pages.
static uint32_t meminfo_pages(const char *field) {
    FILE *file = fopen("/proc/meminfo", "r");
    if (!file)
        return 0;
    char line[256];
    unsigned long long kilobytes = 0;
    size_t length = strlen(field);
    while (fgets(line, sizeof(line), file)) {
        if (strncmp(line, field, length) == 0 && line[length] == ':') {
            sscanf(line + length + 1, "%llu", &kilobytes);
            break;
        }
    }
    fclose(file);
    return (uint32_t)(kilobytes * 1024 / HOST_PAGE_SIZE);
}

enum { HOST_LOAD_INFO = 1, HOST_VM_INFO = 2, HOST_CPU_LOAD_INFO = 3, HOST_VM_INFO64 = 4 };

kern_return_t darwin_host_statistics(mach_port_t host, int flavor, uint32_t *info, uint32_t *count)
    DARWIN_SYMBOL(host_statistics);
kern_return_t darwin_host_statistics(mach_port_t host, int flavor, uint32_t *info, uint32_t *count) {
    (void)host;
    switch (flavor) {
    case HOST_VM_INFO:
    case HOST_VM_INFO64: {
        uint32_t needed = flavor == HOST_VM_INFO ? 15 : 38;
        if (*count < needed)
            return KERN_FAILURE;
        memset(info, 0, needed * sizeof(uint32_t));
        // free, active, inactive and wired, first in both layouts.
        info[0] = meminfo_pages("MemFree");
        info[1] = meminfo_pages("Active");
        info[2] = meminfo_pages("Inactive");
        info[3] = meminfo_pages("Unevictable") + meminfo_pages("Mlocked");
        *count = needed;
        return KERN_SUCCESS;
    }
    case HOST_CPU_LOAD_INFO: {
        if (*count < 4)
            return KERN_FAILURE;
        // Darwin's order: user, system, idle, nice.
        unsigned long long user = 0, nice = 0, system = 0, idle = 0;
        FILE *file = fopen("/proc/stat", "r");
        if (file) {
            if (fscanf(file, "cpu %llu %llu %llu %llu", &user, &nice, &system, &idle) != 4)
                user = nice = system = idle = 0;
            fclose(file);
        }
        info[0] = (uint32_t)user;
        info[1] = (uint32_t)system;
        info[2] = (uint32_t)idle;
        info[3] = (uint32_t)nice;
        *count = 4;
        return KERN_SUCCESS;
    }
    case HOST_LOAD_INFO: {
        if (*count < 6)
            return KERN_FAILURE;
        double loads[3] = {0, 0, 0};
        getloadavg(loads, 3);
        for (int i = 0; i < 3; i++) {
            info[i] = (uint32_t)(loads[i] * 1000);     // LOAD_SCALE
            info[3 + i] = 0;
        }
        *count = 6;
        return KERN_SUCCESS;
    }
    default:
        return KERN_INVALID_ARGUMENT;
    }
}

kern_return_t darwin_host_statistics64(mach_port_t host, int flavor, uint32_t *info, uint32_t *count)
    DARWIN_SYMBOL(host_statistics64);
kern_return_t darwin_host_statistics64(mach_port_t host, int flavor, uint32_t *info, uint32_t *count) {
    return darwin_host_statistics(host, flavor, info, count);
}

// MARK: - Semaphores

// A semaphore's port indexes this table; ports start at 1.
static sem_t *semaphores[4096];
static pthread_mutex_t semaphore_lock = PTHREAD_MUTEX_INITIALIZER;

static sem_t *semaphore(mach_port_t port) { return port > 0 && port <= 4096 ? semaphores[port - 1] : NULL; }

kern_return_t darwin_semaphore_create(mach_port_t task, mach_port_t *port, int policy, int value) DARWIN_SYMBOL(semaphore_create);
kern_return_t darwin_semaphore_create(mach_port_t task, mach_port_t *port, int policy, int value) {
    (void)task; (void)policy;
    sem_t *created = malloc(sizeof(sem_t));
    if (!created || sem_init(created, 0, (unsigned)value) != 0) {
        free(created);
        return KERN_INVALID_ARGUMENT;
    }
    pthread_mutex_lock(&semaphore_lock);
    for (mach_port_t i = 0; i < 4096; i++) {
        if (!semaphores[i]) {
            semaphores[i] = created;
            pthread_mutex_unlock(&semaphore_lock);
            *port = i + 1;
            return KERN_SUCCESS;
        }
    }
    pthread_mutex_unlock(&semaphore_lock);
    sem_destroy(created);
    free(created);
    return KERN_RESOURCE_SHORTAGE;
}

kern_return_t darwin_semaphore_destroy(mach_port_t task, mach_port_t port) DARWIN_SYMBOL(semaphore_destroy);
kern_return_t darwin_semaphore_destroy(mach_port_t task, mach_port_t port) {
    (void)task;
    pthread_mutex_lock(&semaphore_lock);
    sem_t *destroyed = semaphore(port);
    if (destroyed)
        semaphores[port - 1] = NULL;
    pthread_mutex_unlock(&semaphore_lock);
    if (!destroyed)
        return KERN_INVALID_ARGUMENT;
    sem_destroy(destroyed);
    free(destroyed);
    return KERN_SUCCESS;
}

kern_return_t darwin_semaphore_signal(mach_port_t port) DARWIN_SYMBOL(semaphore_signal);
kern_return_t darwin_semaphore_signal(mach_port_t port) {
    sem_t *target = semaphore(port);
    return target && sem_post(target) == 0 ? KERN_SUCCESS : KERN_INVALID_ARGUMENT;
}

kern_return_t darwin_semaphore_wait(mach_port_t port) DARWIN_SYMBOL(semaphore_wait);
kern_return_t darwin_semaphore_wait(mach_port_t port) {
    sem_t *target = semaphore(port);
    if (!target)
        return KERN_INVALID_ARGUMENT;
    if (perry_release_before_blocking_armed()) {
        struct timespec soon;
        perry_release_grace(NULL, &soon);
        if (sem_timedwait(target, &soon) == 0)
            return KERN_SUCCESS;
        perry_release_before_blocking();
    }
    return sem_wait(target) == 0 ? KERN_SUCCESS : KERN_ABORTED;
}

// Waits for at most `wait`, a relative time.
kern_return_t darwin_semaphore_timedwait(mach_port_t port, mach_timespec wait) DARWIN_SYMBOL(semaphore_timedwait);
kern_return_t darwin_semaphore_timedwait(mach_port_t port, mach_timespec wait) {
    sem_t *target = semaphore(port);
    if (!target)
        return KERN_INVALID_ARGUMENT;
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += wait.tv_sec;
    deadline.tv_nsec += wait.tv_nsec;
    if (deadline.tv_nsec >= 1000000000) {
        deadline.tv_sec++;
        deadline.tv_nsec -= 1000000000;
    }
    if (perry_release_before_blocking_armed()) {
        struct timespec soon;
        int last = perry_release_grace(&deadline, &soon);
        if (sem_timedwait(target, &soon) == 0)
            return KERN_SUCCESS;
        if (last)
            return errno == ETIMEDOUT ? KERN_OPERATION_TIMED_OUT : KERN_ABORTED;
        perry_release_before_blocking();
    }
    if (sem_timedwait(target, &deadline) == 0)
        return KERN_SUCCESS;
    return errno == ETIMEDOUT ? KERN_OPERATION_TIMED_OUT : KERN_ABORTED;
}

// MARK: - Suspending threads

// What a suspended thread's signal handler shares with the threads that
// suspend and resume it.
typedef struct suspension {
    pid_t thread;
    int count;                  // suspends not yet resumed
    ucontext_t *_Atomic context;  // while stopped in the handler
    sem_t stopped;
    _Atomic int resume;         // futex word: 1 lets the handler return
    _Atomic int inside;         // futex word: 1 while the thread is in the handler
    struct suspension *next;
} suspension;

static suspension *suspensions;
static pthread_mutex_t suspension_lock = PTHREAD_MUTEX_INITIALIZER;
static int suspend_signal;

static suspension *find_suspension(pid_t thread, int create) {
    for (suspension *entry = suspensions; entry; entry = entry->next)
        if (entry->thread == thread)
            return entry;
    if (!create)
        return NULL;
    suspension *entry = calloc(1, sizeof(*entry));
    entry->thread = thread;
    sem_init(&entry->stopped, 0, 0);
    entry->next = suspensions;
    suspensions = entry;
    return entry;
}

static void stop_here(int signal, siginfo_t *info, void *context) {
    (void)signal; (void)info;
    int saved = errno;
    // Entries are only added, never removed, so the list may be read here.
    suspension *entry = suspensions;
    pid_t self = thread_id();
    while (entry && entry->thread != self)
        entry = entry->next;
    if (entry) {
        atomic_store(&entry->inside, 1);
        atomic_store(&entry->context, (ucontext_t *)context);
        sem_post(&entry->stopped);
        while (!atomic_load(&entry->resume))
            syscall(SYS_futex, &entry->resume, FUTEX_WAIT_PRIVATE, 0, NULL, NULL, 0);
        atomic_store(&entry->context, NULL);
        atomic_store(&entry->inside, 0);
        syscall(SYS_futex, &entry->inside, FUTEX_WAKE_PRIVATE, 1, NULL, NULL, 0);
    }
    errno = saved;
}

// Lets a stopped thread go, and waits, for a second at most, until it is
// out of the handler: suspended again at once, as a garbage collector does
// between its phases, a thread still in the handler would take the new
// stop for the old one's wait and never say it had stopped. With the lock
// held.
static void release_stopped(suspension *entry) {
    atomic_store(&entry->resume, 1);
    syscall(SYS_futex, &entry->resume, FUTEX_WAKE_PRIVATE, 1, NULL, NULL, 0);
    struct timespec wait = { 0, 1000000 };
    for (int tries = 0; tries < 1000 && atomic_load(&entry->inside); tries++)
        syscall(SYS_futex, &entry->inside, FUTEX_WAIT_PRIVATE, 1, &wait, NULL, 0);
}

static void install_suspend_handler(void) {
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = PERRY_SIGNAL_ENTRY(stop_here);
    action.sa_flags = SA_SIGINFO | SA_RESTART;
    sigfillset(&action.sa_mask);
    suspend_signal = SIGRTMIN + 4;
    sigaction(suspend_signal, &action, NULL);
}

kern_return_t darwin_thread_suspend(mach_port_t port) DARWIN_SYMBOL(thread_suspend);
kern_return_t darwin_thread_suspend(mach_port_t port) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, install_suspend_handler);
    pid_t thread = (pid_t)port;
    if (thread == thread_id())
        return KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&suspension_lock);
    suspension *entry = find_suspension(thread, 1);
    if (entry->count++ > 0) {
        pthread_mutex_unlock(&suspension_lock);
        return KERN_SUCCESS;
    }
    atomic_store(&entry->resume, 0);
    if (syscall(SYS_tgkill, getpid(), thread, suspend_signal) != 0) {
        entry->count = 0;
        pthread_mutex_unlock(&suspension_lock);
        if (getenv("PERRY_TRACE_THREADS"))
            fprintf(stderr, "perry: thread_suspend: thread %d is gone: %s\n", thread, strerror(errno));
        return KERN_INVALID_ARGUMENT;
    }
    pthread_mutex_unlock(&suspension_lock);
    // A thread that blocks the signal never stops: give up on it after a
    // second, resumed already, so a signal it takes later doesn't stop it.
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += 1;
    int waited;
    while ((waited = sem_timedwait(&entry->stopped, &deadline)) != 0 && errno == EINTR) {}
    if (waited != 0) {
        if (getenv("PERRY_TRACE_THREADS")) {
            char path[64], name[32] = "?";
            snprintf(path, sizeof(path), "/proc/self/task/%d/comm", thread);
            FILE *file = fopen(path, "r");
            if (file) {
                if (fgets(name, sizeof(name), file))
                    name[strcspn(name, "\n")] = 0;
                fclose(file);
            }
            fprintf(stderr, "perry: thread_suspend: thread %d (%s) did not stop within a second\n", thread, name);
            char line[256];
            snprintf(path, sizeof(path), "/proc/self/task/%d/status", thread);
            if ((file = fopen(path, "r"))) {
                while (fgets(line, sizeof(line), file))
                    if (!strncmp(line, "State:", 6) || !strncmp(line, "SigPnd:", 7) || !strncmp(line, "SigBlk:", 7))
                        fprintf(stderr, "perry:   %s", line);
                fclose(file);
            }
            snprintf(path, sizeof(path), "/proc/self/task/%d/syscall", thread);
            if ((file = fopen(path, "r"))) {
                if (fgets(line, sizeof(line), file))
                    fprintf(stderr, "perry:   in system call: %s", line);
                fclose(file);
            }
        }
        pthread_mutex_lock(&suspension_lock);
        entry->count = 0;
        release_stopped(entry);
        pthread_mutex_unlock(&suspension_lock);
        return KERN_FAILURE;
    }
    return KERN_SUCCESS;
}

// MARK: Threads made suspended

// The threads pthread_create_suspended_np made, with their ports, for
// pthread_mach_thread_np. Kept, as a thread's descriptor may be reused.
struct created_thread {
    pthread_t thread;
    pid_t port;
    struct created_thread *next;
};
static struct created_thread *created_threads;
static pthread_mutex_t created_threads_lock = PTHREAD_MUTEX_INITIALIZER;

static pid_t created_thread_port(pthread_t thread) {
    pid_t port = 0;
    pthread_mutex_lock(&created_threads_lock);
    for (struct created_thread *entry = created_threads; entry; entry = entry->next)
        if (pthread_equal(entry->thread, thread)) {
            port = entry->port;
            break;
        }
    pthread_mutex_unlock(&created_threads_lock);
    return port;
}

#if defined(__i386__) || defined(__x86_64__)
int darwin_pthread_create(pthread_t *thread, const pthread_attr_t *attributes, void *(*function)(void *), void *argument)
    DARWIN_SYMBOL(pthread_create);

struct suspended_start {
    void *(*function)(void *);
    void *argument;
    sem_t started;
};

// The new thread suspends itself before it runs the function, as if
// thread_suspend had stopped it once: its port is known to its maker when
// that returns, and thread_resume lets it go.
static void *start_suspended(void *pointer) {
    struct suspended_start *start = pointer;
    void *(*function)(void *) = start->function;
    void *argument = start->argument;
    pid_t self = thread_id();
    struct created_thread *created = calloc(1, sizeof(*created));
    if (created) {
        created->thread = pthread_self();
        created->port = self;
        pthread_mutex_lock(&created_threads_lock);
        created->next = created_threads;
        created_threads = created;
        pthread_mutex_unlock(&created_threads_lock);
    }
    pthread_mutex_lock(&suspension_lock);
    suspension *entry = find_suspension(self, 1);
    entry->count = 1;
    atomic_store(&entry->resume, 0);
    atomic_store(&entry->inside, 1);
    pthread_mutex_unlock(&suspension_lock);
    sem_post(&start->started);                  // `start` is the maker's, gone from here on
    while (!atomic_load(&entry->resume))
        syscall(SYS_futex, &entry->resume, FUTEX_WAIT_PRIVATE, 0, NULL, NULL, 0);
    atomic_store(&entry->inside, 0);
    syscall(SYS_futex, &entry->inside, FUTEX_WAKE_PRIVATE, 1, NULL, NULL, 0);
    return function(argument);
}

/// int pthread_create_suspended_np(pthread_t *, const pthread_attr_t *,
/// void *(*)(void *), void *): a thread that waits for thread_resume on its
/// port, pthread_mach_thread_np's, before it starts.
int darwin_pthread_create_suspended_np(pthread_t *thread, const pthread_attr_t *attributes, void *(*function)(void *),
                                       void *argument) DARWIN_SYMBOL(pthread_create_suspended_np);
int darwin_pthread_create_suspended_np(pthread_t *thread, const pthread_attr_t *attributes, void *(*function)(void *),
                                       void *argument) {
    struct suspended_start start = { function, argument };
    sem_init(&start.started, 0, 0);
    int error = darwin_pthread_create(thread, attributes, start_suspended, &start);
    if (!error)
        while (sem_wait(&start.started) != 0 && errno == EINTR) {}
    sem_destroy(&start.started);
    return error;
}
#endif

kern_return_t darwin_thread_resume(mach_port_t port) DARWIN_SYMBOL(thread_resume);
kern_return_t darwin_thread_resume(mach_port_t port) {
    pthread_mutex_lock(&suspension_lock);
    suspension *entry = find_suspension((pid_t)port, 0);
    if (!entry || entry->count == 0) {
        pthread_mutex_unlock(&suspension_lock);
        return KERN_FAILURE;
    }
    if (--entry->count == 0)
        release_stopped(entry);
    pthread_mutex_unlock(&suspension_lock);
    return KERN_SUCCESS;
}

// Interrupting a thread's system call: the suspension's signal already does.
// A thread's scheduling policy (its time constraints, its affinity) is
// taken and not acted on: Linux schedules the thread as it would.
kern_return_t darwin_thread_policy_set(mach_port_t thread, int flavor, const int32_t *policy, uint32_t count)
    DARWIN_SYMBOL(thread_policy_set);
kern_return_t darwin_thread_policy_set(mach_port_t thread, int flavor, const int32_t *policy, uint32_t count) {
    (void)thread, (void)flavor, (void)policy, (void)count;
    return KERN_SUCCESS;
}

// The legacy Mach policy numbers select a scheduling mode. Keep the same
// host scheduling behaviour as thread_policy_set.
kern_return_t darwin_thread_policy(mach_port_t thread, int policy, const int32_t *base, uint32_t count, int set_limit)
    DARWIN_SYMBOL(thread_policy);
kern_return_t darwin_thread_policy(mach_port_t thread, int policy, const int32_t *base, uint32_t count, int set_limit) {
    (void)set_limit;
    enum { POLICY_TIMESHARE = 1, POLICY_RR = 2, POLICY_FIFO = 4 };
    if (!base || (policy != POLICY_TIMESHARE && policy != POLICY_RR && policy != POLICY_FIFO) ||
        count < (policy == POLICY_RR ? 2u : 1u))
        return KERN_INVALID_ARGUMENT;
    int32_t timeshare = policy == POLICY_TIMESHARE;
    return darwin_thread_policy_set(thread, 1 /* THREAD_EXTENDED_POLICY */, &timeshare, 1);
}

// A thread's scheduling policy, which is the host's: each flavor's default.
// THREAD_EXTENDED_POLICY (1) timeshares, THREAD_TIME_CONSTRAINT_POLICY (2)
// has no constraint, THREAD_PRECEDENCE_POLICY (3) importance 0, and
// THREAD_AFFINITY_POLICY (4) no affinity tag.
kern_return_t darwin_thread_policy_get(mach_port_t thread, int flavor, int32_t *policy, uint32_t *count, int32_t *get_default)
    DARWIN_SYMBOL(thread_policy_get);
kern_return_t darwin_thread_policy_get(mach_port_t thread, int flavor, int32_t *policy, uint32_t *count, int32_t *get_default) {
    (void)thread;
    uint32_t words = flavor == 2 ? 4 : (flavor >= 1 && flavor <= 4) ? 1 : 0;
    if (!words || !policy || !count || *count < words)
        return KERN_INVALID_ARGUMENT;
    memset(policy, 0, words * sizeof(int32_t));
    if (flavor == 1)
        policy[0] = 1;  // timeshare
    *count = words;
    if (get_default)
        *get_default = 1;
    return KERN_SUCCESS;
}

kern_return_t darwin_thread_abort(mach_port_t port) DARWIN_SYMBOL(thread_abort);
kern_return_t darwin_thread_abort(mach_port_t port) { (void)port; return KERN_SUCCESS; }

kern_return_t darwin_thread_abort_safely(mach_port_t port) DARWIN_SYMBOL(thread_abort_safely);
kern_return_t darwin_thread_abort_safely(mach_port_t port) { (void)port; return KERN_SUCCESS; }

static ucontext_t *stopped_context(mach_port_t port) {
    pthread_mutex_lock(&suspension_lock);
    suspension *entry = find_suspension((pid_t)port, 0);
    ucontext_t *context = entry && entry->count > 0 ? atomic_load(&entry->context) : NULL;
    pthread_mutex_unlock(&suspension_lock);
    return context;
}

// The states are PerryContext.h's, for arm64 or armv7. 32-bit Darwin's
// ARM_THREAD_STATE32 is its ARM_THREAD_STATE.
static int is_thread_flavor(int flavor) {
    return flavor == DARWIN_THREAD_FLAVOR || (sizeof(void *) == 4 && flavor == 9);
}

static kern_return_t get_stopped_state(mach_port_t port, ucontext_t *context, int flavor, uint32_t *state, uint32_t *count);

// A thread that isn't suspended is stopped for the moment the registers are
// read, as Darwin does, which a collector that asks for the state of a
// thread it has not suspended counts on.
kern_return_t darwin_thread_get_state(mach_port_t port, int flavor, uint32_t *state, uint32_t *count) DARWIN_SYMBOL(thread_get_state);
kern_return_t darwin_thread_get_state(mach_port_t port, int flavor, uint32_t *state, uint32_t *count) {
    ucontext_t *context = stopped_context(port);
    if (context)
        return get_stopped_state(port, context, flavor, state, count);
    if (darwin_thread_suspend(port) != KERN_SUCCESS)
        return KERN_FAILURE;
    kern_return_t result = KERN_FAILURE;
    if ((context = stopped_context(port)))
        result = get_stopped_state(port, context, flavor, state, count);
    darwin_thread_resume(port);
    return result;
}

static kern_return_t get_stopped_state(mach_port_t port, ucontext_t *context, int flavor, uint32_t *state, uint32_t *count) {
    (void)port;
    if (is_thread_flavor(flavor) && *count >= DARWIN_THREAD_COUNT) {
        perry_context_get_thread(context, (darwin_thread_state *)state);
        *count = DARWIN_THREAD_COUNT;
        return KERN_SUCCESS;
    }
    if (flavor == DARWIN_FLOAT_FLAVOR && *count >= DARWIN_FLOAT_COUNT) {
        perry_context_get_float(context, (darwin_float_state *)state);
        *count = DARWIN_FLOAT_COUNT;
        return KERN_SUCCESS;
    }
    if (flavor == DARWIN_EXCEPTION_FLAVOR && *count >= DARWIN_EXCEPTION_COUNT) {
        perry_context_get_exception(context, (darwin_exception_state *)state);
        *count = DARWIN_EXCEPTION_COUNT;
        return KERN_SUCCESS;
    }
    return KERN_INVALID_ARGUMENT;
}

#if defined(__x86_64__)
// CoreCLR uses this query to find live pointers on a thread's stack and
// in its registers. The x86_64 stack includes a 128-byte red zone.
kern_return_t darwin_thread_get_register_pointer_values(mach_port_t port, uintptr_t *sp, size_t *length,
                                                       uintptr_t *values) DARWIN_SYMBOL(thread_get_register_pointer_values);
kern_return_t darwin_thread_get_register_pointer_values(mach_port_t port, uintptr_t *sp, size_t *length,
                                                       uintptr_t *values) {
    if (!length || (*length && !values))
        return KERN_INVALID_ARGUMENT;

    darwin_thread_state state = {0};
    if ((pid_t)port == thread_id()) {
        ucontext_t context = {0};
        if (getcontext(&context) != 0)
            return KERN_FAILURE;
        perry_context_get_thread(&context, &state);
    } else {
        uint32_t words = DARWIN_THREAD_COUNT;
        kern_return_t result = darwin_thread_get_state(port, DARWIN_THREAD_FLAVOR, (uint32_t *)&state, &words);
        if (result != KERN_SUCCESS)
            return result;
    }
    if (sp)
        *sp = state.rsp > 128 ? state.rsp - 128 : 0;
    const uintptr_t registers[] = {state.rax, state.rbx, state.rcx, state.rdx, state.rdi, state.rsi, state.rbp,
                                   state.r8, state.r9, state.r10, state.r11, state.r12, state.r13, state.r14, state.r15};
    size_t capacity = *length, needed = 0;
    for (size_t i = 0; i < sizeof(registers) / sizeof(*registers); ++i) {
        if (registers[i] <= 4096)
            continue;
        if (needed < capacity)
            values[needed] = registers[i];
        ++needed;
    }
    *length = needed;
    return capacity && capacity >= needed ? KERN_SUCCESS : 52; // KERN_INSUFFICIENT_BUFFER_SIZE
}
#endif

// The registers take effect when the thread resumes.
kern_return_t darwin_thread_set_state(mach_port_t port, int flavor, const uint32_t *state, uint32_t count) DARWIN_SYMBOL(thread_set_state);
kern_return_t darwin_thread_set_state(mach_port_t port, int flavor, const uint32_t *state, uint32_t count) {
    ucontext_t *context = stopped_context(port);
    if (!context)
        return KERN_FAILURE;
    if (is_thread_flavor(flavor) && count >= DARWIN_THREAD_COUNT) {
        perry_context_set_thread(context, (const darwin_thread_state *)state);
        return KERN_SUCCESS;
    }
    if (flavor == DARWIN_FLOAT_FLAVOR && count >= DARWIN_FLOAT_COUNT) {
        perry_context_set_float(context, (const darwin_float_state *)state);
        return KERN_SUCCESS;
    }
    return KERN_INVALID_ARGUMENT;
}

// MARK: - Threads and the task

// Whether a thread blocks the signal threads are suspended with: one of
// the host's own, as Mesa's and libdispatch's service threads are, which
// block every signal. They run none of the program's code, and can't be
// stopped.
static bool blocks_suspension(pid_t thread) {
    char path[64], line[256];
    snprintf(path, sizeof(path), "/proc/self/task/%d/status", thread);
    FILE *file = fopen(path, "r");
    if (!file)
        return false;
    unsigned long long blocked = 0;
    while (fgets(line, sizeof(line), file)) {
        if (strncmp(line, "SigBlk:", 7) == 0) {
            blocked = strtoull(line + 7, NULL, 16);
            break;
        }
    }
    fclose(file);
    return (blocked >> (SIGRTMIN + 4 - 1)) & 1;
}

/// The task's special ports: its bootstrap port (TASK_BOOTSTRAP_PORT, 4),
/// which is bootstrap_port's, and no others.
extern mach_port_t darwin_bootstrap_port_for_task __asm__("_bootstrap_port");
kern_return_t darwin_task_get_special_port(mach_port_t task, int which, mach_port_t *port)
    DARWIN_SYMBOL(task_get_special_port);
kern_return_t darwin_task_get_special_port(mach_port_t task, int which, mach_port_t *port) {
    (void)task;
    if (!port)
        return KERN_INVALID_ARGUMENT;
    *port = which == 4 ? darwin_bootstrap_port_for_task : 0;
    return KERN_SUCCESS;
}

/// host_request_notification(host, type, port): a message on the port when
/// the calendar changes (HOST_NOTIFY_CALENDAR_CHANGE, 0), which a clock asks
/// for. Taken; none is sent yet.
kern_return_t darwin_host_request_notification(mach_port_t host, int type, mach_port_t port)
    DARWIN_SYMBOL(host_request_notification);
kern_return_t darwin_host_request_notification(mach_port_t host, int type, mach_port_t port) {
    (void)host; (void)port;
    return type == 0 ? KERN_SUCCESS : KERN_INVALID_ARGUMENT;
}

/// Generated Mach message code's string copy: at most `length` bytes, the
/// last always a terminator, and how many were copied with it.
int darwin_mig_strncpy(char *destination, const char *source, int length) DARWIN_SYMBOL(mig_strncpy);
int darwin_mig_strncpy(char *destination, const char *source, int length) {
    if (length <= 0)
        return 0;
    int copied = 0;
    while (copied < length - 1 && source[copied]) {
        destination[copied] = source[copied];
        copied++;
    }
    destination[copied] = 0;
    return copied + 1;
}

/// The host's port for IOKit's kernel side, which Mac OS X's own IOKit asks
/// for: a null port, as there is none yet, so each request on it fails on
/// its own. Failing here instead makes CarbonCore refuse file paths.
kern_return_t darwin_host_get_io_master(mach_port_t host, mach_port_t *port) DARWIN_SYMBOL(host_get_io_master);
kern_return_t darwin_host_get_io_master(mach_port_t host, mach_port_t *port) {
    (void)host;
    if (!port)
        return KERN_INVALID_ARGUMENT;
    *port = 0;
    return KERN_SUCCESS;
}

// The process's threads, in memory vm_deallocate frees: those that can be
// suspended, which a garbage collector that lists them goes on to do to
// each.
kern_return_t darwin_task_threads(mach_port_t task, mach_port_t **list, uint32_t *count) DARWIN_SYMBOL(task_threads);
kern_return_t darwin_task_threads(mach_port_t task, mach_port_t **list, uint32_t *count) {
    (void)task;
    DIR *directory = opendir("/proc/self/task");
    if (!directory)
        return KERN_FAILURE;
    uint32_t capacity = 64, found = 0;
    mach_port_t *ports = malloc(capacity * sizeof(*ports));
    struct dirent *entry;
    while ((entry = readdir(directory))) {
        if (entry->d_name[0] < '0' || entry->d_name[0] > '9')
            continue;
        pid_t thread = (pid_t)atoi(entry->d_name);
        if (blocks_suspension(thread))
            continue;
        if (found == capacity)
            ports = realloc(ports, (capacity *= 2) * sizeof(*ports));
        ports[found++] = (mach_port_t)thread;
    }
    closedir(directory);
    uintptr_t address = 0;
    if (darwin_vm_allocate(TASK_PORT, &address, found * sizeof(*ports) + 1, 1) != KERN_SUCCESS) {
        free(ports);
        return KERN_RESOURCE_SHORTAGE;
    }
    memcpy((void *)address, ports, found * sizeof(*ports));
    free(ports);
    *list = (mach_port_t *)address;
    *count = found;
    return KERN_SUCCESS;
}

// THREAD_BASIC_INFO 3: times, a running or stopped state, the suspend count.
kern_return_t darwin_thread_info(mach_port_t port, int flavor, int32_t *info, uint32_t *count) DARWIN_SYMBOL(thread_info);
kern_return_t darwin_thread_info(mach_port_t port, int flavor, int32_t *info, uint32_t *count) {
    if (flavor != 3 || *count < 10)
        return KERN_INVALID_ARGUMENT;
    memset(info, 0, 10 * sizeof(int32_t));
    pthread_mutex_lock(&suspension_lock);
    suspension *entry = find_suspension((pid_t)port, 0);
    int suspended = entry ? entry->count : 0;
    pthread_mutex_unlock(&suspension_lock);
    info[6] = 1;                            // policy: POLICY_TIMESHARE
    info[7] = suspended ? 2 : 1;            // run_state: TH_STATE_STOPPED or RUNNING
    info[9] = suspended;                    // suspend_count
    *count = 10;
    return KERN_SUCCESS;
}

// TASK_VM_INFO 22's revisions grow by appending; the newest has 93
// natural_t's, the first 38 (up to phys_footprint).
enum { TASK_VM_INFO_FLAVOR = 22, TASK_VM_INFO_REV0_COUNT = 38, TASK_VM_INFO_MAX_COUNT = 93 };

// The process's virtual size, resident size and its peak, in bytes.
static void process_memory(uint64_t *virtual_size, uint64_t *resident, uint64_t *peak) {
    long pages = 0, resident_pages = 0;
    FILE *statm = fopen("/proc/self/statm", "r");
    if (statm) {
        if (fscanf(statm, "%ld %ld", &pages, &resident_pages) != 2)
            pages = resident_pages = 0;
        fclose(statm);
    }
    long page = sysconf(_SC_PAGESIZE);
    *virtual_size = (uint64_t)(pages * page);
    *resident = (uint64_t)(resident_pages * page);
    *peak = *resident;
    FILE *status = fopen("/proc/self/status", "r");
    if (status) {
        char line[256];
        unsigned long long kilobytes;
        while (fgets(line, sizeof(line), status))
            if (sscanf(line, "VmHWM: %llu kB", &kilobytes) == 1)
                *peak = kilobytes * 1024;
        fclose(status);
    }
}

// TASK_VM_INFO: the sizes, with the resident memory as the physical
// footprint (internal memory), which is what iOS limits a process by.
static kern_return_t task_vm_info(int32_t *info, uint32_t *count) {
    if (*count < TASK_VM_INFO_REV0_COUNT)
        return KERN_INVALID_ARGUMENT;
    uint32_t filled = *count < TASK_VM_INFO_MAX_COUNT ? *count : TASK_VM_INFO_MAX_COUNT;
    memset(info, 0, filled * sizeof(int32_t));
    uint64_t virtual_size, resident, peak;
    process_memory(&virtual_size, &resident, &peak);
    uint8_t *bytes = (uint8_t *)info;
    int32_t page = (int32_t)sysconf(_SC_PAGESIZE);
    memcpy(bytes + 0, &virtual_size, 8);        // virtual_size
    memcpy(bytes + 12, &page, 4);               // page_size
    memcpy(bytes + 16, &resident, 8);           // resident_size
    memcpy(bytes + 24, &peak, 8);               // resident_size_peak
    memcpy(bytes + 48, &resident, 8);           // internal
    memcpy(bytes + 56, &peak, 8);               // internal_peak
    memcpy(bytes + 144, &resident, 8);          // phys_footprint
    if (filled >= 42) {
        uint64_t min_address = 0x100000000, max_address = 0x1000000000000;
        memcpy(bytes + 152, &min_address, 8);
        memcpy(bytes + 160, &max_address, 8);
    }
    if (filled >= 44)
        memcpy(bytes + 168, &peak, 8);          // ledger_phys_footprint_peak
    *count = filled;
    return KERN_SUCCESS;
}

/// What the process may still allocate before the system would end it:
/// here the memory Linux counts as available.
size_t darwin_os_proc_available_memory(void) DARWIN_SYMBOL(os_proc_available_memory);
size_t darwin_os_proc_available_memory(void) {
    unsigned long long kilobytes = 0;
    FILE *meminfo = fopen("/proc/meminfo", "r");
    if (meminfo) {
        char line[256];
        while (fgets(line, sizeof(line), meminfo))
            if (sscanf(line, "MemAvailable: %llu kB", &kilobytes) == 1)
                break;
        fclose(meminfo);
    }
    return (size_t)(kilobytes * 1024);
}

uint64_t darwin_mach_absolute_time(void) DARWIN_SYMBOL(mach_absolute_time);
int darwin_mach_timebase_info(uint32_t info[2]) DARWIN_SYMBOL(mach_timebase_info);

// Nanoseconds as Mach time ticks, by the timebase mach_absolute_time uses.
static uint64_t nanoseconds_to_ticks(uint64_t nanoseconds) {
    uint32_t timebase[2] = { 1, 1 };
    darwin_mach_timebase_info(timebase);
    return nanoseconds / timebase[0] * timebase[1] + nanoseconds % timebase[0] * timebase[1] / timebase[0];
}

static uint64_t timeval_ticks(struct timeval time) {
    return nanoseconds_to_ticks((uint64_t)time.tv_sec * 1000000000u + (uint64_t)time.tv_usec * 1000u);
}

// The size of each rusage_info_v<n>: a 16-byte UUID, then 64-bit counters,
// each revision appending to the one before.
static const size_t rusage_info_sizes[] = { 96, 144, 160, 232, 296, 304, 464 };

/// proc_pid_rusage: this process's resource use, in the layout of the
/// flavor (RUSAGE_INFO_V0 to V6) asked for, with times in Mach ticks. The
/// CPU times, page-ins and child times come from getrusage, the memory from
/// /proc/self, the disk bytes from /proc/self/io; energy, wake-ups and the
/// QoS times are not counted, and stay 0. Other processes are not looked at.
int darwin_proc_pid_rusage(int pid, int flavor, void *buffer) DARWIN_SYMBOL(proc_pid_rusage);
int darwin_proc_pid_rusage(int pid, int flavor, void *buffer) {
    if (pid != 0 && pid != getpid()) {
        errno = ESRCH;
        return -1;
    }
    if (flavor < 0 || flavor >= (int)(sizeof(rusage_info_sizes) / sizeof(rusage_info_sizes[0])) || !buffer) {
        errno = EINVAL;
        return -1;
    }
    size_t size = rusage_info_sizes[flavor];
    uint64_t fields[(464 - 16) / 8] = { 0 };
    struct rusage self, children;
    getrusage(RUSAGE_SELF, &self);
    getrusage(RUSAGE_CHILDREN, &children);
    uint64_t virtual_size, resident, peak;
    process_memory(&virtual_size, &resident, &peak);
    uint64_t now = darwin_mach_absolute_time();

    // The start, from /proc/self/stat's start time in clock ticks since boot.
    uint64_t start = now;
    FILE *stat = fopen("/proc/self/stat", "r");
    if (stat) {
        char line[1024];
        if (fgets(line, sizeof(line), stat)) {
            // After the command's closing parenthesis, field 22 is the 20th.
            char *rest = strrchr(line, ')');
            unsigned long long started = 0;
            for (int field = 3; rest && field <= 22; field++) {
                rest = strchr(rest + 1, ' ');
                if (rest && field == 22)
                    started = strtoull(rest + 1, NULL, 10);
            }
            struct timespec boot;
            long hertz = sysconf(_SC_CLK_TCK);
            if (started && hertz > 0 && clock_gettime(CLOCK_BOOTTIME, &boot) == 0) {
                uint64_t uptime = (uint64_t)boot.tv_sec * 1000000000u + (uint64_t)boot.tv_nsec;
                uint64_t since_boot = started * (1000000000u / (uint64_t)hertz);
                if (uptime > since_boot) {
                    uint64_t age = nanoseconds_to_ticks(uptime - since_boot);
                    start = now > age ? now - age : 0;
                }
            }
        }
        fclose(stat);
    }

    uint64_t bytes_read = 0, bytes_written = 0;
    FILE *io = fopen("/proc/self/io", "r");
    if (io) {
        char line[128];
        unsigned long long value;
        while (fgets(line, sizeof(line), io)) {
            if (sscanf(line, "read_bytes: %llu", &value) == 1)
                bytes_read = value;
            else if (sscanf(line, "write_bytes: %llu", &value) == 1)
                bytes_written = value;
        }
        fclose(io);
    }

    // Indices count the 64-bit fields after the UUID.
    fields[0] = timeval_ticks(self.ru_utime);           // ri_user_time
    fields[1] = timeval_ticks(self.ru_stime);           // ri_system_time
    fields[4] = (uint64_t)self.ru_majflt;               // ri_pageins
    fields[6] = resident;                               // ri_resident_size
    fields[7] = resident;                               // ri_phys_footprint
    fields[8] = start;                                  // ri_proc_start_abstime
    fields[10] = timeval_ticks(children.ru_utime);      // ri_child_user_time
    fields[11] = timeval_ticks(children.ru_stime);      // ri_child_system_time
    fields[14] = (uint64_t)children.ru_majflt;          // ri_child_pageins
    fields[16] = bytes_read;                            // ri_diskio_bytesread
    fields[17] = bytes_written;                         // ri_diskio_byteswritten
    fields[18] = fields[0] + fields[1];                 // ri_cpu_time_qos_default
    fields[25] = fields[1];                             // ri_billed_system_time
    fields[27] = bytes_written;                         // ri_logical_writes
    fields[28] = peak;                                  // ri_lifetime_max_phys_footprint
    fields[33] = peak;                                  // ri_interval_max_phys_footprint

    memset(buffer, 0, 16);                              // ri_uuid
    memcpy((uint8_t *)buffer + 16, fields, size - 16);
    return 0;
}

// TASK_DYLD_INFO (17): where dyld's table of loaded images is. Perry has no
// dyld: the table is empty, and its dyld image is a Mach-O header with no
// load commands, which crash reporters walk to look for dyld's symbols and
// find none.
static const struct { uint32_t magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved; } no_dyld_header = {
    0xfeedfacf, 0x0100000c, 0, 7 /* MH_DYLINKER */, 0, 0, 0, 0
};
static struct {
    uint32_t version, infoArrayCount;
    const void *infoArray, *notification;
    uint8_t processDetachedFromSharedRegion, libSystemInitialized;
    const void *dyldImageLoadAddress;
    uint8_t rest[216];
} image_infos = { .version = 1, .libSystemInitialized = 1, .dyldImageLoadAddress = &no_dyld_header };

static kern_return_t task_dyld_info(int32_t *info, uint32_t *count) {
    if (*count < 5)
        return KERN_INVALID_ARGUMENT;
    uint64_t address = (uint64_t)(uintptr_t)&image_infos, size = sizeof(image_infos);
    memcpy(info, &address, 8);
    memcpy(info + 2, &size, 8);
    info[4] = 1; // TASK_DYLD_ALL_IMAGE_INFO_64
    *count = 5;
    return KERN_SUCCESS;
}

// MACH_TASK_BASIC_INFO 20 and TASK_BASIC_INFO_64 5: the memory used. On
// arm64 TASK_BASIC_INFO_64 is TASK_BASIC_INFO_64_2, 18, laid out as 5.
kern_return_t darwin_task_info(mach_port_t task, int flavor, int32_t *info, uint32_t *count) DARWIN_SYMBOL(task_info);
kern_return_t darwin_task_info(mach_port_t task, int flavor, int32_t *info, uint32_t *count) {
    (void)task;
    if (flavor == TASK_VM_INFO_FLAVOR)
        return task_vm_info(info, count);
    if (flavor == 17)
        return task_dyld_info(info, count);
    // TASK_AUDIT_TOKEN, 15: the audit token of this process, which Chromium
    // reads to check what kind of process it is: the user and group ids,
    // the process id, the audit session (the process's own) and its
    // version, which is 1 until it is run again.
    if (flavor == 15) {
        if (task != TASK_PORT || *count < 8)
            return KERN_INVALID_ARGUMENT;
        uint32_t token[8] = { getuid(), geteuid(), getegid(), getuid(), getgid(), (uint32_t)getpid(), (uint32_t)getsid(0), 1 };
        memcpy(info, token, sizeof(token));
        *count = 8;
        return KERN_SUCCESS;
    }
    if (flavor == 18)
        flavor = 5;
    // The words the flavor fills: a caller's count is the room it has, and
    // may be more than its buffer, as for a flavor it sized wrongly.
    uint32_t words = flavor == 20 ? 12 : 10;
    if ((flavor != 20 && flavor != 5) || *count < 10)
        return KERN_INVALID_ARGUMENT;
    long pages = 0, resident = 0;
    FILE *statm = fopen("/proc/self/statm", "r");
    if (statm) {
        if (fscanf(statm, "%ld %ld", &pages, &resident) != 2)
            pages = resident = 0;
        fclose(statm);
    }
    long page = sysconf(_SC_PAGESIZE);
    memset(info, 0, (*count < words ? *count : words) * sizeof(int32_t));
    if (flavor == 20) {
        // virtual_size, resident_size, resident_size_max (64-bit), then times.
        uint64_t values[3] = { (uint64_t)(pages * page), (uint64_t)(resident * page), (uint64_t)(resident * page) };
        memcpy(info, values, sizeof(values));
        *count = 12;
    } else {
        // suspend_count, then virtual and resident sizes (64-bit, packed).
        uint64_t values[2] = { (uint64_t)(pages * page), (uint64_t)(resident * page) };
        memcpy(info + 1, values, sizeof(values));
        *count = 10;
    }
    return KERN_SUCCESS;
}

// MARK: - Mach-O sections

static const void *find_section(const void *header, const char *segment, const char *section);

// The section's header in the image's load commands, or NULL.
const struct darwin_section_64 *darwin_getsectbynamefromheader_64(const void *header, const char *segment, const char *section) {
    if (!header)
        return NULL;
    return perry_macho_is64(header) ? find_section(header, segment, section) : NULL;
}

// A section's header, either size, by segment and section name.
static const void *find_section(const void *header, const char *segment, const char *section) {
    const uint8_t *command = perry_macho_commands(header);
    for (uint32_t i = 0; i < perry_macho_command_count(header); i++, command = perry_macho_next(command)) {
        perry_macho_segment found;
        if (!perry_macho_segment_at(command, &found) || strncmp(found.name, segment, 16) != 0)
            continue;
        for (uint32_t j = 0; j < found.section_count; j++) {
            uint64_t addr, size;
            const uint8_t *entry = perry_macho_section(&found, j, &addr, &size);
            if (strncmp((const char *)entry, section, 16) == 0)
                return entry;
        }
    }
    return NULL;
}

// MARK: - dlopen

// A handle names a library by install name; the program's own is NULL.
typedef struct library_handle {
    char *name;
    struct library_handle *next;
} library_handle;

// dlclose can receive a stale or foreign handle. Check membership before
// dereferencing it, and remove it before another thread can close it.
static pthread_mutex_t library_lock = PTHREAD_MUTEX_INITIALIZER;
static library_handle *open_libraries;

static __thread char *dl_error;

enum { DARWIN_RTLD_NEXT = -1, DARWIN_RTLD_DEFAULT = -2, DARWIN_RTLD_SELF = -3, DARWIN_RTLD_MAIN_ONLY = -5 };

// A bare name's file in a DYLD_LIBRARY_PATH directory, as dyld looks for
// it first: FNA games put their libraries in osx/ and name it there.
static char *library_path_file(const char *name) {
    const char *list = getenv("DYLD_LIBRARY_PATH");
    if (!list || strchr(name, '/'))
        return NULL;
    while (*list) {
        size_t length = strcspn(list, ":");
        char candidate[PATH_MAX];
        if (length && snprintf(candidate, sizeof(candidate), "%.*s/%s", (int)length, list, name) < (int)sizeof(candidate) &&
            access(candidate, F_OK) == 0)
            return realpath(candidate, NULL);
        list += length;
        if (*list == ':')
            list++;
    }
    return NULL;
}

void *darwin_dlopen(const char *path, int mode) DARWIN_SYMBOL(dlopen);
void *darwin_dlopen(const char *path, int mode) {
    (void)mode;
    // Flutter native assets name embedded frameworks as Kit.framework/Kit.
    // Use the executable's run paths for this form, preserving the install
    // name on the handle so dlsym can distinguish identically named exports.
    if (path && *path && *path != '/') {
        const char *suffix = strstr(path, ".framework/");
        size_t length = suffix ? (size_t)(suffix - path) : 0;
        const char *binary = suffix ? suffix + strlen(".framework/") : NULL;
        if (length && !memchr(path, '/', length) && strlen(binary) == length &&
            !strncmp(path, binary, length)) {
            char *install;
            if (asprintf(&install, "@rpath/%s", path) < 0)
                return NULL;
            void *handle = darwin_dlopen(install, mode);
            free(install);
            return handle;
        }
    }
    char *found = path ? library_path_file(path) : NULL;
    if (found) {
        void *handle = darwin_dlopen(found, mode);
        free(found);
        return handle;
    }
    // A bare name that isn't there, and isn't a system library's (those are
    // named "libc.dylib", and dyld finds them in /usr/lib), fails: Mono
    // tries "libCSteamworks" before "libCSteamworks.dylib", and keeps the
    // first that opens.
    // CoreCLR probes "name.dylib" before "libname.dylib". A suffix
    // alone does not identify a system library, and a spurious handle
    // stops the runtime from trying the prefixed file in the app.
    size_t length = path ? strlen(path) : 0;
    bool system_name = length > 9 && strncmp(path, "lib", 3) == 0 && strcmp(path + length - 6, ".dylib") == 0;
    if (length && !strchr(path, '/') && strcmp(path, "__Internal") != 0 &&
        !system_name && access(path, F_OK) != 0) {
        static __thread char message[PATH_MAX + 64];
        snprintf(message, sizeof(message), "dlopen(%s, 0x%04x): tried: '%s' (no such file)", path, mode, path);
        dl_error = message;
        return NULL;
    }
    library_handle *handle = calloc(1, sizeof(*handle));
    // The program, and libraries such as Mono's "__Internal" in it.
    if (path && *path && strcmp(path, "__Internal") != 0) {
        handle->name = strdup(path);
        // A Mach-O library of the app's own that isn't loaded yet is, with
        // what it links. Anything else is one of the system's, by name;
        // /usr/local holds none of them.
        bool system = strncmp(path, "/usr/", 5) == 0 && strncmp(path, "/usr/local/", 11) != 0;
        bool relative = strncmp(path, "@rpath/", 7) == 0;
        if ((path[0] == '/' || relative) && perry_system_load_library && !perry_system_load_library(path) &&
            strncmp(path, "/System/", 8) != 0 && !system &&
            strncmp(path, "/Library/", 9) != 0 && (relative || access(path, F_OK) != 0)) {
            // A file of the app's that isn't there fails, as Mono's probing
            // for "<assembly>.dylib" ahead-of-time code expects.
            static __thread char message[PATH_MAX + 64];
            snprintf(message, sizeof(message), "dlopen(%s, 0x%04x): tried: '%s' (no such file)", path, mode, path);
            dl_error = message;
            free(handle->name);
            free(handle);
            return NULL;
        }
    }
    pthread_mutex_lock(&library_lock);
    handle->next = open_libraries;
    open_libraries = handle;
    pthread_mutex_unlock(&library_lock);
    return handle;
}

// SoftLinking probes a null-terminated list and returns the first library
// actually provided by Perry or present in the Darwin root.
void *darwin_sl_dlopen(const char *const *paths, char **error) DARWIN_SYMBOL(_sl_dlopen);
void *darwin_sl_dlopen(const char *const *paths, char **error) {
    if (error)
        *error = NULL;

    const char *last = NULL;
    for (const char *const *candidate = paths; candidate && *candidate; ++candidate) {
        last = *candidate;
        if (perry_system_load_library && perry_system_load_library(last))
            return darwin_dlopen(last, 0x101 /* RTLD_LAZY | RTLD_FIRST */);
    }

    if (error && asprintf(error, "SoftLinking could not open %s", last ? last : "any library") < 0)
        *error = NULL;
    return NULL;
}

void *darwin_sl_dlopen_audited(const char *const *paths) DARWIN_SYMBOL(_sl_dlopen_audited);
void *darwin_sl_dlopen_audited(const char *const *paths) {
    return darwin_sl_dlopen(paths, NULL);
}

int darwin_dlclose(void *handle) DARWIN_SYMBOL(dlclose);
int darwin_dlclose(void *handle) {
    if ((intptr_t)handle < 0)
        return 0;
    if (!handle)
        return 0;
    pthread_mutex_lock(&library_lock);
    library_handle **link = &open_libraries;
    while (*link && *link != handle)
        link = &(*link)->next;
    library_handle *library = *link;
    if (library)
        *link = library->next;
    pthread_mutex_unlock(&library_lock);
    if (!library) {
        dl_error = "dlclose: invalid handle";
        return -1;
    }
    free(library->name);
    free(library);
    return 0;
}

const char *darwin_dlerror(void) DARWIN_SYMBOL(dlerror);
const char *darwin_dlerror(void) {
    char *error = dl_error;
    dl_error = NULL;
    return error;
}

// Whether an address is in the main executable's segments. A library's
// handle doesn't find the program's own symbols on Darwin: the program is
// none of the library's dependencies. (A game that exports its own
// SteamAPI_Init to wrap libsteam_api's would otherwise find itself.)
const void *darwin_NSGetMachExecuteHeader(void) DARWIN_SYMBOL(_NSGetMachExecuteHeader);
static bool in_main_executable(const void *address) {
    const void *header = darwin_NSGetMachExecuteHeader();
    if (!header || !address)
        return false;
    intptr_t slide = 0;
    const uint8_t *command = perry_macho_commands(header);
    for (uint32_t i = 0; i < perry_macho_command_count(header); i++, command = perry_macho_next(command)) {
        perry_macho_segment segment;
        if (perry_macho_segment_at(command, &segment) && strncmp(segment.name, "__TEXT", 16) == 0)
            slide = (intptr_t)header - (intptr_t)segment.vmaddr;
    }
    command = perry_macho_commands(header);
    for (uint32_t i = 0; i < perry_macho_command_count(header); i++, command = perry_macho_next(command)) {
        perry_macho_segment segment;
        if (!perry_macho_segment_at(command, &segment) || segment.vmsize == 0 || strncmp(segment.name, "__PAGEZERO", 16) == 0)
            continue;
        uintptr_t start = (uintptr_t)(segment.vmaddr + slide);
        if ((uintptr_t)address >= start && (uintptr_t)address < start + segment.vmsize)
            return true;
    }
    return false;
}

#if defined(__arm__)
// On armv7 a call from Darwin code that finds its stack misaligned reaches
// dlsym through perry_align_call (the loader's align_arm.S), which calls it
// with `blx r12`: the return address is then the trampoline's, and the
// program's own is the lr the trampoline pushed, above its saved r4, r5
// and r6, at the stack pointer r4 still holds. thunks_arm.S's _dlsym
// passes the return address and r4 here.
void *perry_dlsym_from(void *handle, const char *symbol, void *returned, const uint32_t *trampoline_frame);
static const void *dlsym_caller(void *returned, const uint32_t *frame) {
    const uint32_t *call = (const uint32_t *)((uintptr_t)returned & ~(uintptr_t)1) - 1;
    if (*call == 0xe12fff3c && frame)    // blx r12
        return (const void *)(uintptr_t)frame[3];
    return returned;
}
#define DLSYM_CALLER dlsym_caller(returned, trampoline_frame)
void *perry_dlsym_from(void *handle, const char *symbol, void *returned, const uint32_t *trampoline_frame) {
#else
void *darwin_dlsym(void *handle, const char *symbol) DARWIN_SYMBOL(dlsym);
#define DLSYM_CALLER __builtin_return_address(0)
void *darwin_dlsym(void *handle, const char *symbol) {
#endif
    if (!symbol || !perry_system_lookup)
        return NULL;
    size_t length = strlen(symbol);
    char *name = malloc(length + 2);
    name[0] = '_';
    memcpy(name + 1, symbol, length + 1);
    const char *library = (intptr_t)handle < 0 || !handle ? NULL : ((library_handle *)handle)->name;
    // RTLD_NEXT: what comes after the caller's own image, which may define
    // the symbol itself to wrap the one it is looking for.
    void *address = (intptr_t)handle == DARWIN_RTLD_NEXT && perry_system_lookup_after
        ? perry_system_lookup_after(DLSYM_CALLER, name) : perry_system_lookup(library, name);
    // A library's handle also finds what it re-exports and depends on, but
    // not the program's own symbols.
    if (!address && library) {
        address = perry_system_lookup(NULL, name);
        if (in_main_executable(address))
            address = NULL;
    }
    free(name);
    if (!address) {
        static __thread char message[256];
        snprintf(message, sizeof(message), "dlsym(%p, %s): symbol not found", handle, symbol);
        dl_error = message;
    }
    return address;
}

// MARK: - Hosts, exceptions and memory

// The host's basic information (HOST_BASIC_INFO, 1): its processors and
// memory, as the device PERRY_HW_MACHINE names reports them.
typedef struct {
    int32_t max_cpus, avail_cpus;
    uint32_t memory_size;
    int32_t cpu_type, cpu_subtype, cpu_threadtype, physical_cpu, physical_cpu_max, logical_cpu, logical_cpu_max;
    uint64_t max_mem;
} darwin_host_basic_info;

kern_return_t darwin_host_info(mach_port_t host, int flavor, int32_t *info, uint32_t *count) DARWIN_SYMBOL(host_info);
kern_return_t darwin_host_info(mach_port_t host, int flavor, int32_t *info, uint32_t *count) {
    (void)host;
    uint32_t words = sizeof(darwin_host_basic_info) / sizeof(int32_t);
    if (flavor != 1 || !info || !count || *count < words)
        return KERN_INVALID_ARGUMENT;
    long cpus = sysconf(_SC_NPROCESSORS_ONLN);
    uint64_t memory = (uint64_t)sysconf(_SC_PHYS_PAGES) * (uint64_t)sysconf(_SC_PAGESIZE);
    darwin_host_basic_info basic = {
        (int32_t)cpus, (int32_t)cpus, memory > UINT32_MAX ? UINT32_MAX : (uint32_t)memory,
        PERRY_CPU_TYPE, PERRY_CPU_SUBTYPE, 0, (int32_t)cpus, (int32_t)cpus, (int32_t)cpus, (int32_t)cpus, memory,
    };
    memcpy(info, &basic, sizeof(basic));
    *count = words;
    return KERN_SUCCESS;
}

/// The host's processors, one record each in new pages the caller
/// deallocates: PROCESSOR_BASIC_INFO (1), five words of type, subtype,
/// running, slot and master; PROCESSOR_CPU_LOAD_INFO (2), four tick counts
/// (user, system, idle, nice) from /proc/stat.
kern_return_t darwin_host_processor_info(mach_port_t host, int flavor, uint32_t *processor_count, int32_t **info,
                                         uint32_t *info_count) DARWIN_SYMBOL(host_processor_info);
kern_return_t darwin_host_processor_info(mach_port_t host, int flavor, uint32_t *processor_count, int32_t **info,
                                         uint32_t *info_count) {
    (void)host;
    uint32_t words = flavor == 1 ? 5 : flavor == 2 ? 4 : 0;
    if (!words || !processor_count || !info || !info_count)
        return KERN_INVALID_ARGUMENT;
    long configured = sysconf(_SC_NPROCESSORS_CONF);
    uint32_t cpus = configured > 0 ? (uint32_t)configured : 1;
    uintptr_t pages = 0;
    kern_return_t result = darwin_vm_allocate(TASK_PORT, &pages, cpus * words * sizeof(int32_t), 1);
    if (result != KERN_SUCCESS)
        return result;
    int32_t *records = (int32_t *)pages;
    if (flavor == 1) {
        for (uint32_t i = 0; i < cpus; i++) {
            int32_t *r = records + i * 5;
            r[0] = PERRY_CPU_TYPE, r[1] = PERRY_CPU_SUBTYPE, r[2] = 1, r[3] = (int32_t)i, r[4] = i == 0;
        }
    } else {
        FILE *stat = fopen("/proc/stat", "r");
        char line[512];
        while (stat && fgets(line, sizeof(line), stat)) {
            unsigned cpu;
            unsigned long long user, nice, system, idle;
            if (sscanf(line, "cpu%u %llu %llu %llu %llu", &cpu, &user, &nice, &system, &idle) == 5 && cpu < cpus) {
                int32_t *r = records + cpu * 4;
                r[0] = (int32_t)(uint32_t)user, r[1] = (int32_t)(uint32_t)system;
                r[2] = (int32_t)(uint32_t)idle, r[3] = (int32_t)(uint32_t)nice;
            }
        }
        if (stat)
            fclose(stat);
    }
    *processor_count = cpus;
    *info = records;
    *info_count = cpus * words;
    return KERN_SUCCESS;
}

// Exception ports: there are none, and none can be set. Crash reporters
// that find so fall back to signal handlers.
kern_return_t darwin_task_get_exception_ports(mach_port_t task, uint32_t mask, uint32_t *masks, uint32_t *count,
                                              mach_port_t *ports, int *behaviors, int *flavors)
    DARWIN_SYMBOL(task_get_exception_ports);
kern_return_t darwin_task_get_exception_ports(mach_port_t task, uint32_t mask, uint32_t *masks, uint32_t *count,
                                              mach_port_t *ports, int *behaviors, int *flavors) {
    (void)task, (void)mask, (void)masks, (void)ports, (void)behaviors, (void)flavors;
    if (count)
        *count = 0;
    return KERN_SUCCESS;
}

kern_return_t darwin_thread_get_exception_ports(mach_port_t thread, uint32_t mask, uint32_t *masks, uint32_t *count,
                                                mach_port_t *ports, int *behaviors, int *flavors)
    DARWIN_SYMBOL(thread_get_exception_ports);
kern_return_t darwin_thread_get_exception_ports(mach_port_t thread, uint32_t mask, uint32_t *masks, uint32_t *count,
                                                mach_port_t *ports, int *behaviors, int *flavors) {
    return darwin_task_get_exception_ports(thread, mask, masks, count, ports, behaviors, flavors);
}

#define MACH_FAILS(name, ...) \
    kern_return_t darwin_##name(__VA_ARGS__) DARWIN_SYMBOL(name); \
    kern_return_t darwin_##name(__VA_ARGS__) { return KERN_FAILURE; }

MACH_FAILS(exception_raise, mach_port_t port, mach_port_t thread, mach_port_t task, int exception, void *code, uint32_t count)
MACH_FAILS(exception_raise_state, mach_port_t port, int exception, void *code, uint32_t count, int *flavor,
           void *old_state, uint32_t old_count, void *new_state, uint32_t *new_count)
MACH_FAILS(exception_raise_state_identity, mach_port_t port, mach_port_t thread, mach_port_t task, int exception,
           void *code, uint32_t count, int *flavor, void *old_state, uint32_t old_count, void *new_state, uint32_t *new_count)

// No ports can be made: there is no Mach IPC.
// Ports within the process: mach_port_allocate (or mach_port_construct)
// makes a port with a queue of messages, which mach_msg sends to and
// receives from, waiting as long as the timeout says. Messages are copied
// whole; port and memory descriptors in them are not carried (they arrive
// as written). Nothing outside the process can reach a port. A port set
// (MACH_PORT_RIGHT_PORT_SET) holds no messages: receiving from it takes the
// next from any port moved into it. Exception ports can be set on the task
// and its threads, and are never raised. Crash reporters start their
// exception servers this way (PLCrashReporter's waits on a set of its
// server port and a notify port, which stops it), and Chromium's
// WaitableEvent signals and waits on a port. Any other name names nothing.
#define PORTS_MAX 16384
#define PORT_QUEUE_MAX 64

struct port_message { uint32_t size; uint8_t *bytes; uint32_t sender_pid; };

struct port {
    mach_port_t name;
    bool live;
    /// A port set, and the set a port is in (0 for none).
    bool set;
    bool importance_receiver;
    mach_port_t member_of;
    uint32_t limit;
    /// A memory entry (not a queue): the file that holds its memory, or -1.
    int memory_fd;
    uint64_t memory_size;
    /// What a memory entry allows its mappings: VM_PROT_READ 1, WRITE 2, EXECUTE 4.
    int memory_protection;
    /// How other processes name the port: this process's own receive port
    /// by `serial`; a stub of another process's by its pid and that port's
    /// serial there.
    uint32_t serial, remote_pid, remote_serial;
    int32_t task_role;
    /// A fileport (fileport_makeport): the descriptor it stands for, or -1.
    int file_fd;
    /// Extra send rights for a fileport or named memory entry.
    uint32_t send_refs;
    uint32_t count, head;
    bool is_timer, timer_armed;
    uint64_t timer_deadline;
    /// The sequence number of the message at the head: how many were taken.
    uint32_t sequence;
    struct port_message queue[PORT_QUEUE_MAX];
};

static pthread_mutex_t ports_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ports_changed = PTHREAD_COND_INITIALIZER;
static struct port ports[PORTS_MAX];
static uint32_t ports_made;

// The port a name names, under the lock; NULL for none.
static struct port *find_port(mach_port_t name) {
    // A name is its port's index, from 0x100, over a generation.
    uint32_t index = (name >> 8) - 0x100;
    return name && index < ports_made && ports[index].live && ports[index].name == name ? &ports[index] : NULL;
}

// A task port sent by a helper is represented by a local stub. Keep the
// requested category on that stub, without changing Linux scheduling.
#define TASK_PORT_SERIAL UINT32_MAX
static int32_t self_role = 1; // TASK_FOREGROUND_APPLICATION

// Called with ports_lock held.
static int32_t *task_role_locked(mach_port_t task) {
    if (task == TASK_PORT)
        return &self_role;
    struct port *port = find_port(task);
    return port && port->remote_pid && port->remote_serial == TASK_PORT_SERIAL ? &port->task_role : NULL;
}

// Only a task port identifies a process. An ordinary remote send right
// can have the same owner but cannot stand in for the task.
kern_return_t darwin_pid_for_task(mach_port_t task, int *pid) DARWIN_SYMBOL(pid_for_task);
kern_return_t darwin_pid_for_task(mach_port_t task, int *pid) {
    if (!pid) return KERN_FAILURE;
    if (task == TASK_PORT) {
        *pid = getpid();
        return KERN_SUCCESS;
    }
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(task);
    uint32_t remote = port && port->remote_serial == TASK_PORT_SERIAL ? port->remote_pid : 0;
    pthread_mutex_unlock(&ports_lock);
    if (!remote || remote > INT_MAX) return KERN_FAILURE;
    *pid = (int)remote;
    return KERN_SUCCESS;
}

kern_return_t darwin_task_policy_set(mach_port_t task, int flavor, const int32_t *policy, uint32_t count)
    DARWIN_SYMBOL(task_policy_set);
kern_return_t darwin_task_policy_set(mach_port_t task, int flavor, const int32_t *policy, uint32_t count) {
    // Other local policies and TASK_SUPPRESSION_POLICY (3) are hints.
    if (flavor != 1 && task == TASK_PORT)
        return KERN_SUCCESS;
    if (!policy || !count || (flavor != 1 && flavor != 3))
        return KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&ports_lock);
    int32_t *role = task_role_locked(task);
    if (role && flavor == 1)
        *role = policy[0];
    pthread_mutex_unlock(&ports_lock);
    return role ? KERN_SUCCESS : KERN_INVALID_ARGUMENT;
}

kern_return_t darwin_task_policy_get(mach_port_t task, int flavor, int32_t *policy, uint32_t *count, int32_t *get_default)
    DARWIN_SYMBOL(task_policy_get);
kern_return_t darwin_task_policy_get(mach_port_t task, int flavor, int32_t *policy, uint32_t *count, int32_t *get_default) {
    if (flavor != 1 || !policy || !count || *count < 1)
        return KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&ports_lock);
    int32_t *role = task_role_locked(task);
    if (role)
        policy[0] = get_default && *get_default ? 1 : *role;
    pthread_mutex_unlock(&ports_lock);
    if (!role)
        return KERN_INVALID_ARGUMENT;
    *count = 1;
    return KERN_SUCCESS;
}

static bool is_port(mach_port_t name) {
    pthread_mutex_lock(&ports_lock);
    bool found = find_port(name) != NULL;
    pthread_mutex_unlock(&ports_lock);
    return found;
}

static uint32_t port_serials;

// A port's serial among processes: this process's count mixed with its pid,
// so a receive right moved here keeps its serial and finds none of this
// process's with it.
static uint32_t next_port_serial(void) {
    uint32_t serial = 0;
    while (serial == 0 || serial == TASK_PORT_SERIAL)
        serial = (uint32_t)getpid() * 0x9E3779B1u + (++port_serials) * 0x85EBCA6Bu;
    return serial;
}
// How many messages have been taken from ports, for waits that look for a
// port to be read.
static uint64_t ports_taken;

// Makes a port, with the ports lock held.
static kern_return_t make_port_locked(uint32_t limit, bool set, mach_port_t *name) {
    uint32_t index = 0;
    while (index < ports_made && ports[index].live)
        index++;
    if (index == PORTS_MAX) {
        if (name)
            *name = 0;
        return KERN_RESOURCE_SHORTAGE;
    }
    if (index == ports_made)
        ports_made++;
    struct port *port = &ports[index];
    // Names as Darwin's look: an index and a generation, never 0 or ~0.
    uint32_t generation = ((port->name & 0xff) + 4) & 0xfc;
    *port = (struct port){ .name = ((index + 0x100) << 8) | generation | 3, .live = true, .set = set, .memory_fd = -1, .file_fd = -1,
                           .serial = next_port_serial(),
                           .limit = limit ? (limit < PORT_QUEUE_MAX ? limit : PORT_QUEUE_MAX) : 5 };
    if (name)
        *name = port->name;
    return KERN_SUCCESS;
}

static kern_return_t make_port(uint32_t limit, bool set, mach_port_t *name) {
    pthread_mutex_lock(&ports_lock);
    kern_return_t result = make_port_locked(limit, set, name);
    pthread_mutex_unlock(&ports_lock);
    return result;
}

// Maps the memory entry file `fd` over [start, start + length) in place of
// what is there, each mapped part keeping its protection: an entry of code
// (PLCrashReporter makes one of each image's Mach-O header, which shares a
// page with its first functions) must stay executable. Each part is replaced
// by one mmap, so no page is ever without its protection.
static bool map_in_place(int fd, uintptr_t start, uintptr_t length) {
    struct part { uintptr_t start, end; int protection; } *parts = NULL;
    size_t count = 0, room = 0;
    FILE *maps = fopen("/proc/self/maps", "r");
    if (!maps)
        return false;
    char line[512];
    bool ok = true;
    while (ok && fgets(line, sizeof(line), maps)) {
        unsigned long from, to;
        char perms[5];
        if (sscanf(line, "%lx-%lx %4s", &from, &to, perms) != 3 || to <= start || from >= start + length)
            continue;
        if (count == room) {
            room = room ? room * 2 : 8;
            struct part *grown = realloc(parts, room * sizeof(*parts));
            if (!grown) {
                ok = false;
                break;
            }
            parts = grown;
        }
        parts[count++] = (struct part){
            .start = from > start ? from : start,
            .end = to < start + length ? to : start + length,
            .protection = (perms[0] == 'r' ? PROT_READ : 0) | (perms[1] == 'w' ? PROT_WRITE : 0) |
                          (perms[2] == 'x' ? PROT_EXEC : 0),
        };
    }
    fclose(maps);
    for (size_t i = 0; ok && i < count; i++) {
        ok = mmap((void *)parts[i].start, parts[i].end - parts[i].start, parts[i].protection, MAP_SHARED | MAP_FIXED,
                  fd, (off_t)(parts[i].start - start)) != MAP_FAILED;
    }
    free(parts);
    return ok && count > 0;
}

// Memory entries, the named memory objects Chromium's shared memory regions
// are: the memory is a file (memfd) that mach_vm_map maps shared, so a
// region and its mappings see the same pages. A new entry
// (MAP_MEM_NAMED_CREATE, 0x20000) is zero memory of the size asked; else the
// entry is of the task's memory at `offset`, which is replaced by a shared
// mapping of a file holding what it held, with the protection it had. Sizes
// are of whole pages. A port sent to another process carries the backing file.
kern_return_t darwin_mach_make_memory_entry_64(mach_port_t task, uint64_t *size, uint64_t offset, int permission,
                                               mach_port_t *entry, mach_port_t parent)
    DARWIN_SYMBOL(mach_make_memory_entry_64);
kern_return_t darwin_mach_make_memory_entry_64(mach_port_t task, uint64_t *size, uint64_t offset, int permission,
                                               mach_port_t *entry, mach_port_t parent) {
    (void)task;
    if (!size || !entry)
        return KERN_INVALID_ARGUMENT;
    uint64_t page = (uint64_t)sysconf(_SC_PAGESIZE);
    uint64_t whole = (*size + page - 1) & ~(page - 1);
    int protection = permission & 7;
    if (parent != 0) {
        // An entry of another entry's memory, with the protection asked for
        // (read-only, for a region's read-only handle) within the parent's.
        pthread_mutex_lock(&ports_lock);
        struct port *other = find_port(parent);
        int other_fd = other ? other->memory_fd : -1;
        uint64_t other_size = other ? other->memory_size : 0;
        int other_protection = other ? other->memory_protection : 0;
        int fd = other_fd >= 0 && !(protection & ~other_protection) ? fcntl(other_fd, F_DUPFD_CLOEXEC, 0) : -1;
        pthread_mutex_unlock(&ports_lock);
        if (other_fd < 0)
            return KERN_INVALID_ARGUMENT;
        if (protection & ~other_protection)
            return 2;    // KERN_PROTECTION_FAILURE
        if (fd < 0)
            return KERN_RESOURCE_SHORTAGE;
        mach_port_t name;
        kern_return_t made = make_port(0, false, &name);
        if (made != KERN_SUCCESS) {
            close(fd);
            return made;
        }
        pthread_mutex_lock(&ports_lock);
        struct port *port = find_port(name);
        port->memory_fd = fd;
        port->memory_size = other_size;
        port->memory_protection = protection ? protection : other_protection;
        pthread_mutex_unlock(&ports_lock);
        *size = other_size;
        *entry = name;
        return KERN_SUCCESS;
    }
    if (whole == 0)
        return KERN_INVALID_ARGUMENT;
    bool create = (permission & 0x20000) != 0;
    int fd = (int)syscall(SYS_memfd_create, "perry-memory-entry", 1U /* MFD_CLOEXEC */);
    if (fd < 0)
        return KERN_RESOURCE_SHORTAGE;
    if (ftruncate(fd, (off_t)whole) != 0) {
        close(fd);
        return KERN_RESOURCE_SHORTAGE;
    }
    if (!create) {
        // The memory as it is, then in place the file's.
        uint64_t start = offset & ~(page - 1);
        whole = (offset + *size + page - 1 - start) & ~(page - 1);
        if (ftruncate(fd, (off_t)whole) != 0 || pwrite(fd, (const void *)(uintptr_t)start, whole, 0) != (ssize_t)whole ||
            !map_in_place(fd, (uintptr_t)start, (uintptr_t)whole)) {
            close(fd);
            return KERN_INVALID_ADDRESS;
        }
    }
    mach_port_t name;
    kern_return_t made = make_port(0, false, &name);
    if (made != KERN_SUCCESS) {
        close(fd);
        return made;
    }
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    port->memory_fd = fd;
    port->memory_size = whole;
    port->memory_protection = protection ? protection : 3;
    pthread_mutex_unlock(&ports_lock);
    *size = whole;
    *entry = name;
    return KERN_SUCCESS;
}

static kern_return_t map_entry(uint64_t *address, uint64_t size, int flags, mach_port_t object, uint64_t offset, int copy,
                               int protection, int maximum) {
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(object);
    // Keep the backing file alive if another thread drops the last right during mmap.
    int backing = port ? port->memory_fd : -1;
    int fd = backing >= 0 ? fcntl(backing, F_DUPFD_CLOEXEC, 0) : -1;
    uint64_t available = port ? port->memory_size : 0;
    int allowed = port ? port->memory_protection : 0;
    pthread_mutex_unlock(&ports_lock);
    if (fd < 0)
        return backing < 0 ? KERN_INVALID_ARGUMENT : KERN_RESOURCE_SHORTAGE;
    if (offset > available || size > available - offset) {
        close(fd);
        return KERN_INVALID_ARGUMENT;
    }
    if ((protection | maximum) & ~allowed & 7) {
        close(fd);
        return 17;    // KERN_INVALID_RIGHT
    }
    int linux_protection = protection & (PROT_READ | PROT_WRITE | PROT_EXEC);
    int sharing = copy ? MAP_PRIVATE : MAP_SHARED;
    void *memory;
    if (flags & 1) {
        // On a Darwin page: a program rounds the address down to one to
        // unmap it, and would take what is before it too.
        memory = perry_map_pages((size_t)size, linux_protection, sharing, fd, (off_t)offset);
    } else {
        void *hint = (void *)(uintptr_t)*address;
        memory = mmap(hint, (size_t)size, linux_protection,
                      sharing | ((flags & 0x4000) ? MAP_FIXED : MAP_FIXED_NOREPLACE), fd, (off_t)offset);
    }
    int error = errno;
    close(fd);
    if (memory == MAP_FAILED)
        return error == EEXIST ? KERN_NO_SPACE : KERN_RESOURCE_SHORTAGE;
    if (!(flags & 1) && memory != (void *)(uintptr_t)*address) {
        munmap(memory, (size_t)size);
        return KERN_NO_SPACE;
    }
    *address = (uintptr_t)memory;
    return KERN_SUCCESS;
}

kern_return_t darwin_mach_port_allocate(mach_port_t task, int right, mach_port_t *name) DARWIN_SYMBOL(mach_port_allocate);
kern_return_t darwin_mach_port_allocate(mach_port_t task, int right, mach_port_t *name) {
    (void)task;
    return make_port(0, right == 3, name);    // MACH_PORT_RIGHT_PORT_SET
}

// mach_port_options_t: flags, then the queue limit.
kern_return_t darwin_mach_port_construct(mach_port_t task, const uint32_t *options, uint64_t context, mach_port_t *name)
    DARWIN_SYMBOL(mach_port_construct);
kern_return_t darwin_mach_port_construct(mach_port_t task, const uint32_t *options, uint64_t context, mach_port_t *name) {
    (void)task, (void)context;
    return make_port(options ? options[1] : 0, false, name);
}

enum { PORT_LIMITS_INFO = 1, PORT_RECEIVE_STATUS = 2, PORT_IMPORTANCE_RECEIVER = 5 };

// A local receive right, with ports_lock held.
static kern_return_t receive_port_error(const struct port *port) {
    if (!port) return 15; // KERN_INVALID_NAME
    if (port->set || port->memory_fd >= 0 || port->file_fd >= 0 || port->remote_pid)
        return 17; // KERN_INVALID_RIGHT
    return KERN_SUCCESS;
}

kern_return_t darwin_mach_port_get_attributes(mach_port_t task, mach_port_t name, int flavor,
                                              uint32_t *attributes, uint32_t *count)
    DARWIN_SYMBOL(mach_port_get_attributes);
kern_return_t darwin_mach_port_get_attributes(mach_port_t task, mach_port_t name, int flavor,
                                              uint32_t *attributes, uint32_t *count) {
    (void)task;
    if (!attributes || !count || (flavor != PORT_LIMITS_INFO && flavor != PORT_RECEIVE_STATUS))
        return KERN_INVALID_ARGUMENT;
    uint32_t words = flavor == PORT_LIMITS_INFO ? 1 : 10;
    if (*count < words) return KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    kern_return_t result = receive_port_error(port);
    if (result == KERN_SUCCESS) {
        if (flavor == PORT_LIMITS_INFO) {
            attributes[0] = port->limit;
        } else {
            // mach_port_status_t: Perry keeps send rights available and
            // does not track make-send counts or notification requests.
            uint32_t status[10] = {
                port->member_of != 0, port->sequence, 0, port->limit, port->count,
                0, 1, 0, 0, port->importance_receiver ? 0x08u : 0
            };
            memcpy(attributes, status, sizeof status);
        }
        *count = words;
    }
    pthread_mutex_unlock(&ports_lock);
    return result;
}

kern_return_t darwin_mach_port_set_attributes(mach_port_t task, mach_port_t name, int flavor,
                                              const uint32_t *attributes, uint32_t count)
    DARWIN_SYMBOL(mach_port_set_attributes);
kern_return_t darwin_mach_port_set_attributes(mach_port_t task, mach_port_t name, int flavor,
                                              const uint32_t *attributes, uint32_t count) {
    (void)task;
    // MACH_PORT_LIMITS_INFO, of at least MACH_PORT_LIMITS_INFO_COUNT (1)
    // words: Darwin takes a larger count, as libxev's byte count (4) is.
    if (flavor != PORT_IMPORTANCE_RECEIVER && (flavor != PORT_LIMITS_INFO || !attributes || count < 1))
        return KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    kern_return_t result = receive_port_error(port);
    if (result == KERN_SUCCESS && flavor == PORT_IMPORTANCE_RECEIVER) {
        // This attribute has no payload. Record the donation flag for
        // receive status; the host scheduler does not use Mach priorities.
        port->importance_receiver = true;
    } else if (result == KERN_SUCCESS) {
        port->limit = attributes[0] < PORT_QUEUE_MAX ? attributes[0] : PORT_QUEUE_MAX;
        pthread_cond_broadcast(&ports_changed);
    }
    pthread_mutex_unlock(&ports_lock);
    return result;
}

static void unpublish_port(mach_port_t name);

static void destroy_port_locked(mach_port_t name);

// A local COPY_SEND descriptor keeps the same name in the receiver.
// The queue owns that extra reference until it hands the message over.
// A MOVE_SEND already transfers an existing reference.
static void queued_memory_rights(uint8_t *bytes, uint32_t size, bool discard) {
    if (size < 28 || !(bytes[3] & 0x80))
        return;
    uint32_t count;
    memcpy(&count, bytes + 24, sizeof(count));
    for (uint32_t offset = 28; count && size - offset >= 12; count--) {
        uint8_t *descriptor = bytes + offset;
        if (descriptor[11] != 0) {
            if (size - offset < 16) break;
            offset += 16;
            continue;
        }
        mach_port_t name;
        memcpy(&name, descriptor, sizeof(name));
        struct port *entry = find_port(name);
        if (entry && entry->memory_fd >= 0) {
            if (!discard && descriptor[10] == 19) {
                entry->send_refs++;
                descriptor[10] = 17;
            } else if (discard && descriptor[10] == 17) {
                if (entry->send_refs) entry->send_refs--;
                else destroy_port_locked(name);
            }
        }
        offset += 12;
    }
}

static void destroy_port_locked(mach_port_t name) {
    struct port *port = find_port(name);
    if (port) {
        unpublish_port(name);
        port->live = false;
        for (uint32_t i = 0; i < port->count; i++) {
            struct port_message *message = &port->queue[(port->head + i) % PORT_QUEUE_MAX];
            queued_memory_rights(message->bytes, message->size, true);
            free(message->bytes);
        }
        if (port->memory_fd >= 0)
            close(port->memory_fd);
        port->memory_fd = -1;
        if (port->file_fd >= 0)
            close(port->file_fd);
        port->file_fd = -1;
        // A set's ports leave it; a port leaves its set.
        for (uint32_t i = 0; port->set && i < ports_made; i++)
            if (ports[i].member_of == name)
                ports[i].member_of = 0;
        port->member_of = 0;
        pthread_cond_broadcast(&ports_changed);
    }
}

static void destroy_port(mach_port_t name) {
    pthread_mutex_lock(&ports_lock);
    destroy_port_locked(name);
    pthread_mutex_unlock(&ports_lock);
}

kern_return_t darwin_mach_port_destruct(mach_port_t task, mach_port_t name, int delta, uint64_t guard)
    DARWIN_SYMBOL(mach_port_destruct);
kern_return_t darwin_mach_port_destruct(mach_port_t task, mach_port_t name, int delta, uint64_t guard) {
    (void)task, (void)delta, (void)guard;
    if (!is_port(name))
        return 15;    // KERN_INVALID_NAME
    destroy_port(name);
    return KERN_SUCCESS;
}

// Fileports and named memory entries have only send rights. Closing the
// last one releases the descriptor without unmapping any existing views.
static void add_send_rights(mach_port_t name, int delta) {
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    if (port && (port->file_fd >= 0 || port->memory_fd >= 0)) {
        if (delta < 0 && port->send_refs < 0u - (uint32_t)delta)
            destroy_port_locked(name);
        else
            port->send_refs += (uint32_t)delta;
    }
    pthread_mutex_unlock(&ports_lock);
}

// The port a receive takes a message from, under the lock: the port if it
// has one, or for a set the first of its ports that has; NULL for none yet.
static struct port *ready_port(struct port *port) {
    if (!port->set)
        return port->count ? port : NULL;
    for (uint32_t i = 0; i < ports_made; i++)
        if (ports[i].live && ports[i].member_of == port->name && ports[i].count)
            return &ports[i];
    return NULL;
}

// MARK: - Ports among processes

// A port of another process is named here by a stub: a port that holds that
// process's pid and the serial it numbers the port with. A message to a stub
// is sent as a datagram to the socket the process listens on (named by its
// pid, in the abstract namespace), and one that arrives there is queued on
// the port with the serial it names. The ports a message carries (in its
// reply field and its port descriptors) go as references, which become stubs
// of that process's; memory entries go as their files, passed as descriptors.
// Messages with other kinds of descriptor can't be sent to another process.
enum { WIRE_MAGIC = 0x50524d31, WIRE_REFS_MAX = 16, WIRE_FDS_MAX = 16, WIRE_MESSAGE_MAX = 1 << 20, WIRE_MEMORY_MAX = 32 << 20 };

struct wire_ref { uint32_t pid, serial, kind; uint32_t fd_index; uint64_t size; };
struct wire_head { uint32_t magic, dest_serial, sender_pid, size, ref_count, reply_ref; };

static int ipc_socket = -1;
static pthread_once_t ipc_once = PTHREAD_ONCE_INIT;

static socklen_t ipc_address(struct sockaddr_un *address, uint32_t pid) {
    memset(address, 0, sizeof(*address));
    address->sun_family = AF_UNIX;
    int length = snprintf(address->sun_path + 1, sizeof(address->sun_path) - 1, "perry-mach-%u", pid);
    return (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + length);
}

static void ipc_deliver(uint8_t *packet, size_t length, int *fds, int fd_count);

static void *ipc_serve(void *unused) {
    (void)unused;
    size_t capacity = sizeof(struct wire_head) + WIRE_REFS_MAX * sizeof(struct wire_ref) + WIRE_MESSAGE_MAX + WIRE_MEMORY_MAX;
    uint8_t *packet = malloc(capacity);
    for (;;) {
        char control[CMSG_SPACE(sizeof(int) * WIRE_FDS_MAX)];
        struct iovec vector = { packet, capacity };
        struct msghdr message = { .msg_iov = &vector, .msg_iovlen = 1, .msg_control = control, .msg_controllen = sizeof(control) };
        ssize_t length = recvmsg(ipc_socket, &message, MSG_CMSG_CLOEXEC);
        if (length < 0) {
            if (errno == EINTR)
                continue;
            break;
        }
        int fds[WIRE_FDS_MAX], fd_count = 0;
        for (struct cmsghdr *c = CMSG_FIRSTHDR(&message); c; c = CMSG_NXTHDR(&message, c)) {
            if (c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS)
                continue;
            int count = (int)((c->cmsg_len - CMSG_LEN(0)) / sizeof(int));
            for (int i = 0; i < count && fd_count < WIRE_FDS_MAX; i++)
                memcpy(&fds[fd_count++], CMSG_DATA(c) + i * sizeof(int), sizeof(int));
        }
        ipc_deliver(packet, (size_t)length, fds, fd_count);
    }
    return NULL;
}

static void ipc_start_once(void) {
    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return;
    struct sockaddr_un address;
    socklen_t length = ipc_address(&address, (uint32_t)getpid());
    int buffer = 4 << 20;
    if (setsockopt(fd, SOL_SOCKET, SO_RCVBUFFORCE, &buffer, sizeof(buffer)) != 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &buffer, sizeof(buffer));
    if (setsockopt(fd, SOL_SOCKET, SO_SNDBUFFORCE, &buffer, sizeof(buffer)) != 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &buffer, sizeof(buffer));
    if (bind(fd, (struct sockaddr *)&address, length) != 0) {
        close(fd);
        return;
    }
    ipc_socket = fd;
    pthread_t thread;
    pthread_attr_t attributes;
    pthread_attr_init(&attributes);
    pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
    pthread_create(&thread, &attributes, ipc_serve, NULL);
    pthread_attr_destroy(&attributes);
}

// The socket other processes send to, listening from now on.
static bool ipc_start(void) {
    pthread_once(&ipc_once, ipc_start_once);
    return ipc_socket >= 0;
}

// The port a name is for others: its process and serial; for a memory
// entry, the file, which `fds` takes.
static bool ipc_describe(mach_port_t name, struct wire_ref *ref, int *fds, int *fd_count) {
    bool found = false;
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    if (port && !port->set) {
        memset(ref, 0, sizeof(*ref));
        if (port->memory_fd >= 0 || port->file_fd >= 0) {
            // The port may be deallocated between unlocking here and sendmsg.
            bool memory = port->memory_fd >= 0;
            int backing = memory ? port->memory_fd : port->file_fd;
            int fd = *fd_count < WIRE_FDS_MAX ? fcntl(backing, F_DUPFD_CLOEXEC, 0) : -1;
            if (fd >= 0) {
                ref->kind = memory ? 1 : 3;
                if (memory) {
                    ref->size = port->memory_size;
                    ref->serial = (uint32_t)port->memory_protection;
                }
                ref->fd_index = (uint32_t)*fd_count;
                fds[(*fd_count)++] = fd;
                found = true;
            }
        } else {
            ref->pid = port->remote_pid ? port->remote_pid : (uint32_t)getpid();
            ref->serial = port->remote_pid ? port->remote_serial : port->serial;
            found = true;
        }
    }
    pthread_mutex_unlock(&ports_lock);
    if (!found && name == TASK_PORT) {
        // This task's own port: another process gets a port of it that
        // nothing answers, and that tells whose it is.
        memset(ref, 0, sizeof(*ref));
        ref->pid = (uint32_t)getpid();
        ref->serial = TASK_PORT_SERIAL;
        found = true;
    }
    return found;
}

// Sends the message to the port `serial` of process `pid`.
static int ipc_send(uint32_t pid, uint32_t serial, const void *message, uint32_t size, uint32_t sender_pid) {
    if (!ipc_start())
        return 0x10000003;
    if (size < 24 || size > WIRE_MESSAGE_MAX)
        return 0x10000008;    // MACH_SEND_MSG_TOO_SMALL
    uint8_t *copy = malloc(size);
    if (!copy)
        return 0x10000004 - 2;
    memcpy(copy, message, size);
    uint32_t *header = (uint32_t *)copy;
    struct wire_ref refs[WIRE_REFS_MAX];
    uint32_t ref_count = 0, reply_ref = 0;
    int fds[WIRE_FDS_MAX], fd_count = 0;
    int result = 0;
    if (header[3]) {
        if (ipc_describe(header[3], &refs[ref_count], fds, &fd_count))
            reply_ref = ++ref_count;
        else
            header[3] = 0;
    }
    // Out-of-line memory goes after the message, in the order of its refs.
    const void *blobs[WIRE_REFS_MAX];
    mach_port_t moved[WIRE_REFS_MAX], given[WIRE_REFS_MAX];
    int moved_count = 0, given_count = 0;
    if (header[0] & 0x80000000u) {
        uint32_t count = size >= 28 ? *(uint32_t *)(copy + 24) : 0, offset = 28;
        for (uint32_t i = 0; i < count && result == 0; i++) {
            if (offset + 12 > size) {
                result = 0x1000000f;    // MACH_SEND_INVALID_TYPE
                break;
            }
            uint8_t type = copy[offset + 11];
            if (type == 0) {
                uint32_t name = *(uint32_t *)(copy + offset);
                uint32_t index = 0;
                if (name) {
                    if (ref_count == WIRE_REFS_MAX || !ipc_describe(name, &refs[ref_count], fds, &fd_count)) {
                        result = 0x1000000f;
                        break;
                    }
                    // MOVE_RECEIVE (16): the receive right goes to the receiver, and
                    // this process's name for the port sends there from now on.
                    if (copy[offset + 10] == 16 && refs[ref_count].kind == 0 && refs[ref_count].pid == (uint32_t)getpid() &&
                        moved_count < WIRE_REFS_MAX) {
                        refs[ref_count].kind = 4;
                        moved[moved_count++] = name;
                    }
                    // MOVE_SEND (17): the send right leaves with the message.
                    if (copy[offset + 10] == 17 && given_count < WIRE_REFS_MAX)
                        given[given_count++] = name;
                    index = ++ref_count;
                }
                *(uint32_t *)(copy + offset) = index;
                offset += 12;
            } else if ((type == 1 || type == 3) && offset + 16 <= size) {
                // Out-of-line memory: sent as its bytes.
                uint64_t address = *(uint64_t *)(copy + offset);
                uint32_t length = *(uint32_t *)(copy + offset + 12);
                uint32_t index = 0;
                if (address && length) {
                    if (ref_count == WIRE_REFS_MAX || length > WIRE_MEMORY_MAX) {
                        result = 0x1000000f;
                        break;
                    }
                    memset(&refs[ref_count], 0, sizeof(refs[0]));
                    refs[ref_count].kind = 2;
                    refs[ref_count].size = length;
                    blobs[ref_count] = (const void *)(uintptr_t)address;
                    index = ++ref_count;
                }
                *(uint64_t *)(copy + offset) = index;
                offset += 16;
            } else {
                // Arrays of ports aren't sent to other processes.
                result = 0x1000000f;
                break;
            }
        }
    }
    // Messages that waited on a port whose receive right moves follow it.
    struct { uint8_t *bytes; uint32_t size, serial, sender_pid; } drained[PORT_QUEUE_MAX];
    int drained_count = 0;
    for (int i = 0; i < moved_count && result == 0; i++) {
        // The name becomes a stub of the port in the receiver, which keeps its serial.
        pthread_mutex_lock(&ports_lock);
        struct port *port = find_port(moved[i]);
        if (port) {
            for (uint32_t k = 0; k < port->count && drained_count < PORT_QUEUE_MAX; k++) {
                struct port_message *queued = &port->queue[(port->head + k) % PORT_QUEUE_MAX];
                drained[drained_count].bytes = queued->bytes;
                drained[drained_count].size = queued->size;
                // Moving the receive right does not change who sent the message.
                drained[drained_count].sender_pid = queued->sender_pid;
                drained[drained_count++].serial = port->serial;
            }
            port->count = 0;
            port->remote_pid = pid;
            port->remote_serial = port->serial;
            pthread_cond_broadcast(&ports_changed);
        }
        pthread_mutex_unlock(&ports_lock);
    }
    if (result == 0) {
        struct wire_head head = { WIRE_MAGIC, serial, sender_pid, size, ref_count, reply_ref };
        struct iovec vector[3 + WIRE_REFS_MAX] = { { &head, sizeof(head) }, { refs, ref_count * sizeof(struct wire_ref) }, { copy, size } };
        int vectors = 3;
        for (uint32_t i = 0; i < ref_count; i++)
            if (refs[i].kind == 2)
                vector[vectors++] = (struct iovec){ (void *)blobs[i], (size_t)refs[i].size };
        struct sockaddr_un address;
        socklen_t length = ipc_address(&address, pid);
        char control[CMSG_SPACE(sizeof(int) * WIRE_FDS_MAX)];
        struct msghdr datagram = { .msg_name = &address, .msg_namelen = length, .msg_iov = vector, .msg_iovlen = (size_t)vectors };
        if (fd_count > 0) {
            memset(control, 0, sizeof(control));
            datagram.msg_control = control;
            datagram.msg_controllen = CMSG_SPACE(sizeof(int) * (size_t)fd_count);
            struct cmsghdr *c = CMSG_FIRSTHDR(&datagram);
            c->cmsg_level = SOL_SOCKET;
            c->cmsg_type = SCM_RIGHTS;
            c->cmsg_len = CMSG_LEN(sizeof(int) * (size_t)fd_count);
            memcpy(CMSG_DATA(c), fds, sizeof(int) * (size_t)fd_count);
        }
        if (sendmsg(ipc_socket, &datagram, MSG_NOSIGNAL) < 0)
            result = errno == EMSGSIZE ? 0x10000008 : 0x10000003;
    }
    for (int i = 0; i < fd_count; i++)
        close(fds[i]);
    for (int i = 0; i < given_count && result == 0; i++)
        add_send_rights(given[i], -1);
    for (int i = 0; i < drained_count; i++) {
        if (result == 0)
            ipc_send(pid, drained[i].serial, drained[i].bytes, drained[i].size, drained[i].sender_pid);
        free(drained[i].bytes);
    }
    free(copy);
    return result;
}

// The stub for a port of another process, made if there is none; this
// process's own port, by serial, if the process is this one. 0 for none.
static mach_port_t ipc_stub(uint32_t pid, uint32_t serial) {
    mach_port_t found = 0;
    pthread_mutex_lock(&ports_lock);
    for (uint32_t i = 0; i < ports_made && !found; i++) {
        struct port *p = &ports[i];
        if (!p->live)
            continue;
        if (pid == (uint32_t)getpid() ? (p->remote_pid == 0 && p->serial == serial && p->memory_fd < 0 && !p->set)
                                      : (p->remote_pid == pid && p->remote_serial == serial))
            found = p->name;
    }
    if (!found && pid != (uint32_t)getpid() && make_port_locked(0, false, &found) == KERN_SUCCESS) {
        struct port *p = find_port(found);
        p->serial = 0;
        p->remote_pid = pid;
        p->remote_serial = serial;
        if (serial == TASK_PORT_SERIAL) p->task_role = 1;
    }
    pthread_mutex_unlock(&ports_lock);
    return found;
}

// Sends a datagram on to another process unchanged.
static void ipc_forward(uint32_t pid, uint8_t *packet, size_t length, int *fds, int fd_count) {
    struct sockaddr_un address;
    socklen_t address_length = ipc_address(&address, pid);
    struct iovec vector = { packet, length };
    char control[CMSG_SPACE(sizeof(int) * WIRE_FDS_MAX)];
    struct msghdr datagram = { .msg_name = &address, .msg_namelen = address_length, .msg_iov = &vector, .msg_iovlen = 1 };
    if (fd_count > 0) {
        memset(control, 0, sizeof(control));
        datagram.msg_control = control;
        datagram.msg_controllen = CMSG_SPACE(sizeof(int) * (size_t)fd_count);
        struct cmsghdr *c = CMSG_FIRSTHDR(&datagram);
        c->cmsg_level = SOL_SOCKET;
        c->cmsg_type = SCM_RIGHTS;
        c->cmsg_len = CMSG_LEN(sizeof(int) * (size_t)fd_count);
        memcpy(CMSG_DATA(c), fds, sizeof(int) * (size_t)fd_count);
    }
    sendmsg(ipc_socket, &datagram, MSG_NOSIGNAL);
}

// Queues a datagram's message on the port it is for.
static void ipc_deliver(uint8_t *packet, size_t length, int *fds, int fd_count) {
    bool used[WIRE_FDS_MAX] = { false };
    struct wire_head head;
    if (length < sizeof(head)) goto done;
    memcpy(&head, packet, sizeof(head));
    if (head.magic != WIRE_MAGIC || head.ref_count > WIRE_REFS_MAX || head.size < 24) goto done;
    size_t refs_size = head.ref_count * sizeof(struct wire_ref);
    if (length < sizeof(head) + refs_size + head.size) goto done;
    // A port whose receive right has moved on: the message follows it.
    uint32_t moved_to = 0;
    pthread_mutex_lock(&ports_lock);
    for (uint32_t i = 0; i < ports_made; i++)
        if (ports[i].live && ports[i].remote_pid && ports[i].serial == head.dest_serial)
            moved_to = ports[i].remote_pid;
    pthread_mutex_unlock(&ports_lock);
    if (moved_to) {
        ipc_forward(moved_to, packet, length, fds, fd_count);
        goto done;
    }
    struct wire_ref refs[WIRE_REFS_MAX];
    memcpy(refs, packet + sizeof(head), refs_size);
    // Out-of-line memory follows the message, in the order of its refs.
    uint64_t blob_total = 0;
    for (uint32_t i = 0; i < head.ref_count; i++)
        if (refs[i].kind == 2)
            blob_total += refs[i].size;
    if (length < sizeof(head) + refs_size + head.size + blob_total) goto done;
    const uint8_t *blob_next = packet + sizeof(head) + refs_size + head.size;
    uint64_t addresses[WIRE_REFS_MAX] = { 0 };
    uint8_t *bytes = malloc(head.size);
    if (!bytes) goto done;
    memcpy(bytes, packet + sizeof(head) + refs_size, head.size);
    mach_port_t names[WIRE_REFS_MAX];
    for (uint32_t i = 0; i < head.ref_count; i++) {
        names[i] = 0;
        if (refs[i].kind == 0) {
            names[i] = ipc_stub(refs[i].pid, refs[i].serial);
        } else if (refs[i].kind == 4) {
            // A receive right moved here: a port that keeps its serial.
            mach_port_t entry;
            if (make_port(0, false, &entry) == KERN_SUCCESS) {
                pthread_mutex_lock(&ports_lock);
                find_port(entry)->serial = refs[i].serial;
                pthread_mutex_unlock(&ports_lock);
                names[i] = entry;
            }
        } else if (refs[i].kind == 2) {
            size_t whole = ((size_t)refs[i].size + 4095) & ~(size_t)4095;
            void *memory = perry_map_pages(whole, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (memory != MAP_FAILED) {
                memcpy(memory, blob_next, (size_t)refs[i].size);
                addresses[i] = (uint64_t)(uintptr_t)memory;
            }
            blob_next += refs[i].size;
        } else if (refs[i].kind == 3 && refs[i].fd_index < (uint32_t)fd_count && !used[refs[i].fd_index]) {
            mach_port_t entry;
            if (make_port(0, false, &entry) == KERN_SUCCESS) {
                pthread_mutex_lock(&ports_lock);
                find_port(entry)->file_fd = fds[refs[i].fd_index];
                pthread_mutex_unlock(&ports_lock);
                used[refs[i].fd_index] = true;
                names[i] = entry;
            }
        } else if (refs[i].fd_index < (uint32_t)fd_count && !used[refs[i].fd_index]) {
            mach_port_t entry;
            if (make_port(0, false, &entry) == KERN_SUCCESS) {
                pthread_mutex_lock(&ports_lock);
                struct port *p = find_port(entry);
                p->memory_fd = fds[refs[i].fd_index];
                p->memory_size = refs[i].size;
                p->memory_protection = (int)refs[i].serial;
                pthread_mutex_unlock(&ports_lock);
                used[refs[i].fd_index] = true;
                names[i] = entry;
            }
        }
    }
    uint32_t *header = (uint32_t *)bytes;
    header[3] = head.reply_ref && head.reply_ref <= head.ref_count ? names[head.reply_ref - 1] : 0;
    if (header[0] & 0x80000000u) {
        uint32_t count = head.size >= 28 ? *(uint32_t *)(bytes + 24) : 0, offset = 28;
        for (uint32_t i = 0; i < count && offset + 12 <= head.size; i++) {
            if (bytes[offset + 11] == 0) {
                uint32_t index = *(uint32_t *)(bytes + offset);
                *(uint32_t *)(bytes + offset) = index && index <= head.ref_count ? names[index - 1] : 0;
                // The received descriptor already owns a separate right.
                if (index && index <= head.ref_count && refs[index - 1].kind == 1 && bytes[offset + 10] == 19)
                    bytes[offset + 10] = 17;
                offset += 12;
            } else {
                if (offset + 16 > head.size)
                    break;
                uint64_t index = *(uint64_t *)(bytes + offset);
                *(uint64_t *)(bytes + offset) = index && index <= head.ref_count ? addresses[index - 1] : 0;
                offset += 16;
            }
        }
    }
    pthread_mutex_lock(&ports_lock);
    struct port *port = NULL;
    for (uint32_t i = 0; i < ports_made; i++)
        if (ports[i].live && ports[i].serial == head.dest_serial && ports[i].memory_fd < 0 && ports[i].file_fd < 0 && !ports[i].set)
            port = &ports[i];
    mach_port_t name = 0, member_of = 0;
    if (port && port->count < PORT_QUEUE_MAX) {
        port->queue[(port->head + port->count) % PORT_QUEUE_MAX] = (struct port_message){ head.size, bytes, head.sender_pid };
        port->count++;
        name = port->name;
        member_of = port->member_of;
        pthread_cond_broadcast(&ports_changed);
        bytes = NULL;
    } else {
        queued_memory_rights(bytes, head.size, true);
    }
    pthread_mutex_unlock(&ports_lock);
    free(bytes);
    if (name)
        perry_kqueue_port_changed(name, member_of);
done:
    for (int i = 0; i < fd_count; i++)
        if (!used[i])
            close(fds[i]);
}

// A fileport: a port that stands for a descriptor, a duplicate of which it
// has. Sent to another process, it arrives as a port standing for a
// duplicate of the descriptor there.
int perry_mach_port_set_fd(uint32_t name, int fd) {
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    if (port)
        port->file_fd = fd;
    pthread_mutex_unlock(&ports_lock);
    return port ? 0 : -1;
}

int perry_mach_port_fd(uint32_t name) {
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    int fd = port ? port->file_fd : -1;
    pthread_mutex_unlock(&ports_lock);
    return fd;
}

// MARK: Services among processes

// A service's name is a file naming the process and the serial of the port
// that receives for it, in a directory of this user's.
// Where the registry directory is: /tmp, or the app's $TMPDIR on Android, which has no /tmp.
static const char *registry_root(void) {
#ifdef __ANDROID__
    const char *temporary = getenv("TMPDIR");
    if (temporary && *temporary)
        return temporary;
#endif
    return "/tmp";
}

static void registry_path(char *path, size_t size, const char *name) {
    int length = snprintf(path, size, "%s/perry-mach-%u/", registry_root(), (unsigned)getuid());
    for (size_t i = 0; name[i] && (size_t)length + 1 < size; i++)
        path[length++] = (name[i] == '/' || (name[i] == '.' && name[i + 1] == '.')) ? '_' : name[i];
    path[length] = 0;
}

// Guarded by ports_lock. The bootstrap check-in lock serializes
// publishers. A destroyed port frees its slot before its name can recur.
static struct {
    mach_port_t port;
    char path[512];
} published[64];
static size_t published_count;
static pthread_once_t cleanup_once = PTHREAD_ONCE_INIT;

static void unpublish_port(mach_port_t name) {
    for (size_t i = 0; i < published_count; i++) {
        if (published[i].port != name) continue;
        unlink(published[i].path);
        published[i] = published[--published_count];
        return;
    }
}

static void unpublish_all(void) {
    pthread_mutex_lock(&ports_lock);
    while (published_count)
        unlink(published[--published_count].path);
    pthread_mutex_unlock(&ports_lock);
}

static void register_cleanup(void) { atexit(unpublish_all); }

// 0 once published, 1101 if another live process has the name.
int perry_mach_publish(const char *name, mach_port_t port) {
    if (!ipc_start())
        return 1107;
    char path[512], temporary[560];
    registry_path(path, sizeof(path), name);
    pthread_mutex_lock(&ports_lock);
    struct port *p = find_port(port);
    uint32_t serial = p ? p->serial : 0;
    for (size_t i = 0; i < published_count; i++) {
        if (strcmp(path, published[i].path) == 0) {
            pthread_mutex_unlock(&ports_lock);
            return 1101;
        }
    }
    bool full = published_count == sizeof(published) / sizeof(published[0]);
    pthread_mutex_unlock(&ports_lock);
    if (!serial || full)
        return 1107;
    char directory[512];
    snprintf(directory, sizeof(directory), "%s/perry-mach-%u", registry_root(), (unsigned)getuid());
    mkdir(directory, 0700);
    snprintf(temporary, sizeof(temporary), "%s.%d", path, (int)getpid());
    FILE *file = fopen(temporary, "w");
    if (!file)
        return 1107;
    fprintf(file, "%d %u\n", (int)getpid(), serial);
    fclose(file);
    int result = 1107;
    for (int attempt = 0; attempt < 2; attempt++) {
        if (link(temporary, path) == 0) {
            result = 0;
            break;
        }
        if (errno != EEXIST || attempt != 0)
            break;
        FILE *old = fopen(path, "r");
        int pid = 0;
        if (old) {
            if (fscanf(old, "%d", &pid) != 1)
                pid = 0;
            fclose(old);
        }
        if (pid > 0 && pid != getpid() && kill(pid, 0) == 0) {
            result = 1101;
            break;
        }
        unlink(path);
    }
    unlink(temporary);
    if (result == 0) {
        pthread_once(&cleanup_once, register_cleanup);
        pthread_mutex_lock(&ports_lock);
        p = find_port(port);
        if (p && p->serial == serial) {
            published[published_count].port = port;
            strcpy(published[published_count++].path, path);
        } else {
            unlink(path);
            result = 1107;
        }
        pthread_mutex_unlock(&ports_lock);
    }
    return result;
}

// ipc_stub returns the original port for a local service and a send
// stub for a service in another process.
mach_port_t perry_mach_lookup(const char *name) {
    char path[512];
    registry_path(path, sizeof(path), name);
    FILE *file = fopen(path, "r");
    if (!file)
        return 0;
    int pid = 0;
    unsigned serial = 0;
    int read = fscanf(file, "%d %u", &pid, &serial);
    fclose(file);
    if (read != 2 || pid <= 0 || kill(pid, 0) != 0)
        return 0;
    ipc_start();
    return ipc_stub((uint32_t)pid, serial);
}

// The time `timeout` milliseconds from now, for pthread_cond_timedwait.
static struct timespec deadline_after(uint32_t timeout) {
    struct timespec now;
    clock_gettime(CLOCK_REALTIME, &now);
    now.tv_sec += timeout / 1000;
    now.tv_nsec += (long)(timeout % 1000) * 1000000;
    if (now.tv_nsec >= 1000000000) {
        now.tv_sec++;
        now.tv_nsec -= 1000000000;
    }
    return now;
}

// A receiver sees the right it acquired, not how the sender supplied
// it. Translate only port descriptors, leaving inline data untouched.
static void received_port_rights(uint8_t *bytes, uint32_t size) {
    if (size < 28) return;
    uint32_t count;
    memcpy(&count, bytes + 24, sizeof(count));
    size_t offset = 28;
    for (uint32_t i = 0; i < count && size - offset >= 12; i++) {
        uint8_t type = bytes[offset + 11];
        size_t length = type == 0 || sizeof(void *) == 4 ? 12 : 16;
        if (type > 4 || length > size - offset) break;
        if (type == 0) {
            uint8_t *right = bytes + offset + 10;
            if (*right == 19 || *right == 20) *right = 17; // COPY_SEND, MAKE_SEND
            else if (*right == 21) *right = 18;           // MAKE_SEND_ONCE
        }
        offset += length;
    }
}

// MACH_SEND_MSG 1, MACH_RCV_MSG 2, MACH_SEND_TIMEOUT 0x10, MACH_RCV_TIMEOUT
// 0x100. MACH_SEND_INVALID_DEST, MACH_SEND_TIMED_OUT, MACH_RCV_INVALID_NAME,
// MACH_RCV_TIMED_OUT, MACH_RCV_TOO_LARGE, MACH_RCV_PORT_DIED.
int darwin_mach_msg(void *message, int option, uint32_t send_size, uint32_t receive_size, mach_port_t receive_name,
                    uint32_t timeout, mach_port_t notify) DARWIN_SYMBOL(mach_msg);
int darwin_mach_msg(void *message, int option, uint32_t send_size, uint32_t receive_size, mach_port_t receive_name,
                    uint32_t timeout, mach_port_t notify) {
    (void)notify;
    uint32_t *header = message;
    if (option & 1) {
        mach_port_t remote = header ? header[2] : 0;
        pthread_mutex_lock(&ports_lock);
        struct port *port = find_port(remote);
        if (!port || port->set) {
            pthread_mutex_unlock(&ports_lock);
            return 0x10000003;
        }
        if (port->remote_pid) {
            uint32_t pid = port->remote_pid, serial = port->remote_serial;
            pthread_mutex_unlock(&ports_lock);
            int sent = ipc_send(pid, serial, message, send_size, (uint32_t)getpid());
            if (sent != 0 || !(option & 2))
                return sent;
            goto receive;
        }
        struct timespec deadline = deadline_after(timeout);
        while (port->live && port->count >= port->limit) {
            if ((option & 0x10) && (timeout == 0 || pthread_cond_timedwait(&ports_changed, &ports_lock, &deadline) == ETIMEDOUT)) {
                pthread_mutex_unlock(&ports_lock);
                return 0x10000004;
            }
            if (!(option & 0x10))
                pthread_cond_wait(&ports_changed, &ports_lock);
        }
        if (!port->live) {
            pthread_mutex_unlock(&ports_lock);
            return 0x10000003;
        }
        uint32_t size = send_size < 24 ? 24 : send_size;
        uint8_t *bytes = malloc(size);
        memcpy(bytes, message, send_size < size ? send_size : size);
        queued_memory_rights(bytes, size, false);
        port->queue[(port->head + port->count) % PORT_QUEUE_MAX] = (struct port_message){ size, bytes, (uint32_t)getpid() };
        port->count++;
        pthread_cond_broadcast(&ports_changed);
        mach_port_t member_of = port->member_of;
        pthread_mutex_unlock(&ports_lock);
        perry_kqueue_port_changed(remote, member_of);
        if (!(option & 2))
            return 0;
    }
receive:
    if (!(option & 2))
        return 0x10004002;
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(receive_name);
    if (!port) {
        pthread_mutex_unlock(&ports_lock);
        return 0x10004002;
    }
    struct timespec deadline = deadline_after(timeout);
    struct port *source = NULL;
    while (port->live && !(source = ready_port(port))) {
        if (option & 0x100) {
            if (timeout == 0 || pthread_cond_timedwait(&ports_changed, &ports_lock, &deadline) == ETIMEDOUT) {
                pthread_mutex_unlock(&ports_lock);
                return 0x10004003;
            }
        } else {
            pthread_cond_wait(&ports_changed, &ports_lock);
        }
    }
    if (!port->live) {
        pthread_mutex_unlock(&ports_lock);
        return 0x10004009;
    }
    struct port_message *next = &source->queue[source->head];
    // MACH_RCV_TRAILER_ELEMENTS (bits 24 to 27): the trailer after the
    // message, of the sender and audit token as asked for.
    uint32_t elements = ((uint32_t)option >> 24) & 0xf;
    uint32_t trailer_size = elements == 0 ? 0 : elements == 1 ? 12 : elements == 2 ? 20 : elements == 3 ? 52 : 60;
    if (next->size + trailer_size > receive_size) {
        // MACH_RCV_LARGE (4) leaves the message queued and says its size.
        if (header && receive_size >= 8)
            header[1] = next->size;
        if (!(option & 4)) {
            queued_memory_rights(next->bytes, next->size, true);
            free(next->bytes);
            source->head = (source->head + 1) % PORT_QUEUE_MAX;
            source->count--;
            ports_taken++;
            source->sequence++;
            pthread_cond_broadcast(&ports_changed);
        }
        pthread_mutex_unlock(&ports_lock);
        return 0x10004004;
    }
    memcpy(message, next->bytes, next->size);
    // The header as the receiver sees it: its remote port is the sender's
    // reply port, with the right it arrives as (a send right, or send-once),
    // and its local port is the one the message came to, also from a set,
    // as a send right.
    uint32_t sent_bits = header[0], reply = header[3], reply_disposition = (sent_bits >> 8) & 0x1f;
    uint32_t reply_bits = !reply ? 0 : (reply_disposition == 18 || reply_disposition == 21) ? 18 : reply_disposition == 16 ? 16 : 17;
    header[0] = (sent_bits & 0x80000000u) | (0x11u << 8) | reply_bits;
    header[1] = next->size;
    header[2] = reply;
    header[3] = source->name;
    if (sent_bits & 0x80000000u) received_port_rights(message, next->size);
    if (trailer_size) {
        uint32_t words[15] = {
            0, trailer_size, source->sequence,                           // type, size, sequence number
            (uint32_t)getuid(), (uint32_t)getgid(),                      // sender
            (uint32_t)getuid(), (uint32_t)geteuid(), (uint32_t)getegid(), (uint32_t)getuid(), (uint32_t)getgid(),
            next->sender_pid, 0, 0,                                      // audit token: auid, ids, pid, asid, version
        };
        memcpy((uint8_t *)message + next->size, words, trailer_size < sizeof(words) ? trailer_size : sizeof(words));
        if (trailer_size > sizeof(words))
            memset((uint8_t *)message + next->size + sizeof(words), 0, trailer_size - sizeof(words));
    }
    free(next->bytes);
    source->head = (source->head + 1) % PORT_QUEUE_MAX;
    source->count--;
    ports_taken++;
    source->sequence++;
    pthread_cond_broadcast(&ports_changed);
    pthread_mutex_unlock(&ports_lock);
    return 0;
}

// What a dispatch source of Mach port messages needs: to wait for a message
// on a port (or a set), and to wait for one to be taken.
// perry_mach_port_wait: how many messages wait, once there are some; 0 at
// the timeout; -1 if the name names no port or it has gone.
int perry_mach_port_wait(uint32_t name, uint32_t timeout) {
    struct timespec deadline = deadline_after(timeout);
    pthread_mutex_lock(&ports_lock);
    int pending = 0;
    for (;;) {
        struct port *port = find_port(name);
        if (!port) {
            pending = -1;
            break;
        }
        pending = port->set ? 0 : (int)port->count;
        for (uint32_t i = 0; port->set && i < ports_made; i++)
            if (ports[i].live && ports[i].member_of == name)
                pending += (int)ports[i].count;
        if (pending > 0 || pthread_cond_timedwait(&ports_changed, &ports_lock, &deadline) == ETIMEDOUT)
            break;
    }
    pthread_mutex_unlock(&ports_lock);
    return pending;
}

uint64_t perry_mach_takes(void) {
    pthread_mutex_lock(&ports_lock);
    uint64_t taken = ports_taken;
    pthread_mutex_unlock(&ports_lock);
    return taken;
}

// Waits until a message has been taken from any port since `seen` takes: 1,
// or 0 at the timeout.
int perry_mach_wait_taken(uint64_t seen, uint32_t timeout) {
    struct timespec deadline = deadline_after(timeout);
    pthread_mutex_lock(&ports_lock);
    int taken = 1;
    while (ports_taken == seen)
        if (pthread_cond_timedwait(&ports_changed, &ports_lock, &deadline) == ETIMEDOUT) {
            taken = 0;
            break;
        }
    pthread_mutex_unlock(&ports_lock);
    return taken;
}

// What kqueue's EVFILT_MACHPORT needs of ports. How many messages wait on a
// port, or on the ports of a set; -1 if the name names neither.
int perry_mach_port_pending(uint32_t name) {
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    int pending = -1;
    if (port) {
        pending = 0;
        if (!port->set) {
            pending = (int)port->count;
        } else {
            for (uint32_t i = 0; i < ports_made; i++)
                if (ports[i].live && ports[i].member_of == name)
                    pending += (int)ports[i].count;
        }
    }
    pthread_mutex_unlock(&ports_lock);
    return pending;
}

// Takes the next message into `buffer` without waiting, with the trailer of
// a message received with no trailer elements asked for (type 0, size 8)
// after it; `size` is both's. 0, or the receive's error: MACH_RCV_TIMED_OUT
// for no message, MACH_RCV_TOO_LARGE if the buffer lacks room (the message
// is dropped, as a receive without MACH_RCV_LARGE does).
int perry_mach_port_take(uint32_t name, void *buffer, uint32_t capacity, uint32_t *size) {
    *size = 0;
    int result = darwin_mach_msg(buffer, 2 | 0x100, 0, capacity > 8 ? capacity - 8 : 0, name, 0, 0);
    if (result != 0)
        return result;
    uint32_t received = ((uint32_t *)buffer)[1];
    uint32_t trailer[2] = { 0, 8 };
    memcpy((uint8_t *)buffer + received, trailer, sizeof trailer);
    *size = received + 8;
    return 0;
}

// Moves a port into a set, or out of its set when `after` is none.
// KERN_INVALID_NAME, KERN_INVALID_RIGHT.
kern_return_t darwin_mach_port_move_member(mach_port_t task, mach_port_t member, mach_port_t after)
    DARWIN_SYMBOL(mach_port_move_member);
kern_return_t darwin_mach_port_move_member(mach_port_t task, mach_port_t member, mach_port_t after) {
    (void)task;
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(member), *set = after ? find_port(after) : NULL;
    kern_return_t result = KERN_SUCCESS;
    if (!port || (after && !set))
        result = 15;
    else if (port->set || (set && !set->set))
        result = 17;
    else
        port->member_of = after;
    // A receive waiting on the set may now have a message.
    pthread_cond_broadcast(&ports_changed);
    pthread_mutex_unlock(&ports_lock);
    if (result == KERN_SUCCESS && after)
        perry_kqueue_port_changed(member, after);
    return result;
}

// A port into a set, and out of it. A port is in one set at most here;
// KERN_NOT_IN_SET (12) for one that isn't in the set named.
kern_return_t darwin_mach_port_insert_member(mach_port_t task, mach_port_t member, mach_port_t set)
    DARWIN_SYMBOL(mach_port_insert_member);
kern_return_t darwin_mach_port_insert_member(mach_port_t task, mach_port_t member, mach_port_t set) {
    return set ? darwin_mach_port_move_member(task, member, set) : 17;
}

kern_return_t darwin_mach_port_extract_member(mach_port_t task, mach_port_t member, mach_port_t set)
    DARWIN_SYMBOL(mach_port_extract_member);
kern_return_t darwin_mach_port_extract_member(mach_port_t task, mach_port_t member, mach_port_t set) {
    (void)task;
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(member);
    kern_return_t result = KERN_SUCCESS;
    if (!port || !find_port(set))
        result = 15;
    else if (port->member_of != set)
        result = 12;
    else
        port->member_of = 0;
    pthread_mutex_unlock(&ports_lock);
    return result;
}

// A right taken out of this task: ports aren't sent elsewhere, so the right
// is the port's name, as the disposition makes it (a send right of
// MOVE_SEND, COPY_SEND and MAKE_SEND; a send-once right of MOVE_SEND_ONCE
// and MAKE_SEND_ONCE; the receive right of MOVE_RECEIVE).
kern_return_t darwin_mach_port_extract_right(mach_port_t task, mach_port_t name, uint32_t disposition,
                                             mach_port_t *right, uint32_t *right_type)
    DARWIN_SYMBOL(mach_port_extract_right);
kern_return_t darwin_mach_port_extract_right(mach_port_t task, mach_port_t name, uint32_t disposition,
                                             mach_port_t *right, uint32_t *right_type) {
    (void)task;
    uint32_t type = disposition == 16 ? 16 : (disposition == 17 || disposition == 19 || disposition == 20) ? 17
                  : (disposition == 18 || disposition == 21) ? 18 : 0;
    if (!type || !right || !right_type)
        return KERN_INVALID_ARGUMENT;
    if (!is_port(name))
        return 15;
    if (disposition == 19)    // MACH_MSG_TYPE_COPY_SEND
        add_send_rights(name, 1);
    *right = name;
    *right_type = type;
    return KERN_SUCCESS;
}

// A message queued on a port, without taking it: the one with the sequence
// number asked for (0: the first), its size with a trailer's, id and
// sequence number, and a
// trailer in the format asked for (MACH_RCV_TRAILER_ELEMENTS: none 0,
// sequence number 1, sender 2, audit 3, context 4, more 5 to 7), naming
// this process, the only sender here. KERN_FAILURE for no such message,
// KERN_INVALID_VALUE (18) for no room for the trailer.
kern_return_t darwin_mach_port_peek(mach_port_t task, mach_port_t name, uint32_t trailer_type, uint32_t *sequence,
                                    uint32_t *size, int32_t *message_id, void *trailer, uint32_t *trailer_size)
    DARWIN_SYMBOL(mach_port_peek);
kern_return_t darwin_mach_port_peek(mach_port_t task, mach_port_t name, uint32_t trailer_type, uint32_t *sequence,
                                    uint32_t *size, int32_t *message_id, void *trailer, uint32_t *trailer_size) {
    (void)task;
    static const uint32_t trailer_sizes[8] = { 8, 12, 20, 52, 60, 68, 68, 68 };
    uint32_t needed = trailer_sizes[(trailer_type >> 24) & 7];
    if (!sequence || !size || !message_id || !trailer || !trailer_size || *trailer_size < needed ||
        ((trailer_type >> 28) & 0xf) != 0)  // MACH_MSG_TRAILER_FORMAT_0
        return 18;
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    kern_return_t result = !port ? 15 : KERN_SUCCESS;
    uint32_t offset = 0;
    if (port && *sequence != 0) {
        if (*sequence >= port->sequence && *sequence - port->sequence < port->count)
            offset = *sequence - port->sequence;
        else
            result = KERN_FAILURE;
    }
    if (port && port->count == 0)
        result = KERN_FAILURE;
    if (result == KERN_SUCCESS) {
        struct port_message *message = &port->queue[(port->head + offset) % PORT_QUEUE_MAX];
        const uint32_t *header = (const uint32_t *)message->bytes;
        *sequence = port->sequence + offset;
        // The size with the minimum trailer, and the trailer's own size
        // field that minimum's, the message's stored trailer, as XNU's are;
        // the elements asked for follow it.
        *size = message->size + 8;
        *message_id = message->size >= 24 ? (int32_t)header[5] : 0;
        uint32_t words[17] = {
            0, 8, *sequence,                                            // type, size, sequence number
            (uint32_t)getuid(), (uint32_t)getgid(),                     // sender
            (uint32_t)getuid(), (uint32_t)geteuid(), (uint32_t)getegid(), (uint32_t)getuid(), (uint32_t)getgid(),
            message->sender_pid, 0, 0,                                  // audit token: auid, ids, pid, asid, version
        };
        memcpy(trailer, words, needed < sizeof(words) ? needed : sizeof(words));
        if (needed > sizeof(words))
            memset((char *)trailer + sizeof(words), 0, needed - sizeof(words));
        *trailer_size = needed;
    }
    pthread_mutex_unlock(&ports_lock);
    return result;
}

// mach_msg's send and receive alone, sized by the message's header and
// received on its local port, with no timeout.
int darwin_mach_msg_send(void *message) DARWIN_SYMBOL(mach_msg_send);
int darwin_mach_msg_send(void *message) {
    const uint32_t *header = message;
    return darwin_mach_msg(message, 1, header ? header[1] : 0, 0, 0, 0, 0);
}

int darwin_mach_msg_receive(void *message) DARWIN_SYMBOL(mach_msg_receive);
int darwin_mach_msg_receive(void *message) {
    const uint32_t *header = message;
    return darwin_mach_msg(message, 2, 0, header ? header[1] : 0, header ? header[3] : 0, 0, 0);
}

// A notification when a port's last send right goes (MACH_NOTIFY_NO_SENDERS):
// send rights aren't counted here, so it is taken and never sent; there was
// none before.
kern_return_t darwin_mach_port_request_notification(mach_port_t task, mach_port_t name, int message_id, uint32_t sync,
                                                    mach_port_t notify, int disposition, mach_port_t *previous)
    DARWIN_SYMBOL(mach_port_request_notification);
kern_return_t darwin_mach_port_request_notification(mach_port_t task, mach_port_t name, int message_id, uint32_t sync,
                                                    mach_port_t notify, int disposition, mach_port_t *previous) {
    (void)task, (void)message_id, (void)sync, (void)notify, (void)disposition;
    if (previous)
        *previous = 0;
    return is_port(name) ? KERN_SUCCESS : 15;
}

// Rights on a port made here are always there.
kern_return_t darwin_mach_port_insert_right(mach_port_t task, mach_port_t name, mach_port_t port, int disposition)
    DARWIN_SYMBOL(mach_port_insert_right);
kern_return_t darwin_mach_port_insert_right(mach_port_t task, mach_port_t name, mach_port_t port, int disposition) {
    (void)task, (void)port, (void)disposition;
    return is_port(name) ? KERN_SUCCESS : KERN_FAILURE;
}

kern_return_t darwin_mach_port_mod_refs(mach_port_t task, mach_port_t name, int right, int delta)
    DARWIN_SYMBOL(mach_port_mod_refs);
kern_return_t darwin_mach_port_mod_refs(mach_port_t task, mach_port_t name, int right, int delta) {
    (void)task;
    if (!is_port(name))
        return KERN_FAILURE;
    // Giving up the receive right (MACH_PORT_RIGHT_RECEIVE 1) ends the port.
    if (right == 1 && delta < 0)
        destroy_port(name);
    else if (right == 0)
        add_send_rights(name, delta);
    return KERN_SUCCESS;
}

// Every right the name has goes: a port made here ends, as its receive
// right is its last. Other names (the task's, the thread's) are left.
kern_return_t darwin_mach_port_destroy(mach_port_t task, mach_port_t name) DARWIN_SYMBOL(mach_port_destroy);
kern_return_t darwin_mach_port_destroy(mach_port_t task, mach_port_t name) {
    (void)task;
    destroy_port(name);
    return KERN_SUCCESS;
}

// Mach timers send one expiry message to their receive port. A single
// worker services the absolute deadlines for all timers in this process.
static pthread_cond_t timer_changed;
static pthread_once_t timer_once = PTHREAD_ONCE_INIT;
static bool timer_ready;

static void *mach_timer_worker(void *unused) {
    (void)unused;
    pthread_mutex_lock(&ports_lock);
    for (;;) {
        struct port *next = NULL;
        for (uint32_t index = 0; index < ports_made; index++) {
            struct port *port = &ports[index];
            if (port->live && port->timer_armed && (!next || port->timer_deadline < next->timer_deadline))
                next = port;
        }
        if (!next) {
            pthread_cond_wait(&timer_changed, &ports_lock);
            continue;
        }

        uint64_t now = darwin_mach_absolute_time();
        if (next->timer_deadline > now) {
            uint32_t timebase[2] = {1, 1};
            darwin_mach_timebase_info(timebase);
            double remaining = (double)(next->timer_deadline - now) * timebase[0] / timebase[1];
            int64_t interval = remaining > 1000000000.0 ? 1000000000 : (int64_t)remaining + 1;
            struct timespec wake;
            clock_gettime(CLOCK_MONOTONIC, &wake);
            wake.tv_sec += (wake.tv_nsec + interval) / 1000000000;
            wake.tv_nsec = (wake.tv_nsec + interval) % 1000000000;
            pthread_cond_timedwait(&timer_changed, &ports_lock, &wake);
            continue;
        }

        next->timer_armed = false;
        if (next->count >= next->limit) continue;
        // A Mach message header and three reserved 64-bit words.
        const uint32_t size = 48;
        uint32_t *message = calloc(1, size);
        if (!message) continue;
        message[1] = size;
        message[2] = next->name;
        next->queue[(next->head + next->count) % PORT_QUEUE_MAX] =
            (struct port_message){size, (uint8_t *)message, (uint32_t)getpid()};
        next->count++;
        mach_port_t name = next->name, member = next->member_of;
        pthread_cond_broadcast(&ports_changed);
        pthread_mutex_unlock(&ports_lock);
        perry_kqueue_port_changed(name, member);
        pthread_mutex_lock(&ports_lock);
    }
    return NULL;
}

static void start_mach_timers(void) {
    pthread_condattr_t attributes;
    if (pthread_condattr_init(&attributes) != 0) return;
    int status = pthread_condattr_setclock(&attributes, CLOCK_MONOTONIC);
    if (!status) status = pthread_cond_init(&timer_changed, &attributes);
    pthread_condattr_destroy(&attributes);
    if (status) return;
    pthread_t worker;
    timer_ready = pthread_create(&worker, NULL, mach_timer_worker, NULL) == 0;
    if (timer_ready) pthread_detach(worker);
    else pthread_cond_destroy(&timer_changed);
}

mach_port_t darwin_mk_timer_create(void) DARWIN_SYMBOL(mk_timer_create);
mach_port_t darwin_mk_timer_create(void) {
    pthread_once(&timer_once, start_mach_timers);
    mach_port_t name = 0;
    if (!timer_ready || make_port(1, false, &name) != KERN_SUCCESS) return 0;
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    if (port) port->is_timer = true;
    pthread_mutex_unlock(&ports_lock);
    return name;
}

kern_return_t darwin_mk_timer_arm(mach_port_t name, uint64_t deadline) DARWIN_SYMBOL(mk_timer_arm);
kern_return_t darwin_mk_timer_arm(mach_port_t name, uint64_t deadline) {
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    bool valid = port && port->is_timer;
    if (valid) {
        port->timer_armed = true;
        port->timer_deadline = deadline;
        pthread_cond_signal(&timer_changed);
    }
    pthread_mutex_unlock(&ports_lock);
    return valid ? KERN_SUCCESS : KERN_INVALID_ARGUMENT;
}

kern_return_t darwin_mk_timer_cancel(mach_port_t name, uint64_t *deadline) DARWIN_SYMBOL(mk_timer_cancel);
kern_return_t darwin_mk_timer_cancel(mach_port_t name, uint64_t *deadline) {
    pthread_mutex_lock(&ports_lock);
    struct port *port = find_port(name);
    bool valid = port && port->is_timer;
    if (valid) {
        if (deadline) *deadline = port->timer_armed ? port->timer_deadline : 0;
        port->timer_armed = false;
        pthread_cond_signal(&timer_changed);
    }
    pthread_mutex_unlock(&ports_lock);
    return valid ? KERN_SUCCESS : KERN_INVALID_ARGUMENT;
}

kern_return_t darwin_mk_timer_destroy(mach_port_t name) DARWIN_SYMBOL(mk_timer_destroy);
kern_return_t darwin_mk_timer_destroy(mach_port_t name) {
    kern_return_t status = darwin_mk_timer_cancel(name, NULL);
    if (status == KERN_SUCCESS) destroy_port(name);
    return status;
}

// mach_msg_destroy gives up moved receive rights and the send rights
// carried by ordinary port descriptors for fileports and memory entries.
// A descriptor is 12 bytes, or 16
// for out-of-line memory and ports and guarded ports in a 64-bit task; each
// has its type and disposition in the word at its 8th byte.
void darwin_mach_msg_destroy(void *message) DARWIN_SYMBOL(mach_msg_destroy);
void darwin_mach_msg_destroy(void *message) {
    const uint32_t *header = message;
    if (!header)
        return;
    uint32_t bits = header[0], size = header[1];
    if ((bits & 0x1f) == 16)
        destroy_port(header[2]);
    if (((bits >> 8) & 0x1f) == 16)
        destroy_port(header[3]);
    if (!(bits & 0x80000000u) || size < 28)
        return;
    const uint8_t *bytes = message, *end = bytes + size;
    uint32_t count = header[6];
    const uint8_t *descriptor = bytes + 28;
    for (uint32_t i = 0; i < count && descriptor + 12 <= end; i++) {
        uint32_t word;
        memcpy(&word, descriptor + 8, sizeof(word));
#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
        uint32_t type = word & 0xff, disposition = (word >> 8) & 0xff;
#else
        uint32_t type = word >> 24, disposition = (word >> 16) & 0xff;
#endif
        size_t length = type == 0 ? 12 : sizeof(void *) == 8 ? 16 : 12;
        if (descriptor + length > end)
            break;
        if (disposition == 17 && type == 0) {
            mach_port_t name;
            memcpy(&name, descriptor, sizeof(name));
            add_send_rights(name, -1);
        } else if (disposition == 16) {
            mach_port_t name;
            if (type == 0) {
                // MACH_MSG_PORT_DESCRIPTOR: the name first.
                memcpy(&name, descriptor, sizeof(name));
                destroy_port(name);
            } else if (type == 4) {
                // MACH_MSG_GUARDED_PORT_DESCRIPTOR: the name after the context.
                memcpy(&name, descriptor + (sizeof(void *) == 8 ? 12 : 4), sizeof(name));
                destroy_port(name);
            } else if (type == 2) {
                // MACH_MSG_OOL_PORTS_DESCRIPTOR: an array of names and its count.
                const mach_port_t *names;
                uint32_t names_count;
                memcpy(&names, descriptor, sizeof(names));
                memcpy(&names_count, descriptor + (sizeof(void *) == 8 ? 12 : 4), sizeof(names_count));
                for (uint32_t j = 0; names && j < names_count; j++)
                    destroy_port(names[j]);
            }
        }
        descriptor += length;
    }
}

// MIG's reply port: one per thread, made when a MIG call first asks for it,
// which the call receives its reply on, and which ends with the thread.
// mig_dealloc_reply_port ends it after a call that went wrong, so the next
// has a new one; mig_put_reply_port has nothing to do, as on Darwin, where
// the thread keeps its port.
static pthread_key_t reply_port_key;
static pthread_once_t reply_port_once = PTHREAD_ONCE_INIT;

static void end_reply_port(void *value) { destroy_port((mach_port_t)(uintptr_t)value); }

static void make_reply_port_key(void) { pthread_key_create(&reply_port_key, end_reply_port); }

mach_port_t darwin_mig_get_reply_port(void) DARWIN_SYMBOL(mig_get_reply_port);
mach_port_t darwin_mig_get_reply_port(void) {
    pthread_once(&reply_port_once, make_reply_port_key);
    mach_port_t port = (mach_port_t)(uintptr_t)pthread_getspecific(reply_port_key);
    if (!port && make_port(0, false, &port) == KERN_SUCCESS)
        pthread_setspecific(reply_port_key, (void *)(uintptr_t)port);
    return port;
}

void darwin_mig_dealloc_reply_port(mach_port_t port) DARWIN_SYMBOL(mig_dealloc_reply_port);
void darwin_mig_dealloc_reply_port(mach_port_t port) {
    (void)port;
    pthread_once(&reply_port_once, make_reply_port_key);
    mach_port_t own = (mach_port_t)(uintptr_t)pthread_getspecific(reply_port_key);
    pthread_setspecific(reply_port_key, NULL);
    if (own)
        destroy_port(own);
}

void darwin_mig_put_reply_port(mach_port_t port) DARWIN_SYMBOL(mig_put_reply_port);
void darwin_mig_put_reply_port(mach_port_t port) { (void)port; }

// Exception ports are taken and never raised; the previous ones are none.
#define EXCEPTION_PORTS_SET(name, target) \
    kern_return_t darwin_##name(mach_port_t target, uint32_t mask, mach_port_t port, int behavior, int flavor) \
        DARWIN_SYMBOL(name); \
    kern_return_t darwin_##name(mach_port_t target, uint32_t mask, mach_port_t port, int behavior, int flavor) { \
        (void)target, (void)mask, (void)port, (void)behavior, (void)flavor; \
        return KERN_SUCCESS; \
    }
#define EXCEPTION_PORTS_SWAP(name, target) \
    kern_return_t darwin_##name(mach_port_t target, uint32_t mask, mach_port_t port, int behavior, int flavor, \
                                uint32_t *masks, uint32_t *count, mach_port_t *ports, int *behaviors, int *flavors) \
        DARWIN_SYMBOL(name); \
    kern_return_t darwin_##name(mach_port_t target, uint32_t mask, mach_port_t port, int behavior, int flavor, \
                                uint32_t *masks, uint32_t *count, mach_port_t *ports, int *behaviors, int *flavors) { \
        (void)target, (void)mask, (void)port, (void)behavior, (void)flavor, (void)masks, (void)ports, (void)behaviors, (void)flavors; \
        if (count) \
            *count = 0; \
        return KERN_SUCCESS; \
    }
EXCEPTION_PORTS_SET(task_set_exception_ports, task)
EXCEPTION_PORTS_SET(thread_set_exception_ports, thread)
EXCEPTION_PORTS_SET(host_set_exception_ports, host)
EXCEPTION_PORTS_SWAP(task_swap_exception_ports, task)
EXCEPTION_PORTS_SWAP(thread_swap_exception_ports, thread)
EXCEPTION_PORTS_SWAP(host_swap_exception_ports, host)

kern_return_t darwin_host_get_exception_ports(mach_port_t host, uint32_t mask, uint32_t *masks, uint32_t *count,
                                              mach_port_t *ports, int *behaviors, int *flavors)
    DARWIN_SYMBOL(host_get_exception_ports);
kern_return_t darwin_host_get_exception_ports(mach_port_t host, uint32_t mask, uint32_t *masks, uint32_t *count,
                                              mach_port_t *ports, int *behaviors, int *flavors) {
    return darwin_task_get_exception_ports(host, mask, masks, count, ports, behaviors, flavors);
}

// MIG's NDR record, which marshalled messages begin with: little-endian,
// ASCII, IEEE floats.
const uint8_t darwin_NDR_record[8] DARWIN_SYMBOL(NDR_record) = { 0, 0, 0, 0, 1, 0, 0, 0 };

// iOS's 16 KB pages.
// arm64 iOS's pages are 16 KB, armv7's 4 KB.
uintptr_t darwin_vm_page_size DARWIN_SYMBOL(vm_page_size) = PERRY_PAGE_SIZE;
uintptr_t darwin_vm_page_mask DARWIN_SYMBOL(vm_page_mask) = PERRY_PAGE_SIZE - 1;
int darwin_vm_page_shift DARWIN_SYMBOL(vm_page_shift) = PERRY_PAGE_SIZE == 16384 ? 14 : 12;
// The kernel's own pages, which a program reads to turn host_statistics64's
// page counts into bytes: the same size here.
uintptr_t darwin_vm_kernel_page_size DARWIN_SYMBOL(vm_kernel_page_size) = PERRY_PAGE_SIZE;
uintptr_t darwin_vm_kernel_page_mask DARWIN_SYMBOL(vm_kernel_page_mask) = PERRY_PAGE_SIZE - 1;
int darwin_vm_kernel_page_shift DARWIN_SYMBOL(vm_kernel_page_shift) = PERRY_PAGE_SIZE == 16384 ? 14 : 12;

// Copies another address's memory, failing rather than faulting where none
// is mapped.
kern_return_t darwin_vm_read_overwrite(mach_port_t task, uintptr_t address, uintptr_t size, uintptr_t data,
                                       uintptr_t *out_size) DARWIN_SYMBOL(vm_read_overwrite);
kern_return_t darwin_vm_read_overwrite(mach_port_t task, uintptr_t address, uintptr_t size, uintptr_t data,
                                       uintptr_t *out_size) {
    (void)task;
    if (address > UINTPTR_MAX - size || data > UINTPTR_MAX - size || !copy_within(data, address, size, false))
        return KERN_INVALID_ADDRESS;
    if (out_size)
        *out_size = size;
    return KERN_SUCCESS;
}

// mach_vm_read_overwrite: the same, with 64-bit addresses, which
// vm_address_t is on arm64.
kern_return_t darwin_mach_vm_read_overwrite(mach_port_t task, uintptr_t address, uintptr_t size, uintptr_t data,
                                            uintptr_t *out_size) DARWIN_SYMBOL(mach_vm_read_overwrite);
kern_return_t darwin_mach_vm_read_overwrite(mach_port_t task, uintptr_t address, uintptr_t size, uintptr_t data,
                                            uintptr_t *out_size) {
    return darwin_vm_read_overwrite(task, address, size, data, out_size);
}

// A copy of memory, in new pages the caller deallocates.
kern_return_t darwin_mach_vm_read(mach_port_t task, uintptr_t address, uintptr_t size, uintptr_t *data, uint32_t *count)
    DARWIN_SYMBOL(mach_vm_read);
kern_return_t darwin_mach_vm_read(mach_port_t task, uintptr_t address, uintptr_t size, uintptr_t *data, uint32_t *count) {
    if (!data || !count || size > UINT32_MAX)
        return KERN_INVALID_ARGUMENT;
    uintptr_t copy = 0;
    kern_return_t result = darwin_vm_allocate(task, &copy, size ? size : 1, 1);   // VM_FLAGS_ANYWHERE
    if (result != KERN_SUCCESS)
        return result;
    uintptr_t copied = 0;
    if (size && (result = darwin_vm_read_overwrite(task, address, size, copy, &copied)) != KERN_SUCCESS) {
        darwin_vm_deallocate(task, copy, size);
        return result;
    }
    *data = copy;
    *count = (uint32_t)size;
    return KERN_SUCCESS;
}

// The pthread for a thread port; only the calling thread's is known.
pthread_t darwin_pthread_from_mach_thread_np(mach_port_t port) DARWIN_SYMBOL(pthread_from_mach_thread_np);
pthread_t darwin_pthread_from_mach_thread_np(mach_port_t port) {
    return port == (mach_port_t)thread_id() ? perry_pthread_to_darwin(pthread_self()) : 0;
}

// The architecture, as NXGetLocalArchInfo describes it.
typedef struct { const char *name; int cputype; int cpusubtype; int byteorder; const char *description; } darwin_arch_info;
#if defined(__arm__)
static const darwin_arch_info local_arch_info = { "armv7", PERRY_CPU_TYPE, PERRY_CPU_SUBTYPE, 1, "arm v7" };
#elif defined(__i386__)
static const darwin_arch_info local_arch_info = { "i386", PERRY_CPU_TYPE, PERRY_CPU_SUBTYPE, 1, "Intel 80x86" };
#elif defined(__x86_64__)
static const darwin_arch_info local_arch_info = { "x86_64", PERRY_CPU_TYPE, PERRY_CPU_SUBTYPE, 1, "Intel x86-64" };
#else
static const darwin_arch_info local_arch_info = { "arm64", PERRY_CPU_TYPE, PERRY_CPU_SUBTYPE, 1, "ARM64" };
#endif

const darwin_arch_info *darwin_NXGetLocalArchInfo(void) DARWIN_SYMBOL(NXGetLocalArchInfo);
const darwin_arch_info *darwin_NXGetLocalArchInfo(void) { return &local_arch_info; }

const darwin_arch_info *darwin_NXGetArchInfoFromCpuType(int type, int subtype) DARWIN_SYMBOL(NXGetArchInfoFromCpuType);
const void *perry_arch_info_from_cpu_type(int32_t cputype, int32_t cpusubtype);
const darwin_arch_info *darwin_NXGetArchInfoFromCpuType(int type, int subtype) {
    if (type == local_arch_info.cputype) return &local_arch_info;
    return perry_arch_info_from_cpu_type(type, subtype);
}

// The 32-bit header's lookup: a 64-bit image has no 32-bit segments, so
// nothing is found there, as on 64-bit Darwin.
const void *darwin_getsectbynamefromheader(const void *header, const char *segment, const char *section)
    DARWIN_SYMBOL(getsectbynamefromheader);
const void *darwin_getsectbynamefromheader(const void *header, const char *segment, const char *section) {
    return header && !perry_macho_is64(header) ? find_section(header, segment, section) : NULL;
}
