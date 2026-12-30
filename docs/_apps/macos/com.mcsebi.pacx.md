---
name: Pac The Man X
bundle_id: "com.mcsebi.pacx"
platform: macos
kind: game
developer: McSebi
reports:
  - pr: 1171
    date: 2026-12-30
    perry: "5f68cfe8"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1a"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "ALSOFT_DRIVERS=null"
      - "SDL_AUDIODRIVER=dummy"
    level: 1
    source: body
    notes: The Intel slice loads the main nib and opens the correct sprite files. Startup stops before the menu with NSInvalidArgumentException when the game adds a nil movie to its music array. QTKit and its QTMovie class were unavailable.
---

Run the main Pac the Man X executable with OpenAL available. This test
used the 1.5.1a distribution and did not exercise the bundled editor.
