---
name: Afterglow
bundle_id: "cloud.morphing.afterglow"
platform: macos
kind: app
reports:
  - pr: 1162
    date: 2026-12-30
    perry: "72192a8e"
    platform: macos
    cpu: x86_64
    app_version: "1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "LP_NUM_THREADS=2"
    level: 1
    source: body
    notes: Both Intel launches aborted at the SwiftUI OpenWindowAction metadata accessor before a window appeared.
---

### Intel startup and window sizing

I ran the x86_64 slice of [Afterglow 1.2](https://morphing.cloud/afterglow/Afterglow-v1.2.dmg)
(build 47) twice with networking disabled and fresh home directories.
[Darling's report](https://appdb.darlinghq.org/software/Afterglow) lists
the same version. Perry reported 432 unresolved imports and 58 missing
weak imports in the main executable. Both launches exited with status
134 before a window appeared.

The installed SwiftUI framework lacked all 18 window symbols checked by
`Scripts/test-afterglow-windows.sh Afterglow.app SwiftUI.framework/SwiftUI`.
The overlay source already included window actions and hidden title
bars. Adding window resizability brought the isolated Intel Mach-O
test object's coverage to 18 of 18. A host test with test interfaces
checked two scene items, fixed sizes, minimum-only limits, automatic
sizing and unbounded or inverted dimensions.

The resize limits are measured when the window opens. Later changes
to content size are not tracked. The full framework requires the
macOS SDK, so launch with the new overlay remains unverified.
