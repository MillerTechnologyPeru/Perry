// macOS EV_ADD re-enables an existing registration unless EV_DISABLE is set.
// Exercise both an epoll-backed socket and a pending user notification.
#include <sys/event.h>
#include <sys/socket.h>
#include <unistd.h>

static int check(int queue, uintptr_t ident, short filter, unsigned trigger) {
    struct timespec poll = {0, 0};
    struct kevent change, event;
    EV_SET(&change, ident, filter, EV_ADD | EV_DISPATCH, trigger, 0, &change);
    if (kevent(queue, &change, 1, &event, 1, &poll) != 1 ||
        event.filter != filter || event.udata != &change || (event.flags & EV_ERROR)) return 1;
    if (kevent(queue, 0, 0, &event, 1, &poll) != 0) return 2;

    // Re-add immediately after dispatch, with the socket still readable.
    EV_SET(&change, ident, filter, EV_ADD | EV_DISPATCH, trigger, 0, &event);
    if (kevent(queue, &change, 1, &event, 1, &poll) != 1 ||
        event.filter != filter || event.udata != &event || (event.flags & EV_ERROR)) return 3;

    // EV_DISABLE must still win even if the filter is ready.
    EV_SET(&change, ident, filter, EV_ADD | EV_DISABLE, trigger, 0, 0);
    if (kevent(queue, &change, 1, &event, 1, &poll) != 0) return 4;
    EV_SET(&change, ident, filter, EV_ADD | EV_DISPATCH, trigger, 0, &event);
    if (kevent(queue, &change, 1, &event, 1, &poll) != 1) return 5;
    if (event.filter != filter || event.ident != ident || event.udata != &event ||
        (event.flags & EV_ERROR)) return 6;
    return kevent(queue, 0, 0, &event, 1, &poll) == 0 ? 0 : 7;
}

int main(void) {
    int pair[2], queue = kqueue();
    if (queue < 0 || socketpair(AF_UNIX, SOCK_STREAM, 0, pair) ||
        write(pair[1], "x", 1) != 1) return 10;
    int socket = check(queue, pair[0], EVFILT_READ, 0);
    int user = check(queue, 42, EVFILT_USER, NOTE_TRIGGER);
    return socket * 10 + user;
}
