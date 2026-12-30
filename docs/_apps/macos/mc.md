---
name: GNU Midnight Commander
executable: "mc"
platform: macos
kind: tool
developer: Midnight Commander Project
reports:
  - pr: 1127
    date: 2026-12-30
    perry: "664629ff"
    platform: macos
    cpu: x86_64
    app_version: "4.8.33"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1152x760"
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/opt/local/lib"
      - "TERM=xterm-256color"
      - "TERMINFO=/opt/local/share/terminfo"
    args:
      - "-u"
      - "/workspace/m27/home/left"
      - "/workspace/m27/home/right"
    level: 4
    source: body
    notes: Both panels worked in xterm. Copy and Move preserved file contents. Chown listed the synthetic users and groups and cancelled without changing ownership.
---

I ran the signed Intel MacPorts package mc-4.8.33_0+slang2 with S-Lang
2.3.3 and GLib 2.88.3 in an offline container. I used normal loading and
disabled the subshell with -u. The account files in the container held
the two users and two groups listed in Tests/Fixtures/account_iteration.c.

Before the fix, File > Chown aborted at setpwent. With the new build I
selected guide.txt and pressed Ctrl-X followed by O. The dialog showed
tester and reader, with editors and readers in the group list. I cancelled
and reopened it. After cancellation the original UID, GID and mode were
unchanged.

I used F5 to copy alpha.txt and F6 to move beta.txt to the opposite
panel. I compared both destination files byte for byte, including the
accented text in alpha.txt. Only alpha.txt remained at its original path
of the two files tested.

I did not apply an ownership change or test the subshell or remote file
systems. Strict loading of mc still stops at the missing mknod import.
