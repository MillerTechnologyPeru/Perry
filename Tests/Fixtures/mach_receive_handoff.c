// Intel macOS, link libSystem. Start with a unique service name, then run
// a second copy with the same name and an extra argument to send the ports.
typedef unsigned port_t;
extern port_t mach_task_self_, bootstrap_port;
extern int bootstrap_check_in(port_t, const char *, port_t *);
extern int bootstrap_look_up(port_t, const char *, port_t *);
extern int mach_port_allocate(port_t, int, port_t *);
extern int mach_port_set_attributes(port_t, port_t, int, unsigned *, unsigned);
extern int usleep(unsigned);
extern int mach_msg(unsigned *, unsigned, unsigned, unsigned, port_t, unsigned, port_t);

enum { messages = 40, receive = 1, limits_info = 1, move_receive = 16, make_send = 20 };

int main(int argc, char **argv) {
    if (argc < 2) return 1;
    port_t service;
    unsigned packet[32] = {0};
    if (argc == 2) {
        if (bootstrap_check_in(bootstrap_port, argv[1], &service)) return 2;
        if (mach_msg(packet, 0x102, 0, sizeof(packet), service, 10000, 0)) return 3;
        if (packet[6] != 2) return 4;
        port_t ports[] = {packet[7], packet[10]};
        for (unsigned i = 0; i < 2; ++i) {
            for (unsigned j = 0; j < messages; ++j) {
                if (mach_msg(packet, 0x102, 0, sizeof(packet), ports[i], 2000, 0)) return 5 + i;
                if (packet[5] != i * messages + j) return 7 + i;
            }
        }
        return 0;
    }

    if (bootstrap_look_up(bootstrap_port, argv[1], &service)) return 9;
    // Complex header, descriptor count, then two 12-byte port descriptors.
    unsigned transfer[13] = {0x80000013, sizeof(transfer), service, 0, 0, 100, 2};
    for (unsigned i = 0; i < 2; ++i) {
        port_t port;
        unsigned limit = messages;
        if (mach_port_allocate(mach_task_self_, receive, &port)) return 10;
        if (mach_port_set_attributes(mach_task_self_, port, limits_info, &limit, 1)) return 11;
        for (unsigned j = 0; j < messages; ++j) {
            unsigned msg[6] = {make_send, sizeof(msg), port, 0, 0, i * messages + j};
            if (mach_msg(msg, 1, sizeof(msg), 0, 0, 0, 0)) return 12;
        }
        transfer[7 + i * 3] = port;
        transfer[9 + i * 3] = move_receive << 16;
    }
    if (mach_msg(transfer, 1, sizeof(transfer), 0, 0, 0, 0)) return 13;

    // Once the receiver exits, an unsuccessful handoff to its stale send
    // right must leave the original receive right and its queue intact.
    unsigned probe[6] = {19, sizeof(probe), service, 0, 0, 102};
    for (unsigned i = 0; ; ++i) {
        if (mach_msg(probe, 0x11, sizeof(probe), 0, 0, 10, 0)) break;
        if (i == 500) return 14;
        usleep(10000);
    }
    port_t retained;
    if (mach_port_allocate(mach_task_self_, receive, &retained)) return 15;
    unsigned last[6] = {make_send, sizeof(last), retained, 0, 0, 123};
    if (mach_msg(last, 1, sizeof(last), 0, 0, 0, 0)) return 16;
    unsigned retry[10] = {0x80000013, sizeof(retry), service, 0, 0, 101, 1, retained, 0, move_receive << 16};
    if (!mach_msg(retry, 1, sizeof(retry), 0, 0, 0, 0)) return 17;
    if (mach_msg(packet, 0x102, 0, sizeof(packet), retained, 100, 0) || packet[5] != 123) return 18;
    return 0;
}
