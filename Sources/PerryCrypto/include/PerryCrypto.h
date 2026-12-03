#ifndef PERRYCRYPTO_H
#define PERRYCRYPTO_H

// libPerrycrypto: the MD5 digest of Mac OS X's libcrypto 0.9.7, over
// Linux's libcrypto.

/// The function for a Mach-O name, or NULL.
void *perry_provider_symbol(const char *name);

#endif
