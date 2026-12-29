---
name: PCRE2 (pcre2grep)
executable: "pcre2grep"
platform: macos
kind: tool
reports:
  - pr: 934
    date: 2026-12-29
    perry: "245390c1"
    platform: macos
    cpu: x86_64
    app_version: "10.49"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    args:
      - "--strict"
    env:
      - "DYLD_LIBRARY_PATH=/workspace/testpcre/lib"
    level: 5
    source: body
    notes: Matches repeated Unicode words and searches gzip and bzip2 files with lookahead. Returns the expected status for a nonmatch and an invalid pattern.
---

Use the MacPorts Sonoma package and point `DYLD_LIBRARY_PATH` to its
`opt/local/lib` directory so Perry loads the matching macOS PCRE2 library.
Run `Scripts/test-pcre2grep.sh /path/to/opt/local` with the loader,
PerrySystem, Perryz and Perrybz2 built. The test covers the 8-bit library
through pcre2grep.
