---
name: Everafter Falls
bundle_id: "unity.MoreMountains.TopDown"
platform: macos
kind: game
tags: [Unity, Mono]
reports:
  - pr: 1343
    date: 2027-01-01
    perry: "5f76f1e3"
    platform: macos
    cpu: arm64
    app_version: "2.1.4"
    hardware: Lenovo Duet 3
    os: Debian sid
    resolution: "1200x720@2"
    graphics: Metal
    level: 2
    source: body
    notes: Launched from Steam, reaches its main menu, drawn through Metal from shaders Perry compiled there. It can crash at start while its shaders are first being compiled, and play is not tested yet.
---

The bundle identifier is the one the game ships with, from a Unity template.
Compiled shaders are kept in `metal-sources` beside the game, so a start that
crashed can be tried again.
