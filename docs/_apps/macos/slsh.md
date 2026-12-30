---
name: S-Lang
executable: "slsh"
platform: macos
kind: tool
developer: John E. Davis
reports:
  - pr: 1126
    date: 2026-12-30
    perry: "0722332d"
    platform: macos
    cpu: x86_64
    app_version: "2.3.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1024x650"
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/opt/local/lib"
      - "TERM=xterm-256color"
    level: 4
    source: body
    notes: Six strict-mode runs passed JSON decoding, array arithmetic, process group lookup, interval timer checks and repeated alarm delivery.
---

I ran the x86_64 slsh 0.9.4-0 interpreter and S-Lang 2.3.3 from the
signed MacPorts Sonoma package slang2-2.3.3_0 in an offline container.

```sh
perry --strict /opt/local/bin/slsh --version
perry --strict /opt/local/bin/slsh Scripts/test-slang.sl
```

The earlier build failed strict loading at getitimer. In normal mode
the shell started but aborted on calls to getpgid, getitimer or setitimer.

The updated build decoded a JSON array, computed an array sum and
returned the same process group for the current PID and PID zero.
I checked the remaining time and previous interval when cancelling
real, virtual and profiling timers. The real timer delivered at least
three SIGALRM signals per run. I did not check virtual or profiling
signal delivery, interactive line editing or every optional module.
