// Rust's fs::copy: a clone if the file system makes them, else a copy, and
// how many bytes it had from the copy's state.
#include "darwin.h"

typedef long ssize_t;
enum { O_RDWR = 2, O_CREAT = 0x200, O_TRUNC = 0x400 };
enum { AT_FDCWD = -2, COPYFILE_DATA = 8, COPYFILE_STATE_COPIED = 8, EINVAL = 22, ENOTSUP = 45 };

int open(const char *path, int flags, ...);
int close(int fd);
int unlink(const char *path);
ssize_t write(int fd, const void *data, size_t size);
ssize_t pread(int fd, void *data, size_t size, long long offset);
int fclonefileat(int from, int directory, const char *to, unsigned flags);
int fcopyfile(int from, int to, void *state, unsigned flags);
void *copyfile_state_alloc(void);
int copyfile_state_free(void *state);
int copyfile_state_get(void *state, unsigned flag, void *out);

int main(int argc, char **argv) {
    (void)argc;
    int from = open(argv[1], O_RDWR | O_CREAT | O_TRUNC, 0600);
    write(from, "eleven byte", 11);
    printf("clone %d, unsupported %d\n", fclonefileat(from, AT_FDCWD, argv[2], 0), *__error() == ENOTSUP);
    int to = open(argv[2], O_RDWR | O_CREAT | O_TRUNC, 0600);
    void *state = copyfile_state_alloc();
    long long copied = -1;
    printf("new state %d %lld\n", copyfile_state_get(state, COPYFILE_STATE_COPIED, &copied), copied);
    printf("copy %d\n", fcopyfile(from, to, state, COPYFILE_DATA));
    printf("copied %d %lld\n", copyfile_state_get(state, COPYFILE_STATE_COPIED, &copied), copied);
    printf("other %d, invalid %d\n", copyfile_state_get(state, 99, &copied), *__error() == EINVAL);
    printf("free %d\n", copyfile_state_free(state));
    char data[32] = {0};
    printf("read %ld %s\n", pread(to, data, sizeof(data) - 1, 0), data);
    close(from);
    close(to);
    unlink(argv[1]);
    unlink(argv[2]);
    return 0;
}
