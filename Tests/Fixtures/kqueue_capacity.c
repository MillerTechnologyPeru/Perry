// An EV_CLEAR socket notification must survive a full output buffer.
// Build as an x86_64 macOS executable against libSystem.
typedef unsigned long uintptr_t;
struct timespec { long tv_sec, tv_nsec; };
struct kevent { uintptr_t ident; short filter; unsigned short flags; unsigned int fflags; long data; void *udata; };
int kqueue(void);
int kevent(int, const struct kevent *, int, struct kevent *, int, const struct timespec *);
int socketpair(int, int, int, int *);
long write(int, const void *, unsigned long);
enum { AF_UNIX = 1, SOCK_STREAM = 1, EVFILT_READ = -1, EVFILT_USER = -10,
       EV_ADD = 1, EV_CLEAR = 0x20, NOTE_TRIGGER = 0x01000000 };

static int check(int slots) {
    int pair[2], queue = kqueue();
    if (queue < 0 || socketpair(AF_UNIX, SOCK_STREAM, 0, pair)) return 1;
    struct kevent changes[3], events[2];
    changes[0] = (struct kevent){ 9, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, 0 };
    for (int i = 0; i < slots; i++)
        changes[i + 1] = (struct kevent){ pair[i], EVFILT_READ, EV_ADD | EV_CLEAR, 0, 0, 0 };
    if (kevent(queue, changes, slots + 1, 0, 0, 0)) return 2;
    for (int i = 0; i < slots; i++)
        if (write(pair[1 - i], "x", 1) != 1) return 3;
    changes[0] = (struct kevent){ 9, EVFILT_USER, 0, NOTE_TRIGGER, 0, 0 };
    if (kevent(queue, changes, 1, 0, 0, 0)) return 4;

    struct timespec poll = {0, 0};
    int seen = 0, total = 0;
    while (total < slots + 1) {
        int count = kevent(queue, 0, 0, events, slots, &poll);
        if (count <= 0) return 5;
        for (int i = 0; i < count; i++)
            for (int j = 0; j <= slots; j++)
                if (events[i].filter == changes[j].filter && events[i].ident == changes[j].ident)
                    seen |= 1 << j;
        total += count;
    }
    if (total != slots + 1 || seen != (1 << (slots + 1)) - 1) return 6;
    return kevent(queue, 0, 0, events, slots, &poll) != 0;
}

int main(void) {
    int result = check(1);
    return result ? result : check(2);
}
