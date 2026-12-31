// Intel macOS, link libSystem. Darwin's signal numbers and wait options.
int fork(void), getpid(void), kill(int, int);
int waitpid(int, int *, int), wait4(int, int *, int, void *), wait(int *);
int pipe(int *), close(int);
long read(int, void *, unsigned long);
void _exit(int);

enum { nohang = 1, untraced = 2, continued = 0x10, stop = 17, resume = 19, usr1 = 30 };

int main(void) {
    int gate[2], status = 0;
    if (pipe(gate)) return 1;
    int child = fork();
    if (child < 0) return 2;
    if (!child) {
        char byte;
        close(gate[1]);
        kill(getpid(), stop);
        read(gate[0], &byte, 1);
        _exit(8);
    }
    close(gate[0]);
    int error = 0;
    if (waitpid(child, &status, untraced) != child || status != ((stop << 8) | 0x7f)) error = 3;
    if (kill(child, resume)) error = 4;
    if (!error && (wait4(child, &status, continued, 0) != child || status != ((resume << 8) | 0x7f))) error = 5;
    status = 123;
    if (waitpid(child, &status, nohang) || status != 123) error = 6;

    // A targeted wait must leave the blocked child alone.
    int other = fork();
    if (!other) _exit(42);
    if (other < 0 || waitpid(other, &status, 0) != other || status != (42 << 8)) error = 7;
    if (kill(child, usr1)) error = 8;
    close(gate[1]);
    if (waitpid(child, &status, 0) != child || status != usr1) error = 9;
    if (error) return error;

    child = fork();
    if (child < 0) return 10;
    if (!child) {
        kill(getpid(), usr1);
        _exit(1);
    }
    if (wait(&status) != child || status != usr1) return 11;
    return 0;
}
