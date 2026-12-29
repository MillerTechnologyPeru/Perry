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
  - pr: 970
    date: 2026-12-29
    perry: "1fd1cafd"
    platform: macos
    cpu: x86_64
    app_version: "1.32.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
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
      - "PERRY_METAL2VULKAN=<debug>/libmetal2vulkan.so"
      - "VK_DRIVER_FILES=<Mesa>/share/vulkan/icd.d/lvp_icd.json"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    graphics: Metal
    level: 4
    source: body
    notes: Local text editing is usable in Restricted Mode. Typing, undo, redo, saving, reopening and Find work. Software rendering is slow.
---

The Rust-based x86_64 macOS build renders the file, menus, toolbar and project trust prompt through metal2vulkan and Mesa lavapipe under Xvfb. A second run at 1100×720 confirmed that choosing Stay in Restricted Mode dismisses the prompt and clicking the line moves the caret. The window refused GPUIView as first responder. Key events went to the window and the file remained unchanged after Save. Rendering was slow on software Vulkan.

The bundled CLI printed its version and the main executable printed help. Both commands exited successfully.

## Keyboard retest in #970

With the same Intel release in Xvfb at 1100 × 720, selecting Stay in
Restricted Mode and clicking the first line now sends keys to GPUIView.
Typing a character and saving changed the file. Backspace, Return and
typing a second line worked. Undo and Save restored the earlier text.
After Redo and Save the file matched the expected two lines byte for byte.

A fresh profile opened the saved file and Find highlighted the single
match for `saving`. Testing used metal2vulkan with Mesa lavapipe and
no network. Trusted projects, language servers and extensions were untested.
