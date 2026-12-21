---
name: "Batman: Arkham Asylum"
bundle_id: "com.feralinteractive.bmaa"
platform: macos
kind: game
tags: [Unreal]
reports:
  - pr: 137
    date: 2026-11-11
    perry: "e825ad36"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    level: 1
    source: body
    notes: Starts and stops at its Steam check.
  - pr: 140
    date: 2026-11-12
    perry: "c741b46c"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    level: 2
    source: body
    notes: Passes its Steam check, shows its launcher and starts the game from PLAY.
  - pr: 146
    date: 2026-11-13
    perry: "6060def5"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: OpenGL
    level: 3
    source: body
    notes: Goes from its menus into a level, and its intro movie plays.
  - pr: 151
    date: 2026-11-13
    perry: "26cb688e"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: OpenGL
    fps: 38
    level: 4
    source: body
    notes: Plays lit, with sound, at about 38 frames a second.
  - pr: 154
    date: 2026-11-14
    perry: "8e06f8e3"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: OpenGL
    level: 4
    source: body
    notes: The mouse cursor hides in play and a start-up crash is fixed.
  - pr: 892
    date: 2026-12-20
    perry: "6ee1ba08"
    platform: macos
    cpu: i386
    hardware: Lenovo Duet 3 (ARM64, FEX 2612.1)
    os: Debian sid
    resolution: "1200x720@2"
    graphics: OpenGL
    level: 3
    source: screenshot
    notes: Launched from Steam through FEX, the launcher opens at the screen's 2x scale, and PLAY reaches the title screen and the saved game menu, drawn with the host's OpenGL. There is no sound, and gameplay is not tested yet.
    screenshots:
      - url: https://github.com/user-attachments/assets/2197fb81-b714-4cba-affb-d4bde3482c39
        caption: Title screen on the Duet 3
      - url: https://github.com/user-attachments/assets/80b19236-87be-437a-9320-8eb524f3a8ae
        caption: Saved game menu on the Duet 3
  - pr: 897
    date: 2026-12-21
    perry: "1555b8e2"
    platform: macos
    cpu: i386
    hardware: Lenovo Duet 3 (ARM64, FEX 2612.1)
    os: Debian sid
    resolution: "1200x720@2"
    graphics: OpenGL
    level: 3
    source: body
    notes: Launched from Steam through FEX, the game reaches play with its sound and mouse look working. Play is slow.
---

Feral's i386 Mac port.
