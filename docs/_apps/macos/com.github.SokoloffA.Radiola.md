---
name: Radiola
bundle_id: "com.github.SokoloffA.Radiola"
platform: macos
kind: app
developer: Alex Sokolov
tags: [Swift]
reports:
  - pr: 720
    date: 2026-12-15
    perry: "009e7fc6"
    platform: macos
    cpu: x86_64
    app_version: "13.3.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: Opens its Stations window with the sidebar, play bar and saved stations, its Settings window, and Sparkle's update prompt. Playback was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/56462f73-6154-4cfd-be07-ec8c7666e044
        caption: The Stations window with the sidebar, play bar and saved stations
      - url: https://github.com/user-attachments/assets/6dca6c0b-997a-4235-8298-997022a04a8c
        caption: Sparkle's update prompt
      - url: https://github.com/user-attachments/assets/2b33ec23-6d2b-4765-8ad8-f6c0044207dd
        caption: Settings, the Controls tab
      - url: https://github.com/user-attachments/assets/cd62ad4b-bc54-4c8c-82eb-91ee593393d6
        caption: Settings, the Appearance tab
      - url: https://github.com/user-attachments/assets/d2d0118a-2147-4439-bbc3-4090eeb100aa
        caption: Settings, the Advanced tab
  - pr: 732
    date: 2026-12-15
    perry: "ef971014"
    platform: macos
    cpu: x86_64
    app_version: "13.3.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: Plays Radio Caroline and shows the stream's song title, tested with PR 720 merged in. The stream was heard on the desktop through PulseAudio.
    screenshots:
      - url: https://github.com/user-attachments/assets/e550c3b8-aee6-45c6-9848-284c2c18ab64
        caption: Playing Radio Caroline, with the stream's song title
---

Radiola is a menu bar app. Its status item has no panel to show in under
Xvfb, so the test set `ShowMainWindowOnStartup` in the app's preferences
to open the Stations window at launch.

The Stations window lays out within the window, with its sidebar, play
bar, station list and toolbox. Its symbols are Perry's own drawings. The
sidebar's labels sit a few points above their icons, and the first group
heading is clipped at the top. Sparkle's prompt leaves a large gap. The
Settings window opens from its menu item; its Controls, Appearance, Audio
and Advanced tabs lay out, and the Updates tab was not opened. The number
in its stepper field is cut off at the right.

With PR 732 (and 720) it plays stations: pressing play on Radio Caroline
started the stream, the window showed the song title, and the samples it
played were real audio at real-time speed. Run on the GNOME desktop
(through XWayland, sharing the host's IPC namespace so Mesa can use the X
server's shared memory) with the PulseAudio socket, the stream was heard.
