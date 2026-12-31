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
  - pr: 1304
    date: 2026-12-31
    perry: "b6a0a0c7"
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
    notes: Numeric live queries passed with a temporary in-memory source. The default store remains empty.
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

## Live query checks in #1304

Console 0.1 build 1 on Intel macOS loads a reverse page and polls for
`ASLMessageID` greater than the newest ID. Perry now handles signed
decimal comparisons on in-memory ASL lists. The Intel `asl_match`
fixture previously exited 10 on the first numeric comparison. It now
passes all six comparisons, malformed input checks and the existing
paging and ownership tests. The isolated C tests also passed with
AddressSanitizer and UndefinedBehaviorSanitizer.

For the populated screenshots I temporarily supplied in-memory records
to the default store calls in a diagnostic build. The initial page
contained one info message with ID 9. Subsequent searches could see
both that message and an error with ID 10. With the old matcher the
window stayed at one row. With the new matcher the first poll returned
ID 10 and five further polls returned zero rows. Warnings & Errors
showed just the error, with a count of 1 of 2.

The test records and diagnostic hooks are excluded from the change.
I rebuilt without them and launched the same app offline with a fresh
home. The window showed 0 of 0 messages and quit normally. Perry still
has no system ASL database. The rating remains level 3.
