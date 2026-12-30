---
name: GraphicConverter
bundle_id: "com.lemkesoft.graphicconverter12"
platform: macos
kind: app
developer: Lemke Software
reports:
  - pr: 1050
    date: 2026-12-30
    perry: "25b545b8"
    platform: macos
    cpu: x86_64
    app_version: "12.5.4"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<absolute path to wide.png>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    args: ["wide.png"]
    level: 2
    source: body
    notes: Try It opens First Steps. New Image lists installed ICC profiles and accepts a selection. Create aborts in a pattern image assertion before editing can be verified.
---

## Intel trial

Tested the x86_64 slice of the [vendor download](https://www.lemkesoft.info/files/graphicconverter/gc12.dmg)
offline in a fresh home directory. The launch document was a copy of
Tests/Fixtures/Darwin/Diorama/wide.png. The document controller could
not open it. The Open an Image dialog also failed to run zenity.

1. Choose Try It, then Single Image and New Image.
2. Leave the size at 1024 × 768 and open the Profile menu. Selecting
   default_rgb updates the field. Some group labels appear upside down.
3. Click Create. Additional windows start opening, then GraphicConverter
   asserts in imageForPatternAtIndex:withForeColor:andBackColor:.
   Leaving the profile at None produced the same failure.

A separate Intel NSImage test loaded all 40 bundled pattern TIFFs.
The cause of the assertion remains unresolved. Editing, converting
and saving an image remain unverified.
