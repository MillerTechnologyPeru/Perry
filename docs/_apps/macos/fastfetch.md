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
  - pr: 1207
    date: 2026-12-30
    perry: "4dc2434f"
    platform: macos
    cpu: x86_64
    app_version: "1.7.2"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    resolution: "1600x1000"
    level: 4
    source: body
    notes: The default terminal report completes. Memory usage matches active plus wired pages. The OS line identifies a simulated arm64 Mac and the CPU label is generic.
---

### Fastfetch 1.7.2

Run the [Intel Darwin release](https://github.com/fastfetch-cli/fastfetch/releases/tag/1.7.2)
with `perry ./fastfetch`. The default color report exits successfully.
For a shorter check, run the following command.

```sh
perry ./fastfetch --pipe true --structure Memory:Disk:Uptime
```

Memory usage changed from zero to 10.05 GiB out of 17.59 GiB in the
test VM. This matches the active and wired page counts Perry derives
from Linux Active, Unevictable and Mlocked. Fastfetch reads the page
size into a four-byte integer. The executable is x86_64 even though the
reported system identity is arm64 and Mac14,2.

### Fastfetch 2.73.1

With the full providers, the JSON command below also works without
`--multithreading false`. The default report still aborts at
`CGWindowServerCreateServerPort`.

#### Earlier reduced build

Use the x86_64 slice of the upstream macOS universal binary.

```sh
perry ./fastfetch --structure CPU:Memory:Uptime:Disk --format json --multithreading false
```

The CPU name and vendor match the host processor, and total memory
matches Linux's MemTotal. The disk reports Perry's simulated macOS
filesystem type. The test uses a reduced provider build without
Objective-C or AppKit.
