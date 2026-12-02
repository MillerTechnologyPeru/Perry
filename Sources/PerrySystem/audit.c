// libbsm's audit tokens: the 32 bytes a process's credentials arrive in, as
// XPC messages and endpoint security carry them. The token is eight
// 32-bit words; each function reads one. Programs get tokens from the
// message they are handling (xpc_dictionary_get_audit_token), so no
// credentials come from here.

#include <stdint.h>

#define DARWIN_SYMBOL(name) __asm__("_" #name) __attribute__((visibility("default"), used))

/// Darwin's audit_token_t, passed by value.
typedef struct {
    uint32_t val[8];
} audit_token_t;

// The words: audit user ID, effective user and group, real user and group,
// process ID, audit session ID, process ID version.
uint32_t darwin_audit_token_to_auid(audit_token_t token) DARWIN_SYMBOL(audit_token_to_auid);
uint32_t darwin_audit_token_to_auid(audit_token_t token) { return token.val[0]; }

uint32_t darwin_audit_token_to_euid(audit_token_t token) DARWIN_SYMBOL(audit_token_to_euid);
uint32_t darwin_audit_token_to_euid(audit_token_t token) { return token.val[1]; }

uint32_t darwin_audit_token_to_egid(audit_token_t token) DARWIN_SYMBOL(audit_token_to_egid);
uint32_t darwin_audit_token_to_egid(audit_token_t token) { return token.val[2]; }

uint32_t darwin_audit_token_to_ruid(audit_token_t token) DARWIN_SYMBOL(audit_token_to_ruid);
uint32_t darwin_audit_token_to_ruid(audit_token_t token) { return token.val[3]; }

uint32_t darwin_audit_token_to_rgid(audit_token_t token) DARWIN_SYMBOL(audit_token_to_rgid);
uint32_t darwin_audit_token_to_rgid(audit_token_t token) { return token.val[4]; }

int32_t darwin_audit_token_to_pid(audit_token_t token) DARWIN_SYMBOL(audit_token_to_pid);
int32_t darwin_audit_token_to_pid(audit_token_t token) { return (int32_t)token.val[5]; }

uint32_t darwin_audit_token_to_asid(audit_token_t token) DARWIN_SYMBOL(audit_token_to_asid);
uint32_t darwin_audit_token_to_asid(audit_token_t token) { return token.val[6]; }

int32_t darwin_audit_token_to_pidversion(audit_token_t token) DARWIN_SYMBOL(audit_token_to_pidversion);
int32_t darwin_audit_token_to_pidversion(audit_token_t token) { return (int32_t)token.val[7]; }
