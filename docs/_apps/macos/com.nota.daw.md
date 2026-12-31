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
  - pr: 1294
    date: 2026-12-31
    perry: "83806bb8"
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
      - "SDL_AUDIODRIVER=dummy"
      - "ALSOFT_DRIVERS=null"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
    level: 3
    source: body
    notes: The editor opens a new project, filters instruments, moves an empty clip and undoes the change. Audio and project persistence remain untested.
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

### Intel editor in #1294

[Nota 0.64.1](https://github.com/nota-daw/nota/releases/tag/v0.64.1) reaches level 3 on x86_64 macOS. Run Nota.App in a fresh home with the Swift runtime override unset. This test used Xvfb at 1600×1000, an isolated network and dummy audio.

- Dismissed What's New and chose New project. Searching for Volt filtered the instrument browser.
- Opened the default empty clip in the piano roll, dragged it from bar 1 to bar 2 and pressed Command-Z. The clip returned to bar 1.
- Audio hardware was unavailable. Playback, recording, project save and reopen, plug-ins and export remain untested.

The previous build stopped in CoreCLR Frame::Pop. Restoring the caller's saved registers from simple Intel frame-pointer unwind records let Avalonia show its next window, where performZoom: was missing. The editor now fills the visible screen. Other unwind formats keep the existing frame-pointer fallback.

Rebuilt PerrySystem and the changed AppKit source locally. The register probe failed on the previous build and passed with these changes. Window zoom, tracking visible rect, application occlusion and window occlusion probes passed.
