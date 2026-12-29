---
name: KeePassXC
bundle_id: "org.keepassxc.keepassxc"
platform: macos
kind: app
developer: KeePassXC Team
tags: [C++]
reports:
  - pr: 943
    date: 2026-12-29
    perry: "56635ffe"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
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
    level: 3
    source: body
    notes: The welcome screen renders and Create Database opens the setup wizard. Keystrokes go to the main window instead of the wizard.
---

Tested the macOS x86_64 release (2.8.0-1) under Xvfb with a fresh profile and DejaVu fonts. The update prompt responds to No. The wizard can drop behind the main window. Clicking the description field did not restore keyboard input. Database creation, unlocking and saving remain unverified. The bundled CLI prints version and help.
