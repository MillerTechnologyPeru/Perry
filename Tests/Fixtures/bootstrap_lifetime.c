// x86_64 macOS, link with libSystem. Firefox checks in a temporary service
// for each helper and drops its receive right when the handshake ends.
extern int bootstrap_check_in(unsigned, const char *, unsigned *);
extern int bootstrap_look_up(unsigned, const char *, unsigned *);
extern int mach_port_mod_refs(unsigned, unsigned, int, int);
extern int mach_port_destroy(unsigned, unsigned);
extern unsigned mach_task_self_, bootstrap_port;
extern int snprintf(char *, unsigned long, const char *, ...);
extern int getpid(void);

int main(void) {
    char name[96];
    unsigned task = mach_task_self_, bootstrap = bootstrap_port;
    for (int i = 0; i < 160; ++i) {
        unsigned port = 0, found = 0;
        snprintf(name, sizeof(name), "org.perry.fixture.%d.%d", getpid(), i / 2);
        if (bootstrap_check_in(bootstrap, name, &port) || !port) return 1;
        if (bootstrap_check_in(bootstrap, name, &found) != 1101 || found) return 2;
        if (bootstrap_look_up(bootstrap, name, &found) || found != port) return 3;
        if (i % 2) {
            if (mach_port_destroy(task, port)) return 4;
        } else if (mach_port_mod_refs(task, port, 1, -1)) return 5;
        if (bootstrap_look_up(bootstrap, name, &found) != 1102 || found) return 6;
    }
    // The limit applies to simultaneous services. Retiring a middle
    // entry must preserve its neighbors and permit the next check-in.
    unsigned ports[64], found = 0;
    for (int i = 0; i < 64; ++i) {
        snprintf(name, sizeof(name), "org.perry.active.%d.%d", getpid(), i);
        if (bootstrap_check_in(bootstrap, name, &ports[i])) return 7;
    }
    snprintf(name, sizeof(name), "org.perry.extra.%d", getpid());
    if (!bootstrap_check_in(bootstrap, name, &found) || found) return 8;
    if (mach_port_destroy(task, ports[23])) return 9;
    if (bootstrap_check_in(bootstrap, name, &ports[23])) return 10;
    snprintf(name, sizeof(name), "org.perry.active.%d.63", getpid());
    if (bootstrap_look_up(bootstrap, name, &found) || found != ports[63]) return 11;
    for (int i = 0; i < 64; ++i)
        if (mach_port_destroy(task, ports[i])) return 12;
    return 0;
}
