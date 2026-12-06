---
name: CotEditor
bundle_id: "com.aynimac.CotEditor"
platform: macos
kind: app
tags: [ObjC]
reports:
  - pr: 553
    date: 2026-12-06
    perry: "11989e12"
    platform: macos
    cpu: i386
    app_version: "1.3.1"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1280x900"
    graphics: OpenGL ES 2
    level: 4
    source: body
    notes: Opens an untitled document fully on-screen without compatibility overrides. Typed text renders, and Backspace followed by replacement text updates the displayed line.
---

The i386 slice ran under `perry32` in a fresh offline Xvfb session.
The document window measured 600×532 pixels. The test typed
`perry test`, erased `test`, and confirmed that the editor displayed
`perry works`. The PowerPC slice awaits testing on the offline iBook.

[Edited text in CotEditor](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/58b4e3f588ed400e60b46778c137ef4e94e5240a/Screenshots/coteditor-i386/edited-text.png)
