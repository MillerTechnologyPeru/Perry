---
name: Heroic Games Launcher
bundle_id: "com.heroicgameslauncher.hgl"
platform: macos
kind: app
developer: Heroic Games Launcher
reports:
  - date: 2026-12-15
    perry: "6ac33fc8"
    platform: macos
    cpu: arm64
    app_version: "2.22.4"
    hardware: Docker on a Mac mini (Apple M4)
    resolution: "1280x800"
    args:
      - "--no-sandbox"
      - "--disable-remote-core-animation"
    os: Debian 13
    graphics: OpenGL
    level: 3
    source: maintainer
    notes: >-
      Opens its window and draws its interface, with the changelog and analytics dialogs, the Log in page with its Epic, GOG and Amazon buttons, the settings pages, and the Epic Store in a webview.
      System Information shows the CPU, the operating system, the tool versions and memory use.
      Signing in, syncing a library and installing or launching a game were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/c092df20-10fb-4a94-95b6-f1d680d3362b
        caption: System Information with its memory use
---

Heroic Games Launcher 2.22.4 is built with Electron 43.1.1. Its main, renderer
and GPU processes run as Perry processes under Xvfb, with `--no-sandbox`.
`--disable-remote-core-animation` keeps Chromium from sharing its layers
through Core Animation's remote context. The Epic Store takes about a minute
to load inside its webview.

Heroic runs Darwin's `vm_stat` and `sysctl -n vm.pagesize` to measure memory
use, so Perry answers both itself: `vm_stat` from `/proc/meminfo`, and
`sysctl` for `vm.pagesize`, `hw.pagesize` and `hw.memsize`. It also exports
`__math_errhandling`, which `isfinite` and the other math macros call.
