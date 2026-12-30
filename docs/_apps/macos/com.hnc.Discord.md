---
name: Discord
bundle_id: "com.hnc.Discord"
platform: macos
kind: app
developer: Discord
reports:
  - pr: 1046
    date: 2026-12-30
    perry: "b8f2f45c"
    platform: macos
    cpu: x86_64
    app_version: "0.0.427"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_OS_VERSION=15.6"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 2
    source: body
    notes: Discord Setup shows Installation paused offline. Retry works by mouse and keyboard. Cancel closes Setup with status 130. The chat client was not installed.
  - pr: 1046
    date: 2026-12-30
    perry: "b8f2f45c"
    platform: macos
    cpu: x86_64
    app_version: "0.0.429"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_OS_VERSION=15.6"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 2
    source: body
    notes: The setup helper opens its offline screen, handles Retry with the mouse and Return, and closes on Cancel. Sign-in and chat remain untested.
---

## Offline installer

Tested the Intel slices of the application and its updater helper in
[0.0.427](https://stable.dl2.discordapp.net/distro/app/stable/osx/universal/0.0.427/Discord.dmg)
and [0.0.429](https://stable.dl2.discordapp.net/distro/app/stable/osx/universal/0.0.429/Discord.dmg).
Both bundles start Discord Setup, which requests a manifest to download
the client. The test deliberately ran without network access.

Run `Scripts/test-discord-setup.sh /path/to/Discord.app` on x86_64 Linux.
It uses a fresh home directory and private Xvfb display. Each Retry
produces another failed manifest request. Tab changes button focus and
Return activates the focused button. The test ends by cancelling setup.

The level covers the installer only. Installation, sign-in, messaging
and voice calls remain untested.
