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
  - pr: 1286
    date: 2026-12-31
    perry: "1f4fe513"
    platform: macos
    cpu: x86_64
    app_version: "16.114"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1440x900"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64-with-local-StoreKit>"
      - "PERRY_OS_VERSION=15.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: With a local StoreKit build Word reached SwiftUI layout twice and crashed earlier in libPerryobjc once. No visible window.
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

## StoreKit metadata and the first Word window in #1286

The downloaded Intel runtime (artifact 18104046690) lacked StoreKit.
Word 16.114 (26101123) aborted at `_$s8StoreKit11TransactionVMa`.
The new `storekit_transaction.swift` fixture imports that accessor when
compiled without optimizations. It checks Transaction.ID, the element
types of currentEntitlements and updates, and iterator construction.
It exited 127 in strict mode with the downloaded runtime and 0 with a
local StoreKit build.

For this diagnostic I compiled Perry's existing StoreKit Swift overlay
for x86_64 macOS 15.0 using retargeted Swift interfaces and a reduced
set of Foundation declarations. The binary linked against the Intel
runtime's Swift and Foundation libraries. I placed it in a separate
runtime tree under `platforms/macos/StoreKit.framework/StoreKit`.
This was a local experiment without Xcode. The packaged build still
needs verification.

Each run used a fresh offline profile. With the local overlay, two
launches created a 580×672 window object, then aborted in SwiftUI
while resolving the Body associated type for
`CommonPaywall.LossAversionSheetHost<CommonPaywall.IPCPlanChooserView>`.
A third launch segfaulted earlier in libPerryobjc during a retain from
mbukernel. No window became visible. Opening and editing documents
remain untested. The terminal capture shows launch diagnostics.
