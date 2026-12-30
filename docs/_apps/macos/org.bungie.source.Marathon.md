---
name: Classic Marathon
bundle_id: "org.bungie.source.Marathon"
platform: macos
kind: game
developer: Bungie and the Aleph One team
reports:
  - pr: 1172
    date: 2026-12-30
    perry: "67ccbfbd"
    platform: macos
    cpu: x86_64
    app_version: "1.11.1"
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
    args:
      - "--windowed"
      - "--nosound"
    level: 4
    source: body
    notes: Begin New Game opened Arrival and the first playable area. W moved the player. The default launch left a one-pixel-wide window. Windowed mode worked after restoring keyboard focus. Audio, multiplayer, saves and campaign completion remain untested.
---

Use the Intel slice of the [Aleph One release](https://github.com/Aleph-One-Marathon/alephone/releases/tag/release-20260930)
with the bundled game data. Focus the game window and press Space to
skip the intro. Click Begin New Game and advance past the chapter screen.
