---
name: Flex
executable: "flex"
platform: macos
kind: tool
reports:
  - pr: 935
    date: 2026-12-29
    perry: "73c0ae11"
    platform: macos
    cpu: x86_64
    app_version: "2.7.26"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/workspace/testflex/lib"
      - "M4=/workspace/apt/root/usr/bin/m4"
    level: 4
    source: body
    notes: Generates a working C scanner with an explicit main function and diagnoses an unterminated character class. Strict loading fails on unresolved imports in libintl.
---

Use the Intel MacPorts Sonoma build with the library directory from
gettext-runtime 1.0 and a native GNU M4. Run
`Scripts/test-flex.sh /path/to/flex /path/to/gettext/opt/local/lib`.
The reduced build warns about CoreFoundation and CoreServices.

The host compiler builds the generated C file. Scanning `abc 123`
prints `word abc` and `number 123` on separate lines. With
`%option main` alone, the linker reported a missing entry point.
