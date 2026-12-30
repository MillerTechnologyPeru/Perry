// An EV_CLEAR socket notification must survive a full output buffer.
// Build as an x86_64 macOS executable against libSystem.
typedef unsigned long uintptr_t;
struct timespec { long tv_sec, tv_nsec; };
struct kevent { uintptr_t ident; short filter; unsigned short flags; unsigned int fflags; long data; void *udata; };
int kqueue(void);
int dup2(int, int);
int kevent(int, const struct kevent *, int, struct kevent *, int, const struct timespec *);
int socketpair(int, int, int, int *);
long write(int, const void *, unsigned long);
enum { AF_UNIX = 1, SOCK_STREAM = 1, EVFILT_READ = -1, EVFILT_WRITE = -2, EVFILT_USER = -10,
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

// epoll can combine two independent kqueue filters in one ready record.
// The write edge and any following socket's read edge must both survive.
static int duplex(int slots) {
    int pair[2], queue = kqueue();
    if (queue < 0 || socketpair(AF_UNIX, SOCK_STREAM, 0, pair)) return 10;
    struct kevent changes[] = {
        { pair[0], EVFILT_READ, EV_ADD | EV_CLEAR, 0, 0, &pair[0] },
        { pair[0], EVFILT_WRITE, EV_ADD | EV_CLEAR, 0, 0, &pair[1] },
        { pair[1], EVFILT_READ, EV_ADD | EV_CLEAR, 0, 0, &queue }
    };
    if (kevent(queue, changes, slots + 1, 0, 0, 0)) return 11;
    if (write(pair[1], "a", 1) != 1 || (slots == 2 && write(pair[0], "b", 1) != 1)) return 12;
    struct timespec poll = {0, 0};
    struct kevent events[2];
    int seen = 0;
    for (int n = 0; n <= slots; ++n) {
        int count = kevent(queue, 0, 0, events, slots, &poll);
        if (count < 0) return 13;
        if (!count) break;
        for (int i = 0; i < count; ++i) {
            int j = 0;
            while (j <= slots && changes[j].udata != events[i].udata) ++j;
            if (j > slots || (seen & (1 << j)) || events[i].filter != changes[j].filter ||
                events[i].ident != changes[j].ident) return 14;
            seen |= 1 << j;
        }
    }
    return seen == (1 << (slots + 1)) - 1 ? 0 : 15;
}

// A queued write must not follow a descriptor number to another socket.
static int reused(void) {
    int pair[2], replacement[2], queue = kqueue();
    if (queue < 0 || socketpair(AF_UNIX, SOCK_STREAM, 0, pair) ||
        socketpair(AF_UNIX, SOCK_STREAM, 0, replacement)) return 20;
    struct kevent changes[] = {
        { pair[0], EVFILT_READ, EV_ADD | EV_CLEAR, 0, 0, 0 },
        { pair[0], EVFILT_WRITE, EV_ADD | EV_CLEAR, 0, 0, 0 }
    }, event;
    if (kevent(queue, changes, 2, 0, 0, 0) || write(pair[1], "x", 1) != 1) return 21;
    struct timespec poll = {0, 0};
    if (kevent(queue, 0, 0, &event, 1, &poll) != 1) return 22;
    if (dup2(replacement[0], pair[0]) != pair[0]) return 23;
    return kevent(queue, 0, 0, &event, 1, &poll) != 0;
}

int main(void) {
    for (int slots = 1; slots <= 2; ++slots) {
        int result = check(slots);
        if (result) return result;
        result = duplex(slots);
        if (result) return result;
    }
    return reused();
}
