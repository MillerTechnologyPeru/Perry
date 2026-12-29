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
  - pr: 965
    date: 2026-12-29
    perry: "7decf544"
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
      - "PERRY_CORETEXT_ENGINE=1"
      - "GOMAXPROCS=1"
      - "GODEBUG=asyncpreemptoff=1"
    level: 3
    source: body
    notes: Restores the library and advances between local FLAC tracks with Go scheduling overrides. Default scheduling still crashes during playback. Audible output is unverified.
  - pr: 978
    date: 2026-12-29
    perry: "1231ae52"
    platform: macos
    cpu: x86_64
    app_version: "0.1.25"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_METAL=0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_TRACE_AUDIO=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Automatically advances between local FLAC tracks with default Go scheduling. Likes persist across launches. The window grows taller on relaunch and audible output is unverified.
  - pr: 983
    date: 2026-12-29
    perry: "465660dc"
    platform: macos
    cpu: x86_64
    app_version: "0.1.25"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_MENUBAR=off"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PULSE_SERVER=unix:<private-runtime>/native"
      - "PERRY_METAL=0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_TRACE_AUDIO=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Imports a folder in Zenity and plays a 997 Hz FLAC through a virtual stereo device. Hiding the menu bar stops window growth. The software UI responds slowly and a double-click can restart playback.
---

The macOS x86_64 release ran in a network-isolated Xvfb session with software drawing. A test-only Zenity substitute selected a temporary Music folder. The Songs view and the on-disk index both showed two silent FLAC files with the expected titles, artist, album and durations. The real desktop folder picker and online services were not tested.

The library survived relaunch. With MediaPlayer and AudioToolbox loaded, double-clicking a track reached a 48 kHz stereo PCM queue and the app exited with SIGSEGV. No audio output was verified.

## Playback retest in #965

The Songs view shows both titles with the shared Core Text engine enabled.
Double-clicking Silent Sample 1 starts a 48 kHz stereo PCM queue. The
elapsed time advances and the player automatically selects Silent Sample 2
after the first 15-second track. The VM has no physical output device.

With the same Go settings and the previous AudioToolbox build, playback
crashes at MyGo Music+0x8f833 in the Go callback. The new queue worker
initializes its Darwin thread-local storage before calling the app.

## Default scheduling retest in #978

With the previous build, limiting Go to one processor still resulted in a
crash during playback. Disabling asynchronous preemption alone allowed both
tracks to finish. Liking Silent Sample 1, quitting and reopening the same
profile showed one entry in Liked Songs.

With the thread signal fix, the Intel app runs with both `GOMAXPROCS` and
`GODEBUG` unset and default error handling. Double-clicking Silent Sample 1
starts the 48 kHz stereo queue. After 15 seconds playback advances to
Silent Sample 2 and its elapsed time increases. Both files are silent.

The window height increased from 806 to 832 to 858 pixels over three
launches. The VM has no physical audio output device.

## Local audio and window restoration in #983

The Intel app imported two silent FLACs through the Zenity folder
chooser. Playback advanced from the first track to the second. With the
menu visible, MyGo saved a height of 806 and requested that as content
height on relaunch. Perry added the 26-pixel menu again, producing 832.

Set `PERRY_APPKIT_MENUBAR=off` to hide the in-window menu. After resizing
to 1140 × 740 and quitting, two launches restored that size at (210, 73).
The Quit keyboard shortcut still worked.

In a separate offline profile, a single click on a 15-second stereo
FLAC test tone produced one continuous signal with a 997 Hz peak on
both channels of a private PulseAudio null sink's 48 kHz monitor.
A double-click produced about 4.5 seconds of tone before restarting.
The software-rendered UI took several seconds to respond. Physical
speakers and online streaming were not tested.
