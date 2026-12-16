---
name: Sloth
bundle_id: "org.sveinbjorn.Sloth"
platform: macos
kind: app
developer: Sveinbjorn Thordarson
tags: [ObjC]
reports:
  - pr: 755
    date: 2026-12-16
    perry: "19194771"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: Lists processes by name, each expanded to its open files, from Linux's lsof. Items' icons are blank where the system has no icon theme, and a few toolbar labels are cut short.
    screenshots:
      - url: https://github.com/user-attachments/assets/af53b279-5812-4b5d-af52-3617b0e2733e
        caption: Processes listed by name, each expanded to its open files
---

Sloth 3.6's universal release ran on its x86_64 slice in an Xvfb session, with
Linux's lsof in the container. After Sparkle's update question was answered,
its window listed 24 processes sorted by name, each expanded to its open files,
and the status line read "Showing 3349 out of 3457 items".

The container had no icon theme, so the items' icons were blank. The "Access
Mode", "Volumes" and "Update" labels were cut short.
