// An event loop polling the kqueue descriptor must see the second user
// notification even when the first kevent call has only one output slot.
#include <sys/event.h>
#include <sys/socket.h>
#include <poll.h>
#include <unistd.h>

static int readable(int queue) {
    struct pollfd fd = { queue, POLLIN, 0 };
    int result = poll(&fd, 1, 0);
    return result == 1 && (fd.revents & POLLIN) ? 1 : result == 0 ? 0 : -1;
}

static int users(void) {
    int queue = kqueue();
    if (queue < 0) return 1;
    struct kevent changes[2], event;
    struct timespec now = { 0, 0 };
    for (int i = 0; i < 2; i++)
        EV_SET(&changes[i], i + 1, EVFILT_USER, EV_ADD | EV_CLEAR, NOTE_TRIGGER, 0, 0);
    if (kevent(queue, changes, 2, 0, 0, 0) || readable(queue) != 1) return 2;
    if (kevent(queue, 0, 0, &event, 1, &now) != 1 || event.filter != EVFILT_USER) return 3;
    uintptr_t first = event.ident;
    if (readable(queue) != 1) return 4;
    if (kevent(queue, 0, 0, &event, 1, &now) != 1 || event.filter != EVFILT_USER ||
        event.ident == first || event.ident + first != 3) return 5;
    if (readable(queue) != 0 || kevent(queue, 0, 0, &event, 1, &now) != 0) return 6;
    return close(queue);
}

// A single socket can also fill two slots, one for each filter.
static int duplex(void) {
    int queue = kqueue(), pair[2];
    if (queue < 0 || socketpair(AF_UNIX, SOCK_STREAM, 0, pair)) return 1;
    struct kevent changes[2], event;
    struct timespec now = { 0, 0 };
    EV_SET(&changes[0], pair[0], EVFILT_READ, EV_ADD | EV_CLEAR, 0, 0, 0);
    EV_SET(&changes[1], pair[0], EVFILT_WRITE, EV_ADD | EV_CLEAR, 0, 0, 0);
    if (kevent(queue, changes, 2, 0, 0, 0) || write(pair[1], "x", 1) != 1) return 2;
    if (kevent(queue, 0, 0, &event, 1, &now) != 1) return 3;
    int first = event.filter;
    if (readable(queue) != 1) return 4;
    if (kevent(queue, 0, 0, &event, 1, &now) != 1 ||
        !((first == EVFILT_READ && event.filter == EVFILT_WRITE) ||
          (first == EVFILT_WRITE && event.filter == EVFILT_READ))) return 5;
    if (readable(queue) != 0) return 6;
    close(pair[0]);
    close(pair[1]);
    return close(queue);
}

int main(void) {
    return 10 * users() + duplex();
}
