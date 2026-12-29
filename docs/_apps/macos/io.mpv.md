---
name: mpv
bundle_id: "io.mpv"
platform: macos
kind: app
developer: mpv developers
tags: [Swift]
reports:
  - pr: 990
    date: 2026-12-29
    perry: "5b830c27"
    platform: macos
    cpu: x86_64
    app_version: "0.42.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    graphics: OpenGL
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=15.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=2"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    args:
      - "--no-config"
      - "--no-audio"
      - "--no-osc"
      - "--no-ytdl"
      - "--no-load-auto-profiles"
      - "--no-load-commands"
      - "--no-load-console"
      - "--no-load-context-menu"
      - "--no-load-positioning"
      - "--no-load-scripts"
      - "--no-load-select"
      - "--no-load-stats-overlay"
      - "--pause"
      - "/workspace/mpv-pattern.mp4"
    level: 3
    source: body
    notes: The Cocoa window plays a local video with scripts disabled. Pause, resume and seeking work. Default playback aborts in LuaJIT. Audio is untested.
---

The [Intel Mac release](https://github.com/mpv-player/mpv/releases/tag/v0.42.0)
ran offline in Xvfb using the x86_64 Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
The input was an eight-second silent MPEG-4 test pattern at 640 × 360
and 12 frames per second.

Space started playback and paused it at frame 24. Right advanced to
frame 84. Space resumed playback and mpv exited with status 0 at the
end of the file. A separate run with the image output wrote three PNGs.

With the bundled scripts enabled, LuaJIT calls the missing
`__register_frame` before video playback. Both continuation flags were
unset for the windowed test.
