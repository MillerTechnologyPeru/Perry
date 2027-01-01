// Stands for the Linux Steam client's steamclient.so. An interface's first
// method answers the version it was asked for by.
#include <stdbool.h>
#include <string.h>

typedef struct interface {
    void **vtable;
    char version[64];
} interface;

static const char *interface_version(interface *self) { return self->version; }
static double interface_sum(interface *self, long a, long b, long c, long d, long e, long f, long g, long h, long i,
                            double x, double y, float z) {
    return self ? a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f + 7 * g + 8 * h + 9 * i + x + y + z : 0;
}
static void *interface_methods[] = { (void *)interface_version, (void *)interface_sum };

static int create_pipe(void *self) { (void)self; return 1; }
static bool release_pipe(void *self, int pipe) { (void)self; return pipe == 1; }
static int connect_user(void *self, int pipe) { (void)self; return pipe == 1 ? 2 : 0; }
static void release_user(void *self, int pipe, int user) { (void)self, (void)pipe, (void)user; }
static void *generic_interface(void *self, int user, int pipe, const char *version) {
    static interface interfaces[16];
    (void)self;
    if (user != 2 || pipe != 1)
        return 0;
    for (int i = 0; i < 16; i++) {
        if (!interfaces[i].vtable) {
            interfaces[i].vtable = interface_methods;
            strncpy(interfaces[i].version, version, sizeof(interfaces[i].version) - 1);
        }
        if (strcmp(interfaces[i].version, version) == 0)
            return &interfaces[i];
    }
    return 0;
}

static void *client_methods[13] = {
    [0] = (void *)create_pipe, [1] = (void *)release_pipe, [2] = (void *)connect_user,
    [4] = (void *)release_user, [12] = (void *)generic_interface,
};
static void *client = client_methods;

void *CreateInterface(const char *version, int *result) {
    if (result)
        *result = 0;
    return strncmp(version, "SteamClient", 11) == 0 ? &client : 0;
}
bool Steam_BGetCallback(int pipe, void *message, int *call) { (void)pipe, (void)message, (void)call; return false; }
void Steam_FreeLastCallback(int pipe) { (void)pipe; }
bool Steam_GetAPICallResult(int pipe, unsigned long long call, void *result, int size, int expected, bool *failed) {
    (void)pipe, (void)call, (void)result, (void)size, (void)expected, (void)failed;
    return false;
}
