---
name: Grapher
bundle_id: "com.apple.grapher"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 792
    date: 2026-12-16
    perry: "a1f4b661"
    platform: macos
    cpu: i386
    app_version: "2.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 2
    source: body
    notes: Mac OS X 10.5's Grapher starts and shows its font check, which reports a conflict with the Symbol font because NSFont doesn't give glyphs and NSBezierPath can't append a glyph's outline yet. QTKit is not there.
    screenshots:
      - url: https://github.com/user-attachments/assets/3c9d6fe3-dfc9-43c4-bcda-d7b953e80287
        caption: The font check after launch
---

Grapher 2.0 from the Mac OS X 10.5 install DVD ran on its i386 slice in an Xvfb
session. It read its 2D layouts, archived and unarchived its fonts with
NSArchiver, and showed its first window: a "Font Conflict" alert saying that
several characters cannot be displayed because of a conflict with the font
"Symbol". Grapher checks that font's glyphs and their outlines, which Perry
doesn't give yet, so the check fails. Past the alert was not tried.
