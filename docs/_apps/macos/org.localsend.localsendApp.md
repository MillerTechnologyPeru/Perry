---
name: LocalSend
bundle_id: "org.localsend.localsendApp"
platform: macos
kind: app
developer: LocalSend
reports:
  - pr: 956
    date: 2026-12-29
    perry: "703a47d9"
    platform: macos
    cpu: x86_64
    app_version: "1.19.1"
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
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
    level: 1
    source: body
    notes: Dart starts but the status bar icon lookup crashes. Supplying the bundled PNG opens a native menu over an empty Flutter window.
  - pr: 1177
    date: 2026-12-30
    perry: "236f98d5"
    platform: macos
    cpu: x86_64
    app_version: "1.19.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=11.7"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: The original bundle displays Receive, Send and Settings. Clicks navigate between tabs and the text dialog accepts a draft. Refreshes stall until the window is resized. The local HTTPS info endpoint replied on loopback. No device discovery or transfer was tested.
  - pr: 1205
    date: 2026-12-30
    perry: "64ab7556"
    platform: macos
    cpu: x86_64
    app_version: "1.19.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=11.7"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Accepted a 4,480-byte file over HTTPS on loopback. All bytes matched in Downloads. The UI needs resizing to refresh and clicking Done aborts in the Swift Foundation overlay.
  - pr: 1289
    date: 2026-12-31
    perry: "d68ae3f8"
    platform: macos
    cpu: x86_64
    app_version: "1.19.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=11.7"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Flutter pages and incoming offers refresh without resizing. The loopback file matched byte for byte before a Swift Foundation abort while updating the Dock tile.
  - pr: 1291
    date: 2026-12-31
    perry: "d6493712"
    platform: macos
    cpu: x86_64
    app_version: "1.19.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64-with-local-AffineTransform>"
      - "PERRY_OS_VERSION=11.7"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: With a local Swift AffineTransform overlay, two loopback transfers matched byte for byte. Done returned to Receive and History listed both files. The installed runtime still lacks AffineTransform.
  - pr: 1315
    date: 2026-12-31
    perry: "d29b6e98"
    platform: macos
    cpu: x86_64
    app_version: "1.19.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64-with-local-AffineTransform>"
      - "PERRY_OS_VERSION=11.7"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Outbound text and file matched on loopback with the local overlay. The installed runtime delivered text but aborted on AffineTransform.
  - pr: 1316
    date: 2026-12-31
    perry: "ec2d26cd"
    platform: macos
    cpu: x86_64
    app_version: "1.19.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64-with-local-AffineTransform>"
      - "PERRY_OS_VERSION=11.7"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Closing a rejected file request aborts on the installed runtime. With the local AffineTransform overlay, the selection survived and a retry delivered all 19 bytes.
---

### Two consecutive LocalSend transfers in #1291

LocalSend 1.19.1 calls `bezierPathByReversingPath` when updating its
Dock progress graphic. With the temporary Foundation overlay described
below, clicking Done aborted on that selector before this change. Perry
now reverses each contour, swaps the cubic handles and preserves the
drawing attributes. The Intel fixture `bezier_reverse` went from exit
134 to 0. Both it and `bezier_miter` passed in strict mode.

Use macOS 11.7 and a fresh profile in an isolated network namespace.
Offer Receipt.txt over HTTPS on loopback, click Accept, wait for Finished
and click Done. Repeat with Second.txt in the same session. Both prepare
requests and both uploads returned HTTP 200. The saved files matched
all 4,480 and 8,704 original bytes respectively. Done returned to Receive
both times. History showed both files. No physical peer was tested.

**Runtime requirement.** The installed December 29 Swift runtime lacks
the AffineTransform metadata accessor. This test used a local x86_64
`libswiftFoundationAdditions.dylib` with transform arithmetic from
`Darwin/Overlays/Foundation/Sources/AffineTransform.swift`, Double for
Intel CGFloat and a small Objective-C bridge to NSAffineTransform. The
temporary library is outside this PR. A full Foundation rebuild with
Xcode remains unverified. The installed runtime alone still aborts
during the Dock update, so the rating stays at level 3.

### LocalSend window refresh in #1289

With macOS 11.7 selected, LocalSend 1.19.1 opened directly to Receive on
two fresh launches. Clicking Send, Settings and Receive redrew the Flutter
window without resizing. The incoming file prompt also appeared on its own.

In an isolated network namespace, accept Receipt.txt from a local HTTPS
client using the v2 protocol. Both prepare-upload and upload returned
HTTP 200. All 4,480 bytes in Downloads matched the test file. LocalSend
logged that it received all files, then aborted while drawing the Dock
tile. The installed Swift Foundation overlay lacked the metadata accessor
for AffineTransform. No other device participated.

Both Intel AppKit fixtures passed in strict mode. The application fixture
checks that showing a second window, hiding only one window and rapidly
hiding and showing the last window produce no extra visibility events.

### Receiving a file in #1205

Launch the unmodified Intel slice with macOS 11.7 selected. In an
isolated network namespace, a local HTTPS client with a temporary
certificate offered Receipt.txt via the v2 prepare-upload endpoint.
Resize the window until the offer appears and click Accept. The client
used the returned session ID and file token for the upload. Both requests
returned HTTP 200. LocalSend showed Finished and the saved file matched
the original 4,480 bytes, including accented text.

Clicking Done aborted on missing Swift Foundation metadata
`_$s10Foundation15AffineTransformVMa` in the tested runtime. The saved
file still matched after exit. Discovery, sending from LocalSend and
transfers between devices remain untested.

### Navigation and server startup


Launch the unmodified 1.19.1 app bundle with macOS 11.7 selected. Focus
the window and resize it several times after startup or a click to advance
the Flutter UI. The Settings page shows the automatic startup switch.
The text dialog displayed the complete unsent draft "Perry Intel test".
StoreKit still logs a channel error. With macOS 14.5 selected, launch
instead crashed in libswift_Concurrency after the server started.

For the loopback check, a test client in the same isolated network
namespace used a temporary client certificate and received HTTP 200 from
the v2 info endpoint. The app reported protocol 2.2. No files or messages
were sent to another device.

### Earlier test

The x86_64 slice of the universal macOS release ran with Mesa lavapipe
and the Swift runtime from [run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
The app requests a deepmap2 image in `setupStatusBarItem`. To test past
that point, copy the app's own
`Contents/Frameworks/App.framework/Resources/flutter_assets/assets/img/logo-32-black.png`
to `Contents/Resources/Assets.car.images/StatusBarItemIcon@1x.png`.

With this workaround the LocalSend menu responded. The main controls
did not appear. One run started the server and then crashed in
`libswift_Concurrency`. Networking was isolated and no files were sent.

### Sending text and a file in #1315

I tested LocalSend 1.19.1 for Intel macOS with a fresh home for each
run. The app and test receiver shared a private network namespace with
only loopback. No other device participated.

After LocalSend starts its HTTPS server on port 53317, run
`python3 Scripts/test-localsend-send.py` in the same namespace. The
receiver uses aiohttp and OpenSSL, creates a temporary certificate and
registers Loopback Test on port 53318. It checks the session, file ID,
token and exact payload before acknowledging the upload.

1. Choose Send, then Text. Enter `Perry outbound test`, confirm and
   select Loopback Test. The receiver matched all 19 bytes. With the
   installed Swift runtime the app then aborted on missing
   `_$s10Foundation15AffineTransformVMa` during the Dock update.
2. Repeat with the local Intel Foundation overlay described in #1291.
   The receiver matched the same 19 bytes. LocalSend showed Finished.
   Clicking Done returned to Send and cleared the selection.
3. In a fresh run with that overlay, create Message.txt containing the
   same 19 bytes without a newline. Choose Send, then File. Select
   Message.txt and choose Loopback Test. All bytes matched and the
   app showed the file name and Finished. Done returned to Send.
   The application menu's Quit LocalSend exited with code 0 in both
   overlay runs.

The file chooser used the host Zenity with its GTK data and schema
directories configured. Without those paths the chooser failed in this
VM. The StoreKit channel still reports an error. Multicast discovery
and transfers across devices are unverified. Level 3 remains unchanged
because the installed runtime still aborts after transfer.

### File rejection and retry in #1316

Run `python3 Scripts/test-localsend-send.py --decline-first` in the
isolated network namespace described in #1315. Use Python 3.10 or
later. Choose Send, File and the 19-byte Message.txt, then select
Loopback Test. Use a file because text previews can accompany the
initial metadata.

The receiver refused the first valid request with HTTP 403. LocalSend
displayed “The recipient has rejected the request.” No upload reached
the receiver before acceptance. On the installed Intel Swift runtime,
clicking Close triggered the missing `_$s10Foundation15AffineTransformVMa`
abort (exit 134). This reproduces the crash without a successful upload.

With the local AffineTransform overlay from #1291, Close returned to
Send with one 19-byte file still selected. Selecting Loopback Test
again sent Message.txt without reopening the chooser. The receiver
verified all 19 bytes and LocalSend showed Finished. Done followed by
Quit LocalSend exited with code 0. Level 3 remains unchanged.
