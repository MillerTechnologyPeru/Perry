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
    perry: "ee7401ab"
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
    notes: Opens its Stations window with the sidebar and saved stations, and Sparkle's update prompt. Parts of the window lay out wider than the window and playback was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/8325db3d-a7b5-4b6e-9b98-41804fdc057e
        caption: The Stations window with the sidebar and saved stations
      - url: https://github.com/user-attachments/assets/6dca6c0b-997a-4235-8298-997022a04a8c
        caption: Sparkle's update prompt
---

Radiola is a menu bar app. Its status item has no panel to show in under
Xvfb, so the test set `ShowMainWindowOnStartup` in the app's preferences
to open the Stations window at launch.

The sidebar's section headings overlap their first rows and its symbols
are missing. Station names draw as bordered text fields. The play toolbar
and bottom buttons are misplaced or clipped, and Sparkle's prompt leaves
a large gap. `NSGridView`, which the preferences window uses, is not
available, and playback needs `AVSampleBufferAudioRenderer`.
