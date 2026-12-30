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
  - pr: 992
    date: 2026-12-29
    perry: "791ba0c2"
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
      - "--pause"
      - "--osd-fonts-dir=/usr/share/fonts/truetype/dejavu"
      - "--osd-font=DejaVu Sans"
      - "/workspace/mpv-pattern.mp4"
    level: 3
    source: body
    notes: Local video plays with the bundled Lua scripts enabled. The statistics overlay renders with an explicit font directory and font. Audio is untested.
  - pr: 1201
    date: 2026-12-30
    perry: "c50b9170"
    platform: macos
    cpu: x86_64
    app_version: "0.42.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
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
      - "--pause"
      - "--sub-file=test.srt"
      - "/workspace/mpv-pattern.mp4"
    level: 3
    source: body
    notes: Statistics and external SRT subtitles appear without mpv font overrides. Text is small and audio remains untested.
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

## Bundled scripts in #992

After #991, the Intel build plays the same test pattern with its
bundled Lua scripts enabled. Both continuation flags remain unset.
With the default font settings, pressing i produces font fallback
errors and no visible statistics.

With the DejaVu directory and font set as above, Space starts playback
and i displays the statistics overlay, including the video dimensions,
frame rate and decoder. Space pauses playback again. Seeking forward
near the end reaches EOF and the player exits with status 0.

## Default font selection in #1201

With the same Intel release and bundled scripts, Shift-I now displays statistics without specifying an OSD font or font directory. The host Fontconfig configuration lists the DejaVu directory. Both continuation flags were unset.

An external UTF-8 SRT file supplied cues at 0.2–4.0 and 4.1–7.9 seconds. Space paused the first cue at frame 16 of the eight-second clip. Two captures one second apart had identical pixels. Right advanced to frame 84 and displayed the second cue. Space resumed playback to a clean exit at EOF.

The text is small at 640 × 360. A diagnostic run selected DejaVu Math TeX Gyre for both regular and bold text. Audio was disabled.
