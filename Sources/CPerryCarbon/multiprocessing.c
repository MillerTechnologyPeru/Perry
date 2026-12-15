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

// Tasks and the main thread are preemptively scheduled by the host.
Boolean carbon_MPTaskIsPreemptive(void *task) CARBON_SYMBOL(MPTaskIsPreemptive);
Boolean carbon_MPTaskIsPreemptive(void *task) {
    (void)task;
    return 1;
}

/// A Thread Manager task reference identifies this process, not a thread.
static char thread_task_context;

OSErr carbon_GetThreadCurrentTaskRef(void **task) CARBON_SYMBOL(GetThreadCurrentTaskRef);
OSErr carbon_GetThreadCurrentTaskRef(void **task) {
    if (!task) return paramErr;
    *task = &thread_task_context;
    return noErr;
}

#pragma pack(push, 2)
typedef struct queue_element { struct queue_element *next; int16_t type; } queue_element;
typedef struct { int16_t flags; queue_element *head, *tail; } queue_header;
#pragma pack(pop)
static pthread_mutex_t queue_lock = PTHREAD_MUTEX_INITIALIZER;

void carbon_Enqueue(queue_element *, queue_header *) CARBON_SYMBOL(Enqueue);
void carbon_Enqueue(queue_element *element, queue_header *queue) {
    if (!element || !queue) return;
    pthread_mutex_lock(&queue_lock);
    element->next = NULL;
    if (queue->tail) queue->tail->next = element;
    else queue->head = element;
    queue->tail = element;
    pthread_mutex_unlock(&queue_lock);
}

OSErr carbon_Dequeue(queue_element *, queue_header *) CARBON_SYMBOL(Dequeue);
OSErr carbon_Dequeue(queue_element *element, queue_header *queue) {
    if (!element || !queue) return paramErr;
    pthread_mutex_lock(&queue_lock);
    queue_element *previous = NULL, *item = queue->head;
    while (item && item != element) {
        previous = item;
        item = item->next;
    }
    if (item) {
        if (previous) previous->next = item->next;
        else queue->head = item->next;
        if (queue->tail == item) queue->tail = previous;
    }
    pthread_mutex_unlock(&queue_lock);
    return item ? noErr : -1;
}

#include <ucontext.h>
#include <stdatomic.h>

extern void carbon_thread_state(uint32_t, uint32_t, int32_t);
extern uint32_t carbon_thread_next(uint32_t, uint32_t, uint32_t);

typedef void *(*thread_entry)(void *);
typedef uint32_t (*thread_scheduler)(void *);
typedef struct cooperative_thread {
    uint32_t id;
    ucontext_t context;
    thread_entry entry;
    void *argument, **result;
    struct cooperative_thread *next;
} cooperative_thread;

static _Thread_local cooperative_thread primary, *running, *finished;
static _Thread_local thread_scheduler scheduler;
static _Atomic uint32_t next_id = 0x10000000;

static cooperative_thread *current(void) {
    if (!running) {
        primary.id = (uint32_t)gettid();
        running = &primary;
        carbon_thread_state(primary.id, primary.id, 0);
    }
    return running;
}

static cooperative_thread *lookup(uint32_t id) {
    if (id == 1) return current();
    if (id == 2) return &primary;
    for (cooperative_thread *thread = &primary; thread; thread = thread->next)
        if (thread->id == id) return thread;
    return NULL;
}

static void collect_finished(void) {
    if (!finished) return;
    free(finished->context.uc_stack.ss_sp);
    free(finished);
    finished = NULL;
}

static void unlink_thread(cooperative_thread *thread) {
    cooperative_thread *previous = &primary;
    while (previous->next && previous->next != thread) previous = previous->next;
    if (previous->next) previous->next = thread->next;
    carbon_thread_state(primary.id, thread->id, -1);
    finished = thread;
}

static void start_thread(void) {
    collect_finished();
    cooperative_thread *thread = running;
    void *result = thread->entry(thread->argument);
    if (thread->result) *thread->result = result;
    unlink_thread(thread);
    running = lookup(carbon_thread_next(primary.id, thread->id, 0));
    if (!running) running = &primary;
    setcontext(&running->context);
}

OSErr carbon_GetCurrentThread(uint32_t *thread) CARBON_SYMBOL(GetCurrentThread);
OSErr carbon_GetCurrentThread(uint32_t *thread) {
    if (!thread) return paramErr;
    *thread = current()->id;
    return noErr;
}

thread_entry carbon_NewThreadEntryUPP(thread_entry) CARBON_SYMBOL(NewThreadEntryUPP);
thread_entry carbon_NewThreadEntryUPP(thread_entry entry) { return entry; }

OSErr carbon_NewThread(uint32_t, thread_entry, void *, size_t, uint32_t, void **, uint32_t *) CARBON_SYMBOL(NewThread);
OSErr carbon_NewThread(uint32_t style, thread_entry entry, void *argument, size_t size,
                       uint32_t options, void **result, uint32_t *out) {
    if (!out || !entry) return paramErr;
    if (style != 1) return unimpErr;
    current();
    cooperative_thread *thread = calloc(1, sizeof *thread);
    if (!thread) return memFullErr;
    if (getcontext(&thread->context)) { free(thread); return unimpErr; }
    if (size < 1024 * 1024) size = 1024 * 1024;
    thread->context.uc_stack.ss_sp = malloc(size);
    if (!thread->context.uc_stack.ss_sp) { free(thread); return memFullErr; }
    thread->context.uc_stack.ss_size = size;
    thread->context.uc_link = NULL;
    thread->entry = CARBON_DARWIN(entry);
    thread->argument = argument;
    thread->result = result;
    thread->id = atomic_fetch_add(&next_id, 1);
    thread->next = primary.next;
    primary.next = thread;
    makecontext(&thread->context, start_thread, 0);
    carbon_thread_state(primary.id, thread->id, (options & 1) != 0);
    *out = thread->id;
    return noErr;
}

OSErr carbon_YieldToThread(uint32_t) CARBON_SYMBOL(YieldToThread);
OSErr carbon_YieldToThread(uint32_t requested) {
    cooperative_thread *caller = current();
    if (!requested && scheduler && primary.next) {
        uint32_t info[4] = {sizeof info, caller->id, 0, 0};
        requested = scheduler(info);
    }
    if (requested == 1) requested = caller->id;
    if (requested == 2) requested = primary.id;
    uint32_t next = carbon_thread_next(primary.id, caller->id, requested);
    cooperative_thread *target = lookup(next);
    if (!target) return -617;
    if (target == caller) { sched_yield(); return noErr; }
    running = target;
    if (swapcontext(&caller->context, &target->context)) { running = caller; return unimpErr; }
    collect_finished();
    return noErr;
}

OSErr carbon_YieldToAnyThread(void) CARBON_SYMBOL(YieldToAnyThread);
OSErr carbon_YieldToAnyThread(void) { return carbon_YieldToThread(0); }

// A cooperative application can wait for an event indefinitely. Give its
// scheduler an opportunity to wake or run workers between event polls.
bool carbon_yield_for_events(void) {
    if (!primary.next || running != &primary) return false;
    carbon_YieldToAnyThread();
    return primary.next != NULL;
}

OSErr carbon_SetThreadState(uint32_t, int16_t, uint32_t) CARBON_SYMBOL(SetThreadState);
OSErr carbon_SetThreadState(uint32_t id, int16_t state, uint32_t suggested) {
    current();
    cooperative_thread *thread = lookup(id);
    if (!thread) return -617;
    if (state != 0 && state != 1) return paramErr;
    carbon_thread_state(primary.id, thread->id, state);
    if (state == 1 && thread == running) {
        OSErr status = carbon_YieldToThread(suggested);
        if (status) carbon_thread_state(primary.id, thread->id, 0);
        return status;
    }
    return noErr;
}

OSErr carbon_SetThreadReadyGivenTaskRef(void *, uint32_t) CARBON_SYMBOL(SetThreadReadyGivenTaskRef);
OSErr carbon_SetThreadReadyGivenTaskRef(void *task, uint32_t id) {
    if (task != &thread_task_context) return paramErr;
    return carbon_SetThreadState(id, 0, 0);
}

OSErr carbon_DisposeThread(uint32_t, void *, Boolean) CARBON_SYMBOL(DisposeThread);
OSErr carbon_DisposeThread(uint32_t id, void *result, Boolean recycle) {
    (void)recycle;
    current();
    cooperative_thread *thread = lookup(id);
    if (!thread || thread == &primary) return -617;
    if (thread->result) *thread->result = result;
    unlink_thread(thread);
    if (thread == running) {
        running = &primary;
        setcontext(&primary.context);
    }
    collect_finished();
    return noErr;
}

OSErr carbon_SetThreadScheduler(thread_scheduler) CARBON_SYMBOL(SetThreadScheduler);
OSErr carbon_SetThreadScheduler(thread_scheduler proc) {
    scheduler = CARBON_DARWIN(proc);
    return noErr;
}

typedef void (*deferred_task_proc)(int32_t);
void carbon_InvokeDeferredTaskUPP(int32_t, deferred_task_proc) CARBON_SYMBOL(InvokeDeferredTaskUPP);
void carbon_InvokeDeferredTaskUPP(int32_t parameter, deferred_task_proc proc) {
    if (proc) CARBON_DARWIN(proc)(parameter);
}
