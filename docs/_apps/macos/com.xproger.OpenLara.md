---
name: OpenLara
bundle_id: "com.xproger.OpenLara"
platform: macos
kind: game
developer: XProger
tags: [C++, ObjC]
reports:
  - pr: 1154
    date: 2026-12-30
    perry: "d52c3900"
    platform: macos
    cpu: x86_64
    app_version: "0.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    graphics: OpenGL
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_OS_VERSION=14.5"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "LP_NUM_THREADS=2"
    level: 1
    source: body
    notes: The engine created a window and an OpenGL context, reported missing title data and exited with status 0 before displaying a title screen.
---

### Intel Mac engine startup

The [upstream Mac archive](https://github.com/XProger/OpenLara/releases/download/latest/OpenLara_osx.zip)
contains version 0.1, build 1. The engine prints March 2, 2023. The
archive SHA-256 was
`a75e324d13086954475d39471f5088063c125f590a088bee6653aa373fd0d6d6`.
[Darling](https://appdb.darlinghq.org/software/OpenLara) lists 1.0 Intel.
I could not confirm that the builds match.

Perry resolved 241 imports. Only the weak symbol `_objc_loadClassref`
was absent. The x86_64 executable created a 1280 × 720 window and an
OpenGL context. It reported OpenGL 4.5 on Mesa llvmpipe, then exited without displaying
a title screen. The archive does not include the game data. The engine
logged `error loading file "level/1/TITLE"`. The host also lacked a
default audio device. Audio, menus, controls and gameplay remain untested.

Run `Scripts/test-openlara.sh .build/debug/perry /path/to/OpenLara.app`
on x86_64 Linux with Xvfb and bubblewrap. The check uses strict binding
and an empty Resources mount to reproduce the missing-data exit without
changing the bundle. The stock archive produced the same result.
