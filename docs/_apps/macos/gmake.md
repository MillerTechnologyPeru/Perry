---
name: GNU Make
executable: "gmake"
platform: macos
kind: tool
developer: GNU Project
reports:
  - pr: 931
    date: 2026-12-29
    perry: "3293c2aa"
    platform: macos
    cpu: x86_64
    app_version: "4.4.1"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    env:
      - "PERRY_EXPOSE_HOST=1"
    args:
      - "--strict"
    level: 4
    source: body
    notes: Runs shell recipes, skips an up-to-date target and rebuilds on request. Shell redirection needs the host path setting so Make can find /bin/sh.
---

The Intel macOS Sonoma bottle from Homebrew runs this Makefile with
`PERRY_EXPOSE_HOST=1 perry --strict ./gmake`. The setting makes host paths
visible to the guest. Use it only with trusted tools and recipes.

```make
output: input
	tr a-z A-Z < $< > $@
```

With `hello from perry` in the input file, the output contains
`HELLO FROM PERRY`. A second invocation skips the target, and both
`-B` and `-j2 -B` rebuild it. A separate recipe running `false` makes
GNU Make exit with status 2.
