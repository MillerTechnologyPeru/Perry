---
name: Geekbench
bundle_id: "com.primatelabs.parkdale"
platform: macos
kind: app
developer: Primate Labs
tags: [ObjC]
reports:
  - pr: 1045
    date: 2026-12-30
    perry: "dc457410"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Displays the license window and scrolls through formatted text. The heading is clipped and scrolling can lag. The agreement was left unanswered and no benchmarks ran.
---

### 7.1.2

Tested the Intel slice of the [Mac download](https://geekbench-cdn.b-cdn.net/Geekbench-7.1.2-Mac.zip)
offline with a fresh profile. The original launch aborted at
`-[NSTextView readRTFDFromFile:]` while opening the bundled `eula.rtf`.

With Cairo and Core Text enabled, the agreement showed bold headings
and body text. The mouse wheel scrolled the agreement in both directions.
Some updates took several seconds and the heading next to the icon was
clipped. A separate run with the default renderer showed stale pixels
and ended in a trap after a debugger attachment attempt.

Neither Agree nor Disagree was selected. The benchmark controls,
workloads and result submission remain untested.
