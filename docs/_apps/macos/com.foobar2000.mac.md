---
name: foobar2000
bundle_id: "com.foobar2000.mac"
platform: macos
kind: app
developer: Peter Pawlowski
reports:
  - pr: 964
    date: 2026-12-29
    perry: "06511038"
    platform: macos
    cpu: x86_64
    app_version: "2.26.5"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Waits at startup without opening a window. No library or playback.
  - pr: 1263
    date: 2026-12-31
    perry: "d977fe1d"
    platform: macos
    cpu: x86_64
    app_version: "2.26.5"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "SDL_AUDIO_DRIVER=dummy"
      - "ALSOFT_DRIVERS=null"
    level: 3
    source: body
    notes: With the AppKit provider, a playlist survived relaunch and File > Open loaded a silent WAV. The track row was blank. Audible playback unverified.
---

Tested the Intel slice of the [official Mac download](https://www.foobar2000.org/mac)
with a fresh profile offline under Xvfb and the macOS Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).

The app now resolves initstate and setstate. With the NSRunLoop change,
startup alternates polling with short sleeps. In a three-second sample
the process used 5.3% of one core, down from 98.5% with only the random
state change. No player window appeared during the first minute.

## Opening files and managing playlists in #1263

For foobar2000 2.26.5 on Intel macOS, point Perry at the app bundle so
it creates the profile directories. Use the AppKit provider with the
macOS Swift runtime from #964.

```sh
PERRY_NATIVE_FRAMEWORKS=off .build/debug/perry /path/to/foobar2000.app
```

Launching the inner executable with an empty home stopped at an alert
about creating the profile directory. The native framework run with
the bundle logged library initialization but showed no player window.
All checks below used the provider on a private X11 display offline.

Before the fix, opening File aborted at the missing NSMenu identifier
getter. The menu now opens. I chose New Playlist, quit with Ctrl-Q and
reopened the same profile. The new playlist appeared beside the default
one and both names were in the playlist index. The menu identifier
fixture reproduced the exception before the change and passed three
strict runs after it, including the copy and keyed archive checks.

SDL rejected the app’s extension list and canceled Open. Perry now
passes supported extensions to SDL and shortens the displayed label.
The file chooser showed both buttons and listed Silence.wav. The app
indexed that 12-second stereo file from the profile’s Music directory
and logged opening it for playback at 44.1 kHz, 16 bits.

The host had no default audio device. With SDL_AUDIO_DRIVER=dummy and
ALSOFT_DRIVERS=null, the WAV decoder opened the track and foobar2000
recorded 12.0000000 seconds in core.totalTimePlayed after about 12
seconds. Audible output remains unverified. The selected row stayed
blank and the window read “Not playing” throughout the captures. The
File menu, playlist persistence and decoder progress support level 3.
