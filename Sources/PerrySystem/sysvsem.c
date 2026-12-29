// System V semaphores over Linux's. The keys, flags and struct sembuf are
// the same; semctl's commands and struct semid_ds are not. PyInstaller's
// bootloader, among others, makes one.

#include "PerrySystem.h"

#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <string.h>
#include <sys/ipc.h>
#include <sys/sem.h>

enum {
    DARWIN_IPC_RMID = 0,
    DARWIN_IPC_SET = 1,
    DARWIN_IPC_STAT = 2,
    DARWIN_GETNCNT = 3,
    DARWIN_GETPID = 4,
    DARWIN_GETVAL = 5,
    DARWIN_GETALL = 6,
    DARWIN_GETZCNT = 7,
    DARWIN_SETVAL = 8,
    DARWIN_SETALL = 9,
};

#pragma pack(push, 4)
struct darwin_semid_ds {
    struct {
        uint32_t uid, gid, cuid, cgid;
        uint16_t mode, seq;
        int32_t key;
    } sem_perm;
    int32_t sem_base;
    uint16_t sem_nsems;
    long sem_otime;
    int32_t sem_pad1;
    long sem_ctime;
    int32_t sem_pad2;
    int32_t sem_pad3[4];
};
#pragma pack(pop)

// semctl's fourth argument, which the caller defines as Darwin and glibc ask.
union semaphore_argument {
    int val;
    void *buf;
    unsigned short *array;
};

// Zed derives its IPC key from a file. A zero placeholder instead
// selects IPC_PRIVATE and creates a new semaphore set on each call.
key_t darwin_ftok(const char *path, int project) DARWIN_SYMBOL(ftok);
key_t darwin_ftok(const char *path, int project) {
    return ftok(path, project);
}

int darwin_semget(key_t key, int count, int flags) DARWIN_SYMBOL(semget);
int darwin_semget(key_t key, int count, int flags) {
    return semget(key, count, flags);
}

int darwin_semop(int id, struct sembuf *operations, size_t count) DARWIN_SYMBOL(semop);
int darwin_semop(int id, struct sembuf *operations, size_t count) {
    return semop(id, operations, count);
}

int perry_vsemctl(int id, int number, int command, va_list arguments) {
    union semaphore_argument argument = { 0 };
    struct semid_ds status;

    switch (command) {
    case DARWIN_IPC_RMID: return semctl(id, number, IPC_RMID);
    case DARWIN_GETNCNT: return semctl(id, number, GETNCNT);
    case DARWIN_GETPID: return semctl(id, number, GETPID);
    case DARWIN_GETVAL: return semctl(id, number, GETVAL);
    case DARWIN_GETZCNT: return semctl(id, number, GETZCNT);
    case DARWIN_GETALL:
    case DARWIN_SETALL:
    case DARWIN_SETVAL:
        argument = va_arg(arguments, union semaphore_argument);
        command = command == DARWIN_GETALL ? GETALL : command == DARWIN_SETALL ? SETALL : SETVAL;
        return semctl(id, number, command, argument);
    case DARWIN_IPC_STAT:
    case DARWIN_IPC_SET:
        break;
    default:
        errno = EINVAL;
        return -1;
    }

    struct darwin_semid_ds *darwin = va_arg(arguments, union semaphore_argument).buf;
    if (!darwin) {
        errno = EFAULT;
        return -1;
    }
    argument.buf = &status;
    if (semctl(id, number, IPC_STAT, argument) != 0)
        return -1;
    if (command == DARWIN_IPC_SET) {
        status.sem_perm.uid = darwin->sem_perm.uid;
        status.sem_perm.gid = darwin->sem_perm.gid;
        status.sem_perm.mode = darwin->sem_perm.mode;
        return semctl(id, number, IPC_SET, argument);
    }
    memset(darwin, 0, sizeof(*darwin));
    darwin->sem_perm.uid = status.sem_perm.uid;
    darwin->sem_perm.gid = status.sem_perm.gid;
    darwin->sem_perm.cuid = status.sem_perm.cuid;
    darwin->sem_perm.cgid = status.sem_perm.cgid;
    darwin->sem_perm.mode = status.sem_perm.mode;
    darwin->sem_nsems = (uint16_t)status.sem_nsems;
    darwin->sem_otime = (long)status.sem_otime;
    darwin->sem_ctime = (long)status.sem_ctime;
    return 0;
}
