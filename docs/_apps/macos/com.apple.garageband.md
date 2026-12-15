---
name: GarageBand ’09
bundle_id: "com.apple.garageband"
platform: macos
kind: app
developer: Apple
tags: [ObjC, C++]
reports:
  - pr: 706
    date: 2026-12-14
    perry: "c28b8071"
    platform: macos
    cpu: i386
    app_version: "5.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    graphics: OpenGL
    env:
      - "SDL_RENDER_DRIVER=opengl"
    level: 3
    source: body
    notes: Opens the editor and reopens a saved Piano project with the renamed track intact. Audio playback and recording remain unverified.
---

GarageBand ’09 5.0 (build 356) ran offline under Xvfb using the factory
content from the iLife ’09 installer. The tested i386 build used normal
Perry error handling. The local GUI test ran on the GarageBand changes
based on `5f024f51`, before rebasing the same changes onto master.

Open a copy of the factory Piano project. The track list, timeline,
transport, and instrument inspector render. Double-click the Grand Piano
track name, enter **Perry Studio**, and press Return. Save the `.band`
project, quit GarageBand, and start it again with the saved project.
The reopened track list shows **Perry Studio**, which also appears in
the saved project archive.

The loop browser displayed zero items during testing. Audio playback,
recording, and PowerPC remain unverified. The regenerated project preview
contains PNG data under GarageBand’s `.tiff` filename.

![Perry Studio in the reopened GarageBand project](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/e6ca4c18ca5a646387f226d9c21bb3137cb1251b/pr-706/garageband-09-i386-reopened-perry-studio.png)
