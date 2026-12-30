// kqueue and kevent over epoll. A kqueue is an epoll descriptor with a
// table of what was registered on it: reading and writing descriptors
// (EVFILT_READ, EVFILT_WRITE), timers (EVFILT_TIMER, a timerfd each), user
// events (EVFILT_USER, which an eventfd of the queue's wakes it for), Mach
// ports (EVFILT_MACHPORT, which mach.c's ports tell the queues about as
// messages arrive) and processes' exits (EVFILT_PROC's NOTE_EXIT, a pidfd
// each), and file changes (EVFILT_VNODE, an inotify descriptor each).
// Events come back as Darwin's struct kevent, with EV_ADD, EV_DELETE,
// EV_ENABLE, EV_DISABLE, EV_ONESHOT, EV_CLEAR, EV_DISPATCH and EV_RECEIPT
// as Darwin treats them; other filters are refused with EINVAL.

#include "PerrySystem.h"

int perry_signal_to_linux(int signal);

#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <poll.h>
#include <sys/eventfd.h>
#include <signal.h>
#include <sys/inotify.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/timerfd.h>
#include <sys/wait.h>

#ifndef SYS_pidfd_open
#define SYS_pidfd_open 434    // every architecture's, from Linux 5.3
#endif
#include <time.h>
#include <unistd.h>

// dyld.c's: the SDK the program was linked with, 0 for 10.6's and earlier.
uint32_t darwin_dyld_get_program_sdk_version(void) DARWIN_SYMBOL(dyld_get_program_sdk_version);

/// A change or an event, at kevent64's width: kevent's records are these
/// without the two words of extension.
struct kev {
    uintptr_t ident;
    int16_t filter;
    uint16_t flags;
    uint32_t fflags;
    intptr_t data;
    void *udata;
    uint64_t ext[2];
};

/// Darwin's struct kevent.
struct darwin_kevent {
    uintptr_t ident;
    int16_t filter;
    uint16_t flags;
    uint32_t fflags;
    intptr_t data;
    void *udata;
};

struct darwin_timespec { long tv_sec; long tv_nsec; };

enum {
    EVFILT_READ_ = -1, EVFILT_WRITE_ = -2, EVFILT_VNODE_ = -4, EVFILT_PROC_ = -5, EVFILT_MACHPORT_ = -8, EVFILT_TIMER_ = -7, EVFILT_USER_ = -10,
    EV_ADD_ = 0x1, EV_DELETE_ = 0x2, EV_ENABLE_ = 0x4, EV_DISABLE_ = 0x8, EV_ONESHOT_ = 0x10,
    EV_CLEAR_ = 0x20, EV_RECEIPT_ = 0x40, EV_DISPATCH_ = 0x80, EV_ERROR_ = 0x4000, EV_EOF_ = 0x8000,
};

enum {
    NOTE_SECONDS_ = 0x1, NOTE_USECONDS_ = 0x2, NOTE_NSECONDS_ = 0x4, NOTE_ABSOLUTE_ = 0x8,
    NOTE_TRIGGER_ = 0x01000000, NOTE_FFLAGSMASK_ = 0x00ffffff, NOTE_FFCTRLMASK_ = 0xc0000000,
    NOTE_FFAND_ = 0x40000000, NOTE_FFOR_ = 0x80000000, NOTE_FFCOPY_ = 0xc0000000,
    NOTE_EXIT_ = 0x80000000, NOTE_EXITSTATUS_ = 0x04000000,
};

/// MACH_RCV_MSG: a Mach port's event takes the message into the buffer the
/// change gave; and the receive's result for no message.
enum { MACH_RCV_MSG_ = 0x2, MACH_RCV_TIMED_OUT_ = 0x10004003 };

/// What epoll's data says a ready descriptor is.
enum { TAG_DESCRIPTOR = 1, TAG_TIMER = 2, TAG_WAKE = 3, TAG_PROCESS = 4, TAG_VNODE = 5 };

typedef struct entry {
    uintptr_t ident;
    int16_t filter;
    uint16_t flags;         // EV_ONESHOT, EV_CLEAR, EV_DISPATCH as registered
    uint32_t fflags;
    intptr_t data;
    void *udata;
    uint64_t ext[2];        // a Mach port's receive buffer and its size
    bool enabled;
    bool pending_write;     // a write edge that did not fit alongside a read
    bool triggered;         // a user event, until delivered
    int timer;              // a timer's timerfd, a process's pidfd, an inotify descriptor, or -1
    dev_t device;
    ino_t inode;
    off_t size;
    nlink_t links;
    struct entry *next;
} entry;

typedef struct queue {
    int epoll;              // the descriptor the last kevent named
    int descriptors;        // how many of queues[] are this one
    int wake;               // eventfd for user events
    entry *entries;
    pthread_mutex_t lock;
} queue;

/// Queues by their descriptor: a queue made on a descriptor number
/// replaces whatever an earlier, since closed, queue there left.
enum { MAX_QUEUES = 4096 };
static queue *queues[MAX_QUEUES];
static pthread_mutex_t queues_lock = PTHREAD_MUTEX_INITIALIZER;

/// How many Mach port entries there are, so that sending a message looks at
/// the queues only when one may be waiting for it.
static int port_entries;

/// Lets go of one of a queue's descriptors, under queues_lock.
static void free_queue(queue *q) {
    if (--q->descriptors > 0) return;
    for (entry *e = q->entries, *next; e; e = next) {
        next = e->next;
        if (e->filter == EVFILT_MACHPORT_) __atomic_fetch_sub(&port_entries, 1, __ATOMIC_RELAXED);
        if (e->timer >= 0) close(e->timer);
        free(e);
    }
    if (q->wake >= 0) close(q->wake);
    pthread_mutex_destroy(&q->lock);
    free(q);
}

static uint64_t tag(int kind, int fd) { return ((uint64_t)kind << 32) | (uint32_t)fd; }

int darwin_kqueue(void) DARWIN_SYMBOL(kqueue);
int darwin_kqueue(void) {
    int epoll = epoll_create1(EPOLL_CLOEXEC);
    if (epoll < 0) return -1;
    if (epoll >= MAX_QUEUES) {
        close(epoll);
        errno = EMFILE;
        return -1;
    }
    queue *q = calloc(1, sizeof(*q));
    q->epoll = epoll;
    q->descriptors = 1;
    q->wake = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
    pthread_mutex_init(&q->lock, NULL);
    struct epoll_event event = { .events = EPOLLIN, .data.u64 = tag(TAG_WAKE, q->wake) };
    epoll_ctl(epoll, EPOLL_CTL_ADD, q->wake, &event);
    pthread_mutex_lock(&queues_lock);
    queue *old = queues[epoll];
    queues[epoll] = q;
    if (old) free_queue(old);
    pthread_mutex_unlock(&queues_lock);
    return epoll;
}

/// A duplicate of a queue's descriptor is the same queue, as Rust's mio
/// expects of the one it clones.
void perry_kqueue_duplicated(int from, int to) {
    if (from < 0 || from >= MAX_QUEUES || to < 0 || to >= MAX_QUEUES || from == to) return;
    pthread_mutex_lock(&queues_lock);
    queue *q = queues[from];
    if (q && queues[to] != q) {
        queue *old = queues[to];
        q->descriptors++;
        queues[to] = q;
        if (old) free_queue(old);
    }
    pthread_mutex_unlock(&queues_lock);
}

static entry *find(queue *q, uintptr_t ident, int16_t filter) {
    for (entry *e = q->entries; e; e = e->next)
        if (e->ident == ident && e->filter == filter) return e;
    return NULL;
}

/// Points epoll at what a descriptor's read and write entries want.
static int update_descriptor(queue *q, int fd) {
    entry *read = find(q, (uintptr_t)fd, EVFILT_READ_), *write = find(q, (uintptr_t)fd, EVFILT_WRITE_);
    // Changing either filter rearms both directions in epoll.
    if (write) write->pending_write = false;
    uint32_t events = 0;
    bool edge = true;
    if (read && read->enabled) { events |= EPOLLIN | EPOLLRDHUP; edge &= (read->flags & EV_CLEAR_) != 0; }
    if (write && write->enabled) { events |= EPOLLOUT; edge &= (write->flags & EV_CLEAR_) != 0; }
    if (!events) {
        epoll_ctl(q->epoll, EPOLL_CTL_DEL, fd, NULL);
        return 0;
    }
    if (edge) events |= EPOLLET;
    struct epoll_event event = { .events = events, .data.u64 = tag(TAG_DESCRIPTOR, fd) };
    if (epoll_ctl(q->epoll, EPOLL_CTL_MOD, fd, &event) == 0) return 0;
    if (errno != ENOENT) return -1;
    return epoll_ctl(q->epoll, EPOLL_CTL_ADD, fd, &event);
}

/// Arms a timer from its period in the units fflags name.
static int arm_timer(entry *e) {
    int64_t amount = e->data;
    int64_t nanoseconds = (e->fflags & NOTE_SECONDS_) ? amount * 1000000000LL
        : (e->fflags & NOTE_USECONDS_) ? amount * 1000LL
        : (e->fflags & NOTE_NSECONDS_) ? amount
        : amount * 1000000LL;
    if (nanoseconds <= 0) nanoseconds = 1;
    struct itimerspec spec = {0};
    spec.it_value.tv_sec = nanoseconds / 1000000000LL;
    spec.it_value.tv_nsec = nanoseconds % 1000000000LL;
    if (!(e->flags & EV_ONESHOT_) && !(e->fflags & NOTE_ABSOLUTE_)) spec.it_interval = spec.it_value;
    int flags = 0;
    if (e->fflags & NOTE_ABSOLUTE_) {
        // Absolute deadlines are wall-clock times.
        flags = TFD_TIMER_ABSTIME;
    }
    if (!e->enabled) memset(&spec, 0, sizeof(spec));
    return timerfd_settime(e->timer, flags, &spec, NULL);
}

enum {
    NOTE_DELETE_ = 1, NOTE_WRITE_ = 2, NOTE_EXTEND_ = 4, NOTE_ATTRIB_ = 8,
    NOTE_LINK_ = 16, NOTE_RENAME_ = 32, NOTE_REVOKE_ = 64
};

// Suspend readiness, not the inotify watch. Writes must accumulate until
// EV_ENABLE, without waking a thread waiting for a different knote.
static int update_vnode(queue *q, entry *e, int operation) {
    struct epoll_event event = { .events = e->enabled ? EPOLLIN : 0, .data.u64 = tag(TAG_VNODE, e->timer) };
    return epoll_ctl(q->epoll, operation, e->timer, &event) ? errno : 0;
}

// Follow the open descriptor, including files already unlinked by the caller.
// Separate instances keep independent registrations for aliases of one inode.
static int watch_vnode(queue *q, entry *e) {
    struct stat st;
    if (fstat((int)e->ident, &st)) return errno;
    if (e->timer >= 0) {
        // inotify follows the inode even after the guest closes its fd.
        // Preserve queued notes only if this is still the same file.
        if (e->device == st.st_dev && e->inode == st.st_ino)
            return update_vnode(q, e, EPOLL_CTL_MOD);
        epoll_ctl(q->epoll, EPOLL_CTL_DEL, e->timer, NULL);
        close(e->timer);
    }
    e->device = st.st_dev;
    e->inode = st.st_ino;
    e->size = st.st_size;
    e->links = st.st_nlink;
    char path[64];
    snprintf(path, sizeof(path), "/proc/self/fd/%d", (int)e->ident);
    e->timer = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
    if (e->timer < 0) return errno;
    uint32_t mask = IN_ATTRIB | IN_MODIFY | IN_DELETE_SELF | IN_MOVE_SELF;
    if (S_ISDIR(st.st_mode)) mask |= IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO;
    if (inotify_add_watch(e->timer, path, mask) < 0) return errno;
    return update_vnode(q, e, EPOLL_CTL_ADD);
}

static int apply_change(queue *q, const struct kev *change);

static uint32_t vnode_changes(queue *q, entry *e) {
    _Alignas(struct inotify_event) char buffer[4096];
    // One kevent combines all pending notes. Snapshot the byte count so a
    // busy writer cannot keep us draining the watch under the queue lock.
    int pending = 0;
    if (ioctl(e->timer, FIONREAD, &pending) < 0) pending = sizeof(buffer);
    uint32_t notes = 0;
    while (pending > 0) {
        size_t length = (size_t)pending < sizeof(buffer) ? (size_t)pending : sizeof(buffer);
        ssize_t n = read(e->timer, buffer, length);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        pending -= (int)n;
        for (ssize_t i = 0; i < n;) {
            struct inotify_event *event = (void *)(buffer + i);
            i += sizeof(*event) + event->len;
            if (event->mask & (IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO)) notes |= NOTE_WRITE_;
            if (event->len) continue;
            if (event->mask & IN_MODIFY) notes |= NOTE_WRITE_;
            if (event->mask & IN_ATTRIB) notes |= NOTE_ATTRIB_;
            if (event->mask & IN_MOVE_SELF) notes |= NOTE_RENAME_;
            if (event->mask & IN_DELETE_SELF) notes |= NOTE_DELETE_;
            if (event->mask & IN_UNMOUNT) notes |= NOTE_REVOKE_;
        }
    }
    struct stat st;
    // inotify follows the original inode after close or dup2. A queued
    // change for it must not reach a new owner of the descriptor number.
    if (fstat((int)e->ident, &st) < 0) {
        if (errno != EBADF) return notes & e->fflags;
    } else if (st.st_dev == e->device && st.st_ino == e->inode) {
        if (st.st_size > e->size) notes |= NOTE_EXTEND_;
        if (st.st_nlink != e->links) notes |= st.st_nlink ? NOTE_LINK_ : NOTE_DELETE_;
        e->size = st.st_size;
        e->links = st.st_nlink;
        return notes & e->fflags;
    }
    apply_change(q, &(struct kev){ .ident = e->ident, .filter = EVFILT_VNODE_, .flags = EV_DELETE_ });
    return 0;
}

static int apply_change(queue *q, const struct kev *change) {
    int16_t filter = change->filter;
    if (filter != EVFILT_READ_ && filter != EVFILT_WRITE_ && filter != EVFILT_TIMER_ && filter != EVFILT_USER_ &&
        filter != EVFILT_MACHPORT_ && filter != EVFILT_PROC_ && filter != EVFILT_VNODE_)
        return EINVAL;
    entry *e = find(q, change->ident, filter);
    if (change->flags & EV_DELETE_) {
        if (!e) return ENOENT;
        for (entry **link = &q->entries; *link; link = &(*link)->next) {
            if (*link == e) { *link = e->next; break; }
        }
        if (e->timer >= 0) {
            epoll_ctl(q->epoll, EPOLL_CTL_DEL, e->timer, NULL);
            close(e->timer);
        }
        if (filter == EVFILT_MACHPORT_) __atomic_fetch_sub(&port_entries, 1, __ATOMIC_RELAXED);
        int fd = (int)e->ident;
        free(e);
        if (filter == EVFILT_READ_ || filter == EVFILT_WRITE_) update_descriptor(q, fd);
        return 0;
    }
    bool added = false;
    if (!e) {
        if (!(change->flags & EV_ADD_)) return ENOENT;
        e = calloc(1, sizeof(*e));
        e->ident = change->ident;
        e->filter = filter;
        e->timer = -1;
        e->enabled = true;
        e->next = q->entries;
        q->entries = e;
        added = true;
        if (filter == EVFILT_MACHPORT_) __atomic_fetch_add(&port_entries, 1, __ATOMIC_RELAXED);
        if (filter == EVFILT_PROC_) {
            // Readable once the process has exited, even if it already has.
            e->timer = (int)syscall(SYS_pidfd_open, (pid_t)change->ident, 0);
            if (e->timer < 0) {
                int error = errno == EINVAL ? ESRCH : errno;
                apply_change(q, &(struct kev){ .ident = e->ident, .filter = filter, .flags = EV_DELETE_ });
                return error;
            }
            struct epoll_event event = { .events = EPOLLIN, .data.u64 = tag(TAG_PROCESS, e->timer) };
            epoll_ctl(q->epoll, EPOLL_CTL_ADD, e->timer, &event);
        }
    }
    if (change->flags & EV_ADD_) {
        e->flags = change->flags & (EV_ONESHOT_ | EV_CLEAR_ | EV_DISPATCH_);
        e->udata = change->udata;
        if (filter != EVFILT_USER_) { e->fflags = change->fflags; e->data = change->data; }
        e->ext[0] = change->ext[0];
        e->ext[1] = change->ext[1];
    }
    // EV_ADD also rearms registrations disabled by EV_DISPATCH.
    bool was_enabled = e->enabled;
    if (change->flags & (EV_ADD_ | EV_ENABLE_)) e->enabled = true;
    if (change->flags & EV_DISABLE_) e->enabled = false;
    switch (filter) {
    case EVFILT_READ_:
    case EVFILT_WRITE_:
        if (update_descriptor(q, (int)e->ident) != 0) {
            int error = errno;
            if (added) apply_change(q, &(struct kev){ .ident = e->ident, .filter = filter, .flags = EV_DELETE_ });
            return error;
        }
        return 0;
    case EVFILT_VNODE_: {
        if (!(change->flags & EV_ADD_)) return update_vnode(q, e, EPOLL_CTL_MOD);
        int error = watch_vnode(q, e);
        if (error) apply_change(q, &(struct kev){ .ident = e->ident, .filter = filter, .flags = EV_DELETE_ });
        return error;
    }
    case EVFILT_TIMER_:
        if (e->timer < 0) {
            e->timer = timerfd_create((change->fflags & NOTE_ABSOLUTE_) ? CLOCK_REALTIME : CLOCK_MONOTONIC,
                                      TFD_CLOEXEC | TFD_NONBLOCK);
            if (e->timer < 0) return errno;
            struct epoll_event event = { .events = EPOLLIN, .data.u64 = tag(TAG_TIMER, e->timer) };
            epoll_ctl(q->epoll, EPOLL_CTL_ADD, e->timer, &event);
        }
        if ((change->flags & (EV_ADD_ | EV_ENABLE_ | EV_DISABLE_)) && arm_timer(e) != 0) return errno;
        return 0;
    case EVFILT_MACHPORT_: {
        // A name that is no port or port set is no entry; one with messages
        // waiting wakes the queue's waiters.
        int pending = perry_mach_port_pending((uint32_t)e->ident);
        if (pending < 0) {
            apply_change(q, &(struct kev){ .ident = e->ident, .filter = filter, .flags = EV_DELETE_ });
            return ENOENT;
        }
        if (pending > 0 && e->enabled) {
            uint64_t one = 1;
            (void)!write(q->wake, &one, sizeof(one));
        }
        return 0;
    }
    case EVFILT_PROC_:
        // Only the exit is told: forks and execs (NOTE_FORK, NOTE_EXEC) aren't.
        return 0;
    case EVFILT_USER_: {
        uint32_t value = change->fflags & NOTE_FFLAGSMASK_;
        switch (change->fflags & NOTE_FFCTRLMASK_) {
        case NOTE_FFAND_: e->fflags &= value; break;
        case NOTE_FFOR_: e->fflags |= value; break;
        case NOTE_FFCOPY_: e->fflags = value; break;
        default: break;
        }
        if (change->fflags & NOTE_TRIGGER_) e->triggered = true;
        // A waiter may already have consumed the wake before the disable.
        if (e->enabled && e->triggered && (!was_enabled || (change->fflags & NOTE_TRIGGER_))) {
            uint64_t one = 1;
            (void)!write(q->wake, &one, sizeof(one));
        }
        return 0;
    }
    }
    return EINVAL;
}

/// After an entry's event is delivered: gone with EV_ONESHOT, disabled
/// with EV_DISPATCH, reset if a user event with EV_CLEAR.
static void delivered(queue *q, entry *e) {
    if (e->filter == EVFILT_USER_ && (e->flags & EV_CLEAR_)) e->triggered = false;
    if (e->flags & EV_ONESHOT_) {
        apply_change(q, &(struct kev){ .ident = e->ident, .filter = e->filter, .flags = EV_DELETE_ });
    } else if (e->flags & EV_DISPATCH_) {
        e->enabled = false;
        if (e->filter == EVFILT_READ_ || e->filter == EVFILT_WRITE_) update_descriptor(q, (int)e->ident);
        if (e->filter == EVFILT_TIMER_) arm_timer(e);
        if (e->filter == EVFILT_VNODE_) update_vnode(q, e, EPOLL_CTL_MOD);
    }
}

static void report(struct kev *out, entry *e, uint16_t extra, intptr_t data) {
    *out = (struct kev){ .ident = e->ident, .filter = e->filter, .flags = (uint16_t)(e->flags | extra),
                                   .fflags = e->filter == EVFILT_USER_ ? e->fflags : 0, .data = data, .udata = e->udata };
}

/// An exited process's event: NOTE_EXIT, with EV_EOF and EV_ONESHOT as
/// Darwin gives them, and with NOTE_EXITSTATUS the wait status in the data,
/// read without reaping the process so the program's own wait still can.
/// The status is laid out alike on both systems, but signals are numbered
/// apart.
static void process_exited(struct kev *out, entry *e, int pidfd) {
    intptr_t status = 0;
    siginfo_t info = { 0 };
    if ((e->fflags & NOTE_EXITSTATUS_) && waitid((idtype_t)3, (id_t)pidfd, &info, WEXITED | WNOWAIT) == 0) {   // P_PIDFD
        int signal = 0;
        for (int darwin = 1; darwin <= 31 && info.si_code != CLD_EXITED; darwin++)
            if (perry_signal_to_linux(darwin) == info.si_status) { signal = darwin; break; }
        if (info.si_code == CLD_EXITED) status = (info.si_status & 0xff) << 8;
        else status = signal | (info.si_code == CLD_DUMPED ? 0x80 : 0);
    }
    report(out, e, EV_EOF_ | EV_ONESHOT_, status);
    out->fflags = NOTE_EXIT_ | (e->fflags & NOTE_EXITSTATUS_);
}

/// The user events triggered and enabled, and the Mach ports with messages
/// waiting, as many as fit. A port's event is for as long as it has a
/// message; with MACH_RCV_MSG and a buffer, it takes the message into the
/// buffer, followed by the trailer, and tells its size and how the receive
/// went. Otherwise the event's data is the port's name.
static int collect_ready(queue *q, struct kev *events, int capacity, int count) {
    for (entry *e = q->entries, *next; e && count < capacity; e = next) {
        next = e->next;
        if (!e->enabled) continue;
        if (e->pending_write) {
            e->pending_write = false;
            // The caller may have closed, reused or filled the socket.
            struct stat st;
            struct pollfd pfd = { .fd = (int)e->ident, .events = POLLOUT };
            if (fstat(pfd.fd, &st) || st.st_dev != e->device || st.st_ino != e->inode ||
                poll(&pfd, 1, 0) <= 0 || !(pfd.revents & (POLLOUT | POLLHUP | POLLERR))) continue;
            report(&events[count++], e, (pfd.revents & (POLLHUP | POLLERR)) ? EV_EOF_ : 0, 65536);
            delivered(q, e);
        } else if (e->filter == EVFILT_USER_ && e->triggered) {
            report(&events[count++], e, 0, 0);
            delivered(q, e);
        } else if (e->filter == EVFILT_MACHPORT_ && perry_mach_port_pending((uint32_t)e->ident) > 0) {
            struct kev *out = &events[count];
            report(out, e, EV_ADD_, (intptr_t)e->ident);
            if ((e->fflags & MACH_RCV_MSG_) && e->ext[0]) {
                uint32_t size = 0;
                int result = perry_mach_port_take((uint32_t)e->ident, (void *)(uintptr_t)e->ext[0], (uint32_t)e->ext[1], &size);
                if (result == (int)MACH_RCV_TIMED_OUT_) continue;   // taken by another thread
                out->data = 0;
                out->fflags = (uint32_t)result;
                out->ext[0] = e->ext[0];
                out->ext[1] = size;
            }
            count++;
            delivered(q, e);
        }
    }
    return count;
}

/// A message has arrived on a port (in a port set, if `set` is not 0): wakes
/// the queues that watch either.
void perry_kqueue_port_changed(uint32_t name, uint32_t set) {
    if (__atomic_load_n(&port_entries, __ATOMIC_RELAXED) == 0) return;
    pthread_mutex_lock(&queues_lock);
    for (int i = 0; i < MAX_QUEUES; i++) {
        queue *q = queues[i];
        if (!q) continue;
        pthread_mutex_lock(&q->lock);
        for (entry *e = q->entries; e; e = e->next) {
            if (e->filter == EVFILT_MACHPORT_ && e->enabled && (e->ident == name || (set && e->ident == set))) {
                uint64_t one = 1;
                (void)!write(q->wake, &one, sizeof(one));
                break;
            }
        }
        pthread_mutex_unlock(&q->lock);
    }
    pthread_mutex_unlock(&queues_lock);
}

// Reading the eventfd consumes the entire counter. A caller that polls
// the kqueue descriptor before its next kevent needs a fresh wake for
// remaining notifications. Even a short batch can leave a Mach filter
// ready because collect_ready takes at most one message per port.
static void wake_remaining(queue *q) {
    for (entry *e = q->entries; e; e = e->next) {
        if (!e->enabled) continue;
        if (e->pending_write || (e->filter == EVFILT_USER_ && e->triggered) ||
            (e->filter == EVFILT_MACHPORT_ && perry_mach_port_pending((uint32_t)e->ident) > 0)) {
            uint64_t one = 1;
            (void)!write(q->wake, &one, sizeof(one));
            return;
        }
    }
}

static int kevent_core(int kq, const struct kev *changes, int change_count, struct kev *events, int event_count,
                       const struct darwin_timespec *timeout) {
    pthread_mutex_lock(&queues_lock);
    queue *q = kq >= 0 && kq < MAX_QUEUES ? queues[kq] : NULL;
    pthread_mutex_unlock(&queues_lock);
    if (!q) {
        errno = EBADF;
        return -1;
    }
    int count = 0;
    pthread_mutex_lock(&q->lock);
    // The one the queue was made on may be closed by now.
    q->epoll = kq;
    for (int i = 0; i < change_count; i++) {
        int error = apply_change(q, &changes[i]);
        if (error || (changes[i].flags & EV_RECEIPT_)) {
            if (count < event_count) {
                // The change comes back with EV_ERROR added to its flags, as
                // macOS returns it now. Mac OS X 10.6's kernel and earlier
                // ones returned EV_ERROR alone, which libevent 1.4 and 2.0
                // test for before they use kqueue; a program linked with
                // those SDKs (one with no SDK version) gets that.
                events[count] = changes[i];
                events[count].flags = darwin_dyld_get_program_sdk_version() == 0 ? EV_ERROR_ : changes[i].flags | EV_ERROR_;
                events[count].data = perry_darwin_errno_from_linux(error);
                count++;
            } else if (error) {
                pthread_mutex_unlock(&q->lock);
                errno = error;
                return -1;
            }
        }
    }
    if (count || event_count <= 0) {
        pthread_mutex_unlock(&q->lock);
        return count;
    }
    count = collect_ready(q, events, event_count, count);
    // The wake counter covers the user and port events just inspected.
    // Writers hold this same lock. Any excess stays pending for the next call.
    bool collected = count != 0;
    if (collected) {
        uint64_t value;
        (void)!read(q->wake, &value, sizeof(value));
        if (count == event_count) wake_remaining(q);
    }
    pthread_mutex_unlock(&q->lock);

    // epoll consumes edge notifications even if we never copy them out.
    if (count == event_count) return count;

    int wait = -1;
    if (count) wait = 0;
    else if (timeout) wait = (int)(timeout->tv_sec * 1000 + (timeout->tv_nsec + 999999) / 1000000);
    struct timespec start;
    if (wait > 0) clock_gettime(CLOCK_MONOTONIC, &start);
    int budget = wait;
    struct epoll_event ready[64];
    int remaining = event_count - count;
    int capacity = remaining < 64 ? remaining : 64;
    int found;
retry:
    found = epoll_wait(q->epoll, ready, capacity, wait);
    if (found < 0) {
        if (errno == EINTR && count) return count;
        return count ? count : -1;
    }
    pthread_mutex_lock(&q->lock);
    bool woke = false, filtered_vnode = false;
    for (int i = 0; i < found && count < event_count; i++) {
        int kind = (int)(ready[i].data.u64 >> 32), fd = (int)(uint32_t)ready[i].data.u64;
        uint32_t flags = ready[i].events;
        if (kind == TAG_WAKE) {
            uint64_t value;
            while (read(q->wake, &value, sizeof(value)) > 0) {}
            woke = true;
        } else if (kind == TAG_TIMER) {
            uint64_t expirations = 0;
            if (read(fd, &expirations, sizeof(expirations)) <= 0) continue;
            for (entry *e = q->entries; e; e = e->next) {
                if (e->filter != EVFILT_TIMER_ || e->timer != fd || !e->enabled) continue;
                report(&events[count++], e, 0, (intptr_t)expirations);
                delivered(q, e);
                break;
            }
        } else if (kind == TAG_VNODE) {
            for (entry *e = q->entries; e; e = e->next) {
                if (e->filter != EVFILT_VNODE_ || e->timer != fd) continue;
                // Another thread may have disabled the watch after epoll_wait.
                if (!e->enabled) break;
                uint32_t notes = vnode_changes(q, e);
                if (!notes) filtered_vnode = true;
                else {
                    report(&events[count], e, 0, 0);
                    events[count++].fflags = notes;
                    delivered(q, e);
                }
                break;
            }
        } else if (kind == TAG_PROCESS) {
            for (entry *e = q->entries; e; e = e->next) {
                if (e->filter != EVFILT_PROC_ || e->timer != fd) continue;
                if (e->enabled && (e->fflags & NOTE_EXIT_)) process_exited(&events[count++], e, fd);
                // The process is gone: its entry goes, as Darwin's does.
                apply_change(q, &(struct kev){ .ident = e->ident, .filter = EVFILT_PROC_, .flags = EV_DELETE_ });
                break;
            }
        } else if (kind == TAG_DESCRIPTOR) {
            uint16_t eof = (flags & (EPOLLHUP | EPOLLRDHUP | EPOLLERR)) ? EV_EOF_ : 0;
            bool rearmed = false;
            entry *read_entry = find(q, (uintptr_t)fd, EVFILT_READ_);
            if (read_entry && read_entry->enabled && (flags & (EPOLLIN | EPOLLHUP | EPOLLRDHUP | EPOLLERR))) {
                int available = 0;
                if (ioctl(fd, FIONREAD, &available) != 0) available = 1;
                report(&events[count++], read_entry, eof, available);
                rearmed = (read_entry->flags & (EV_ONESHOT_ | EV_DISPATCH_)) != 0;
                delivered(q, read_entry);
            }
            entry *write_entry = find(q, (uintptr_t)fd, EVFILT_WRITE_);
            if (write_entry && write_entry->enabled && (flags & (EPOLLOUT | EPOLLHUP | EPOLLERR))) {
                // One epoll record can yield two filters. Reserve one slot
                // for each later record whose edge epoll already consumed.
                if (event_count - count <= found - i - 1) {
                    if (rearmed) continue;
                    struct stat st;
                    if (!fstat(fd, &st)) {
                        write_entry->device = st.st_dev;
                        write_entry->inode = st.st_ino;
                        write_entry->pending_write = true;
                    }
                    continue;
                }
                report(&events[count++], write_entry, (flags & (EPOLLHUP | EPOLLERR)) ? EV_EOF_ : 0, 65536);
                delivered(q, write_entry);
            }
        }
    }
    // A single wake can represent many events. Collect them after the
    // descriptor edges already returned by epoll have had their slots.
    if (woke) count = collect_ready(q, events, event_count, count);
    // Re-arm after epoll_wait so it cannot collect our own wake and
    // deliver the same filter twice in one batch.
    if (collected || woke || count == event_count) wake_remaining(q);
    pthread_mutex_unlock(&q->lock);

    // An inotify wake can contain only changes outside the requested mask.
    // Keep waiting without applying the changelist again or restarting the timeout.
    if (!count && filtered_vnode && wait != 0) {
        if (budget > 0) {
            struct timespec now;
            clock_gettime(CLOCK_MONOTONIC, &now);
            int64_t elapsed = (now.tv_sec - start.tv_sec) * 1000000000LL + now.tv_nsec - start.tv_nsec;
            if (elapsed >= budget * 1000000LL) return 0;
            wait = budget - (int)(elapsed / 1000000);
        }
        goto retry;
    }
    return count;
}

/// kevent, over the same records without the extensions.
int darwin_kevent(int kq, const struct darwin_kevent *changes, int change_count, struct darwin_kevent *events,
                  int event_count, const struct darwin_timespec *timeout) DARWIN_SYMBOL(kevent);
int darwin_kevent(int kq, const struct darwin_kevent *changes, int change_count, struct darwin_kevent *events,
                  int event_count, const struct darwin_timespec *timeout) {
    if (change_count < 0 || event_count < 0) {
        errno = EINVAL;
        return -1;
    }
    struct kev *converted = calloc((size_t)change_count + 1, sizeof(*converted));
    struct kev *results = calloc((size_t)event_count + 1, sizeof(*results));
    if (!converted || !results) {
        free(converted), free(results);
        errno = ENOMEM;
        return -1;
    }
    for (int i = 0; i < change_count; i++) {
        converted[i] = (struct kev){ .ident = changes[i].ident, .filter = changes[i].filter, .flags = changes[i].flags,
                                     .fflags = changes[i].fflags, .data = changes[i].data, .udata = changes[i].udata };
    }
    int count = kevent_core(kq, converted, change_count, results, event_count, timeout);
    for (int i = 0; i < count && i < event_count; i++) {
        events[i] = (struct darwin_kevent){ .ident = results[i].ident, .filter = results[i].filter, .flags = results[i].flags,
                                            .fflags = results[i].fflags, .data = results[i].data, .udata = results[i].udata };
    }
    int saved = errno;
    free(converted), free(results);
    errno = saved;
    return count;
}

// MARK: - kevent64

/// Darwin's kevent64_s: kevent's fields at 64 bits, and two words of
/// extensions, which a Mach port's event uses for its receive buffer.
struct kev64 {
    uint64_t ident;
    int16_t filter;
    uint16_t flags;
    uint32_t fflags;
    int64_t data;
    uint64_t udata;
    uint64_t ext[2];
};

enum { KEVENT_FLAG_IMMEDIATE = 0x1, KEVENT_FLAG_ERROR_EVENTS = 0x2 };

/// kevent over kevent64_s records. KEVENT_FLAG_IMMEDIATE waits for nothing;
/// KEVENT_FLAG_ERROR_EVENTS applies the changes only, and returns the ones
/// that failed (each change asks for a receipt, which leaves ready events
/// where they are).
int darwin_kevent64(int kq, const struct kev64 *changes, int change_count, struct kev64 *events,
                    int event_count, unsigned flags, const struct darwin_timespec *timeout) DARWIN_SYMBOL(kevent64);
int darwin_kevent64(int kq, const struct kev64 *changes, int change_count, struct kev64 *events,
                    int event_count, unsigned flags, const struct darwin_timespec *timeout) {
    if (change_count < 0 || event_count < 0) {
        errno = EINVAL;
        return -1;
    }
    bool errors_only = flags & KEVENT_FLAG_ERROR_EVENTS;
    struct kev *converted = calloc((size_t)change_count + 1, sizeof(*converted));
    int out_capacity = errors_only ? change_count : event_count;
    struct kev *results = calloc((size_t)out_capacity + 1, sizeof(*results));
    if (!converted || !results) {
        free(converted), free(results);
        errno = ENOMEM;
        return -1;
    }
    for (int i = 0; i < change_count; i++) {
        converted[i] = (struct kev){
            .ident = (uintptr_t)changes[i].ident, .filter = changes[i].filter, .flags = changes[i].flags,
            .fflags = changes[i].fflags, .data = (intptr_t)changes[i].data, .udata = (void *)(uintptr_t)changes[i].udata,
            .ext = { changes[i].ext[0], changes[i].ext[1] },
        };
        if (errors_only)
            converted[i].flags |= EV_RECEIPT_;
    }
    struct darwin_timespec immediately = { 0, 0 };
    const struct darwin_timespec *wait = (flags & KEVENT_FLAG_IMMEDIATE) || errors_only ? &immediately : timeout;
    int count = kevent_core(kq, converted, change_count, results, out_capacity, wait);
    int written = 0;
    for (int i = 0; i < count && written < event_count; i++) {
        if (errors_only && results[i].data == 0)
            continue;   // a change that succeeded
        events[written++] = (struct kev64){
            .ident = results[i].ident, .filter = results[i].filter, .flags = results[i].flags,
            .fflags = results[i].fflags, .data = results[i].data, .udata = (uint64_t)(uintptr_t)results[i].udata,
            .ext = { results[i].ext[0], results[i].ext[1] },
        };
    }
    int saved = errno;
    free(converted), free(results);
    errno = saved;
    return count < 0 ? -1 : written;
}
