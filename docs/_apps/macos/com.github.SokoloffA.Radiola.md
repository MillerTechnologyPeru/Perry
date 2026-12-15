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
    perry: "bc1fec28"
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
    notes: Opens its Stations window with the sidebar and saved stations, its Settings window, and Sparkle's update prompt. Parts of the Stations window lay out wider than the window and playback was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/8325db3d-a7b5-4b6e-9b98-41804fdc057e
        caption: The Stations window with the sidebar and saved stations
      - url: https://github.com/user-attachments/assets/6dca6c0b-997a-4235-8298-997022a04a8c
        caption: Sparkle's update prompt
      - url: https://github.com/user-attachments/assets/2b33ec23-6d2b-4765-8ad8-f6c0044207dd
        caption: Settings, the Controls tab
      - url: https://github.com/user-attachments/assets/cd62ad4b-bc54-4c8c-82eb-91ee593393d6
        caption: Settings, the Appearance tab
      - url: https://github.com/user-attachments/assets/d2d0118a-2147-4439-bbc3-4090eeb100aa
        caption: Settings, the Advanced tab
---

Radiola is a menu bar app. Its status item has no panel to show in under
Xvfb, so the test set `ShowMainWindowOnStartup` in the app's preferences
to open the Stations window at launch.

The sidebar's section headings overlap their first rows and its symbols
are missing. Station names draw as bordered text fields. The play toolbar
and bottom buttons are misplaced or clipped, and Sparkle's prompt leaves
a large gap. The Settings window opens from its menu item; its Controls,
Appearance, Audio and Advanced tabs lay out, and the Updates tab was not
opened. The number in its stepper field is cut off at the right.
Playback needs `AVSampleBufferAudioRenderer`.
