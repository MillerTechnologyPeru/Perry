---
name: Rex
bundle_id: "com.superlogical.rex"
platform: macos
kind: app
developer: Superlogical
reports:
  - pr: 949
    date: 2026-12-29
    perry: "d7b2a218"
    platform: macos
    cpu: x86_64
    app_version: "1.0.2"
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
    level: 1
    source: body
    notes: The main app crashes during Swift startup. The bundled server accepts local control requests but cannot create a terminal.
---

The x86_64 slice of Rex 1.0.2 stopped before opening a window, just after
a missing Swift concurrency call for ContinuousClock.Instant. This test
environment had no macOS Swift runtime.

The bundled Rex Server executable reports version 1.0.1. In a fresh,
network-isolated profile, `rex server start` and `rex server status`
succeeded over the local Unix socket. The listener identified the user by
peer credentials. `rex ls` returned an empty session list, `rex api list
--quiet` listed 107 methods and `rex server stop` shut down the server.

Creating a session with `rex new` failed. Direct Darwin system calls to
grant, unlock and name the pseudoterminal failed, leaving the terminal
path empty.
