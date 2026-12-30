---
name: Tumult Hype
bundle_id: "com.tumult.Hype4"
platform: macos
kind: app
developer: Tumult Inc.
reports:
  - pr: 997
    date: 2026-12-29
    perry: "0b4c9e0b"
    platform: macos
    cpu: x86_64
    app_version: "4.1.22"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=10.14.3"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Sign Up Later opens the unlock screen. Continuing in Free Viewer mode leaves the unlock screen visible. No document preview or editing verified.
---

Launch the [Hype 4.1.22 bundle](https://tumult.com/hype/download/Hype-786.dmg)
(build 786) as `perry Hype4.app` to initialize the container. Launching the
executable directly skips this step. Hype redirects stderr to
`~/Library/Logs/HypeLog.txt` and can hang during X11 startup if the directory
is absent. Its bundled Swift runtime requires a system version before 10.14.4.

Tested the Intel slice offline with Xvfb and WPE. The welcome screen accepts
checkbox changes. The unlock page renders with a price lookup warning.
Use Free Viewer opens a confirmation dialog. No trial or purchase was started.
