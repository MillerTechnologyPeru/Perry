---
name: GLib
executable: "gio"
platform: macos
kind: tool
developer: GNOME Project
reports:
  - pr: 1128
    date: 2026-12-30
    perry: "0c4d4f28"
    platform: macos
    cpu: x86_64
    app_version: "2.88.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1024x650"
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/opt/local/lib"
    level: 3
    source: body
    notes: Local GIO file copies, moves and symlink handling passed. Resource compilation and extraction worked. Mount listing still aborts at setfsent.
  - pr: 1129
    date: 2026-12-30
    perry: "182e19b4"
    platform: macos
    cpu: x86_64
    app_version: "2.88.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1024x650"
    env:
      - "LC_ALL=C"
      - "DYLD_LIBRARY_PATH=/opt/local/lib"
      - "PERRY_DISCS=Archive=/workspace/g29/home/Archive"
    level: 3
    source: body
    notes: Mount listing exits normally with no rows. A GLib client verified two configured entries and one simulated live volume. Strict loading still fails at endservent.
---

I ran the x86_64 gio utility from the signed MacPorts Sonoma package
glib2-2.88.3_1+x11 in an offline container with normal loading.

```sh
python3 Scripts/test-glib-gio.py .build/debug/perry /opt/local/bin/gio
```

Previously gio copy wrote the contents but aborted at lchmod before
restoring permissions. The updated build preserved mode 0751 and a
payload containing UTF-8 text and every byte value. Copying a relative
link with -P preserved the link. The default copy produced a regular
file. Changing permissions on the link with gio set -n reported that
the operation was unsupported and left the target mode intact. Moving
the regular copy and reading it back with gio cat preserved all bytes.

I also compiled an XML manifest with glib-compile-resources, listed its
entry with gresource and compared the extracted file with the original.
Local listing and tree display worked. The command gio mount -l still
aborts at setfsent and strict loading stops at endfsent.

## Filesystem table iteration (#1129)

I used the same Intel MacPorts build and mounted a private test file at
/etc/fstab inside the test container. I linked Scripts/test-glib-mounts.c
against libgio-2.0 and libglib-2.0 for x86_64 macOS. PERRY_DISCS mapped
Archive to an empty directory. No device was mounted.

Previously both gio mount -l and the client aborted at setfsent. With
the new glibc wrappers the command returned zero and printed no rows.
The client read both configured paths, device names, filesystem types
and options. Archive appeared in the live list and Work did not.
The client failed as expected with either the private table empty or
the simulated volume absent.

The local copy, move and symlink checks from #1128 passed again.
Strict loading now stops at endservent. I did not test removable media.
