---
name: e2fsprogs
executable: "e2fsck"
platform: macos
kind: tool
developer: E2fsprogs Project
reports:
  - pr: 1125
    date: 2026-12-30
    perry: "eff60f78"
    platform: macos
    cpu: x86_64
    app_version: "1.47.4"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1024x650"
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/opt/local/lib"
    level: 4
    source: body
    notes: e2fsck optimized a directory with 300 files and passed a read-only recheck. All extracted files matched their original UTF-8 contents.
---

I ran the signed MacPorts Sonoma build of e2fsprogs 1.47.4 revision 0
in an offline container with a private device directory. I used normal
loading with the Intel libraries under /opt/local.

```sh
python3 Scripts/test-e2fsprogs.py .build/debug/perry /opt/local/sbin
```

The test uses mke2fs to create an 8 MiB ext2 image and debugfs to write
300 files with distinct contents. Previously e2fsck -fyD aborted in pass
3A when it called qsort_r. With the Darwin comparator adapter, optimization
finished and e2fsck -fn returned zero. I extracted all 300 files with
debugfs and compared them byte for byte. The image remained unmounted.

This covers regular image files. I did not test physical devices or
recovery from corruption. Strict loading of e2fsck still encounters
unresolved imports including backtrace_symbols_fd.
