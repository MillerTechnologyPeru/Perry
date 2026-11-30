#ifndef PERRYCUPS_H
#define PERRYCUPS_H

// libPerrycups: Darwin's CUPS imports, bound to Linux's libcups.

/// Linux's symbol for a Mach-O name, or NULL. The loader asks for imports
/// this library does not define itself.
void *perry_provider_symbol(const char *name);

#endif
