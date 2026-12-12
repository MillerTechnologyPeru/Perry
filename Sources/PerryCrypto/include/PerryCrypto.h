#ifndef PERRYCRYPTO_H
#define PERRYCRYPTO_H

// libPerrycrypto: Mac OS X's libcrypto 0.9.7 (digests, big numbers,
// Diffie-Hellman, RC4, base64 BIOs, random bytes and error strings), over
// Linux's libcrypto.

/// The function for a Mach-O name, or NULL.
void *perry_provider_symbol(const char *name);

#endif
