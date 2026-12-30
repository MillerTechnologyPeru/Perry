---
name: Zsh
executable: "zsh"
platform: macos
kind: tool
developer: Zsh Developers
reports:
  - pr: 1105
    date: 2026-12-30
    perry: "391168a2"
    platform: macos
    cpu: x86_64
    app_version: "5.9.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1024x650"
    env:
      - "LC_ALL=C"
      - "TERM=xterm-256color"
      - "TERMINFO=<ncurses share/terminfo>"
      - "DYLD_LIBRARY_PATH=<MacPorts library directories>"
    args:
      - "-f"
      - "-i"
    level: 4
    source: body
    notes: Interactive editing, pipelines, filename expansion and foreground and background jobs worked. Strict loading stops at __mktemp.
---

I tested the signed MacPorts Sonoma x86_64 package for Zsh 5.9.2 in
an offline container with a fresh home directory. I mounted its module
tree at /opt/local and used the library directories for ncurses 6.6,
GDBM 1.26, PCRE2 10.49, libiconv 1.19 and gettext-runtime 1.0.

The original shell evaluated arithmetic but aborted while waiting for
a pipeline. In xterm, the updated shell ran the following commands.
The external utilities came from the Linux host.

```zsh
print -l tea coffee tea | sort | uniq -c
print "total = $(print $((6 * 7)))"
print alpha > alpha.txt; print beta > beta.txt
print -l *.txt; cat alpha.txt beta.txt
sleep 0.2 & pid=$!; wait $pid; print "exit status = $?"
```

The counts were one coffee and two teas. Command substitution printed
42. Both names expanded in order and both files retained their contents.
The background job reported zero. A separate background subshell
exiting with 7 returned 7 through wait.

I used the Left arrow to correct a command before running it. Ctrl-C
interrupted sleep with status 130. Ctrl-Z suspended another sleep,
jobs listed it, and fg resumed it. Strict loading still reports the
unresolved import `__mktemp`. I did not test user startup files.
