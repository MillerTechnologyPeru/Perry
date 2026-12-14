---
name: OpenMTP
bundle_id: "io.ganeshrvel.openmtp"
platform: macos
kind: app
developer: Ganesh Rathinavel
reports:
  - date: 2026-12-14
    perry: "b34e5257"
    platform: macos
    cpu: arm64
    app_version: "3.3.0"
    hardware: Docker on a Mac mini (Apple M4)
    os: Debian 13
    graphics: OpenGL
    level: 3
    source: maintainer
    notes: >-
      Opens its window and draws the whole interface through Chromium's GPU process, with its release dialog, toolbars, icons and both file panes.
      Mouse input works: the dialog closes and a double-click opens a folder in the Computer pane.
      Its kalam helper runs and reports that no device is connected.
      Transferring files from a phone was not tried, as the container has no USB device.
---

OpenMTP 3.3.0 is a JavaScript app built with Electron 18 (Chromium 100) that moves files to
Android phones over MTP, through `kalam`, a Go library it loads. Its main,
renderer and GPU processes run as Perry processes that talk over Perry's
Mach port emulation, and the GPU process draws with ANGLE's OpenGL backend
into IOSurfaces. It was started with `--no-sandbox` under Xvfb.
