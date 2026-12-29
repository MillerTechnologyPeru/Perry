---
name: OBS Studio
bundle_id: "com.obsproject.obs-studio"
platform: macos
kind: app
developer: OBS Project
tags: [C++]
reports:
  - pr: 977
    date: 2026-12-29
    perry: "cf6a6bd0"
    platform: macos
    cpu: x86_64
    app_version: "31.0.4"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "DYLD_LIBRARY_PATH=<OBS.app>/Contents/Frameworks"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_TRACE=load"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Opens the main window and saves a second scene. The preview stays blank and the first run crashes in libobs-opengl after adding the scene. Both scenes return on relaunch.
---

The [Intel release](https://github.com/obsproject/obs-studio/releases/tag/31.0.4)
ran offline in Xvfb with Perrycurl and Mesa llvmpipe. The bundled Frameworks
directory supplies libobs-opengl.dylib. OBS lists 23 modules after plugin
discovery and opens the auto-configuration wizard.

With capture permissions denied, clicking Continue and cancelling the wizard
opens the scene editor. Adding an empty scene saves Scene 2 in Untitled.json.
The preview stays white. OpenGL reports framebuffer and texture errors before
a crash in libobs-opengl. Opening a copy of the saved profile restores Scene
and Scene 2 with the second selected. Recording, streaming and device input
were not tested.
