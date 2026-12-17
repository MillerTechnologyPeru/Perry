// What glibc declares and Bionic at API 28 does not, for the C targets in an Android build. Package.swift
// includes this in each C target's every file when PERRY_ANDROID=1; PerrySystem has its own, in bionic.c.
#ifndef PERRY_ANDROID_H
#define PERRY_ANDROID_H
#if defined(__ANDROID__) && !defined(__ASSEMBLER__)

#include <fcntl.h>
#include <malloc.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

// The kernel's system calls.
static inline int statx(int directory, const char *path, int flags, unsigned mask, struct statx *info) {
    return (int)syscall(__NR_statx, directory, path, flags, mask, info);
}
static inline int renameat2(int from_directory, const char *from, int to_directory, const char *to, unsigned flags) {
    return (int)syscall(__NR_renameat2, from_directory, from, to_directory, to, flags);
}

static inline void *valloc(size_t size) { return memalign((size_t)getpagesize(), size); }

#endif
#endif
