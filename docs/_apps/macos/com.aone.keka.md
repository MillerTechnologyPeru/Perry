---
name: Keka
bundle_id: "com.aone.keka"
platform: macos
kind: app
developer: aONe
tags: [ObjC, Swift]
reports:
  - pr: 781
    date: 2026-12-16
    perry: "ca0e1b55"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: New Window opens the compression window with its format menu, method slider, split, password and option checkboxes. Its top edge is cut off, the AES-256 checkbox overlaps the repeated password field, and compressing a file was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/5a37ffec-1b3d-43c0-b7c0-662d2faa8348
        caption: The compression window after New Window
---

Keka 1.6.8's universal release ran on its x86_64 slice in an Xvfb session.
Its asset catalogs' images and the SF Symbols it names were rendered on a Mac
with Scripts/extract-assets.sh into the app's copy beforehand.

New Window opened the compression window: the ZIP format menu, the method
slider from Store to Slow, the split menu, the password and repeat fields with
their lock and reveal buttons, and the option checkboxes. The window's top edge
is cut off, the "Password" label is shortened, and the AES-256 checkbox sits
over the repeat field. Compressing a file was not tried.
