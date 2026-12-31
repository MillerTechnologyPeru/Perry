---
name: IINA
bundle_id: "com.colliderli.iina"
platform: macos
kind: app
developer: IINA
reports:
  - pr: 951
    date: 2026-12-29
    perry: "521b9217"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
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
    level: 3
    source: body
    notes: Opens the welcome window, File menu and Open URL dialog. The window is too narrow and opening a local FLAC crashes before playback.
  - pr: 969
    date: 2026-12-29
    perry: "aefdb827"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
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
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The welcome window retains its full width and Open URL displays its dialog. A local FLAC still crashes before playback.
  - pr: 982
    date: 2026-12-29
    perry: "b5d1b9f2"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The bundled plugin starts and Choose Media Files opens with default selector handling. Selecting a local FLAC crashes before playback. Preferences also crashes.
  - pr: 991
    date: 2026-12-29
    perry: "cc7bcefd"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The welcome window and Open URL dialog open with default error handling. Launching with a local MP4 aborts before playback in Swift Foundation.
  - pr: 995
    date: 2026-12-29
    perry: "f44b3947"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Opening a local MP4 passes Swift alias resolution and the slider track query. The player crashes during window setup before displaying a frame.
  - pr: 1011
    date: 2026-12-29
    perry: "7ad25fae"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Opening a local MP4 creates an OpenGL context. The display link callback crashes before playback.
  - pr: 1012
    date: 2026-12-29
    perry: "8af95fd8"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_UNIMPLEMENTED=continue"
    level: 3
    source: body
    notes: The player window opens and responds to pause. The image can stay green. Default error handling stops at volumeIsLocal.
  - pr: 1013
    date: 2026-12-29
    perry: "1eda0404"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_QUARTZ_DISPLAY_TRACE=1"
    level: 4
    source: body
    notes: Local video plays with pause, seek and resume. The Swift volumeIsLocal getter still requires continuation.
  - pr: 1082
    date: 2026-12-30
    perry: "0f27e82c"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_QUARTZ_DISPLAY_TRACE=1"
    level: 4
    source: body
    notes: Local playback, pause and resume verified with continuation on the older runtime. The new Swift volume getter awaits an integrated runtime test.
  - pr: 1248
    date: 2026-12-31
    perry: "0a71fccd"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_QUARTZ_DISPLAY_TRACE=1"
    level: 4
    source: body
    notes: Local video played, paused, sought and resumed after the offscreen context handoff fix. The published Swift runtime still requires continuation.
---

The Intel slice of the official 1.5.1 DMG ran under Xvfb with PerryCFNetwork
and PerryJavaScriptCore. The macOS Swift runtime came from the
`perry-swift-runtime-x86_64` artifact of
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259)
at commit `2880e7e5`. Without JavaScriptCore the bundled user script plugin
stopped startup.

A fresh profile displayed the Highlights window with an offline error and
the welcome window with overlapping controls. Open URL accepted a test
address and Cancel closed the dialog. A separate launch with a local silent
FLAC file crashed in Swift Foundation from PlayerCore.openURLs. The bundled
`iina-cli --help` printed its usage and exited successfully.

## Welcome window retest in #969

With the same Intel Swift runtime, a fresh offline profile and the optional
WPE backend unavailable, the welcome window measured 560 × 466 including
the menu bar. Previously it shrank to 186 pixels wide. Both Open and
Open URL fit beside the app name. Clicking Open URL displayed the
576 × 296 dialog. A separate launch with a silent FLAC still crashed
after the missing Swift Foundation URL alias initializer.

## JavaScriptCore retest in #982

With the same Intel Swift runtime and an offline profile, the plugin
no longer sends `toObject`, `isNull` or `isObject` to a dictionary.
The welcome window opens and File → Open displays Choose Media Files.
Cancelling returns to the welcome window. Opening Preferences then
traps while the window is being built.

In a second session, selecting a silent FLAC reaches the missing Swift
Foundation `URL(resolvingAliasFileAt:options:)` initializer and crashes.

## Display and LuaJIT retest in #991

The Intel build opens its welcome window with both continuation flags
unset. Clicking Open URL opens the address and authentication fields.
No address or credentials were submitted. This run used a fresh home,
isolated networking and no Linux WPE backend.

A separate launch with an eight-second silent 640 × 360 MP4 stops at
Swift Foundation’s missing `URL(resolvingAliasFileAt:options:)`
initializer before displaying a video frame.

## Local files in #995

The Intel build was tested under the same offline conditions as #991
with both continuation flags unset. Launching with a silent 640 × 360
MP4 reached player window setup. In a fresh profile, File → Open showed
Choose Media Files and selecting a relative symbolic link to the same
clip reached the same point.

Both runs passed the Swift URL alias initializer and the playback
slider’s `barRectFlipped:` query. Both then stopped with SIGSEGV in
the Swift runtime, with `IINA+0x396227` as the first app frame.
No video frame appeared.

## Player initialization in #1011

With the same Intel release and offline settings as #995, the duration
labels initialize and the toolbar no longer triggers a resize while
the player is loading. IINA creates an OpenGL context and sets the
layer color space.

Opening the silent 640 × 360 MP4 directly and choosing a relative
symbolic link to it through File → Open both ended in SIGSEGV in
libswiftCore on the display link thread. The first application frame
was `IINA+0x3f2aad` in both runs. No video frame was verified.

## Display link and player controls in #1012

The Intel player passes the previous display link callback failure.
The virtual display used the installed sRGB profile at
`/usr/share/color/icc/sRGB.icc`. With both continuation flags unset,
opening the eight-second silent MP4 stops at the missing Swift Foundation
getter `URLResourceValues.volumeIsLocal`.

With only `PERRY_UNIMPLEMENTED=continue`, opening an 80-second loop of
the clip showed the player window. Space displayed Pause and the elapsed
time. The image stayed green and SDL reported that it could not make
the OpenGL context current. An earlier diagnostic run with both flags
showed the pattern and responded to seek, but successive captures did
not confirm motion. Audio and in-app picture-in-picture remain untested.

## Local video playback in #1013

With the Intel release and `PERRY_UNIMPLEMENTED=continue`, the 80-second
silent test clip played in the player window. The file repeats a 640 × 360
MPEG-4 pattern at 12 frames per second. Sixteen window captures matched
distinct decoded source frames in playback order, including across a loop.
Space paused at 00:30, Right advanced to 00:36 and Space resumed playback.
The OpenGL context errors seen in #1012 did not recur during this test.

The installed Swift overlay still lacks `URLResourceValues.volumeIsLocal`.
Opening the original clip with default error handling stopped there.
Audio, network streams and picture-in-picture playback were not tested.


## Volume locality and playback on IINA 1.5.1

Opening a local MP4 offline with the x86_64 runtime and default error handling
stopped at the missing Swift URLResourceValues.volumeIsLocal getter.
With PERRY_UNIMPLEMENTED=continue on the same runtime, the frames advanced,
two captures taken two seconds apart after pressing Space were identical,
and pressing Space again resumed motion.

A separate x86_64 macOS test confirmed that the NSURL provider reports the
local file as local. The Swift overlay now forwards the requested key to that
provider. The installed runtime predates this change, so startup with the
rebuilt overlay still needs verification.

## Offscreen OpenGL handoff in #1248

On the Intel build, the player could stall on a green frame as the
rendering thread waited for the main thread to release its context.
Removing the surface alone left EGL bound to the main thread. Perry
now clears the binding when a worker requests that same context on
its hidden drawable. View-backed contexts keep their previous behavior.

The Intel opengl_layer_handoff fixture failed at check 4 before the
fix. Three runs each passed three transfers afterward. The reverse
direction also passed twelve transfers with nested CGL locks.

Using the published Intel runtime with continuation, I opened the
80-second silent local MP4 from #1013 offline on Xvfb. After the
video appeared, captures two seconds apart differed. I pressed Space
and the next two captures two seconds apart matched exactly. Right
changed the paused frame and Space resumed playback.

The published runtime still lacks the Swift volumeIsLocal getter.
A separate local test bridge forwarded the requested volume key to
NSURL and supplied the getter. The same playback checks passed with
both continuation flags unset using that bridge. It was only a test
build. The full Swift overlay from #1082 still needs a macOS build.

Both runs logged two early context binding failures before playback.
I left the web backend unavailable for these tests. In a separate
earlier configuration with the web backend enabled, a QuartzCore
transaction crashed during layout. Audio and streams were not tested.
