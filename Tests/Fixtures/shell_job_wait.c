// Intel macOS, link libSystem. Wait for a child without missing SIGCHLD.
struct action { void (*handler)(int); unsigned mask; int flags; };
int sigaction(int, const struct action *, struct action *);
int sigprocmask(int, const unsigned *, unsigned *);
int sigsuspend(const unsigned *);
int fork(void);
void _exit(int);
int wait3(int *, int, void *);
int killpg(int, int);
int nice(int);
int *__error(void);

enum { child_signal = 20, block = 1, set_mask = 3, interrupted = 4 };
static volatile int notified;
static void notify(int signal) { notified = signal; }

int main(void) {
    unsigned bit = 1u << (child_signal - 1), old, current;
    struct action action = { notify, 0, 0 };
    if (sigaction(child_signal, &action, 0) || sigprocmask(block, &bit, &old)) return 1;
    if (killpg(0, 0)) return 2;
    int child = fork();
    if (child < 0) return 3;
    if (!child) {
        *__error() = 0;
        _exit(nice(1) == -1 && *__error() ? 8 : 7);
    }
    unsigned temporary = old & ~bit;
    while (!notified) {
        if (sigsuspend(&temporary) != -1 || *__error() != interrupted) return 4;
    }
    if (notified != child_signal) return 5;
    if (sigprocmask(set_mask, &old, &current) || !(current & bit)) return 6;
    int status = 0;
    if (wait3(&status, 0, 0) != child || status != (7 << 8)) return 7;
    return 0;
}
