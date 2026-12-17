---
name: TextMate
bundle_id: "com.macromates.TextMate"
platform: macos
kind: app
tags: [ObjC, C++]
reports:
  - pr: 61
    date: 2026-11-06
    perry: "c69df9a5"
    platform: macos
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 4
    source: body
    notes: Runs, lays out as on macOS, follows dark mode, takes typing, and its status bar menus work.
    screenshots:
      - url: https://github.com/user-attachments/assets/583ae095-704f-4392-945b-34402596610f
        caption: Editor with the language menu
  - pr: 62
    date: 2026-11-06
    perry: "473396e0"
    platform: macos
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 4
    source: body
    notes: Bundle commands run from submenus, and tabs and syntax colors draw.
  - pr: 415
    date: 2026-11-25
    perry: "01c90075"
    platform: macos
    cpu: x86_64
    app_version: "2.0.23"
    hardware: HP Notebook
    os: Debian 13
    level: 4
    source: maintainer
    notes: The x86_64 build runs with no missing functions or selectors logged; its editor, gutter and status bar draw and it takes typing.
  - pr: 551
    date: 2026-12-06
    perry: "4caa71fe"
    platform: macos
    cpu: i386
    app_version: "1.5.10"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1280x900"
    graphics: OpenGL ES 2
    level: 2
    source: body
    notes: The registration and terminal setup dialogs render and can be dismissed. The process stays running. The editor needs AppKit tooltip and ATSUI text-layout APIs.
  - pr: 826
    date: 2026-12-17
    perry: "ccd2e54d"
    platform: macos
    cpu: arm64
    app_version: "2.0.23"
    hardware: Unihertz Titan 2
    os: Android 15
    resolution: "1436x1440"
    graphics: OpenGL ES 2
    env:
      - "PERRY_UNIMPLEMENTED=continue"
    level: 4
    source: screenshot
    notes: Runs in an APK, fills the screen at the display's scale, takes touch and typed text, and draws its gutter, editor and status bar. Networking and file watching are not provided yet.
    screenshots:
      - url: https://github.com/user-attachments/assets/0c58f350-6ce2-4152-9e4b-86528a3c080a
        caption: Editor on a Unihertz Titan 2
  - pr: 827
    date: 2026-12-17
    perry: "d91e3301"
    platform: macos
    cpu: arm64
    app_version: "2.0.23"
    hardware: Samsung SM-S156V
    os: Android 16
    resolution: "1080x2340"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
    level: 4
    source: screenshot
    notes: Runs as com.macromates.TextMate.perry.macos with no Android bars over it, shows its own menu bar, and takes the on-screen keyboard, with the editor and status bar resizing above it.
    screenshots:
      - url: https://github.com/user-attachments/assets/e5a5361c-d739-4d20-95bb-7b380397b57d
        caption: Editor above the on-screen keyboard
---

On x86_64 TextMate looks its home folder up with `getpwuid`, and retries
until it finds it, so it needs a user database entry for the user it runs
as (a container may not have one). Its bundles are read from
`~/Library/Application Support/TextMate/Managed`, here a copy of a Mac's.

TextMate 1.5.10 ran with `perry32` in an offline Xvfb session using SDL's
OpenGL ES 2 renderer. The test selected **Later** at registration and
**Don't Create** at terminal setup. The same bundle also contains a PowerPC
slice, which awaits testing on the offline iBook.

[Registration Request dialog](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/e2c24e41c6c66328efa21c17bfcfdf1f8161330e/Screenshots/textmate-i386/registration.png) · [Enhanced Terminal Usage dialog](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/e2c24e41c6c66328efa21c17bfcfdf1f8161330e/Screenshots/textmate-i386/terminal-setup.png)
