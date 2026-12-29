---
name: CMake
bundle_id: "org.cmake.cmake"
platform: macos
kind: app
developer: Kitware
tags: [C++]
reports:
  - pr: 959
    date: 2026-12-29
    perry: "f5bd1580"
    platform: macos
    cpu: x86_64
    app_version: "3.23.2"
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
    args: ["-S", "/workspace/cmproject", "-B", "/workspace/cm6/build"]
    level: 4
    source: body
    notes: The Qt GUI configures a project and generates Unix Makefiles. Repaints can lag and some button labels clip.
---

The Intel slice of Kitware's universal release ran under Xvfb with the
C++ runtime built using the repository's Dockerfile settings for Darwin
stream state. A stock Debian libc++ build crashed during configuration.

The test used a CMake project with no compiler languages, a Boolean option
and a cached greeting string. Configure opened the generator dialog.
Choosing Unix Makefiles and clicking Done wrote the cache and greeting
file. Generate produced a Makefile and an install script. The bundled
`cmake` command generated a separate build tree and passed a file
write and readback script. Compiling source code was not tested.
