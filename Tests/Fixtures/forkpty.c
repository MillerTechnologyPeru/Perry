// Intel Darwin ABI. Exercise the terminal and child session used by iTerm.
struct attributes {
    unsigned long input, output, control, local;
    unsigned char characters[20];
    unsigned long ispeed, ospeed;
};
struct size { unsigned short rows, columns, x, y; };
extern int forkpty(int *, char *, struct attributes *, struct size *);
extern int isatty(int), close(int), waitpid(int, int *, int), ioctl(int, unsigned long, ...);
extern long write(int, const void *, unsigned long), read(int, void *, unsigned long);
extern int tcgetattr(int, struct attributes *);
extern void cfmakeraw(struct attributes *), _exit(int);

static int check(struct attributes *settings) {
    int master = -1, status = -1;
    struct size requested = {31, 94, 0, 0}, actual = {0};
    int child = forkpty(&master, 0, settings, &requested);
    if (child < 0) return 1;
    if (!child) {
        struct attributes current;
        if (!isatty(0) || !isatty(1) || !isatty(2)) _exit(2);
        if (ioctl(0, 0x40087468, &actual) || actual.rows != 31 || actual.columns != 94) _exit(3);
        if (tcgetattr(0, &current)) _exit(4);
        if (settings && (current.local & (0x8 | 0x100))) _exit(5); // ECHO, ICANON
        _exit(write(1, "T", 1) == 1 ? 0 : 6);
    }
    char byte;
    long count = read(master, &byte, 1);
    int waited = waitpid(child, &status, 0);
    close(master);
    if (waited != child || status) return 7;
    return count == 1 && byte == 'T' ? 0 : 8;
}

int main(void) {
    int result = check(0);
    if (result) return result;
    struct attributes raw = {0};
    cfmakeraw(&raw);
    raw.ispeed = raw.ospeed = 9600;
    return check(&raw);
}
