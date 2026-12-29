---
name: Zed
bundle_id: "dev.zed.Zed"
platform: macos
kind: app
developer: Zed Industries
reports:
  - pr: 942
    date: 2026-12-29
    perry: "722b4b5a"
    platform: macos
    cpu: x86_64
    app_version: "1.32.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "PERRY_METAL_TRACE=1"
      - "LP_NUM_THREADS=2"
    graphics: Metal
    level: 3
    source: body
    notes: Opens a local text file, draws the editor and accepts mouse clicks. Typed text does not reach the document.
---

The Rust-based x86_64 macOS build renders the file, menus, toolbar and project trust prompt through metal2vulkan and Mesa lavapipe under Xvfb. A second run at 1100×720 confirmed that choosing Stay in Restricted Mode dismisses the prompt and clicking the line moves the caret. The window refused GPUIView as first responder. Key events went to the window and the file remained unchanged after Save. Rendering was slow on software Vulkan.

The bundled CLI printed its version and the main executable printed help. Both commands exited successfully.
