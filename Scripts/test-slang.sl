% Run with the x86_64 macOS slsh and S-Lang 2.3.3 modules.
import ("json");

variable samples = json_decode ("[3,5,8,13,21]");
if ((length (samples) != 5) or (samples[4] != 21) or (sum ([1:10]) != 55))
  throw ApplicationError, "JSON or array calculation failed";
message ("PASS JSON decoding and array sum");

variable group = getpgid (0);
if ((group < 0) or (group != getpgrp ()) or (group != getpgid (getpid ())))
  throw ApplicationError, "Inconsistent process group";
message ("PASS process group lookup");

define check_timer (which, name)
{
   variable remaining, period, previous, interval;
   setitimer (which, 30.0, 0.25);
   (remaining, period) = getitimer (which);
   setitimer (which, 0, 0, &previous, &interval);
   if ((remaining <= 0) or (previous <= 0) or (period != 0.25) or (interval != period))
     throw ApplicationError, "Incorrect timer state";
   (remaining, period) = getitimer (which);
   if (remaining != 0)
     throw ApplicationError, "Timer still active";
   vmessage ("PASS %s: read, cancel and recover previous interval", name);
}

check_timer (ITIMER_REAL, "ITIMER_REAL");
check_timer (ITIMER_VIRTUAL, "ITIMER_VIRTUAL");
check_timer (ITIMER_PROF, "ITIMER_PROF");

variable ticks = 0;
define count_alarm (sig)
{
   if (sig == SIGALRM) ticks++;
}

signal (SIGALRM, &count_alarm);
setitimer (ITIMER_REAL, 0.05, 0.05);
loop (50)
{
   sleep (0.02);
   if (ticks >= 3) break;
}
setitimer (ITIMER_REAL, 0);
if (ticks < 3)
  throw ApplicationError, "Expected at least three alarms";
message ("PASS periodic SIGALRM delivery");
