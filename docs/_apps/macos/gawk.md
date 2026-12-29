---
name: GNU Awk
executable: "gawk"
platform: macos
kind: tool
developer: GNU Project
reports:
  - pr: 936
    date: 2026-12-29
    perry: "e1d4030e"
    platform: macos
    cpu: x86_64
    app_version: "5.4.1"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/workspace/testgawk/lib"
    level: 4
    source: body
    notes: Aggregates comma-separated fields and runs shell commands through one-way pipes, two-way pipes and a pseudoterminal. The reduced build still has unresolved imports in strict mode.
---

Use the Intel MacPorts Sonoma binary with the library directory from
gettext-runtime 1.0. In the C locale the following program sends a line
to the host's cat process and reads it back.

```awk
BEGIN {
    c = "cat"
    print "round trip" |& c
    close(c, "to")
    c |& getline result
    print result
    close(c)
}
```

A separate test with `PROCINFO[c,"pty"]=1` and `c="echo ready"`
reads back `ready`. CoreFoundation and CoreServices are absent from
the test build.
