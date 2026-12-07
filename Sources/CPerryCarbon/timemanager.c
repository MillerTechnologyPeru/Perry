// The Time Manager: tasks a program installs, primed to run once after a
// delay, each time they're primed. Mac OS X runs them on a thread of their
// own, apart from the program's; so do these. RAD's Bink decodes and reads
// its movies from them.

#include "PerryCarbon.h"

#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <time.h>
