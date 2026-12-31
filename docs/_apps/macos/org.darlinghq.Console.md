---
name: ASL Console
bundle_id: "org.darlinghq.Console"
platform: macos
kind: app
developer: Darling
tags: [ObjC]
reports:
  - pr: 1281
    date: 2026-12-31
    perry: "1fdc49c6"
    platform: macos
    cpu: x86_64
    app_version: "0.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 3
    source: body
    notes: The main window opens and the query and level controls respond. No system ASL database is available, so the table stays empty.
---

## Log queries in #1281

I ran Console 0.1 build 1 from the Utilities folder in
[Darling’s Intel distribution](https://github.com/darlinghq/darling/releases/download/ci--rest-x86_64/rest.x86_64.c97f270ddd7e.tar.zst)
with a fresh home directory and networking isolated. The app previously
stopped at `asl_match` during the initial reverse search.

The ASL Console window now opens with a query sidebar, a seven-column
table and a message count. I selected os_log Messages, switched to
Warnings & Errors, unchecked Live and chose Warning and above from
the level menu. Command-Q exited with status zero.

Perry sends logs to stderr and has no system ASL database. The table
stayed at 0 of 0 messages. I could test the controls, but could not
verify live updates or filtering of populated rows in the app.

The separate Intel `asl_match` fixture passed in strict mode with
three in-memory messages. It checks forward and reverse iteration,
one-record pages, the last examined index, multiple queries, UTF-8
values and result ownership after releasing the input list. The
in-memory matcher supports equality and key presence. Other comparison
operators do not match. The same fixture against the isolated C routines
passed AddressSanitizer and UndefinedBehaviorSanitizer on Linux.
