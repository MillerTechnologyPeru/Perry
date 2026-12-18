#include "perry_bluetooth_pal.h"

// The PAL's interface is its header; this keeps the target a library, for the provider's modules.
unsigned perry_bluetooth_pal_abi(void) { return PERRY_BLUETOOTH_PAL_ABI; }
