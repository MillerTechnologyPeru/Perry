---
name: Myth II
bundle_id: "net.projectmagma.myth2"
platform: macos
kind: game
developer: Project Magma
reports:
  - pr: 1169
    date: 2026-12-30
    perry: "b976571b"
    platform: macos
    cpu: x86_64
    app_version: "1.8.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: OpenGL
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "ALSOFT_DRIVERS=null"
      - "SDL_AUDIODRIVER=dummy"
    level: 4
    source: body
    notes: Universal Build 454 Demo showed the windowed menu and loaded the 3D tutorial. The mission objectives dialog responded to clicks. Edge scrolling and minimap clicks moved the camera. Some launcher labels were clipped. Cutscenes were disabled because QTKit was unavailable. Audio and campaign completion remain untested.
---

Keep the demo's tags and other data beside the Universal app bundle.
In the initial dialog choose Windowed, check the first box to skip
cutscenes, and click OK. Select Tutorial from the main menu.
