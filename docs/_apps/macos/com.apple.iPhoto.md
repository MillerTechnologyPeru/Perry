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
  - pr: 603
    date: 2026-12-07
    perry: "59b513ac"
    platform: macos
    cpu: i386
    app_version: "8.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "2560x1440"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: Renders six mixed-format imports after reopening, including a JPEG rotated from its EXIF tag. Both duplicate choices work. JPEG 2000, cropping, and edited export remain blocked.
    screenshots:
      - url: https://github.com/user-attachments/assets/c652e8af-67b8-45d3-a484-8384c84a3571
        caption: Six mixed-format photos after reopening, with the upright EXIF JPEG and RGBA PNG preview
      - url: https://github.com/user-attachments/assets/6ec96388-b028-4ff8-a807-d09e4327d25b
        caption: iPhoto duplicate dialog with the incoming JPEG and the existing rotated image
  - pr: 692
    date: 2026-12-14
    perry: "f62c0a1d"
    platform: macos
    cpu: i386
    app_version: "8.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "2560x1440"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: File Export displays the JPEG settings. Full Size and Small JPEGs preserve the tested camera EXIF with Title and keywords selected. Automatic orientation correction still creates a library derivative without camera EXIF.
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
`PRAGMA quick_check`.

A later batch used seven synthetic inputs. iPhoto stored six originals
byte-for-byte and displayed their thumbnails after reopening. The EXIF
orientation 6 JPEG produced a 500×800 upright derivative from the 800×500
original. The ICC-tagged JPEG retained its embedded sRGB profile in the
original. Its thumbnail had no embedded profile, and color-managed display
was unverified. The PNG preserved its alpha channel in the original and
composited it over black in the JPEG preview. The BMP preview reopened.
The GIF's two frames and the TIFF's two pages survived in their originals.
The library displayed the first frame or page of each. Playback and
page navigation were unverified.

iPhoto rejected the JPEG 2000 input as unreadable. Mixed batches with
and without that input stopped at QuickTime's missing
`MakeImageDescriptionForPixMap` after committing the imports. The six
successful imports rendered after reopening, and all four SQLite
databases passed `PRAGMA quick_check`. Full-size photo display remains
unverified.

In the duplicate dialog, Don't Import left one library entry. Import
kept both entries and stored both byte-identical originals in separate
event folders. Manual rotation survived reopening with the original
intact. The crop editor stopped at `IPGLImageLayer` because
`CAOpenGLLayer` was unavailable. File Export reached its save picker and
then stopped at QuickTime's missing `SetIdentityMatrix`. No edited export
was produced. PowerPC remains unverified.

## File Export and JPEG EXIF

With iPhoto 8.0 on Debian 13, the File Export panel displayed the JPEG
format, quality, metadata, size, and filename controls. A synthetic JPEG
exported at Full Size (500 × 800) and Small (200 × 320) with **Title and
keywords** checked. Both JPEGs decoded and preserved nine source EXIF
values, including camera make and model, capture time, exposure, aperture,
ISO, focal length, and orientation. The original in the library matched the
source byte for byte.

iPhoto's automatic orientation correction still produced a library derivative
without camera EXIF. JPEG export from that derivative left those tags absent.

![iPhoto File Export with JPEG and Title and keywords enabled](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/ca32ee17a54dc1fb77c7ebb153621047b799afb4/pr-692/iphoto-jpeg-exif-export.png)
