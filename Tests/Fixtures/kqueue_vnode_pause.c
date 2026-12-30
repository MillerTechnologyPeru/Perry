typedef unsigned long uintptr_t;
struct timespec { long tv_sec, tv_nsec; };
struct kevent { uintptr_t ident; short filter; unsigned short flags; unsigned int fflags; long data; void *udata; };
int kqueue(void);
int kevent(int, const struct kevent *, int, struct kevent *, int, const struct timespec *);
void *tmpfile(void);
int fileno(void *);
long write(int, const void *, unsigned long);
enum { EVFILT_VNODE = -4, EV_ADD = 1, EV_ENABLE = 4, EV_DISABLE = 8,
       EV_CLEAR = 0x20, EV_DISPATCH = 0x80, NOTE_WRITE = 2 };

int main(void) {
    void *file = tmpfile();
    if (!file) return 1;
    int fd = fileno(file), queue = kqueue();
    if (fd < 0 || queue < 0) return 2;
    struct kevent watch = { fd, EVFILT_VNODE, EV_ADD | EV_CLEAR | EV_DISABLE | EV_DISPATCH,
                            NOTE_WRITE, 0, file };
    struct kevent event;
    struct timespec poll = {0, 0}, timeout = {1, 0};
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 3;

    // Start disabled, then let EV_DISPATCH pause delivery after each event.
    for (int i = 0; i < 3; ++i) {
        if (i == 2) {
            watch.flags = EV_ENABLE;
            if (kevent(queue, &watch, 1, 0, 0, 0)) return 4;
            watch.flags = EV_DISABLE;
            if (kevent(queue, &watch, 1, 0, 0, 0)) return 5;
        }
        if (write(fd, "x", 1) != 1) return 6;
        if (kevent(queue, 0, 0, &event, 1, &poll) != 0) return 7;
        watch.flags = EV_ENABLE;
        if (kevent(queue, &watch, 1, &event, 1, &timeout) != 1) return 8;
        if (event.filter != EVFILT_VNODE || event.ident != (uintptr_t)fd ||
            event.udata != file || event.fflags != NOTE_WRITE) return 9;
        if (kevent(queue, 0, 0, &event, 1, &poll) != 0) return 10;
    }
    // Re-adding the same watch also enables it. Preserve a pending write.
    if (write(fd, "y", 1) != 1) return 11;
    if (kevent(queue, 0, 0, &event, 1, &poll) != 0) return 12;
    watch.flags = EV_ADD | EV_CLEAR;
    if (kevent(queue, &watch, 1, &event, 1, &timeout) != 1 ||
        event.fflags != NOTE_WRITE) return 13;
    return 0;
}
