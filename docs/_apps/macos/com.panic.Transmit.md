---
name: Transmit
bundle_id: "com.panic.Transmit"
platform: macos
kind: app
developer: Panic
reports:
  - pr: 1004
    date: 2026-12-29
    perry: "d1e66d97"
    platform: macos
    cpu: x86_64
    app_version: "5.9.2"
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
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
    level: 1
    source: body
    notes: Startup reaches SMLoginItemSetEnabled and aborts before a window appears. Diagnostic continuation reaches a nil dictionary value during document setup.
  - pr: 1204
    date: 2026-12-30
    perry: "2053238b"
    platform: macos
    cpu: x86_64
    app_version: "5.9.2"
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
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GSETTINGS_BACKEND=memory"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: Get Started opens the two-pane window. Go to Folder opens the local chooser, but the local list stays empty after selection. Transfers are unverified.
---

Tested the Intel slice of [Transmit 5.9.2](https://download.panic.com/transmit/Transmit%205.9.2.zip) (502866) offline with a fresh profile and the [x86_64 Swift runtime](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).

With both `PERRY_UNIMPLEMENTED=continue` and `PERRY_OBJC_UNRECOGNIZED=continue`, AppKit creates two windows. Neither appears before NSDictionary rejects a nil object at index zero. File browsing and transfers remain unverified.

## Opening the main window in #1204

Tested the Intel slice offline with fresh profiles and the Swift runtime above. With both continuation flags set, the Favorites editor now reuses the nickname placeholder without a dictionary exception. Leave the optional email empty and click Get Started. The main window shows the local file pane and Quick Connect. Some labels overlap or are clipped.

With Zenity installed, choose Go → Go to Folder and select a folder containing `Transfer.txt` under Documents. The chooser closes, but the file does not appear in the local pane. The previous run logged eleven boot disk name errors. The run with root folder lookup logged none. No credentials were entered and no server connection or file transfer was tested.

Default error handling still stops at `SMLoginItemSetEnabled`. The two-pane result requires diagnostic continuation.
