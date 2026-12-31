---
name: Firefox
bundle_id: "org.mozilla.firefox"
platform: macos
kind: app
developer: Mozilla
tags: [C++, ObjC]
reports:
  - pr: 783
    date: 2026-12-16
    perry: "27d77c9d"
    platform: macos
    cpu: i386
    app_version: "3.6.28"
    hardware: HP Notebook
    os: Debian 12
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 3
    source: body
    notes: The browser window opens with its menus, toolbar and tabs, and loads a page typed into the address bar. Little beyond that has been tried.
  - pr: 796
    date: 2026-12-17
    perry: "f81a4fd1"
    platform: macos
    cpu: i386
    app_version: "3.6.28"
    hardware: HP Notebook
    os: Debian 12
    level: 3
    source: body
    notes: Runs with no environment flags. A fresh profile starts, the browser window opens, a typed address loads, and the Preferences and About windows render.
  - pr: 948
    date: 2026-12-29
    perry: "02ac573b"
    platform: macos
    cpu: x86_64
    app_version: "162.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "MOZ_CRASHREPORTER_DISABLE=1"
      - "MOZ_NO_REMOTE=1"
    args:
      - "-no-remote"
      - "-profile"
      - "<temporary profile>"
      - "file:///path/to/index.html"
    level: 1
    source: body
    notes: Initializes the profile with software rendering, then crashes launching a content process before displaying the browser.
  - pr: 960
    date: 2026-12-29
    perry: "1fe51993"
    platform: macos
    cpu: x86_64
    app_version: "162.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "MOZ_CRASHREPORTER_DISABLE=1"
      - "MOZ_NO_REMOTE=1"
    args:
      - "-no-remote"
      - "-profile"
      - "<temporary profile>"
      - "file:///path/to/index.html"
    level: 1
    source: body
    notes: Enumerates font tables and initializes a fresh profile. Launching a content process still crashes in libmozglue before the local page appears.
  - pr: 974
    date: 2026-12-29
    perry: "b814ceed"
    platform: macos
    cpu: x86_64
    app_version: "162.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "MOZ_CRASHREPORTER_DISABLE=1"
      - "MOZ_NO_REMOTE=1"
    args:
      - "-no-remote"
      - "-profile"
      - "<temporary profile>"
      - "file:///path/to/index.html"
    level: 1
    source: body
    notes: Initializes the profile with default error handling. Crashes in libmozglue during content process launch before a browser window appears.
  - pr: 1018
    date: 2026-12-29
    perry: "fc589562"
    platform: macos
    cpu: x86_64
    app_version: "162.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "MOZ_CRASHREPORTER_DISABLE=1"
      - "MOZ_NO_REMOTE=1"
      - "PERRY_CXX_MALLOC_ZONES=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "-no-remote"
      - "-profile"
      - "<temporary profile>"
      - "file:///path/to/index.html"
    level: 2
    source: body
    notes: Briefly displays the browser window and menu bar. Tab process check-in fails and a worker crashes before the local page renders.
  - pr: 1019
    date: 2026-12-29
    perry: "e7bcba82"
    platform: macos
    cpu: x86_64
    app_version: "162.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "MOZ_CRASHREPORTER_DISABLE=1"
      - "MOZ_NO_REMOTE=1"
      - "PERRY_CXX_MALLOC_ZONES=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "-no-remote"
      - "-profile"
      - "<temporary profile>"
      - "file:///path/to/index.html"
    level: 2
    source: body
    notes: Child processes get past the Mach check-in. The menu bar appears, but sandbox initialization errors and a worker crash still prevent the local page from loading.
  - pr: 1035
    date: 2026-12-29
    perry: "1a185803"
    platform: macos
    cpu: x86_64
    app_version: "162.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "MOZ_CRASHREPORTER_DISABLE=1"
      - "MOZ_NO_REMOTE=1"
      - "PERRY_CXX_MALLOC_ZONES=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "-no-remote"
      - "-profile"
      - "<temporary profile>"
      - "file:///path/to/index.html"
    level: 2
    source: body
    notes: File and Help menus respond. About opens a blank second window and Quit exits cleanly. Child sandbox failures persist and the local page stays blank.
  - pr: 1043
    date: 2026-12-29
    perry: "dc1cb8f8"
    platform: macos
    cpu: x86_64
    app_version: "162.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "MOZ_CRASHREPORTER_DISABLE=1"
      - "MOZ_NO_REMOTE=1"
      - "PERRY_CXX_MALLOC_ZONES=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "-no-remote"
      - "-profile"
      - "<temporary profile>"
      - "file:///path/to/index.html"
    level: 2
    source: body
    notes: No bootstrap check-in errors appeared during the offline retest. File opened and Quit exited normally. The local page stayed blank and child processes repeatedly failed sandbox initialization.
  - pr: 1224
    date: 2026-12-31
    perry: "1a24620e"
    platform: macos
    cpu: x86_64
    app_version: "162.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "MOZ_CRASHREPORTER_DISABLE=1"
      - "MOZ_NO_REMOTE=1"
      - "PERRY_CXX_MALLOC_ZONES=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "-no-remote"
      - "-profile"
      - "<temporary profile>"
      - "file:///path/to/index.html"
    level: 2
    source: body
    notes: The File menu opened and Quit exited normally. The local page stayed blank. Sandbox profiles remain unsupported and helper processes still crashed.
---

[PR #783](https://github.com/MillerTechnologyPeru/Perry/pull/783) was tested
with the i386 build. On a new home folder Firefox makes its default profile,
opens the browser window and asks whether to be the default browser. After No,
typing `http://example.com/` in the address bar loads the page.

The default start page reports "Server not found", because its host no longer
resolves.

[PR #796](https://github.com/MillerTechnologyPeru/Perry/pull/796) added the
calls Firefox was missing, so it runs without `PERRY_UNIMPLEMENTED=continue` or
`PERRY_OBJC_UNRECOGNIZED=continue`. A fresh profile starts, `http://example.com/`
loads, and the Preferences and About windows render.

[PR #948](https://github.com/MillerTechnologyPeru/Perry/pull/948) tested the
x86_64 slice of Firefox 162.0 offline under Xvfb. With default graphics
settings Firefox crashed during GPU process launch. Setting
`layers.gpu-process.enabled` and `layers.gpu-process.force-enabled` to false
and `gfx.webrender.software` to true let startup proceed further. The fresh
profile skipped the welcome page, default browser check and data submission.

`--version` printed Mozilla Firefox 162.0. The cookies, permissions and
storage databases passed SQLite integrity checks. The browser then crashed
in libmozglue while starting a content process. No page was displayed.

[PR #960](https://github.com/MillerTechnologyPeru/Perry/pull/960) repeated
the offline Intel test with the same software rendering preferences.
Firefox now resolves `CGFontCopyTableTags`. A separate strict probe read
all 20 tables in DejaVu Sans by their tags. The remaining crash occurs
during `ContentParent::BeginSubprocessLaunch`.

[PR #974](https://github.com/MillerTechnologyPeru/Perry/pull/974) repeats the
offline Intel test with the same software rendering preferences and Perry's
resolver library loaded. With default error handling Firefox gets past the
Carbon modifier and input source queries. The fresh cookies, permissions and
storage databases pass SQLite integrity checks. No missing API or unknown
selector is logged before the crash in `ContentParent::BeginSubprocessLaunch`.

## Intel window startup in #1018

The x86_64 build of Firefox 162.0 ran with the offline profile settings
from #948 and the rebuilt libperry-c++ runtime. Without zone routing,
the parent crashed releasing a string in the content launch path.
With `PERRY_CXX_MALLOC_ZONES=1`, the same startup sequence got past
that point. No continuation flags were set.

The first window briefly displayed File, Edit, View, History, Bookmarks,
Tools and Help above an empty content area. Firefox reported invalid
child process check-in messages. A worker then crashed in libmozglue
while growing a byte buffer for a stream loader. The local HTML page
never appeared. Menu interaction and browsing remain unverified.

## Child process check-in in #1019

Repeated the offline Intel test from #1018 with a fresh profile.
The previous run logged ten invalid child check-in messages. This run
logged none and reported no task identity mismatch. In a separate
two-process test the received task port resolved to the sender PID in
the audit trailer. An ordinary port from the same process was rejected
by `pid_for_task`.

The menu bar appeared above an empty window. Child processes reported
sandbox errors, including a missing `sandbox_init_with_parameters`.
A worker still crashed in libmozglue before the local page appeared.
All four SQLite files in the profile passed integrity checks.

## Intel menu interaction in #1035

Repeated the offline Firefox 162.0 test from #1019 with a new profile.
On this host the Linux process memory copy call returns ENOSYS.
The fallback let Firefox grow its buffer without the previous
libmozglue crash. The next two startup failures were a missing
workspace content type lookup and a missing thread disk policy query.

With all three changes, File and Help opened their menus. Help → About
Firefox opened a second window. Both content areas stayed blank.
File → Quit Firefox closed both windows and the process returned zero.
All 13 SQLite databases in the profile passed integrity checks after exit.

Child processes still reported sandbox initialization failures, including
a missing `sandbox_init_with_parameters`. The local HTML page did not
appear. Neither browsing nor interaction with page content was verified.

## Helper service lifetime in #1043

Retested the Intel build offline with a fresh profile, the preferences
from #948 and the rebuilt C++ runtime from #1018. Without that runtime
two preliminary launches crashed in libmozglue before the window opened.

The #1035 log contained four lines mentioning failed `bootstrap_check_in`
calls. The retest contained none. An Intel fixture also checked 160
successive registrations and removals, including reuse of each name.
Perry still limits the registry to 64 simultaneous services.

The File menu opened over an empty window. The local HTML page never
appeared. Child processes still failed sandbox initialization and Firefox
kept retrying. The run logged 73 child crash reports before shutdown.
Use a bounded test run. File → Quit Firefox returned zero and the 13
SQLite databases in the profile passed integrity checks.

## Sandbox error handling in #1224

The Intel sandbox_profile_error fixture previously aborted in default
mode. With PERRY_UNIMPLEMENTED=continue it received zero, which indicates
success even though Perry cannot enforce the profile. Both runs now
receive -1. The fixture frees two independent diagnostics and checks a
request without an error output pointer.

I ran Firefox 162.0 offline with the #948 preferences, the #1018 C++
runtime and a fresh profile. The browser used default error handling.
The File menu opened, but the content area stayed blank. The log still
showed sandbox errors and 14 helper crash reports, including faults in
libmozglue. The test used a 30-second limit and ended early when I chose
Quit Firefox. The parent exited with status zero. All 13 SQLite databases
passed integrity checks. No web content was tested.
