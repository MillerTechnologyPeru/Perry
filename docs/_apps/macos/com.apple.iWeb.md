---
name: iWeb ’09
bundle_id: "com.apple.iWeb"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 575
    date: 2026-12-07
    perry: "afac2b4b"
    platform: macos
    cpu: i386
    app_version: "3.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1440x1000"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: Creates, edits, saves, and reopens a new site. Save loses follow-up text edits on a reopened page, and longer sessions can exhaust the i386 address space.
    screenshots:
      - url: https://github.com/user-attachments/assets/8a25102c-a290-422a-90ee-e6b792424ab9
        caption: Edited Welcome page after reopening
---

The test used iWeb 3.0 (build 300) from iLife ’09 in an offline Xvfb
session with normal Perry error handling. Command-S saved the edited
Welcome heading in the nested page XML inside `Domain.sites2`. After a
clean quit and relaunch, the heading and layout rendered again and the
index and page archive checksums matched the saved copies. The PowerPC
slice awaits a separate test.
