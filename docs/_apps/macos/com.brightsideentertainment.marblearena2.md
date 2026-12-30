---
name: Marble Arena 2
bundle_id: "com.brightsideentertainment.marblearena2"
platform: macos
kind: game
developer: Brightside Entertainment
reports:
  - pr: 1170
    date: 2026-12-30
    perry: "8bf42dfe"
    platform: macos
    cpu: x86_64
    app_version: "1.0"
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
    notes: The windowed launcher opened the 3D game. The welcome prompt accepted keyboard input and holding W moved the marble across the course. The launcher news panel was offline. Fullscreen, audio, editor and multiplayer remain untested.
---

Choose Play with the default windowed settings. Use Return and Escape
to leave the player prompt and resume the level. Hold W to roll forward.
