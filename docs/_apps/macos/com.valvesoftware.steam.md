---
name: Steam
bundle_id: "com.valvesoftware.steam"
platform: macos
kind: app
developer: Valve
reports:
  - pr: 1168
    date: 2026-12-30
    perry: "d970d7e2"
    platform: macos
    cpu: x86_64
    app_version: "6.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 2
    source: body
    notes: The 6.0 bootstrapper now copies itself into Application Support and relaunches. It displays a readable alert requiring a case-insensitive filesystem. The initial process also logs a named pipe assertion. Two fresh offline profiles reached the alert. Client updates, sign-in and games remain untested.
---

The version comes from the installer bundle in Valve's steam.dmg. The
updater reports a March 2, 2026 build. No installed client version was
verified. Before the AppKit change, the updater aborted when it sent
`setString:` to a directly allocated `NSText`.
