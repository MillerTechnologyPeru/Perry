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
  - pr: 940
    date: 2026-12-29
    perry: "3745b15a"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_CLICKS=m:Find;t:probe;m:Noop;m:Noop;m:Noop;m:Noop;k:859,63"
    level: 3
    source: body
    notes: Find narrows the open files to one match and the clear button restores the list. Redrawing is slow in the debug build.
---

## December 29

Sloth ran in Xvfb with DejaVu fonts and Linux lsof scoped to two test
processes in a separate PID namespace. One process held PerrySlothProbe.txt
open. Searching for `probe` reduced 17 visible items to one out of 19.
Clearing the field restored all 17. Previously the query disappeared and
the list stayed filtered. Finder integration and Get Info were not tested.

## December 16

Sloth 3.6's universal release ran on its x86_64 slice in an Xvfb session, with
Linux's lsof in the container. After Sparkle's update question was answered,
its window listed 24 processes sorted by name, each expanded to its open files,
and the status line read "Showing 3349 out of 3457 items".

The container had no icon theme, so the items' icons were blank. The "Access
Mode", "Volumes" and "Update" labels were cut short.
