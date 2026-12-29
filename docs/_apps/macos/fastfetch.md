---
name: Fastfetch
executable: "fastfetch"
platform: macos
kind: tool
reports:
  - pr: 938
    date: 2026-12-29
    perry: "dd27bdb1"
    platform: macos
    cpu: x86_64
    app_version: "2.73.1"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    level: 3
    source: body
    notes: Reports the CPU, memory, uptime and root disk in JSON mode with multithreading disabled. The normal text display stops at an unresolved Objective-C call in the reduced build.
---

Use the x86_64 slice of the upstream macOS universal binary.

```sh
perry ./fastfetch --structure CPU:Memory:Uptime:Disk --format json --multithreading false
```

The CPU name and vendor match the host processor, and total memory
matches Linux's MemTotal. The disk reports Perry's simulated macOS
filesystem type. The test uses a reduced provider build without
Objective-C or AppKit.
