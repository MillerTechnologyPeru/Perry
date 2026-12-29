---
name: CotEditor
bundle_id: "com.coteditor.CotEditor"
platform: macos
kind: app
developer: CotEditor Project
reports:
  - pr: 952
    date: 2026-12-29
    perry: "5203cc0a"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    args: ["sample.txt"]
    level: 3
    source: body
    notes: Opens an Untitled window with menus and status fields. Neither the supplied text nor typed characters appear.
  - pr: 952
    date: 2026-12-29
    perry: "5203cc0a"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Crashes in libswiftCore after an unresolved Foundation NotificationCenter.ObservationToken metadata request.
  - pr: 966
    date: 2026-12-29
    perry: "802cfc76"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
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
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=/workspace/cotmenu/sample.txt"
    args: ["/workspace/cotmenu/sample.txt"]
    level: 4
    source: body
    notes: Opens a plain text file, selects all, accepts multiline edits and saves them. A fresh launch reads back the saved text. The byte count stays stale until reopening.
---

The Intel builds from the official GitHub releases ran under Xvfb with the
macOS Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
On 2.5.7 the document nib now sets the split view divider color without
raising an exception. The window receives key events but the editor stays
blank. Versions 3.9.7 and 4.2.0 also pass the divider setup and then trap
inside CotEditor. Version 7.1.2 fails before opening a window.

## Editing retest in #966

CotEditor 2.5.7 names its editor nib through the view controller's
overridden nibName. The editor now receives keyboard input. Select All
and Save work through the menu shortcuts. Replacing a 19-byte file with
two lines and a trailing newline produced the expected 58 bytes on disk.
A fresh profile displayed both lines and the updated byte count.
The launch used PERRY_APPKIT_OPEN to deliver the document.

With the nib lookup change, the Intel builds of 3.9.7 and 4.2.0 still
trap at startup. Version 4.8.7 fails after unresolved NSView invalidation
metadata. Versions 5.2.3, 6.2.6 and 7.1.2 report an unimplemented
_toHalfWidth conversion in Swift Foundation with this launch path.
