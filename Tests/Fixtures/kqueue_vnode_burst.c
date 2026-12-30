// Intel macOS. A rename queued behind a burst of edits must be part of
// the same vnode notification, even for a one-shot registration.
#include <sys/event.h>
#include <sys/stat.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int check(int fd, int flags, const char *from, const char *to) {
    int queue = kqueue();
    if (queue < 0) return 1;
    struct kevent watch, result;
    unsigned notes = NOTE_WRITE | NOTE_ATTRIB | NOTE_RENAME;
    EV_SET(&watch, fd, EVFILT_VNODE, EV_ADD | flags, notes, 0, 0);
    if (kevent(queue, &watch, 1, 0, 0, 0)) return 2;
    // Alternate operations so consecutive writes cannot collapse together.
    for (int i = 0; i < 160; ++i) {
        if (write(fd, "x", 1) != 1 || fchmod(fd, i & 1 ? 0600 : 0640)) return 3;
    }
    if (rename(from, to)) return 4;
    struct timespec poll = {0, 0};
    if (kevent(queue, 0, 0, &result, 1, &poll) != 1) return 5;
    if (result.ident != (uintptr_t)fd || result.filter != EVFILT_VNODE ||
        (result.fflags & notes) != notes) return 6;
    if (kevent(queue, 0, 0, &result, 1, &poll) != 0) return 7;
    return close(queue) ? 8 : 0;
}

int main(void) {
    char dir[] = "/tmp/perry-burst-XXXXXX";
    if (!mkdtemp(dir) || chdir(dir)) return 10;
    FILE *file = fopen("notes", "w");
    if (!file) return 11;
    int status = check(fileno(file), EV_ONESHOT, "notes", "draft");
    if (!status) status = check(fileno(file), EV_CLEAR, "draft", "notes");
    fclose(file);
    unlink("draft");
    unlink("notes");
    chdir("/");
    rmdir(dir);
    return status;
}
