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
  - pr: 602
    date: 2026-12-07
    perry: "f4ed62b9"
    platform: macos
    cpu: i386
    app_version: "8.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "2560x1440"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: Imports a baseline JPEG and displays it again after quitting and reopening the library. The original matches the source byte for byte, and all four library databases pass SQLite checks.
    screenshots:
      - url: https://github.com/user-attachments/assets/bbef09f9-cf13-4fc8-a97f-b31ff8b02ff8
        caption: BlueHills in iPhoto after quitting and reopening the library
---

The iLife ’09 release opened its 1000×659 library window in an offline
Xvfb session with normal Perry error handling. The sidebar drew its
labels and icons, and clicking Events switched the library view. All four
SQLite library databases passed `PRAGMA quick_check`.

After a JPEG was selected in Import to Library, the import worker
advanced to a QuickTime graphics importer lookup. Perry returned no
handler, and iPhoto presented its Unreadable Files dialog. The library
contained zero photos after the import attempt.

The JPEG import follow-up used a synthetic 960×640 baseline JPEG,
`BlueHills.jpg`. Import to Library stored the original byte for byte and
generated a 360×240 preview. After a normal quit and relaunch, the same
library displayed the photo again. All four SQLite databases passed
`PRAGMA quick_check`. EXIF and ICC preservation, other formats, and
PowerPC remain unverified.
