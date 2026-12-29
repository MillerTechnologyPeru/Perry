---
name: GNU Tar
executable: "gnutar"
platform: macos
kind: tool
developer: GNU Project
reports:
  - pr: 937
    date: 2026-12-29
    perry: "23b3889d"
    platform: macos
    cpu: x86_64
    app_version: "1.35"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/workspace/testtar/lib"
    level: 4
    source: body
    notes: Creates, lists and extracts a gzip archive with a nested file and a relative symbolic link. The reduced build has unresolved imports in strict mode.
---

Run `Scripts/test-gnutar.sh /path/to/gnutar /path/to/gettext/opt/local/lib`
with the Intel MacPorts Sonoma executable, the library directory from
gettext-runtime 1.0 and native gzip on PATH. The test compares the
extracted bytes directly and through the restored link, and checks the
link target. It does not cover ACLs.

The default loader warns about missing CoreFoundation and CoreServices
in this build.
