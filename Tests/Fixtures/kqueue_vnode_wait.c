typedef unsigned long uintptr_t;
struct timespec { long tv_sec, tv_nsec; };
struct kevent { uintptr_t ident; short filter; unsigned short flags; unsigned int fflags; long data; void *udata; };
int kqueue(void);
int kevent(int, const struct kevent *, int, struct kevent *, int, const struct timespec *);
void *tmpfile(void);
int fileno(void *);
long write(int, const void *, unsigned long);
enum { EVFILT_VNODE = -4, EVFILT_TIMER = -7, EV_ADD = 1, EV_ONESHOT = 0x10,
       EV_CLEAR = 0x20, NOTE_RENAME = 32 };

int main(void) {
    void *file = tmpfile();
    if (!file) return 1;
    int fd = fileno(file), queue = kqueue();
    if (fd < 0 || queue < 0) return 2;
    struct kevent watch = { fd, EVFILT_VNODE, EV_ADD | EV_CLEAR, NOTE_RENAME, 0, file };
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 3;

    // A write wakes inotify, but the caller only asked for renames.
    // The same kevent call should wait for the timer, even with one slot.
    struct kevent timer = { 42, EVFILT_TIMER, EV_ADD | EV_ONESHOT, 0, 30, file };
    struct kevent event;
    struct timespec timeout = { 1, 0 }, poll = { 0, 0 };
    if (write(fd, "x", 1) != 1) return 4;
    if (kevent(queue, &timer, 1, &event, 1, &timeout) != 1) return 5;
    if (event.filter != EVFILT_TIMER || event.ident != 42 || event.udata != file) return 6;
    if (write(fd, "y", 1) != 1) return 7;
    if (kevent(queue, 0, 0, &event, 1, &poll) != 0) return 8;
    return 0;
}
