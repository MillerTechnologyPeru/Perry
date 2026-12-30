---
name: VLC
bundle_id: "org.videolan.vlc"
platform: macos
kind: app
developer: VideoLAN
tags: [ObjC]
reports:
  - pr: 299
    date: 2026-11-23
    perry: "798db2ea"
    platform: macos
    cpu: x86_64
    app_version: "3.0.17.3"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "SDL_VIDEODRIVER=x11"
    level: 3
    source: body
    notes: Shows its main window with the toolbar, search, sidebar, drop zone, playback controls and full menu bar. The playlist title wraps and the time label overlaps the rewind button; playing media was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/c439463d-4fdd-4b59-a4a2-3d97c950c3ad
        caption: The main window without the Fullscreen Controls panel, before the sidebar's color was fixed
      - url: https://github.com/user-attachments/assets/c5b64586-50d8-4451-97d0-1b6309745a98
        caption: The sidebar in the source list's light gray, Playlist selected
  - pr: 954
    date: 2026-12-29
    perry: "4d03131f"
    platform: macos
    cpu: x86_64
    app_version: "3.0.24"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    args: ["--no-plugins-cache", "pattern.avi"]
    level: 4
    source: body
    notes: Plays local MPEG-4 video through the end. Pause and resume work. Clicking the timeline did not seek. Audible playback was unverified.
  - pr: 1200
    date: 2026-12-30
    perry: "8cde3e1e"
    platform: macos
    cpu: x86_64
    app_version: "3.0.24"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    args: ["--no-plugins-cache", "--sub-file=sub.srt", "pattern.avi"]
    level: 4
    source: body
    notes: Plays local MPEG-4 video with external SRT subtitles under default error handling. Pause, resume and quit work. Audio remains unverified.
---

The media player's x86_64 build under `perry`. It took windows at alpha 0
kept hidden, for the Fullscreen Controls panel it fades in, and `NSAlert`'s
legacy constructor (#298), and the source list background system color for
its sidebar (#299). It links libc++, so `perry` needs `libperry-c++` and
`libperry-c++abi`, which outside the `perry-dev` image are on its
`LD_LIBRARY_PATH` from a folder they were copied to.

The official Intel 3.0.24 DMG matched VideoLAN's SHA-256. Under Xvfb with
PerryOpenGL, PerryVideoToolbox and PerryMediaPlayer, a 480×270 test pattern
played for 40 seconds and returned to the playlist. Pause held the frame at
15.5 seconds. Resume advanced both the frame counter and the clock.

A separate silent FLAC test advanced with `--aout=dummy`. The VM had no
default ALSA device. The usability rating covers local video playback.

### Local subtitles with default error handling

Open a 40-second, 480 × 270 MPEG-4 AVI with a visible frame counter and a UTF-8 SRT file containing two cues at 1–18 and 19–37 seconds. Decline network metadata access. Both cues appear in the video window. Pausing with the toolbar holds frame 62 with identical video pixels two seconds apart. Playback resumes to frame 98, displays the second cue and returns to the playlist at the end. Command-Q exits with status zero.

The test clip was silent. VLC logged audio device property errors. Seeking was not retested.
