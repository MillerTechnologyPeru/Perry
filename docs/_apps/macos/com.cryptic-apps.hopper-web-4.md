---
name: Hopper
bundle_id: "com.cryptic-apps.hopper-web-4"
platform: macos
kind: app
developer: Cryptic Apps
reports:
  - pr: 1149
    date: 2026-12-30
    perry: "367e00b5"
    platform: macos
    cpu: x86_64
    app_version: "6.7.0 Demo"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_LIBRARY_PATH=/tmp:/workspace/Perry/.build/debug"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: The Intel demo reaches main and exits on SIGILL before opening a window. Seven imports remain unresolved in the main executable.
---

I tested the Intel slice of [Hopper Disassembler 6.7.0 Demo](https://www.hopperapp.com/downloader/public/Hopper-6.7.0-demo.dmg)
offline with a fresh profile, no document and the x86_64 Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
The bundle reports 6.7.0-demo, build 42.6320128. The disk image matched
Homebrew's SHA-256 checksum.

With the ncurses provider installed, `--report=json` showed 1,184 resolved
and 14 unresolved imports in the main executable before the change. After
adding five AppKit constants and two XPC dictionary functions, 1,191
resolved and seven remained unresolved. These cover XPC connections,
AuthorizationExecuteWithPrivileges and SMJobBless. The Intel
`appkit_editor_imports` fixture checked the string values, binary data
copy and replacement, empty data, missing keys and type mismatches.

A separate launch with `PERRY_TRACE=init` and both crash flags unset
reached main at 0x10000b527 and exited with status 132. With crash
reporting enabled the instruction pointer was Hopper Disassembler+0xb553
before and after the change. I could not establish the cause or test
the editor. The screenshot shows the terminal diagnostics.
