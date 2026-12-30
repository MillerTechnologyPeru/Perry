---
name: WordCraft
bundle_id: "ai.storyteller.wordcraft"
platform: macos
kind: app
developer: Storytold
reports:
  - pr: 1032
    date: 2026-12-29
    perry: "b4fced10"
    platform: macos
    cpu: x86_64
    app_version: "0.22.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LP_NUM_THREADS=2"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
    level: 1
    source: body
    notes: The editor gets past the initial contentsScale observation. Device creation fails before the editor appears. The bundled CLI converts, validates and renders a multilingual DOCX.
---

Both executables came from the [Intel Mac disk image](https://github.com/storytold/wordcraft/releases/tag/v0.22.0).
Tests used Xvfb, software Vulkan, an isolated network and default error handling.

The initial observer in raw-window-metal 1.1.0 previously received
`NSNull` for the layer's `contentsScale` and panicked. With a numeric
value, startup reaches the wgpu device request. The adapter reports
15 inter-stage shader variables and the editor requires 16. No document
window appears, so the GUI rating remains at the launch stage.

The bundled `wordcraft-cli` converted a UTF-8 text file containing
German and Cyrillic text to DOCX. A second invocation validated the
file. The text command reproduced the 77 input bytes followed by one
extra newline. Strict rendering produced a 1191 × 1684 PNG with both
languages visible. These commands run independently of the editor.
