---
name: Super Meat Boy
bundle_id: "com.supermeatboy.SuperMeatBoy"
platform: macos
kind: game
developer: Team Meat
tags: [C++]
reports:
  - pr: 686
    date: 2026-12-14
    perry: "b7e4a3cc"
    platform: macos
    cpu: x86_64
    app_version: "1.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: OpenGL
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 3
    resolution: "1024x768"
    source: body
    notes: Launched from Steam through Perry's compatibility tool, it opens its SDL window, draws its title screen and, past Press Start, the menus and Chapter 1's level map, fullscreen. Its saves' glob, globfree and UpdateSystemActivity are stubs; playing a level was not tried.
---

Steam's macOS build (build 3241924), downloaded through the Perry (macOS)
compatibility tool from #686 and started by Steam like a native game. It
links SDL2, OpenAL and `libsteam_api`, which Perry's provider bridges to
the running Linux Steam client.
