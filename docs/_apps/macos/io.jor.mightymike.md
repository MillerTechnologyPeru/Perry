---
name: Mighty Mike
bundle_id: "io.jor.mightymike"
platform: macos
kind: game
developer: Pangea Software and Jorio
reports:
  - pr: 1175
    date: 2026-12-30
    perry: "cd5954cf"
    platform: macos
    cpu: x86_64
    app_version: "3.0.2"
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
    notes: The Intel slice displayed the animated menu, one-player selection and area map. Prehistoric Plaza loaded and scrolled in both directions with arrow input. An enemy collision reduced health. Audio, saves and two-player mode remain untested.
---

Launch [Mighty Mike 3.0.2](https://github.com/jorio/MightyMike/releases/tag/v3.0.2)
as an app bundle so Perry creates Library/Preferences in the container.
The bare executable logged a directory creation error in a fresh home.
Hold Return briefly at each prompt to choose Play, One Player, Play
and the highlighted area.
