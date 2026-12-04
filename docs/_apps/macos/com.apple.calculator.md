---
name: Calculator
bundle_id: "com.apple.calculator"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 539
    date: 2026-12-03
    perry: "471397c1"
    platform: macos
    cpu: ppc
    app_version: "4.2"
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
    notes: Leopard's PowerPC slice, run from the iBook's Mac OS X partition, opens its window with the full keypad and its menus. The display stays blank, though its text field draws "0", and typed keys don't reach the buttons.
    screenshots:
      - url: https://github.com/user-attachments/assets/e2a1fbc7-c5ff-458b-b4be-36ec58f50cb4
        caption: Calculator's window on the iBook G4, its display blank
  - date: 2026-12-04
    perry: "20b402e4"
    platform: macos
    cpu: ppc
    app_version: "4.2"
    hardware: Apple iBook G4 (PowerBook6,7)
    os: Swift Linux
    resolution: "1024x768"
    graphics: OpenGL
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "SDL_VIDEO_DRIVER=wayland"
      - "SDL_RENDER_DRIVER=opengl"
    level: 4
    source: maintainer
    notes: Usable by clicking its keys, and the display shows the result.
---

Leopard's Calculator, a small Cocoa app whose arithmetic is in the private
`Calculate.framework`. That framework isn't on Linux, so it is copied from a
Mac OS X install into the app's container, at
`System/Library/PrivateFrameworks/Calculate.framework`, where the loader
looks for libraries at absolute paths the host lacks.

Its PowerPC slice runs under `perry` on an iBook G4 running 32-bit PowerPC
Linux. It crashed as it finished launching until the runtime's
`objc_msgSend` and the loader's calls into Darwin code put the address of
the function they call in r12. Darwin's ABI does that, and Calculator's
methods, built `-mdynamic-no-pic`, find their data from it. It also needs
libgcc's 64-bit integer helpers and `strtold` and `modfl` with Mac OS X
10.4's 128-bit long double. The display was blank until a box's content
view followed the box's size: Calculator shrinks the display's box to one
line.
