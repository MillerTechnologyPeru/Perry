#ifndef PERRYSTEAMAPI_H
#define PERRYSTEAMAPI_H

// libPerrysteam_api: Steamworks' libsteam_api.dylib, over the running Linux
// Steam client's steamclient.so.

/// The loader asks for imports this library does not define itself: the flat
/// C API's. PERRY_STEAM_TRACE names those there are none for.
void *perry_provider_symbol(const char *name);

#endif
