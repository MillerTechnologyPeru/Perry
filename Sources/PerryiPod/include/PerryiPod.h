#ifndef PERRYIPOD_H
#define PERRYIPOD_H

// libPerryiPod: the provider for iPod.framework, the iPods in disk mode that
// are plugged in.

/// Linux's symbol for a Mach-O name, or NULL. The loader asks for imports
/// this library does not define itself.
void *perry_provider_symbol(const char *name);

#endif
