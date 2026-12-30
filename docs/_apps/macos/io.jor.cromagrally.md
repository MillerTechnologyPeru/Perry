---
name: Cro-Mag Rally
bundle_id: "io.jor.cromagrally"
platform: macos
kind: app
developer: Pangea Software
reports:
  - pr: 1029
    date: 2026-12-29
    perry: "b4f71783"
    platform: macos
    cpu: x86_64
    app_version: "3.0.1"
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
    notes: Single-player practice is playable on Desert and Jungle. Steering, acceleration, pause, resume and returning to the menu work. The timer preference survives a relaunch. Audio output, multiplayer and full races remain untested.
---

The [3.0.1 Mac release](https://github.com/jorio/CroMagRally/releases/tag/3.0.1)
ran under Perry using its x86_64 slice. Both launches used the same
isolated home directory, Xvfb, dummy audio and default error handling.

1. Choose Play, Single Player, Practice and Desert. Select Brog and the
   Mammoth Mobile. Hold Up to accelerate and use Left to steer.
2. Press Escape, change Timer from Hidden to Simple and resume. The
   lap clock advanced from 0:09.83 to 0:14.36 as the car turned.
3. Select Retire Game from the pause menu and quit from the main menu.
   The process exited successfully and wrote a 456-byte preferences file.
4. Relaunch and select Jungle in Practice. The timer appeared at the
   start and reached 0:04.01 while driving. The pause menu still showed
   Simple without another change to the setting.
