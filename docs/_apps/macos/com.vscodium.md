---
name: VSCodium
bundle_id: "com.vscodium"
platform: macos
kind: app
developer: VSCodium contributors
reports:
  - pr: 946
    date: 2026-12-29
    perry: "dd8f0e65"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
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
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: Opens the workbench and selects the requested text file. Its content stays blank during loading and saving was not verified.
  - pr: 979
    date: 2026-12-29
    perry: "a6b83e1e"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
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
      - "PERRY_APPKIT_TRACE=1"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: Opens the workbench without the two helper scheduling errors. The selected tab still shows a loading indicator and the test file stays unchanged after Command-S.
  - pr: 1014
    date: 2026-12-29
    perry: "3bb4bc8b"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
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
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: Displays the requested text file and accepts edits. Saving can remain pending for over a minute.
  - pr: 1020
    date: 2026-12-29
    perry: "55034306"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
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
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: Verified two saves across fresh profiles with Cairo. Some launches still leave edits unwritten and the extension host can become unresponsive.
  - pr: 1025
    date: 2026-12-29
    perry: "bed17def"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: The extension host activated built-in extensions. Reopened and edited a local file with default function and selector handling. Startup can still stall or abort.
  - pr: 1034
    date: 2026-12-29
    perry: "b469b07d"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.json"
    level: 3
    source: body
    notes: The built-in JSON formatter, diagnostics and symbol picker worked. Two profiles saved the expected files. Another launch stalled before the editor appeared.
  - pr: 1041
    date: 2026-12-29
    perry: "15a5cf45"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: Expanded an HTML list with Emmet, formatted and saved it, then reopened a copy in a fresh profile and edited it. Both saves matched the expected bytes. The earlier startup stalls remain unexplained.
  - pr: 1071
    date: 2026-12-30
    perry: "e7937b09"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: The editor saves UTF-8 text and can show the newer-file warning. Startup, reloads and conflict handling remain unreliable.
  - pr: 1072
    date: 2026-12-30
    perry: "880054ee"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: The UTF-8 save and newer-file warning pass in an isolated profile. Startup and external reloads remain unreliable.
  - pr: 1077
    date: 2026-12-30
    perry: "6ebfebec"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: The editor opened the HTML file. Extension startup and automatic reload remain unreliable. A separate file watch test now waits through unrelated changes.
  - pr: 1078
    date: 2026-12-30
    perry: "7953580e"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: Replacing the profile settings file changed the editor font size live. The separate HTML document reload test still timed out.
  - pr: 1084
    date: 2026-12-30
    perry: "3a20228c"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: The editor saved UTF-8 text but still showed Plan after an external write changed it to Rivers. A separate watcher test now discards events from reused descriptors.
  - pr: 1089
    date: 2026-12-30
    perry: "7f02dcb1"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: VSCodium saved UTF-8 text. A write from another process changed the file to Rivers while the open tab still displayed Plan. Startup and automatic reload remain intermittent.
  - pr: 1094
    date: 2026-12-30
    perry: "65cb7221"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: The browser process watched an isolated Managed Preferences directory. An offline session saved UTF-8 and reloaded in-place and atomic edits. The standard run saved the file but still showed Plan after the 20-second wait for Rivers.
  - pr: 1104
    date: 2026-12-30
    perry: "1c7ba4b5"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: The standard run timed out waiting for HTML extension activation. With early window focus, Command-S preserved UTF-8 but an external write still left the old heading visible.
  - pr: 1111
    date: 2026-12-30
    perry: "7ac2e93f"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Two fresh profiles reopened an atomically replaced text file with Command-Shift-T. Automatic HTML reload remains intermittent.
  - pr: 1114
    date: 2026-12-30
    perry: "db8c0200"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "index.html"
    level: 3
    source: body
    notes: Three live reloads and a subsequent local save preserved the UTF-8 file on two CPUs. Other fresh profiles stalled during HTML extension activation.
  - pr: 1124
    date: 2026-12-30
    perry: "985b96d7"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: A plain text run picked up three external edits and preserved UTF-8 on save. Other profiles missed the first update or stalled during startup.
  - pr: 1136
    date: 2026-12-30
    perry: "6ac58df6"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Compare displayed both versions and preserved the external file after a completed save. A separate overlapping save overwrote an external edit.
  - pr: 1137
    date: 2026-12-30
    perry: "984fa503"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Conflict comparison preserved the external file. Two initial saves stalled and an untouched document missed an external update.
  - pr: 1144
    date: 2026-12-30
    perry: "2715d8e7"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: After three live reloads and a clean save, Command-S silently overwrote a same-size external replacement twice. Initial saves and live reload remain intermittent.
  - pr: 1150
    date: 2026-12-30
    perry: "6ea7fd9a"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: An automatic backup contained the exact UTF-8 draft, but the restored tab stayed blank for 90 seconds. Another profile timed out before backup.
  - pr: 1151
    date: 2026-12-30
    perry: "50a3162e"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Socket and user events now rearm after dispatch. The editor still timed out waiting for a complete draft backup and for a tab to close.
  - pr: 1156
    date: 2026-12-30
    perry: "5ebeb33b"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Main-queue work runs while blocks keep rescheduling. Draft backup and tab closing still timed out.
  - pr: 1161
    date: 2026-12-30
    perry: "c415c7c8"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Polling finds the remaining notifications after a partial batch. The initial save worked but live reload missed an atomic replacement.
  - pr: 1180
    date: 2026-12-30
    perry: "28895960"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Three external updates including an atomic replacement and a final UTF-8 save passed in one profile. Other runs stalled. A short kevent64 batch now leaves pending Mach messages visible to poll.
  - pr: 1195
    date: 2026-12-30
    perry: "791c3d30"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Compare Active File with Saved showed both versions and preserved equal-length external edits. Ordinary Save silently overwrote a same-size replacement. Draft recovery timed out.
  - pr: 1217
    date: 2026-12-31
    perry: "010a1d4d"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Command-C copied a whole unsaved UTF-8 draft to a separate X11 client without changing the original file. Startup and draft backup still stall intermittently.
  - pr: 1218
    date: 2026-12-31
    perry: "f8a9b69e"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Command-V pasted external UTF-8 text and Save retained every byte. Japanese characters and an emoji were missing on screen.
  - pr: 1219
    date: 2026-12-31
    perry: "ccc0c251"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Japanese text rendered in a file and after pasting from X11. Save preserved all UTF-8 bytes. The penguin emoji remained blank.
  - pr: 1220
    date: 2026-12-31
    perry: "ac7b95ee"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: VSCodium displayed Japanese text and a color penguin emoji after pasting from X11. Save preserved all UTF-8 bytes.
  - pr: 1225
    date: 2026-12-31
    perry: "1240844f"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 3
    source: body
    notes: Another X11 client read the selected text, replaced it and supplied two new lines. Paste and Save preserved the UTF-8 bytes. Intermittent stalls remain.
  - pr: 1241
    date: 2026-12-31
    perry: "ff9b3222"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "Project"
    level: 3
    source: body
    notes: The project watcher stayed running. Explorer showed new files, Find in Files found three matches and Quick Open loaded a nested file. The open tab stayed stale after an external replacement.
  - pr: 1242
    date: 2026-12-31
    perry: "c9524721"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "Project"
    level: 3
    source: body
    notes: After startup, the clean project tab reloaded in-place edits and two atomic replacements. The next save preserved both lines. Startup stalls can still leave stale text.
  - pr: 1243
    date: 2026-12-31
    perry: "d872f00f"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: Bash supported job control, Ctrl-C and file writes in the integrated terminal after startup. Initialization can still stall.
  - pr: 1252
    date: 2026-12-31
    perry: "b8cfe600"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
      - "GIT_EXEC_PATH=/tmp/dugite/libexec/git-core"
      - "GIT_TEMPLATE_DIR=/tmp/dugite/share/git-core/templates"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "<disposable Project folder>"
    level: 3
    source: body
    notes: Source Control used macOS Git 2.56.1 to inspect a diff, stage one of three changes and commit it offline. Startup stalls remain.
  - pr: 1265
    date: 2026-12-31
    perry: "e2a7fc25"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "ELECTRON_RUN_AS_NODE=1"
      - "PERRY_APPKIT_TRACE=1"
    args:
      - "<absolute path to Scripts/test-vscodium-watcher.cjs>"
    level: 3
    source: body
    notes: Intel Parcel watcher reports immediate nested writes and files in imported folders. Watcher-only retest.
  - pr: 1266
    date: 2026-12-31
    perry: "0bfca11a"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "<disposable Project folder>"
    level: 3
    source: body
    notes: Explorer discovered a populated folder and a new sibling file. The editor reloaded external changes in Restricted Mode.
  - pr: 1277
    date: 2026-12-31
    perry: "4b9632dc"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "<notes.txt on first launch only>"
    level: 3
    source: body
    notes: A revised UTF-8 draft survived forced termination and saved with both edits intact in a fresh profile. Earlier startup stalls remain unresolved.
  - pr: 1285
    date: 2026-12-31
    perry: "96b15a80"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "<notes.txt on first launch only>"
    level: 3
    source: body
    notes: Compare Active File with Saved showed the restored draft and an equal-size external edit without changing disk bytes. The first run timed out waiting for a backup.
  - pr: 1292
    date: 2026-12-31
    perry: "713080a5"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "<notes.txt>"
    level: 3
    source: body
    notes: The offline editor copied a complete UTF-8 draft to X11. Separate recovery runs timed out before rendering or backing up. Mach transfer tests passed, but startup stalls remain.
  - pr: 1295
    date: 2026-12-31
    perry: "74a89265"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "<notes.txt>"
    level: 3
    source: body
    notes: Save As writes the exact UTF-8 draft to a separate file and preserves an equal-size external replacement. Startup and backup stalls remain.
  - pr: 1299
    date: 2026-12-31
    perry: "e56d3d63"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "<notes.txt>"
    level: 3
    source: body
    notes: Cancelling Save As preserved the draft. Retrying and saving another edit updated only the new file. Ordinary Save on the original can overwrite equal-size changes.
  - pr: 1302
    date: 2026-12-31
    perry: "79dfa3b0"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: Intel node-pty reports Darwin SIGUSR1. Integrated Bash suspended, resumed and interrupted a job with status 130 after clicking the prompt. Startup and save issues remain.
  - pr: 1307
    date: 2026-12-31
    perry: "398aeca8"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: Parcel now reports symlinks imported with a folder. The Explorer showed the link. Startup and equal-size save conflicts remain open.
  - pr: 1312
    date: 2026-12-31
    perry: "6881d75f"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: Parcel reports imported empty folders and their first files. Startup and equal-size save conflicts remain open.
  - pr: 1317
    date: 2026-12-31
    perry: "9078f510"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: FSEvents now identifies live symbolic links during creation, rename and removal. Startup and equal-size save conflicts remain open.
  - pr: 1324
    date: 2026-12-31
    perry: "fce0d28d"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: FSEvents now tracks equivalent Unicode spellings separately on filesystems that distinguish them. Startup and equal-size save conflicts remain open.
  - pr: 1325
    date: 2026-12-31
    perry: "a91afe80"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: Intel VSCodium can stat, list and read through normalized folder names with GLib installed. Startup and equal-size save conflicts remain open.
  - pr: 1326
    date: 2026-12-31
    perry: "2943ebae"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: Intel VSCodium can write files through normalized folder names with GLib installed. Startup and equal-size save conflicts remain open.
  - pr: 1331
    date: 2026-12-31
    perry: "40b81ef7"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 3
    source: body
    notes: Intel VSCodium can rename files through normalized folder names with GLib installed. Startup and equal-size save conflicts remain open.
---

Electron previously stopped during window initialization when it looked up swipeWithEvent: on the parent of the content view. With a frame view in place, the menu bar, Restricted Mode banner, file tab, breadcrumbs and status bar appeared. Typing and pressing Command-S while the tab was loading left the test file unchanged. A separate run without --disable-gpu showed an unresponsive window alert.

This run used a fresh profile under Xvfb in a network-isolated container. Electron’s own sandbox was disabled for this test. Updates, telemetry and automatic extension checks were turned off in the profile. Online services and third-party extensions were not tested.

## Helper process retest in #979

The Intel build opened a temporary text file in a fresh, offline profile
with the same isolation and startup settings as above. The previous
build logged failures for both TASK_CATEGORY_POLICY and
TASK_SUPPRESSION_POLICY. Neither appeared on this run.

The workbench displayed the file tab, breadcrumbs and Restricted Mode
banner. Clicking the editor, pressing Command-Right, typing a space
followed by `saved` and pressing Command-S sent key events to the
renderer. The loading indicator remained and the file still contained
only `Intel Mac editor test` and its original newline.

## Intel editor retest in #1014

With the default renderer, waiting past the loading indicator revealed
the file contents. Command-S wrote a second line to disk. A separate
process with a fresh profile opened the same file and displayed both
lines. The main thread was sampled in Onyx2D while drawing a full
1200 × 826 image.

With `PERRY_BITMAP_RENDERER=cairo` the text was visible within 13 seconds
of launch on this debug build. Typing a second line updated the editor,
but the status bar continued to show “Writing into file…” and the file
on disk still contained only the original line after a minute.

Both runs used the offline Xvfb setup described above. Allow time for
the first load and check the saved file before closing the editor.

## Intel VSCodium with Cairo in #1020

Start with a file containing `Intel editor verification` and a newline.
In a fresh profile with the arguments above plus `--log trace`, typing
`Saved in VSCodium` on line two and pressing Command-S produced the
expected 43 bytes. The renderer logged about eight seconds between
starting the write and finishing the save.

A second process with a fresh profile and no trace argument opened the
same file through a hard link and displayed both lines. Appending
` again` and pressing Command-S produced exactly 49 bytes, verified
with `cmp`. The renderer also reported an unresponsive extension host.

In another fresh profile, the editor displayed the new text but the
file stayed at its original 26 bytes for over five minutes. Check the
file on disk before closing the window.

## Intel worker startup in #1025

A Node worker created with the bundled Electron runtime crashed in
`SafeGetenv` while initializing the compile cache. With the live
environment exposed through `_NSGetEnviron`, three workers created
before and after replacing and deleting a variable each read the
expected value. The GUI extension host logged “Eager extensions activated”.

In an offline profile with `VSCODE_CLI=1`, typing `Check worker startup`
on the second line, replacing `Check` with `Verified` and saving changed
the file on disk. The final build reopened it in a fresh profile with
the settings above. Appending ` again` and saving produced the exact
expected contents, checked with `cmp`.

Other launches stalled during extension initialization. In a separate
JSON test with extensions enabled, the language server process started
but the extension host became unresponsive and Format Document reported
no formatter. Another JSON launch aborted. Keep level 3.

## Intel JSON editing in #1034

Three fresh offline profiles used Xvfb with updates, extension checks,
chat and telemetry turned off. The built-in JSON extension was available
with installed extensions disabled. The test file contained
`{"name":"Intel","enabled":true,"count":3}` and a newline.

In one profile, Shift-Option-F formatted the document. Removing the comma
after `true` and pressing F8 showed “Expected comma” (514). Undo restored
the comma. Changing the count to 4 and pressing Command-S wrote five lines
with four-space indentation and no final newline. Command-Shift-O listed
all three keys. The saved file matched all 60 expected bytes.

Another profile, limited to one host CPU, saved the exact formatted file
with the original count of 3. Drawing lagged behind input. A third launch
stalled before showing the editor. The event queue regression test passes,
but the cause of the startup stall is still unknown.

## Intel HTML editing in #1041

The initial offline launch logged 53 failures from Chromium's
`CountResidentBytesInSharedMemory`. Two fresh profiles with the updated
system provider logged none during the tests. The built-in HTML and
Emmet extensions activated with installed extensions disabled.

1. In a local HTML document with an empty body, type `ul>li*3` and
   accept the Emmet suggestion with Return.
2. Type Plan, Build and Test, using Tab between items. Format with
   Shift-Option-F and save with Command-S. The result matched all 177
   expected bytes, including four-space indentation and no final newline.
3. Open a copy in a fresh profile. Command-Shift-O lists eight symbols,
   including the three list items. Find Build, close Find, type Compile
   over the selection and save. The result matched all 179 expected bytes.

Escape left focus in Find on the first attempt. Clicking its close
button returned focus to the selection. The editor initially showed
plain text while the extension host started. These runs do not establish
that the startup stalls seen in #1034 are fixed.

## External changes and save conflicts in #1071

Run the following in the build environment with an x86_64 Mac bundle.

```sh
xvfb-run -a -s "-screen 0 1600x900x24" python3 Scripts/test-vscodium.py .build/debug/perry /path/to/VSCodium.app
```

The test uses a temporary profile, a private display and a network-isolated
bubblewrap sandbox. Electron's own sandbox is disabled. Installed extensions
are disabled and the built-in HTML extension loads.

1. Append a line to a document containing `Café` and save. The bytes match.
2. Type another line and change the disk copy outside the editor.
3. Press Command-S. VSCodium reports that the file is newer and offers
   Compare and Overwrite. The external version remains byte-for-byte intact.

In a separate run, Escape closed Find, typing replaced the selection,
and Replace All changed six HTML tags. Undo and Save restored the earlier
file. An atomic replacement appeared in the editor. An in-place update in
another profile left the old text visible. Some launches stalled while
loading extensions or saving. The test times out if the warning never appears.

During a separate timing test, the disk bytes changed after the external
write. That run did not record the resulting bytes, so it is unclear
whether any external text survived. The script now waits for the edits
to appear on screen and reports unexpected disk contents.

## Watching replacement files in #1072

In the x86_64 VSCodium 1.143.17232 test from #1071, the first save matched
the expected UTF-8 bytes. After a competing edit, the editor offered Compare
and Overwrite and left the external file intact. This run used a fresh
offline profile with the same bubblewrap isolation and Electron options.

A separate Intel Mach-O test reproduced a stale watch. After reusing a
descriptor for a new file and registering it again, writes to the old file
still produced events. The updated runtime reports writes to the new file
and preserves pending events when the file stays the same. The test also
covers reuse after disabling a watch. It does not establish the cause of
the intermittent reload and save failures in #1071.


## External file reloads in #1077

Run the isolated test from #1071 with `--reload` to check a clean editor
after an in-place write, an atomic replacement and a write to the new inode.
On the previous runtime, two fresh profiles saved the UTF-8 file but kept
showing Plan after the first external write changed the title to Rivers.

With the updated runtime, VSCodium opened the file in restricted mode.
One run timed out waiting for the HTML extension to activate.
Another run saved the correct UTF-8 bytes. After the in-place write the
disk contained Rivers, but the editor still showed Plan after 20 seconds.
The test stopped before the atomic replacement.

A separate Intel Mach-O fixture registered a rename-only watch, wrote to
the file and waited for a timer. Before the fix the wait returned zero
immediately. It now delivers the timer without replaying the registration.
This fixes a premature timeout in kevent. The cause of the editor's
intermittent reload failure remains unconfirmed.


## Watching settings changes in #1078

In an offline x86_64 VSCodium 1.143.17232 session using the isolation
and arguments from #1071, I opened index.html and replaced the temporary
profile's User/settings.json with a sibling file containing the previous
settings plus `"editor.fontSize": 32` and `"workbench.colorTheme": "Default Light Modern"`.
The editor enlarged the text without restarting. This test checks the font
size only. VSCodium also watches settings.json directly, so the visual
result alone does not isolate which notification triggered the update.

A trace showed file-level FSEvents subscriptions on the profile's User
directory and extensions directory. The Intel fsevents_runloop fixture
separately verified changes and renames on the scheduled loop, including
a stop and restart. Support covers C string paths and immediate directory
entries. Recursive watching, history and dispatch queue delivery remain open.

The #1077 document reload test still saved the expected UTF-8 bytes but
timed out on the first external write. Startup also stalled in a separate
trace run.


## File descriptor reuse and document reload in #1084

I ran the offline x86_64 test from #1071 with `--reload` on a fresh
profile. VSCodium opened index.html in restricted mode and saved a new
line without changing the accented text. The first in-place update
changed Plan to Rivers on disk. The editor still showed Plan after the
20-second wait, so the atomic replacement steps did not run.

The separate Intel kqueue_vnode_reuse fixture reproduced a stale write
notification between replacing a descriptor and registering a new watch.
The updated runtime discarded writes from the old inode and from a closed
descriptor. This test does not establish the cause of the editor timeout.

## Shared memory and graphics buffers in #1089

I ran the x86_64 build in an isolated network with a fresh profile using
`Scripts/test-vscodium.py --reload`. The editor opened index.html in Restricted
Mode. Command-S saved the appended line and preserved Café on disk. After
an in-place write changed Plan to Rivers, the tab still showed Plan at the
20-second timeout. The test stopped before the atomic replacement.

In 31 samples of the main process during that run, the highest count of
open `perry-memory-entry` descriptors was 28. The last sample had seven.
A prior diagnostic run reached 832. The runs spent different amounts of
time in startup, so these counts are observations from separate sessions.

The Intel memory-entry fixture checked that releasing the last right
prevents another mapping while existing views still share writes. It
also created and released 20,000 entries. With a limit of 56 descriptors,
the IOSurface fixture cycled through 256 temporary surfaces while keeping
one live port readable. Both fixtures failed before their respective fixes.

A second fresh profile timed out waiting for HTML extension activation
before the save test could begin.


## Managed Preferences and external edits (#1094)

A diagnostic run showed VSCodium requesting dispatch delivery for
`/Library/Managed Preferences/` without the file-events flag. It used
file events for the profile. With the new provider, the browser process
held live inotify watches on an isolated, read-only mount of the managed
directory. I created two empty text files there from the host while the
editor ran. I did not test applying a management policy.

The Intel dispatch fixture checks the callback queue, directory paths,
file paths and stopping delivery. Both dispatch and run-loop fixtures
passed ten consecutive runs. Watches cover immediate children only.

In the isolated run of `Scripts/test-vscodium.py --reload` I allowed
40 seconds per update. Command-S preserved Café and saved the appended
line. The editor showed Rivers after a write, Mountains after an atomic
replacement and Forests after a write to the new file. All three captures
were taken within 11 seconds of the save capture.

The standard run saved the file but still showed Plan after the 20-second wait for Rivers. The editor uses a separate Node.js file
watcher for index.html, so the successful reload does not establish
that dispatch delivery fixed document updates.

## Socket readiness and external edits (#1104)

I tested x86_64 VSCodium offline with separate fresh profiles. The
standard reload test opened index.html but timed out after 120 seconds
waiting for HTML extension activation. In a second run I focused the
first visible editor window and waited for Plan to appear instead of
waiting for the extension. Command-S saved the appended line and
preserved Café. After an external write the disk copy contained Rivers
but the editor still showed Plan after 20 seconds. The atomic replacement
steps did not run.

Separately, the Intel kqueue_capacity fixture reproduced a lost socket
notification when a single descriptor was both readable and writable.
With the fix it passed 20 consecutive runs using one and two output
slots, including descriptor replacement. The cause of the editor
timeouts remains unconfirmed.

## Reopening a replaced file (#1111)

I ran `Scripts/test-vscodium.py --reopen` on the x86_64 app in a fresh
profile with private network and PID namespaces. This check uses
notes.txt and waits for the text to render independently of the HTML
extension. It starts with Plan and Café.

Command-W closed the tab. I atomically replaced the file with one
containing Rivers, Café and Updated. Command-Shift-T reopened notes.txt
with the new text. The bytes on disk still matched the replacement. A second fresh profile passed
the same sequence.

Live reload remains intermittent. In a separate HTML run, Command-S
wrote the expected UTF-8 bytes and the watcher's inotify descriptor
received a change after the external write. Plan was still visible
after 20 seconds. The save capture still showed an unsaved-change
badge when the test began the external edit.

The reload check now waits for the badge to appear and clear on the
default 1× display. I verified detection against saved screenshots.
The revised HTML run timed out during extension activation, so the
full reload sequence remains unverified.

## Saving after live HTML updates (#1114)

I ran x86_64 VSCodium offline with a fresh profile on each launch.
The reload check waited for the unsaved-change badge to clear before
writing externally. After the initial Command-S, the editor displayed
Rivers after an in-place write, Mountains after an atomic replacement
and Forests after an in-place write to the replacement.

I extended the check to append Reviewed in the editor and save again.
It compares the complete file on disk with the last external version
plus the new line and checks again after the badge clears. This catches
an editor that displays fresh content but writes an older version.

A diagnostic run with logging for undelivered Mach messages passed the
extended check. The file retained Forests, Café and Saved, followed by
Reviewed. No drops were logged at the instrumented queue. This does
not establish why extension activation sometimes stalls.

The normal build passed the extended check with the test process and
its children restricted to CPUs 0 and 1. I used the following command
with the same isolated setup as #1111.

```sh
taskset -c 0,1 xvfb-run -a -s "-screen 0 1600x900x24" \
  python3 Scripts/test-vscodium.py --reload .build/debug/perry /path/to/VSCodium.app
```

Three other launches of the extended test on the normal build without
the CPU restriction timed out waiting 120 seconds for HTML activation.
The earlier reload-only test passed without the restriction. One run
with two CPUs is insufficient to establish a workaround.

## Plain text save timing and live updates (#1124)

In a fresh offline profile, VSCodium displayed index.html but the
activation log never showed HTML activation within 120 seconds. I also
tried Developer: Reload Window during that run. I used a plain text
file to check whether the save and reload failures require HTML.

```sh
xvfb-run -a -s "-screen 0 1600x900x24" \
  python3 Scripts/test-vscodium.py --plain-text --reload \
  .build/debug/perry /path/to/VSCodium.app --screenshots /path/to/captures
```

The document starts with Plan and Café on separate lines. The test adds
Saved, checks the bytes on disk and waits for the unsaved-change badge
to clear. Several early runs exceeded the original 20-second write limit.
A diagnostic run with trace logging showed the file changing about 33
seconds after the edit. The renderer reported save success about 25
seconds after that. These timings include startup and vary with load.

The plain text test now allows 60 seconds for the initial write and
reports elapsed times for the write and the badge separately. It still
requires each external update to appear within 20 seconds. In the trace
run and another run restricted to CPU 0, the initial UTF-8 save passed
but the editor still displayed Plan after the disk copy changed to Rivers.

With the final script, a fresh run without CPU affinity or diagnostic
logging reached disk in 3.5 seconds and cleared the badge in 10.8 seconds.
The editor picked up Rivers, Mountains after atomic replacement, and
Forests after an in-place write to the replacement. After I appended
Reviewed and saved, the file contained Forests, Café, Saved and Reviewed
on separate lines. The complete bytes matched again after the badge
cleared. The intermittent failures keep this at level 3.

## Comparing a save conflict (#1136)

I used a fresh offline profile on an isolated 1600 by 900 display.

```sh
xvfb-run -a -s "-screen 0 1600x900x24" \
  python3 Scripts/test-vscodium.py --compare --plain-text \
  .build/debug/perry /path/to/VSCodium.app --screenshots /path/to/captures
```

The initial save reached disk in 5.5 seconds. The unsaved badge cleared
after 14.3 seconds. I added Local to the last line in the editor and
replaced Plan with External version on disk. Command-S showed the
newer-file warning. Compare opened a split editor. Its panes were
initially blank. The left pane then showed External version and the
right showed Plan and SavedLocal. The external UTF-8 file still matched
byte for byte. I did not choose either resolution.

**Data loss in an overlapping save.** In a separate run with
`--plain-text` alone, the first write reached disk while VSCodium
still showed a save in progress. After the competing edits, the disk
file contained Plan, Café, Saved and Local on separate lines. The
external change was lost. Another fresh profile timed out after 60
seconds on its first save. The new mode distinguishes these cases
from comparison after a completed save. It leaves the original test
available to reproduce the overlap.

## File notification bursts and save conflicts (#1137)

I ran the x86_64 build of VSCodium 1.143.17232 offline in separate
profiles using the display and launch options from #1136. With the
updated runtime, the first save in `--compare` reached disk in 9 seconds.
The unsaved badge cleared in 18.1 seconds. Compare showed External
version on the left and Plan with SavedLocal on the right. The external
UTF-8 file stayed intact.

In a separate diagnostic run before this change, the guest saw the same
28-byte length and nanosecond modification time as the host after the
external edit. The warning appeared on that run. This does not explain
the overwrite seen in #1136.

The Intel `kqueue_vnode_burst` test isolated a separate notification
problem. After 160 alternating writes and permission changes followed by
a rename, the previous runtime reported only the first batch of changes.
A one-shot watch then disappeared before the rename could be delivered.
The updated runtime reports write, attribute and rename together for
both one-shot and reusable watches. Ten consecutive runs passed.

Two fresh `--plain-text --reload` runs timed out after 60 seconds waiting
for the initial save. The disk file still contained Plan and Café.
In a separate check I skipped the local save and changed Plan to Rivers
12 seconds after the document appeared. The editor still showed Plan
after the 20-second reload window. Live reload remains unreliable.

## Equal-length edits after live reload (#1144)

**Data loss risk.** In two offline x86_64 runs with separate profiles,
VSCodium silently replaced an external edit after the previous save had
completed. The disposable notes.txt contained Forests, Café, Saved and
Reviewed on four lines. I appended Local in the editor, then atomically
replaced the file with a 28-byte copy headed Valleys. Command-S wrote
Forests and ReviewedLocal back to disk, losing Valleys.

To reproduce, run the following command. The check fails if the external
file changes. It captures the editor before the temporary file is removed.

```sh
xvfb-run -a -s "-screen 0 1600x900x24" python3 Scripts/test-vscodium.py \
  --reload --compare --same-size --screenshots /tmp/codium-equal \
  .build/debug/perry /path/to/VSCodium.app
```

The bundled workbench's write validation compares the prior file tag
with a tag built from the **old** modification time and the current
size. Equal sizes can therefore skip the conflict warning. This is
consistent with the observed overwrite. I did not test native macOS.

Omitting `--same-size` changed the file from 28 to 37 bytes. Command-S
showed the newer-file warning and Compare displayed External version
on the left and Forests with ReviewedLocal on the right. The external
file stayed intact. The live comparison check timed out because OCR
misread ReviewedLocal. The adjusted threshold recognized both panes
in that screenshot and the earlier comparisons from #1136 and #1137.
I did not rerun the entire workflow after adjusting OCR.

A separate plain-text reload run preserved the complete UTF-8 file
after three external updates and a local save. Another profile stalled
on its initial save for 60 seconds. With CPU affinity limited to cores
0 and 1, a further run saved the file but missed the first live update
within 20 seconds. The editor remains unreliable.


## Interrupted editing on Intel macOS

Run `Scripts/test-vscodium.py --recover` with the Perry executable and
the VSCodium bundle on a private X display. The test uses a disposable
profile and checks that the backup names the correct file and contains
the original two lines plus a third line, `Draft`. It verifies that
`notes.txt` still contains only `Plan` and `Café` before interrupting
the isolated editor and relaunching with the same profile and no file
argument.

One run produced no complete backup within 90 seconds. Another wrote
the full draft. On relaunch, the notes.txt tab opened but its contents
stayed blank through the 90-second recovery check. The status bar showed
a pending settings.json write. The backup was still present during the
stall. This test could not establish whether a later launch would recover
the edit.

Separate Command-Q trials also stalled. One wrote a complete backup but
did not exit within a minute. The other had no complete backup after
30 seconds. The same-size overwrite reported in #1144 remains a separate
risk.


## Re-registering dispatched events (#1151)

The Intel macOS fixture `Tests/Fixtures/kqueue_readd.c` reproduced a
missed event after EV_DISPATCH disabled a filter. A socket still had
unread data and a user notification was triggered again. Neither was
delivered after EV_ADD. The fixture exited with 33, indicating that
both checks failed at the first re-registration. With the updated
runtime the fixture exited with zero and six earlier Intel fixtures
also passed. EV_ADD now re-enables these filters unless the caller
also passes EV_DISABLE.

I ran `Scripts/test-vscodium.py` offline with two fresh profiles. In
`--recover`, the draft appeared in the editor but the test found no
complete backup within 90 seconds. It stopped before relaunch.
In `--reopen`, the window title still referenced notes.txt 20 seconds
after Command-W, so the test stopped before replacing the file.
These results do not establish a link between the event issue and
the editor stalls. VSCodium remains at level 3.


## Main queue progress during polling (#1156)

AppKit repeatedly asks the run loop to return after handling a source.
If a block queued a new block every time it ran, the loop could return
before checking the main dispatch queue on every poll. The Intel Mac
fixture `runloop_main_queue` queues one callback alongside a repeating
block and polls eight times. The original runtime missed the callback
in three runs. The updated runtime ran it exactly once in each of three
runs. In separate four-second samples of VSCodium's main thread, I saw
the original build poll a readable dispatch descriptor without reading
it and the updated build read it repeatedly.

With separate offline profiles, `Scripts/test-vscodium.py --recover`
timed out waiting for a complete draft backup after 90 seconds on both
builds. Neither reached relaunch. On the updated build, `--reopen`
timed out waiting for Command-W to close the tab within 20 seconds.

The separate --plain-text --reload run timed out on its first save.
After 60 seconds the file still contained only Plan and Café, without
the appended Saved line. Live reload was not reached. The queue fix
alone does not resolve these editor stalls.


## Polling a partially drained kqueue (#1161)

The Intel Mac fixture `Tests/Fixtures/kqueue_poll_batch.c` requests
one event at a time. After receiving one of two user notifications,
polling the queue should show the remaining event. The test repeats
this with simultaneous read and write readiness on a socket. In ten
baseline runs, both checks failed. In ten runs with the updated
runtime, both passed and the queue stopped reporting readiness once
drained. The existing capacity and four vnode fixtures passed too.

In the offline `--plain-text --reload` test, one baseline profile
picked up Rivers, Mountains and Forests and saved the final UTF-8
file with Reviewed appended. On the updated runtime the first save
reached disk in 2 seconds and the editor marked it clean in 4.4
seconds. Rivers appeared, but the editor still showed Rivers after
the 20-second wait for Mountains. The change to polling has no
confirmed effect on these intermittent stalls.

Both baseline and both updated profiles displayed the dirty draft in
the recovery test. None produced a complete backup within 90 seconds,
so the test did not reach relaunch. One baseline run used trace logging.
I did not retest the equal-size overwrite reported in #1144.


### Mach port polling and VSCodium 1.143.17232

The Intel fixture in `Tests/Fixtures/kqueue_poll_level.c` queues three
messages on one port with room for four events. On all ten baseline
runs, poll missed the second message. With the fix, ten runs delivered
all messages in order and the queue became idle after the last receive.

In an offline plain text test the initial save reached disk in 0.5 seconds
and the editor marked it clean in 4.6 seconds. Rivers, Mountains and
Forests appeared, including the atomic replacement with Mountains.
The final save preserved Forests and Café and appended Reviewed.

A second fresh profile timed out during the initial save after 60 seconds.
The original bytes remained on disk. In another profile, the dirty tab
appeared but the expected draft backup did not appear within 90 seconds.
The test stopped before relaunch. Baseline runs also included both a
successful reload sequence and an initial save timeout. These results do
not establish a connection between the polling defect and the editor
stalls. The same-size overwrite reported in #1144 was not retested.

### Comparing changes before saving (#1195)

**Save can silently overwrite another edit of the same length.** In an
offline test, an atomic replacement changed Forests to Valleys while
the editor had an unsaved Local suffix. Both disk versions were 28 bytes.
Command-S wrote Forests and the local suffix over Valleys without a
warning. A larger replacement triggered a warning and Compare showed
both versions with the external bytes intact.

Before saving, press Command-K, then D (File → Compare Active File with
Saved). Wait for both panes to fill. Check the disk copy on the left
against the unsaved buffer on the right. If both contain changes, keep
a separate copy of the draft before reconciling them. The comparison
does not prevent subsequent overwrites.

Run `Scripts/test-vscodium.py` with `--compare-saved --same-size` to
check an in-place edit (Plan to Lake, 16 bytes). Add `--reload` to
check the atomic replacement after three live updates and a UTF-8 save.
Both tests displayed the expected headings and local suffix and retained
the exact external bytes. The test sends no Save after replacement.

In a separate interruption test, the editor backed up a dirty draft
but the test could not confirm the restored draft within 90 seconds
of relaunch.

### Copying a dirty draft (#1217)

Command-A followed by Command-C previously terminated VSCodium on
`-[NSPasteboard prepareForNewContentsWithOptions:]`. With the updated
AppKit provider, a separate Tk client read the exact three lines
Plan, Café and Draft from the X11 clipboard. The file still contained
only the original two lines.

Run `Scripts/test-vscodium.py` with `--copy-draft` on a private X display
with Python tkinter installed. This checks plain text only. To keep a
copy before reconciling edits, paste into a separate document and save
it while VSCodium is still open. The same-size overwrite risk from
#1195 remains.

### Interrupting a dirty editor

Before the clipboard change, the first fresh profile showed the dirty draft but produced no complete
backup within 90 seconds. In another profile, I waited 15 seconds after
the document appeared before typing. The backup then contained the
expected file URI and all three lines. The initial relaunch test timed
out capturing the window. A separate launch with that profile and no
file argument restored the unsaved tab. Command-S wrote the original
UTF-8 text plus the new Draft line and cleared the dirty indicator.
One successful recovery does not establish that delaying an edit
prevents the intermittent backup stall.

### Pasting from another application (#1218)

VSCodium asks NSImage about the pasteboard even when pasting plain text.
Before this change, Command-V terminated the editor on the missing
`+[NSImage canInitWithPasteboard:]` selector.

Run `Scripts/test-vscodium.py` with `--paste-draft` and Python tkinter on
a private X display. A separate client supplies the two lines
`Pasted café` and `Tokyo 東京 🐧`. Command-A and Command-V replace the
editor contents. The original file stays unchanged until Command-S.
After saving, the dirty badge clears and the file matches the clipboard
text byte for byte.

The test passed with both a DejaVu-only font configuration and Debian's
system fonts. The Japanese characters and emoji appeared as boxes in
the first run and were blank in the second. The standalone Intel fixture
also read a 2 by 1 PNG from a named pasteboard. Pasting an image into
VSCodium was not tested.

### Japanese fallback fonts (#1219)

With the Debian system font configuration, FontConfig selected face 0
of NotoSansCJK-Regular.ttc for 東京. The scaled font used for measuring
those glyphs was Noto Color Emoji. Both glyphs had zero advance and
empty bounds. Loading the selected file and face index directly made
東京 and 日本語 visible in the same test document.

The Intel fixture `font_collection_face.m` checks both Japanese and
Korean faces with Debian's fonts-noto-cjk and fonts-noto-color-emoji
installed. It failed on the advance check before the change and passed
afterward.

One paste trial timed out capturing the window. In a fresh profile
`Scripts/test-vscodium.py --paste-draft` pasted the two lines from #1218,
showed 東京, saved every UTF-8 byte and cleared the dirty badge. The
penguin emoji was still blank. Intermittent editor stalls and the
same-size overwrite risk remain unresolved.

### Color emoji in the editor (#1220)

With Debian's system Fontconfig configuration, fonts-noto-color-emoji
and fonts-noto-cjk installed, the Intel editor displayed `Tokyo 東京 🐧`
in a document and after a paste from a separate X11 client. The penguin
was blank in #1219. Two intermediate builds timed out waiting for the
paste. The final `Scripts/test-vscodium.py --paste-draft` run saved the
exact UTF-8 text and cleared the dirty badge.

The Intel fixture `font_bitmap_bounds.m` checks the bitmap bounds,
color glyph trait and rendered pixels. A mark drawn before the emoji
must survive. It passed with both the default renderer and
`PERRY_BITMAP_RENDERER=cairo`. VSCodium used Cairo. The intermittent
editor stalls and same-size overwrite risk remain unresolved.

### Replacing copied text from another client (#1225)

On a private display, open notes.txt containing Plan and Café on separate
lines. After the editor renders, wait six seconds, select all and copy.
A second X11 client read the original UTF-8 bytes. Another client then
took ownership with `Pasted café` and `Tokyo 東京 🐧` on separate lines.
Select all, paste and save. Both lines appeared and the file changed
only on Save. The bytes matched exactly.

In a separate Intel test, run `Scripts/test-pasteboard-external.py`
with Perry and the compiled `pasteboard_external.m` fixture. The original
build failed at check 7. The updated general pasteboard detects a change
in the clipboard text, increments its count once and drops the previous
owner's private string and data. The named pasteboard retains its contents.
An ownership change with identical text cannot be detected this way.

Paste timed out after 60 seconds on the baseline and an intermediate
build. The successful exchange does not establish that the intermittent
stall is fixed. The same-size overwrite risk also remains.

### Folder watches and project search in #1241

The Intel app opened an offline Project folder in Restricted Mode.
Before this change a Node helper aborted in Parcel's watcher.node at
`FSEventStreamSetExclusionPaths`. The bundled Intel ripgrep 15.0.0
found all three Cedar lines when run directly. The search panel did
not show them during the baseline test.

With exclusions implemented, the watcher stayed alive with inotify
watches on Project and Notes. After expanding Notes, I created pine.txt
in Project and birch.txt in Notes from outside the editor. Explorer
showed both files. The initial search was still pending during startup.
After extension initialization I repeated Command-Shift-F and searched
for Cedar. The results showed one line in north.txt and two in
Notes/south.txt. Command-P, south and Return opened the latter.

I atomically replaced south.txt on disk, changing Cedar trail to Oak
trail. The open editor still showed Cedar trail in two subsequent
captures. The earlier same-size overwrite risk also remains.

The Intel `fsevents_runloop` fixture passed eight consecutive strict
runs. It checks that an eight-path exclusion list survives rejected
empty and nine-path updates. Creating Note and writing inside it did
not suppress writes and renames in Notes. The test covers new and
existing directories across restarts. Changing exclusions on a running
stream recreates its watches, so events during that transition may be
lost.

### Parcel watcher updates in #1242

The Intel build bundles a native Parcel watcher. Run
`Scripts/test-vscodium-watcher.cjs` through the application's executable
with `ELECTRON_RUN_AS_NODE=1` to exercise it directly. The test waits
for an in-place update before renaming a different file over that path.
The second file has a distinct modification time because Parcel can
suppress notifications with matching timestamps.

With only the file-event change, the first update timed out. With only
the run-loop change, the first update arrived but Parcel classified the
replacement as a creation. With both changes, three consecutive runs
reported updates for both operations. The Intel `fsevents_runloop`
fixture also distinguishes a replacement from an ordinary rename.

An unbounded background loop that ran an initial block now allows up
to 100 ms for the first source to arrive. A slower registration can
still miss that window. The file-event provider tracks up to 65,536
names per stream. Untracked destinations receive the ordinary rename
flag. An inotify overflow discards the name cache until restart.

In an offline project I waited for extension initialization in Restricted
Mode and opened Notes/south.txt with Command-P. An external in-place
edit changed Cedar trail to River path in the open tab. Renaming next.txt
over south.txt changed the line to Oak trail. Repeating that operation
with Elm trail also updated the tab despite the identical byte count.
I clicked at the end of the line, typed “ east” and pressed Command-S.
The file matched Elm trail east and Cedar grove on separate lines with
the final newline intact.

Other launches stalled during initialization. When opening the project
and file together in a separate profile, the tab stayed stale after an
external edit. This test used a clean tab and does not address conflicts
with unsaved edits or establish that all startup stalls are resolved.

### Integrated terminal in #1243

The Intel app reported that /bin/bash did not exist. The iOS path
filter also applied to macOS. With the updated provider macOS apps
can look up Bash, sh and zsh in /bin and /usr/bin when installed.

Separately, launching the bundled node-pty module and spawn-helper
directly produced “no job control in this shell”. Perry discarded
the Darwin POSIX_SPAWN_SETSID flag, so the new process could not
acquire the terminal as its controlling terminal.

The Intel spawn_session fixture failed at check 3 before the change.
The new session, process group, flag reset and unchanged parent session
checks now pass, as does spawn_directory. With ELECTRON_RUN_AS_NODE=1,
run Scripts/test-vscodium-terminal.cjs through the app executable.
Five consecutive tests verified Bash job control, resizing from
24 rows by 74 columns to 31 by 92 and interrupting a foreground
command with Ctrl-C. This used the local host shell.

In an empty window with the default shortcut mapping, Ctrl-C selected
Copy and sleep ran to completion. Set `PERRY_APPKIT_CONTROL_AS_COMMAND=off`
to leave Control available to the app. The Edit menu then showed Super+C
for Copy. After extension host initialization, Ctrl-backtick opened Bash.
The terminal reported 17 rows and 154 columns with job control enabled.
Ctrl-C interrupted sleep 60 with status 130. A file written from Bash
read back as live both in the terminal and on disk.

Tested on Xvfb with CPU affinity 0,1, isolated networking, temporary
home and profile, updates and telemetry disabled, and no startup editor.
Some launches stalled during initialization. This test did not exercise
a trusted project or a desktop global menu.

### Source Control with macOS Git in #1252

VSCodium 1.143.17232 used its built-in Git extension and the Intel macOS
build of Git 2.56.1 from [dugite-native v2.56.1-1](https://github.com/desktop/dugite-native/releases/tag/v2.56.1-1).
The profile pointed `git.path` at that package. The Git log identified
the selected executable. The test trusted only a new disposable Project
folder containing three text files and no remote.

In Source Control, north.txt showed a change from “Willow” to “Willow
grove”. I staged north.txt and clicked Commit with the message
“Clarify north route”. Host Git verified the commit. Neither west.txt
nor Notes/south.txt was staged. The repository passed `git fsck --full`.

To repeat the GUI test, initialize a disposable repository with
north.txt containing two lines, “Cedar path” and “Willow”. Commit
that file. Add “ grove” to the second line, then create west.txt and
Notes/south.txt without staging them. Configure the repository's
user.name and user.email for the test commit.

Mount the extracted macOS x64 Git package at /tmp/dugite and point
the profile's git.path at /tmp/dugite/bin/git. Open the folder on a
private 1280×800 display with CPU affinity 0,1. In Manage Workspace
Trust, trust only that folder. Close the dialog, open Source Control,
inspect north.txt, then stage it with the plus button on its row.
Enter the message and click Commit. Verify the new revision and the
two remaining untracked paths with host Git.

The manual check completed. A second run passed after closing the
trust dialog manually. Other launches stalled during extension startup
or while displaying the diff. The GUI sequence was not reliable enough
to use as an unattended check.

For a separate check of the bundled Node runtime, pass the same package
to the app executable in Node mode. Use a temporary home and set
GIT_AUTHOR_NAME and GIT_AUTHOR_EMAIL to the desired test identity.

```sh
ELECTRON_RUN_AS_NODE=1 .build/debug/perry \
  /path/to/VSCodium.app/Contents/MacOS/VSCodium \
  "$PWD/Scripts/test-vscodium-git.cjs" /path/to/dugite
```

Three runs passed concurrent HEAD, index and status reads, selective
staging, a commit with the message supplied on stdin, and a full
repository check. This isolates those operations from the editor UI.

The test used an isolated network and disabled updates, telemetry and
installed extensions. It does not cover remotes or authentication.
The intermittent startup stalls and the same-size overwrite risk in
#1195 keep the rating at level 3.

### New project folders in #1265

The Intel VSCodium 1.143.17232 Parcel watcher missed a file written immediately after creating its parent directories in three consecutive runs. Perry now reports regular files found while installing watches on new subtrees. Initial registration stays silent. Large batches fall back to a subtree rescan request.

Run `Scripts/test-vscodium-watcher.cjs` with the bundled executable in Node mode. All five checks passed in three consecutive runs, covering an in-place edit, atomic replacement, immediate nested file creation, a subsequent edit and import of a populated directory. The strict FSEvents run-loop fixture also passed three times. This checks the watcher independently of the editor UI. Level 3 remains unchanged.

### Explorer folder import in #1266

VSCodium 1.143.17232 on Intel macOS picked up a populated directory moved into an open project in Restricted Mode. Explorer showed Atlas without a manual refresh. Expanding it and opening forest.txt displayed “Redwood forest”. An external write changed the open editor to “Sequoia woodland trail” and a new lake.txt appeared alongside it.

Run on a private 1280×800 display with the dependencies listed in the test script.

```sh
xvfb-run -a -s "-screen 0 1280x800x24" python3 Scripts/test-vscodium.py \
  .build/debug/perry /path/to/VSCodium.app --explorer --screenshots /tmp/explorer
```

This exercises the editor UI after #1265. It does not isolate the source of each refresh. Startup reliability and equal-length save conflicts remain open, so the rating stays at level 3.

The manual check and a standalone automated run passed. Two overlapping development runs timed out in ImageMagick under memory pressure.

### Recovering a revised draft in #1277

Run `Scripts/test-vscodium.py` with `--recover --revise` on a private
1280×800 X display. The test starts typing when it detects Plan in
notes.txt. It checks the backup URI and full UTF-8 body after appending
Draft and again after appending Reviewed. Escape dismisses suggestions
before the second Return so the revision starts on a new line.

An initial run of the old recovery check reported a restored tab before
the new window took focus, then timed out waiting for the file to save.
The test now waits for the interrupted editor to disappear from X11
before relaunching VSCodium with the same profile and no file argument.

In two fresh profiles pinned to CPUs 0 and 1, the restored dirty tab
contained both edits. The source still contained only Plan and Café.
Command-S wrote all four lines byte for byte and cleared the dirty
indicator in each run. These runs used Restricted Mode with extensions
disabled. They do not resolve the earlier intermittent startup and
backup stalls or the equal-size overwrite risk in #1195. Level stays at 3.

### Comparing a recovered draft with an external edit in #1285

On a private 1280×800 display run `Scripts/test-vscodium.py` with
`--recover --revise --changed-on-disk`. This uses a temporary profile,
an isolated network namespace, Restricted Mode and disabled extensions.

The test checks the backup URI and exact UTF-8 contents after each of
two edits. After interrupting the disposable editor and waiting for its
window to disappear, it atomically replaces Plan with Lake in notes.txt.
Both disk versions are ten bytes including the second line, Café.
The editor reopens the profile without a file argument.

To inspect the two copies, press Command-K then D in the restored tab
(File → Compare Active File with Saved). Avoid Save until you have a
separate copy of any edits you need. A replacement of the same size can
be overwritten without a warning as observed in #1195.

The first profile showed the unsaved badge but produced no complete
draft backup within 90 seconds. A fresh profile with the updated
PerrySystem library completed the test. Both runs used CPUs 0 and 1.
The retry alone does not establish what caused the first stall.

The comparison showed Lake on the left and Plan, Draft and Reviewed
on the right. The replacement stayed byte-for-byte intact after
relaunch and comparison. This check never sends Save. Startup and
backup stalls and the ordinary Save risk keep the rating at level 3.

### VSCodium helper startup and backup recovery in #1292

On Intel VSCodium 1.143.17232, run `Scripts/test-vscodium.py` with
`--recover --revise --changed-on-disk` on a private 1280×800 display.
The test uses an isolated network namespace and a disposable profile.
Before the patch one launch rendered the dirty tab but never produced
a complete backup in 90 seconds. An instrumented retry logged 30 Mach
receive-right transfers across startup and relaunch, each involving
one port. That retry saved both backup revisions but timed out waiting
for the restored tab.

Perry previously redirected a port before the transfer succeeded.
It also shared a 64-message buffer across every port in one transfer.
The new Intel fixture sends two receive rights with 40 messages each,
then attempts another handoff after the recipient exits. Before the
change the receiver timed out on the second queue (exit 6) and the
sender lost its queued message on failure (exit 18). Three patched
runs delivered all 80 messages in order and retained the unsent queue.
Bootstrap lifetime and Mach memory entry checks also passed.

The first patched run shared CPUs 0 and 1 with another editor and
timed out waiting for the initial document.
A fresh profile on CPUs 2 and 3 reached the editor and displayed Draft
with an unsaved badge. No complete UTF-8 backup appeared within 90 seconds,
so the test stopped before interrupting the editor or replacing notes.txt.

The transfer tests cover two specific IPC failures. The trace did not
show a multi-port transfer or failed send in VSCodium. The cause of the
startup stalls remains open. The equal-size overwrite risk from #1195
also remains.

A separate patched launch with `--copy-draft` on CPUs 0 and 1 passed.
Command-A and Command-C copied all three lines (Plan, Café and Draft)
to a separate X11 clipboard reader without changing the original file.
Copy to a separate document and verify the contents before closing an
editor that has stalled. The unsaved badge alone does not confirm a backup.

### Save As after an external replacement in #1295

On Intel VSCodium 1.143.17232, Command-Shift-S previously aborted with
an unrecognized `-[NSArray allObjects]` while Electron assembled the file
filters for NSSavePanel. Perry now returns a snapshot that preserves
array order and duplicate values.

In an offline, disposable profile on a private 1280×800 X11 display,
open notes.txt containing Plan and Café on separate lines. Append Draft
without saving. Replace the disk file atomically with Lake and Café,
the same byte count as the original. Choose Save As and enter rescue.txt
in the Zenity dialog. The saved copy contains Plan, Café and Draft,
and notes.txt retains Lake and Café. Both files were checked byte for byte.

Run `Scripts/test-vscodium.py` with `--save-as` and a working Zenity
installation. The test used Zenity 4.1.90 with GTK's Cairo renderer,
memory settings backend and the local GTK schema and data directories.
The default chooser environment failed with exit code -5 before configuring GTK.

Level 3. Ordinary Save after an equal-size replacement remains risky.
Startup can stall and a separate interrupted-draft test timed out waiting
for a complete backup. Save As requires a responsive editor.
One run timed out waiting for the chooser with completion suggestions
still visible. The test now dismisses suggestions before Save As.

### Cancelling and retrying Save As in #1299

Use `Scripts/test-vscodium.py` with `--save-as --cancel-first` on a
private 1280×800 X11 display with the Zenity configuration from #1295.
The test uses an offline disposable profile and a temporary notes.txt.

After adding Draft to Plan and Café, replace notes.txt on disk with
Lake and Café. Cancel the Save As dialog, then retry with rescue.txt.
The editor retained its unsaved badge after cancellation. No copy was
created until the retry, which wrote all three lines. Appending Reviewed
and pressing Command-S updated only rescue.txt. Both files matched their
expected UTF-8 bytes and the unsaved badge cleared.

This checks the destination of subsequent saves. Ordinary Save directly
on the original dirty tab can still overwrite an equal-size replacement.
Level 3 remains appropriate. Earlier runs timed out during typing,
screenshot capture and a search for the chooser. The editor and
automation are still sensitive to startup stalls and system load.

### Terminal child status in #1302

In VSCodium 1.143.17232, the bundled Intel node-pty module reported
signal 10 for a child shell that terminated itself with SIGUSR1. That
is the Linux x86_64 number. macOS assigns 10 to SIGBUS and 30 to SIGUSR1.

Perry now translates waitpid and wait4 on Intel through the status
conversion used by wait3. The selected child PID is preserved. The
shared wait path also translates wait, including signal termination.

Run `Scripts/test-vscodium-terminal.cjs` through the app executable with
`ELECTRON_RUN_AS_NODE=1`. The previous build failed the SIGUSR1 check.
Three consecutive runs now reported 30 and passed the Bash job control,
resize, suspend, resume and interrupt checks. The host provided the shells.

The Intel wait_child_status fixture failed on the prior build. It
now passes stopped and continued status checks, a nonblocking poll,
waiting for a specific child, exit 42 and signal termination. The
shell_job_wait, forkpty, spawn_session and spawn_directory fixtures passed.

In a separate offline GUI run, open the integrated terminal in an empty
window with Ctrl-backtick. Click the Bash prompt. The first keystrokes
before clicking did not reach the shell. The terminal reported 17 rows
by 154 columns. Ctrl-Z stopped sleep 60, bg resumed it, fg returned it
to the foreground and Ctrl-C interrupted it. The prompt and the file
written by tee both showed status 130. The GUI log warned about a late
PTY host heartbeat. Level 3 remains unchanged. Startup can stall and
saving over an external edit of equal size is still risky.

### Imported symbolic links in #1307

VSCodium 1.143.17232 on Intel missed a symbolic link in a folder moved
into a watched project. Perry now reports links discovered when adding
a new subtree, without following the links. This covers directory
entries identified as symlinks by the host filesystem.

Run `Scripts/test-vscodium-watcher.cjs` with the bundled executable in
Node mode. Before the change the original five checks passed and the
link timed out. Afterward all six passed on three consecutive runs.
The link resolved to the expected text in the project.

In strict mode the new Intel `fsevents_import_link` fixture exited 6
before the change. It now receives one creation event flagged as a
symlink. A write inside the external directory it points to produced
no additional event during the observation period. Both this fixture
and `fsevents_runloop` passed three consecutive runs.

For the GUI check run `Scripts/test-vscodium.py` with `--explorer` on
a private 1280×800 X11 display. With a fresh offline profile, Atlas
appeared in Explorer after import. The editor reloaded forest.txt with
“Sequoia woodland trail” and Explorer showed the new lake.txt. Opening
trail.txt displayed “Cedar path” from ../north.txt. This verifies the
GUI workflow. The separate Parcel test isolates the watcher change.

Level 3 remains unchanged. Startup can still stall and saving directly
over an external edit of the same size can still overwrite that edit.

### Imported empty folders in #1312

Intel VSCodium 1.143.17232 uses Parcel to watch project trees.
Moving a folder containing docs/empty into a watched project
timed out waiting for the empty directory's creation event.
Perry registered watches for descendants but announced only files
and symbolic links discovered during that scan.

Perry now reports each newly watched subdirectory before its
contents. The incoming event already covers the top folder.
Startup scans remain silent. The notifications share the existing
batch limit and fallback to a subtree rescan.

Run Scripts/test-vscodium-watcher.cjs using the app executable with
ELECTRON_RUN_AS_NODE=1. All eight checks passed three consecutive
times, including creation of the first file inside docs/empty.
The expanded Intel fsevents_import_link fixture previously exited 6.
It now verifies one creation per directory and link, with distinct
type flags and no events through the external link. It and the
fsevents_runloop fixture passed three times each in strict mode.

Scripts/test-vscodium.py --explorer passed in a fresh, offline profile
on a 1280×800 private X11 display. Explorer showed Valley inside Atlas.
After opening the empty folder I created river.txt externally, selected
the new row and verified “Waterfall” in the editor. The external reload
and symbolic link checks also passed. Explorer can enumerate a folder
when opened, so the separate Parcel check isolates the notification fix.

Level 3 remains unchanged. Startup and file opening can stall.
Direct Save over an equal-size external edit can still lose that edit.

### Live symbolic links in #1317

Intel VSCodium 1.143.17232 uses FSEvents through Parcel. Links found
during a directory scan had the correct type, but a link created in
an already watched directory had the regular file flag. Perry now uses
lstat on arrival and remembers the item type for the old name when a
link moves or disappears. It does not watch the link target.

The Intel fsevents_import_link fixture exited 6 before the change.
It passed three times in strict mode after the change, checking the
link flag on creation, both sides of a rename and removal. Writes in
the external directory produced no events through either link.
The fsevents_runloop regression test also passed three times.

Run Scripts/test-vscodium-watcher.cjs with the Intel app executable
and ELECTRON_RUN_AS_NODE=1. All ten Parcel checks passed three times,
including creation and deletion of direct.txt with the target intact.
The native fixture checks type flags that Parcel does not expose.

The cache still holds at most 65,536 names per stream. A link that
disappears before inspection or falls outside the cache can still
be reported as a regular file on removal.

Scripts/test-vscodium.py --explorer passed with a fresh offline profile
on a private 1280×800 X11 display. After the external reload, imported
link and empty folder checks, I added path.txt pointing to lake.txt in
the open Atlas folder. Explorer displayed the link and selecting it
opened path.txt with the target text “Birch”. Level 3 remains unchanged
because startup stalls and equal-size save conflicts remain unresolved.

### Unicode sibling names in #1324

On a Linux filesystem that accepts both spellings of `café`, create
one directory with U+00E9 and another with U+0065 U+0301. Swift
string equality treated the second name as a duplicate. That suppressed
the creation event and deleting the first directory could also remove
the other watch. Compare valid UTF-8 path bytes when matching watches,
checking exclusions and tracking file types.

With Intel VSCodium 1.143.17232 and ELECTRON_RUN_AS_NODE=1, run
Scripts/test-vscodium-watcher.cjs against the bundled Parcel watcher.
The previous provider timed out on the second directory. All 17 checks
passed three times after the change, including creating a file under
the remaining directory and adding two similarly named symlinks.
The extra sibling checks run only when the filesystem distinguishes the
names. The Intel fsevents_runloop and fsevents_import_link fixtures
also passed in strict mode.

In two fresh offline editor profiles on X11, Explorer showed a café
row after the first directory was removed. The GUI runs did not
confirm that both rows appeared together or that river.txt opened
in the surviving folder. On retry, expanding the row produced “Unable
to resolve nonexistent file”. Startup and tree updates were slow. Level 3
is unchanged, with startup stalls and equal-size save conflicts open.

### Normalized folder lookup in #1325

VSCodium 1.143.17232 normalizes names from macOS directory listings
to NFC. After removing the composed spelling of `café` in #1324,
Parcel still reported changes in the surviving decomposed folder.
Looking it up by the name used by Explorer failed with ENOENT.

On the Intel build, using ELECTRON_RUN_AS_NODE=1 and
Scripts/test-vscodium-watcher.cjs, stat failed before this change.
Once stat worked, scandir still failed because it opened the unmodified
path. Directory scans now share opendir's lookup. On a missing non-ASCII
component the file lookup tries NFD and NFC via the host GLib library. Exact
names win when both exist. Without GLib the existing lookup remains.

All 19 checks passed on three runs. They covered separate inode numbers
for the two directories, listing the survivor, reading a child through
the alternate spelling, reverse lookup and keeping a fullwidth dot
distinct. The system, fsevents_runloop and fsevents_import_link Intel
fixtures also passed in strict mode. The fallback covers existing path
lookups. Creating, renaming and deleting through alternate spellings
remain outside this test.

With a fresh offline profile on X11, create both spellings in the
open project, remove the composed directory and expand the remaining
café row. Create river.txt externally under the decomposed name and
click it in Explorer. The editor displayed “Waterfall” and the test
exited 0. Explorer showed one row while both names existed. Level 3
remains unchanged because startup stalls and equal-size save conflicts
are still open.

### Saving through a normalized folder name in #1326

With the Intel VSCodium 1.143.17232 runtime, a read through the
normalized café folder worked after #1325. Writing to that same
notes.txt with fs.writeFileSync still failed with ENOENT. The editor
uses a file descriptor opened with O_CREAT, which skipped lookup.

When open with O_CREAT returns ENOENT, Perry now retries with the
canonical Unicode spelling of existing parent directories using host
GLib. The final component and open flags are passed through unchanged.
This covers existing and new files under an alternate parent spelling.
It does not translate a differently spelled final filename, rename or
unlink, or create missing directories.

Run Scripts/test-vscodium-watcher.cjs with ELECTRON_RUN_AS_NODE=1.
All 22 checks passed on three completed runs. An existing file was
updated in the original directory. Exclusive creation returned EEXIST
for that file and succeeded for a new name. O_NOFOLLOW rejected a
symbolic link with ELOOP. Wrong-case and missing parents returned
ENOENT. The strict Intel system, fsevents_runloop and
fsevents_import_link fixtures passed.

Two additional runtime attempts timed out at startup while two editor
profiles were running. The parallel editor attempts also timed out.

In a separate offline X11 session with a new profile, repeat the #1325
Explorer steps through opening river.txt. Click in the editor to focus
it, select all, type `River crossing` and press Command-S. The first
keyboard attempt left focus in Explorer. After clicking the editor and
repeating the edit, the original file contained exactly the 14 bytes
`River crossing`. The host directory listing showed just one river.txt
and no second café folder. The test exited 0. Level 3 remains unchanged
because startup stalls and equal-size save conflicts remain open.

### Renaming files through normalized parent directories in #1331

Intel VSCodium 1.143.17232 could read and write a file inside a decomposed
café directory using its composed name. Renaming fresh.txt through the same
path failed with ENOENT.

The x86_64 rename wrapper tries both paths exactly first. On ENOENT it uses
the existing GLib lookup for parent directories on either side and retries
the host rename with the original final names. This preserves the host's
atomic replacement and symlink behavior. The fallback does not fold case,
create missing folders or translate final names.

Ran Scripts/test-vscodium-watcher.cjs with ELECTRON_RUN_AS_NODE=1 and
networking off. All 25 checks passed three times, including renaming in
place, moving out, replacing a file, moving a symbolic link and rejecting
wrong-case filenames and missing parents. The strict Intel system,
fsevents_runloop and fsevents_import_link fixtures passed.
A separate Intel runtime test verified exact directory precedence when
both spellings exist, nested normalized parents and two distinct Unicode
spellings of the final filename.

In an offline X11 session, repeat the Explorer setup from #1326 with
river.txt open in the surviving decomposed directory. Select the file
in Explorer, press Return, type brook and press Return. The first run
sent the sequence twice and left the filename unchanged. With a fresh
profile and one sequence, Explorer and the editor breadcrumb both
showed brook.txt. The original directory contained only brook.txt,
with exactly the bytes `Waterfall\n`. No duplicate folder appeared.

Level 3 remains unchanged. Intermittent startup stalls and equal-size
save conflicts remain open.
