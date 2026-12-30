---
name: Sonic Robo Blast 2
# The Mac release leaves CFBundleIdentifier empty. Use CFBundleExecutable as the key.
bundle_id: "srb2"
platform: macos
kind: game
developer: Sonic Team Junior
reports:
  - pr: 1165
    date: 2026-12-30
    perry: "9180fe01"
    platform: macos
    cpu: x86_64
    app_version: "2.2.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    args: ["-windowed", "-width", "640", "-height", "400", "-software", "-nomusic", "-nosound"]
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIODRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 4
    source: body
    notes: The single-player menus opened the tutorial. Space advanced the instructions and W moved the player through five rings. A separate run with -warp 1 loaded the first level and registered seven rings. The game viewport stayed at 320x200 despite the requested 640x400. Audio and multiplayer were untested.
---
