// Multiprocessing Services' tasks, queues and events, over pthreads: a
// task is a thread, started through libSystem's pthread_create so that it
// is set up as the program's own threads are; a queue holds messages of
// three words, waited for in turn; an event is a set of flags that a wait
// takes and clears. Critical regions and semaphores are CoreServices'.
//
// A Duration is milliseconds when positive and microseconds when negative;
// kDurationImmediate (0) doesn't wait and kDurationForever (0x7fffffff)
// waits without end.

#include "PerryCarbon.h"

#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
