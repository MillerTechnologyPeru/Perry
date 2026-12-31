// Intel macOS. Pass the absolute path of libSystem.Native.dylib from
// osu!.app/Contents/MacOS. The two libraries must resolve independently.
extern void *dlopen(const char *, int);
extern void *dlsym(void *, const char *);
extern int getpid(void);

extern int socket(int, int, int);
extern int bind(int, const void *, unsigned);
extern int getsockname(int, void *, unsigned *);
extern int getpeername(int, void *, unsigned *);
extern int listen(int, int);
extern int accept(int, void *, unsigned *);
extern long recv(int, void *, unsigned long, int);
extern int close(int);

extern int socketpair(int, int, int, int *);
extern unsigned geteuid(void);

static int test_identity(void *native) {
    int (*groups)(const char *, unsigned, unsigned *, int *) =
        dlsym(native, "SystemNative_GetGroupList");
    int (*peerID)(long, unsigned *) = dlsym(native, "SystemNative_GetPeerID");
    if (!groups || !peerID) return 16;

    // No account is required. The base group is always included.
    unsigned ids[32] = {0};
    int count = 0;
    if (groups("osu-fixture", 511, ids, &count) != -1 ||
        count < 1 || count > 32 || ids[0]) return 17;
    int required = count;
    if (required > 1) {
        count = 1;
        if (groups("osu-fixture", 511, ids, &count) != -1 ||
            count != required || ids[0] != 511 || ids[1]) return 18;
    }
    count = 32;
    if (groups("osu-fixture", 511, ids, &count) != 0 ||
        count != required || ids[0] != 511) return 19;

    int pair[2];
    if (socketpair(1, 1, 0, pair)) return 20; // AF_UNIX, SOCK_STREAM
    unsigned uid = ~0u;
    if (peerID(pair[0], &uid) || uid != geteuid()) return 21;
    close(pair[0]);
    close(pair[1]);
    uid = 123;
    if (peerID(-1, &uid) != -1 || uid != 123) return 22;
    return 0;
}

static int test_connectx(void *native) {
    int (*connectx)(long, void *, int, const void *, int, int, int *) =
        dlsym(native, "SystemNative_Connectx");
    int (*disconnect)(long) = dlsym(native, "SystemNative_Disconnect");
    if (!connectx || !disconnect) return 9;

    // Darwin sockaddr_in for 127.0.0.1 with an ephemeral port.
    unsigned char address[16] = {16, 2, 0, 0, 127, 0, 0, 1};
    unsigned length = sizeof(address);
    int server = socket(2, 1, 0);
    if (server < 0 || bind(server, address, length) || listen(server, 1) ||
        getsockname(server, address, &length)) return 10;

    for (int initial = 0; initial <= 1; initial++) {
        int client = socket(2, 1, 0);
        int sent = -1;
        if (client < 0 || connectx(client, address, length, initial ? "osu!" : 0,
                                   initial * 4, initial, &sent)) return 11;
        if (sent != initial * 4) return 12;
        int peer = accept(server, 0, 0);
        if (peer < 0) return 13;
        char data[4];
        if (initial && (recv(peer, data, sizeof(data), 0x40) != 4 ||
                        __builtin_memcmp(data, "osu!", 4))) return 14;
        if (disconnect(client) || getpeername(client, address, &length) == 0) return 15;
        close(peer);
        close(client);
    }
    close(server);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    void *native = dlopen(argv[1], 2);
    if (!native) return 2;
    int (*pid)(void) = dlsym(native, "SystemNative_GetPid");
    if (!pid || pid() != getpid()) return 3;

    void *icu = dlopen("/usr/lib/libicucore.dylib", 2);
    if (!icu) return 4;
    void (*convert)(const char *, unsigned short *, int) = dlsym(icu, "u_charsToUChars");
    if (!convert) return 5;
    unsigned short text[4] = {0};
    convert("osu!", text, 4);
    if (text[0] != 'o' || text[1] != 's' || text[2] != 'u' || text[3] != '!') return 6;

    int (*language)(const char *, char *, int, int *) = dlsym(icu, "uloc_getLanguage");
    if (!language) return 7;
    int error = 0;
    char result[8] = {0};
    if (language("en_US", result, sizeof(result), &error) != 2 || error ||
        result[0] != 'e' || result[1] != 'n' || result[2]) return 8;
    int status = test_connectx(native);
    return status ? status : test_identity(native);
}
