---
name: Ghostty
bundle_id: "com.mitchellh.ghostty"
platform: macos
kind: app
developer: Mitchell Hashimoto
tags: [Swift]
reports:
  - pr: 620
    date: 2026-12-09
    perry: "ee6e327b"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: Metal
    env:
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: Opens a terminal window, starts the user's shell in a pty and draws its prompt with Ghostty's Metal renderer. It runs only when Perry reports macOS 14, and typing and the rest of the terminal are untested.
---

Ghostty's window, menus and SwiftUI views run on Perry's x86_64 SwiftUI,
which hosts them with `NSHostingView` and `NSViewRepresentable`. Its
renderer draws each frame with Metal into textures over IOSurfaces (#621),
and its shell runs through Darwin's `login -flp`, kqueue's `EVFILT_PROC`
and termios (#620).

It needs `PERRY_OS_VERSION=14.5`. When Perry reports macOS 15, Ghostty
uses SwiftUI APIs Perry's SwiftUI lacks, such as `pointerStyle`, and
crashes. Perry's default, macOS 26, hasn't been tested since #613 fixed
the crash there.
