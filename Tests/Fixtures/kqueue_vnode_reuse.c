typedef unsigned long uintptr_t;
struct timespec { long tv_sec, tv_nsec; };
struct kevent { uintptr_t ident; short filter; unsigned short flags; unsigned int fflags; long data; void *udata; };
int kqueue(void);
int kevent(int, const struct kevent *, int, struct kevent *, int, const struct timespec *);
void *tmpfile(void);
int fileno(void *);
int dup(int);
int close(int);
int dup2(int, int);
long write(int, const void *, unsigned long);
enum { EVFILT_VNODE = -4, EV_ADD = 1, EV_DISABLE = 8, EV_CLEAR = 0x20, NOTE_WRITE = 2 };

// A watcher that reopens a replaced document can get its old fd number.
// Keep both inodes alive so we can also test for writes to the old file.
int main(void) {
    void *original = tmpfile(), *replacement = tmpfile();
    if (!original || !replacement) return 1;
    int old = fileno(original), current = dup(old), queue = kqueue();
    if (old < 0 || current < 0 || queue < 0) return 2;
    struct kevent watch = { current, EVFILT_VNODE, EV_ADD | EV_CLEAR, NOTE_WRITE, 0, 0 };
    struct kevent event;
    struct timespec poll = {0, 0}, timeout = {1, 0};
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 3;
    if (write(old, "a", 1) != 1) return 4;
    // Updating an existing registration must preserve pending changes.
    watch.udata = &watch;
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 5;
    if (kevent(queue, 0, 0, &event, 1, &timeout) != 1 ||
        event.udata != &watch || !(event.fflags & NOTE_WRITE)) return 6;

    if (dup2(fileno(replacement), current) != current) return 7;
    watch.udata = &event;
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 8;
    if (write(old, "b", 1) != 1) return 9;
    if (kevent(queue, 0, 0, &event, 1, &poll) != 0) return 10;
    if (write(current, "c", 1) != 1) return 11;
    if (kevent(queue, 0, 0, &event, 1, &timeout) != 1 ||
        event.ident != (uintptr_t)current || event.filter != EVFILT_VNODE ||
        event.udata != &event || !(event.fflags & NOTE_WRITE)) return 12;
    watch.flags = EV_DISABLE;
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 13;
    if (dup2(old, current) != current) return 14;
    watch.flags = EV_ADD | EV_CLEAR;
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 15;
    if (write(current, "d", 1) != 1) return 16;
    if (kevent(queue, 0, 0, &event, 1, &timeout) != 1 ||
        event.ident != (uintptr_t)current || !(event.fflags & NOTE_WRITE)) return 17;
    // The old inode can still change before the replacement is registered.
    // Its events must not be attributed to the reused descriptor.
    if (dup2(fileno(replacement), current) != current) return 18;
    if (write(old, "x", 1) != 1) return 19;
    if (kevent(queue, 0, 0, &event, 1, &poll) != 0) return 20;
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 21;
    if (close(current) || write(fileno(replacement), "y", 1) != 1) return 22;
    if (kevent(queue, 0, 0, &event, 1, &poll) != 0) return 23;
    return 0;
}
