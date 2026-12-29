---
name: ScummVM
bundle_id: "org.scummvm.app"
platform: macos
kind: app
developer: ScummVM Team
tags: [C++]
reports:
  - pr: 980
    date: 2026-12-29
    perry: "581b2a94"
    platform: macos
    cpu: x86_64
    app_version: "2026.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Opens the launcher and restores the music volume and Mute all setting after quitting and relaunching. Gameplay, saves, audio output and MIDI playback remain untested.
---

The [Intel Mac build](https://downloads.scummvm.org/frs/scummvm/2026.4.0/scummvm-2026.4.0-macosx-x86_64.dmg)
runs with Perry's CoreMIDI provider. Both `--version` and `--list-engines` exit successfully.

In Global Options → Volume, change music volume from 192 to 95 and enable
Mute all. Click Apply, OK and Quit. The ScummVM Preferences file records
both values and the panel shows them again on the next launch. Both
sessions exit normally. The test VM has no audio output device.
