---
name: Sketch
bundle_id: "com.bohemiancoding.sketch3"
platform: macos
kind: app
developer: Bohemian Coding
reports:
  - pr: 1049
    date: 2026-12-30
    perry: "d2a67761"
    platform: macos
    cpu: x86_64
    app_version: "3.1.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: File > New opens an Untitled editor. Dragging the divider reveals the canvas. Starting a rectangle aborts with a nil strokedPathHelperContext.
  - pr: 1049
    date: 2026-12-30
    perry: "d2a67761"
    platform: macos
    cpu: x86_64
    app_version: "3.8.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 2
    source: body
    notes: The welcome screen and File menu respond. New ends in a segmentation fault before a document window appears.
---

## Intel welcome window

Tested the archived Mac builds of
[3.1.1](https://download.sketch.com/sketch-3.1.1.zip) and
[3.8.3](https://download.sketch.com/sketch-3.8.3.zip) offline with fresh
profiles. The setup included PerryStdCXX and the Swift runtime libraries
on the library search path for the WPE WebKit helper.

Both builds previously stopped at URLForImageResource: during startup.
After image lookup succeeded, creating a document stopped at the
NSBezierPath defaultMiterLimit getter.

On 3.1.1, choose File > New. The toolbar and inspector appear, but the
canvas starts at zero width. Drag the left edge of the inspector to the
right. The canvas appears and Sketch logs that there is no page.
Press R and start dragging in the white area. Sketch aborts while
inserting a nil value for strokedPathHelperContext into a dictionary.
Some welcome text is clipped or hard to read. Saving remains untested.

On 3.8.3, File > New still crashes before showing an editor. No account,
registration or online services were tested.
