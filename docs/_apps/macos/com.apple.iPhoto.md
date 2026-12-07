---
name: iPhoto
bundle_id: com.apple.iPhoto
platform: macos
kind: app
developer: Apple
tags: [ObjC, C++]
reports:
  - pr: 597
    date: 2026-12-07
    perry: "d6076d20"
    platform: macos
    cpu: i386
    app_version: "8.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "2560x1440"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: Opens the library window with working sidebar labels and icons. The import chooser returns the JPEG, but the QuickTime graphics importer cannot open it.
    screenshots:
      - url: https://github.com/user-attachments/assets/735b6548-1610-4938-81c9-8c346fca2171
        caption: iPhoto ’09 i386 library window with readable sidebar labels and icons
---

The iLife ’09 release opened its 1000×659 library window in an offline
Xvfb session with normal Perry error handling. The sidebar drew its
labels and icons, and clicking Events switched the library view. All four
SQLite library databases passed `PRAGMA quick_check`.

After a JPEG was selected in Import to Library, the import worker
advanced to a QuickTime graphics importer lookup. Perry returned no
handler, and iPhoto presented its Unreadable Files dialog. The library
contained zero photos after the import attempt.
