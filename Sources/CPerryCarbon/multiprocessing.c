// Multiprocessing Services' tasks, queues and events, over pthreads: a
// task is a thread, started through libSystem's pthread_create so that it
// is set up as the program's own threads are; a queue holds messages of
// three words, waited for in turn; an event is a set of flags that a wait
// takes and clears. Critical regions and semaphores are CoreServices'.
//
// A Duration is milliseconds when positive and microseconds when negative;
// kDurationImmediate (0) doesn't wait and kDurationForever (0x7fffffff)
// waits without end.

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "PerryCarbon.h"

#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/// A Thread Manager task reference identifies this process, not a thread.
static char thread_task_context;

OSErr carbon_GetThreadCurrentTaskRef(void **task) CARBON_SYMBOL(GetThreadCurrentTaskRef);
OSErr carbon_GetThreadCurrentTaskRef(void **task) {
    if (!task) return paramErr;
    *task = &thread_task_context;
    return noErr;
}

OSErr carbon_GetCurrentThread(uint32_t *thread) CARBON_SYMBOL(GetCurrentThread);
OSErr carbon_GetCurrentThread(uint32_t *thread) {
    if (!thread) return paramErr;
    *thread = (uint32_t)gettid();
    return noErr;
}

OSErr carbon_SetThreadScheduler(void *scheduler) CARBON_SYMBOL(SetThreadScheduler);
OSErr carbon_SetThreadScheduler(void *scheduler) {
    // Host threads use the kernel scheduler and cannot install a Carbon callback.
    return scheduler ? -4 /* unimpErr */ : noErr;
}
