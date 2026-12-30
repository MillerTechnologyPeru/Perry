// Intel macOS timeval ends with four padding bytes. A direct call to
// Linux setitimer would interpret those bytes as part of tv_usec.
struct time_value {
    long seconds;
    int microseconds;
    unsigned padding;
};
struct timer_value {
    struct time_value interval, value;
};
extern int getitimer(int, struct timer_value *);
extern int setitimer(int, const struct timer_value *, struct timer_value *);
extern int getpgid(int);
extern int getpid(void);
extern int getpgrp(void);

int main(void) {
    if (getpgid(0) != getpgrp() || getpgid(getpid()) != getpgrp()) return 1;
    struct timer_value timer = {{0, 125000, ~0U}, {60, 0, ~0U}};
    if (setitimer(0, &timer, 0)) return 2;
    struct timer_value current;
    if (getitimer(0, &current) || current.interval.microseconds != 125000 ||
        current.value.seconds < 1 || current.value.seconds > 60) return 3;
    timer.value.microseconds = 1000000;
    if (setitimer(0, &timer, 0) != -1) return 4;
    struct timer_value stop = {0}, previous;
    if (setitimer(0, &stop, &previous) || previous.interval.microseconds != 125000 ||
        previous.value.seconds < 1) return 5;
    if (getitimer(0, &current) || current.value.seconds || current.value.microseconds) return 6;
    if (getitimer(-1, &current) != -1) return 7;
    return 0;
}
