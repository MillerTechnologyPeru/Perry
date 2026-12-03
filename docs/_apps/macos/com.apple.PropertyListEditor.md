---
name: Property List Editor
bundle_id: "com.apple.PropertyListEditor"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 538
    date: 2026-12-03
    perry: "2c0da97b"
    platform: macos
    cpu: ppc
    app_version: "5.3"
    hardware: Apple iBook G4 (PowerBook6,7)
    os: Swift Linux
    resolution: "1024x768"
    graphics: OpenGL
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "SDL_VIDEO_DRIVER=wayland"
      - "SDL_RENDER_DRIVER=opengl"
    level: 3
    source: body
    notes: Xcode 3's PowerPC slice opens Bean's Info.plist in about 30 seconds and shows its keys, types and values in the outline, with each row's type pop-up, then idles at about 2% CPU. Editing a value and undoing it haven't been tried, and the window's title reads "Property List Editor" rather than the file's name.
    screenshots:
      - url: https://github.com/user-attachments/assets/34635483-2a45-4ac4-8c2c-0b02142e3d19
        caption: Bean's Info.plist open on the iBook G4
---

Xcode 3's property list editor, a Cocoa document app built on Xcode's
private DevTools frameworks. It runs from
`Developer/Applications/Utilities/` in an Xcode 3 folder, where its
`@loader_path` rpath finds those frameworks in
`Developer/Library/PrivateFrameworks`. A document is opened at launch with
`PERRY_APPKIT_OPEN`.

Its PowerPC slice runs under `perry` on an iBook G4 running 32-bit PowerPC
Linux. Reaching its window took the loader passing structures by value to
the map and hash table functions, branches to the runtime page's write
barriers, and r2 restored after Darwin methods. It also took positional
format arguments read a word apart, and the pop-up and combo box cell
methods its own cells call. Opening a document took bitmaps drawn in the
machine's own byte order, fonts kept by name rather than matched by
fontconfig for every string, and a table that no longer redraws itself for
the values it puts in its cells while drawing. Before that last fix, the
app kept the processor busy and ran out of memory. Undo, which it registers
through `-prepareWithInvocationTarget:`, is recorded now that Foundation
forwards messages on ppc.
