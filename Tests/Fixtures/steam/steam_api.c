// Stands for the libsteam_api.dylib a game ships: flat functions, each of
// which calls a method of the interface it is given.

typedef struct interface { void **vtable; } interface;

const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(interface *self) {
    return ((const char *(*)(interface *))self->vtable[0])(self);
}

// Every argument register, and two on the stack.
double SteamAPI_ISteamApps_Sum(interface *self, long a, long b, long c, long d, long e, long f, long g, long h, long i,
                               double x, double y, float z) {
    return ((double (*)(interface *, long, long, long, long, long, long, long, long, long, double, double, float))self->vtable[1])(
        self, a, b, c, d, e, f, g, h, i, x, y, z);
}

// Perry has its own of these, as they would need this library's state.
int SteamAPI_InitFlat(char *message) { (void)message; return 3; }
interface *SteamAPI_SteamApps_v009(void) { return 0; }
interface *SteamAPI_SteamUtils_v010(void) { return 0; }
interface *SteamAPI_SteamNetworkingSockets_SteamAPI_v012(void) { return 0; }
interface *SteamAPI_SteamGameServer_v015(void) { return 0; }
