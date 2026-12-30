---
name: Robrix
bundle_id: "rs.robius.robrix"
platform: macos
kind: app
developer: Project Robius
reports:
  - pr: 1033
    date: 2026-12-29
    perry: "23682972"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0-beta.8"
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
      - "PERRY_METAL_I32_INDEX_OFFSET=1"
      - "PERRY_SWIFT_RUNTIME=/workspace/swiftnew/perry-swift-runtime-x86_64"
    level: 2
    source: body
    notes: Login renders and accepts text. Switching to dark mode works. Requires the Intel index offset option. Sign-in and messaging are untested.
---

Tested the [x64 disk image](https://github.com/project-robius/robrix/releases/tag/v1.0.0-beta.8)
twice with separate profiles, GameController built, Xvfb and software Vulkan.
Startup previously stopped at delegate protocol lookup. Without the index
offset option, the menu appeared over a blank window and the renderer
reported out-of-range index offsets.

With the option enabled, the Matrix login form appeared. I typed a dummy
User ID on the first run and switched to dark mode on the second.
Initial drawing can be slow. The network was isolated, so homeserver
discovery failed. No credentials were submitted. Calls and media capture
are untested.
