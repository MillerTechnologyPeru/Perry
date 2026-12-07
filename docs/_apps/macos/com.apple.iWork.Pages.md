---
name: Pages ’09
bundle_id: "com.apple.iWork.Pages"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 574
    date: 2026-12-07
    perry: "8add142b"
    platform: macos
    cpu: i386
    app_version: "4.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1440x1000"
    graphics: OpenGL ES 2
    level: 4
    source: body
    notes: Opens and edits Pages documents with working formatting buttons. The centered edit reopens in the same layout, and Save, Save As, Save a Copy, and Cancel work.
    screenshots:
      - url: https://github.com/user-attachments/assets/3d97bfab-f833-4c0e-8abf-97d4343efc72
        caption: Formatting buttons and centered text with an underlined span
---

The test used Pages 4.0 (build 727) from the iWork ’09 retail DVD in an
offline Xvfb session with normal Perry error handling. Bold, Italic,
Underline, and Center wrote their styles into the saved document.
Save As opened the edited copy as the active document. Save a Copy kept
the original document active. Both operations preserved the original ZIP
byte for byte, and Cancel kept the unsaved edit visible.
