---
name: Nota
bundle_id: "com.nota.daw"
platform: macos
kind: app
developer: Nota DAW
reports:
  - pr: 1024
    date: 2026-12-29
    perry: "66a42482"
    platform: macos
    cpu: x86_64
    app_version: "0.64.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIO_DRIVER=dummy"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
    level: 1
    source: body
    notes: The bundled .NET runtime passes write barrier initialization but crashes at a null instruction pointer before a window appears.
  - pr: 1176
    date: 2026-12-30
    perry: "731e1d15"
    platform: macos
    cpu: x86_64
    app_version: "0.64.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIO_DRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "LP_NUM_THREADS=2"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
    level: 2
    source: body
    notes: The splash window draws the Nota logo, version and progress bar. CoreCLR crashes before the editor opens. Disabling ReadyToRun reproduced the crash. Audio and editing remain untested.
---

Run the Intel Nota.App executable with PERRY_SWIFT_RUNTIME unset.
The loader now rejects the missing nota_engine.dylib so CoreCLR can
try libnota_engine.dylib. With crash reporting enabled the process
stopped in Frame::Pop at libcoreclr.dylib+0x1914d8.

### Earlier test

Tested the [x86_64 audio workstation](https://github.com/nota-daw/nota/releases/tag/v0.64.1)
in Xvfb with an isolated home and network namespace. The app ships
CoreCLR 10.0.16. The initial run with function continuation reported
missing session and memory queries and stopped at an assertion in
`writebarriermanager.cpp` line 880.

With default error handling after the fixes, the process reaches managed
code and stops with signal 11 at address zero. The crash report includes
`libcoreclr.dylib+0x3c82bc`. No audio controls appeared. Recording,
playback, import and export remain untested.
