---
name: MyGo Music
bundle_id: "dev.egoist.music"
platform: macos
kind: app
developer: EGOIST
reports:
  - pr: 945
    date: 2026-12-29
    perry: "50d0274b"
    platform: macos
    cpu: x86_64
    app_version: "0.1.25"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_METAL=0"
    level: 3
    source: body
    notes: Imports a folder and restores the indexed tracks on relaunch. Starting playback exits the app in the test environment.
---

The macOS x86_64 release ran in a network-isolated Xvfb session with software drawing. A test-only Zenity substitute selected a temporary Music folder. The Songs view and the on-disk index both showed two silent FLAC files with the expected titles, artist, album and durations. The real desktop folder picker and online services were not tested.

The library survived relaunch. With MediaPlayer and AudioToolbox loaded, double-clicking a track reached a 48 kHz stereo PCM queue and the app exited with SIGSEGV. No audio output was verified.
