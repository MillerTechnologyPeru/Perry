// A game that links Steam's flat C API, as those not built in C++ do.
#include "darwin.h"

typedef struct interface interface;
int SteamAPI_InitFlat(char *message);
interface *SteamAPI_SteamApps_v009(void);
interface *SteamAPI_SteamUtils_v010(void);
interface *SteamAPI_SteamNetworkingSockets_SteamAPI_v012(void);
interface *SteamAPI_SteamGameServer_v015(void);
const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(interface *self);
double SteamAPI_ISteamApps_Sum(interface *self, long a, long b, long c, long d, long e, long f, long g, long h, long i,
                               double x, double y, float z);

int main(void) {
    char message[1024];
    printf("before %d\n", SteamAPI_SteamApps_v009() != 0);
    printf("init %d\n", SteamAPI_InitFlat(message));
    interface *apps = SteamAPI_SteamApps_v009();
    printf("apps %s\n", SteamAPI_ISteamApps_GetCurrentGameLanguage(apps));
    printf("utils %s\n", SteamAPI_ISteamApps_GetCurrentGameLanguage(SteamAPI_SteamUtils_v010()));
    printf("sockets %s\n", SteamAPI_ISteamApps_GetCurrentGameLanguage(SteamAPI_SteamNetworkingSockets_SteamAPI_v012()));
    printf("server %d\n", SteamAPI_SteamGameServer_v015() != 0);
    printf("same %d\n", SteamAPI_SteamApps_v009() == apps);
    for (int i = 0; i < 2; i++)
        printf("sum %g\n", SteamAPI_ISteamApps_Sum(apps, 1, 2, 3, 4, 5, 6, 7, 8, 9, 0.5, 0.25, 0.125f));
    return 0;
}
