// Polling a kqueue must still work when kevent64 returned a short batch.
// A single Mach filter takes one message per call, even with spare slots.
#include <mach/mach.h>
#include <poll.h>
#include <sys/event.h>
#include <unistd.h>

static int readable(int queue) {
    struct pollfd fd = { queue, POLLIN, 0 };
    return poll(&fd, 1, 0) == 1 && (fd.revents & POLLIN);
}

int main(void) {
    int queue = kqueue();
    mach_port_t port;
    if (queue < 0 || mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port)) return 1;
    mach_msg_header_t message = { .msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_MAKE_SEND, 0),
                                  .msgh_size = sizeof(message), .msgh_remote_port = port };
    unsigned char buffer[256] __attribute__((aligned(8)));
    struct kevent64_s change = { .ident = port, .filter = EVFILT_MACHPORT, .flags = EV_ADD,
                                .fflags = MACH_RCV_MSG, .ext = { (uintptr_t)buffer, sizeof(buffer) } };
    if (kevent64(queue, &change, 1, 0, 0, 0, 0)) return 2;
    for (int i = 1; i <= 3; i++) {
        message.msgh_id = i;
        if (mach_msg(&message, MACH_SEND_MSG, sizeof(message), 0, 0, 0, 0)) return 3;
    }
    struct timespec now = {0, 0};
    for (int i = 1; i <= 3; i++) {
        struct kevent64_s events[4];
        if (!readable(queue)) return 10 + i;
        if (kevent64(queue, 0, 0, events, 4, 0, &now) != 1 || events[0].fflags ||
            ((mach_msg_header_t *)buffer)->msgh_id != i) return 20 + i;
    }
    if (readable(queue)) return 30;
    mach_port_destroy(mach_task_self(), port);
    return close(queue);
}
