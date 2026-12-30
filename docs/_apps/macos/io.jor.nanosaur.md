---
name: Nanosaur
bundle_id: "io.jor.nanosaur"
platform: macos
kind: app
developer: Pangea Software
reports:
  - pr: 1027
    date: 2026-12-29
    perry: "b63640ca"
    platform: macos
    cpu: x86_64
    app_version: "1.4.4"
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
    notes: Playable in two fresh profiles. Movement, turning, firing, pause and resume work. Audio output and full-game completion were not tested.
---

The x86_64 slice of the [1.4.4 Mac release](https://github.com/jorio/Nanosaur/releases/tag/v1.4.4)
reached the first playable area twice under Xvfb. Press Space through
the introduction and select the dinosaur. Hold Up to run and Right to
turn. The terrain and minimap rotate together.

In the second run, holding Space fired visible projectiles and reduced
ammunition from 50 to 48. Escape opened the pause menu at 19:45.
Selecting Resume with Space returned to the same tree and the countdown
continued to 19:43. Both runs used dummy audio and an isolated network.
