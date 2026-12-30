---
name: Bugdom 2
bundle_id: "io.jor.bugdom2"
platform: macos
kind: app
developer: Pangea Software
reports:
  - pr: 1028
    date: 2026-12-29
    perry: "17e04a71"
    platform: macos
    cpu: x86_64
    app_version: "4.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIODRIVER=dummy"
      - "SDL_AUDIO_DRIVER=dummy"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
    level: 4
    source: body
    notes: Playable in the first garden. Arrow keys, pause and resume work. Mouse acceleration stays at the host setting. Audio output, saves and later levels were not tested.
---

The Intel slice of the [4.0.0 Mac release](https://github.com/jorio/Bugdom2/releases/tag/v4.0.0)
previously stopped at `NXOpenEventStatus` when starting a game.
Perry now reports that the event driver is unavailable. The game logs
the failed open and continues without changing mouse acceleration.

Select Play with Return and advance through the introduction. Hold Up
to run along the green fence toward the tree. Escape opens a menu with
Resume, Settings and End Game. Selecting Resume allowed movement with
Right and Down. On both pauses the game reported that it had left
mouse acceleration unchanged.

Tested under Xvfb with an isolated network, dummy audio and default
handling of unimplemented functions.
