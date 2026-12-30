---
name: Check
executable: "check-tests"
platform: macos
kind: tool
developer: Check Project
reports:
  - pr: 1107
    date: 2026-12-30
    perry: "1667c557"
    platform: macos
    cpu: x86_64
    app_version: "0.15.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1024x650"
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/opt/local/lib"
    level: 4
    source: body
    notes: A custom Intel runner linked against libcheck passed six forked tests. Check reported a deliberate assertion failure in the terminal and XML.
---

I cross-compiled `Scripts/test-check.c` with Clang and ld64.lld for
x86_64 macOS 14 and linked it to libcheck from the signed MacPorts
Sonoma package (0.15.2 revision 1). The runner is a test client.
This report covers the library through that client.

I mounted the package at /opt/local in an offline container with a
writable working directory and /var/tmp for Check's communication files.

```sh
perry --strict ./check-tests
perry --strict ./check-tests fail
```

The first run returned 0. Check ran the PID assertion in a separate
process, passed four loop iterations and recognized an expected child
exit of 7. The second run returned 1 and identified the failing
assertion with its source line and both values. I parsed check.xml
after each run and verified six successes in both files and a single
failure in the second. I did not test timeout handling or signal traps.
