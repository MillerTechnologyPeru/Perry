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
  - pr: 1179
    date: 2026-12-30
    perry: "c5056d50"
    platform: macos
    cpu: x86_64
    app_version: "0.22.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_METAL_MAC1=1"
      - "PERRY_METAL_SOURCES=<writable shader directory>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LP_NUM_THREADS=2"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "GSETTINGS_SCHEMA_DIR=<GTK 4 schema directory>"
      - "XDG_DATA_DIRS=<GTK share directory>:/usr/share"
      - "GSETTINGS_BACKEND=memory"
    level: 4
    source: body
    notes: With PERRY_METAL_MAC1=1, the editor creates and saves a new DOCX and edits and reopens an existing multilingual document. Both files pass validation. Default launch still fails at the wgpu limit check.
---

With the experimental Mac feature set enabled, the Intel editor displayed
the home screen and document ribbon. Typed into a blank document and saved
it through Zenity. The file chooser needed the GTK 4 schemas on this host.

Opened a disposable DOCX by path, appended a paragraph and clicked Save.
A fresh profile reopened the saved file with the new paragraph and the
original German and Russian text intact. The bundled CLI validated both
documents. The tests ran offline.

The software Vulkan device reported 128 vertex output components and
128 fragment input components. The opt-in setting enables the legacy
macOS GPUFamily1 v1 query. Full support for that feature set is unverified.
Without it wgpu reports 15 inter-stage variables and the editor requires 16.

### Earlier test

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
