---
name: Microsoft Word
bundle_id: "com.microsoft.Word"
platform: macos
kind: app
developer: Microsoft
reports:
  - pr: 1222
    date: 2026-12-31
    perry: "3dbaba32"
    platform: macos
    cpu: x86_64
    app_version: "16.114"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1440x900"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=15.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: Word starts and aborts while resolving Swift type metadata for StoreKit.Transaction before any window appears.
---

I extracted the Word application from Microsoft's 16.114 installer
(build 26101123), keeping the Intel slices of universal binaries.
I launched the executable offline with a fresh home directory under Xvfb.

With the Intel Swift runtime, Word initially stopped at
`pthread_yield_np`. After the scheduler change, a diagnostic run reached
`-[NSWorkspace preferredFilenameExtensionForType:]` during startup.
A separate run without the crash diagnostics segfaulted.

With both changes and crash diagnostics enabled, Word reached the
missing type metadata accessor for `StoreKit.Transaction` and aborted.
I saw no window and could not test opening or editing documents.
