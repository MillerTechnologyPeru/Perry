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
  - pr: 1264
    date: 2026-12-31
    perry: "a144bec9"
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
    notes: Selecting Title, Duration and Codec in the header now fills an existing playlist row. Columns still need to be chosen again after relaunch. Audible output unverified.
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

## Showing playlist metadata in #1264

With the provider settings from #1263, right-click the gray header
above the playlist and select Title. Repeat for Duration and Codec.
These choices also work after loading a track.

I opened a 12-second silent stereo file named Probe.wav in foobar2000
2.26.5 for Intel Mac. Before the change, selecting columns after loading
the file drew the headers and left the row blank. Perry now rebuilds
cached rows when the visible columns change. The same steps displayed
Probe, 0:12 and PCM. Removing Duration moved PCM next to Probe. Adding
Duration again placed 0:12 after PCM. A separate profile showed the
same metadata when I chose the columns before opening the file.

After Ctrl-Q and relaunch, the playlist still contained one row, but
the table had zero columns again. The three column IDs were present in
the profile’s mac.playlist.columns setting. Repeat the header steps
after launch. The status still read “Not playing” during the silent
test with dummy output. Audible playback remains unverified.

The Intel table_live_columns fixture failed at check 2 before the
change and passed three strict runs afterward. It covers adding,
moving, hiding, showing and removing columns without asking the data
source for another row count. The table_width_heights fixture also passed.
