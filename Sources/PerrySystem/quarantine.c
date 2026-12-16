#define _GNU_SOURCE
#include "PerrySystem.h"

#include <errno.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

struct quarantine_process {
    char *identifier;
    uint32_t flags;
};

struct quarantine_process *darwin_qtn_proc_alloc(void) DARWIN_SYMBOL(_qtn_proc_alloc);
struct quarantine_process *darwin_qtn_proc_alloc(void) {
    return calloc(1, sizeof(struct quarantine_process));
}

void darwin_qtn_proc_free(struct quarantine_process *process) DARWIN_SYMBOL(_qtn_proc_free);
void darwin_qtn_proc_free(struct quarantine_process *process) {
    if (!process)
        return;
    free(process->identifier);
    free(process);
}

int darwin_qtn_proc_set_identifier(struct quarantine_process *process, const char *identifier)
    DARWIN_SYMBOL(_qtn_proc_set_identifier);
int darwin_qtn_proc_set_identifier(struct quarantine_process *process, const char *identifier) {
    if (!process || !identifier)
        return perry_darwin_errno_from_linux(EINVAL);
    char *copy = strdup(identifier);
    if (!copy)
        return perry_darwin_errno_from_linux(ENOMEM);
    free(process->identifier);
    process->identifier = copy;
    return 0;
}

int darwin_qtn_proc_set_flags(struct quarantine_process *process, uint32_t flags) DARWIN_SYMBOL(_qtn_proc_set_flags);
int darwin_qtn_proc_set_flags(struct quarantine_process *process, uint32_t flags) {
    if (!process)
        return perry_darwin_errno_from_linux(EINVAL);
    process->flags = flags;
    return 0;
}

int darwin_qtn_proc_apply_to_self(struct quarantine_process *process) DARWIN_SYMBOL(_qtn_proc_apply_to_self);
int darwin_qtn_proc_apply_to_self(struct quarantine_process *process) {
    if (!process)
        return perry_darwin_errno_from_linux(EINVAL);
    // Linux has no Darwin kernel quarantine policy to apply.
    if (process->flags || process->identifier)
        return perry_darwin_errno_from_linux(ENOTSUP);
    return 0;
}
