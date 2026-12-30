---
name: Baldi's Basics in Education and Learning
bundle_id: "com.BasicallyGames.BaldisBasicsClassicTest"
platform: macos
kind: game
developer: Basically Games
tags: [Unity, Mono]
reports:
  - pr: 1166
    date: 2026-12-30
    perry: "ca16e21e"
    platform: macos
    cpu: x86_64
    app_version: "1.4.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: OpenGL
    resolution: "1280x800"
    args: ["-screen-fullscreen", "0", "-screen-width", "960", "-screen-height", "600", "-noaudio", "-logFile", "-"]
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
    notes: The title screen identifies v1.4.3 even though Info.plist says 1.4.2. Space dismissed the warning. Mouse clicks opened Start and Story Mode. The hallway and HUD rendered, W and A moved the player, and the mouse turned the view. Audio, notebook puzzles and completion remain untested.
---
