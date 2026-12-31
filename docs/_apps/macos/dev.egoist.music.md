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
  - pr: 1009
    date: 2026-12-29
    perry: "08c36719"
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
    level: 4
    source: body
    notes: Local playlists are usable with software drawing and the in-window menu hidden. Adding, reordering, playing and removing tracks survive relaunch. Controls respond slowly. Use a single click for playback.
  - pr: 1239
    date: 2026-12-31
    perry: "bd15adf2"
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
    level: 4
    source: body
    notes: Local LRC markers followed the playback clock in Lyrics, Stage and Wall. Up Next showed the three tracks in order. Software rendering still took several seconds to respond.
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

## Local playlists in #1009

The Intel build opened an offline copy of the two-track test library
from #983. The software renderer took several seconds to reflect some
actions. The window stayed at 1140 × 740 across three launches with
the menu hidden. No continuation flags were set.

I created Local Mix, added Silent Sample 1 through the mouse submenu
and added Silent Sample 2 using End, Right, Down and Return in the song
menu. Move Down put the second track first. After quitting and reopening,
the playlist still showed that order.

One click on Play started Silent Sample 2 and advanced to Silent Sample 1.
The saved queue matched the playlist and the private PulseAudio sink
received a 48 kHz stereo stream. Both files were silent. Removing Silent
Sample 2 from the playlist and relaunching left one playlist entry and
both files in Songs.

The rating covers local playback with these settings. The double-click
restart and menu-related window growth from #983 were not retested.
Online services and physical audio output were not tested.

## Timed text and queue views in #1239

I copied the offline library from #1009 and added a 64-second silent
stereo FLAC named Sample3.flac with the title Clock check. I placed
Sample3.lrc next to it with six lines, one every ten seconds from
`[00:00.00]Marker 0 at 00 seconds` to `[00:50.00]Marker 5 at 50 seconds`.
The Intel build found the new track on launch.

I clicked Clock check once in Songs and opened Lyrics. At 0:06 and
0:14 the highlighted lines were markers 0 and 1. Up Next showed Clock
check followed by Silent Sample 1 and Silent Sample 2. Stage showed
marker 2 at 0:28 and Wall showed marker 3 at 0:34. Returning to Lyrics
at 0:43 showed marker 4 highlighted.

A private PulseAudio null sink received a 48 kHz stereo stream. These
checks compare the text to the displayed clock. They do not measure
audible synchronization. The files had no cover art and the in-window
menu remained hidden.
