#ifndef PERRYAPPLESRP_H
#define PERRYAPPLESRP_H

// libPerryAppleSRP: AppleSRP, which signs in with a password without sending
// it (SRP-6a), over Linux's libcrypto.

/// The function for a Mach-O name, or NULL.
void *perry_provider_symbol(const char *name);

#endif
