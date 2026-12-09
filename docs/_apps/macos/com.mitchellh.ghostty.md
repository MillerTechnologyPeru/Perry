---
name: Ghostty
bundle_id: "com.mitchellh.ghostty"
platform: macos
kind: app
developer: Mitchell Hashimoto
tags: [Swift]
reports:
  - pr: 631
    date: 2026-12-09
    perry: "0c81d38a"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: Metal
    level: 3
    source: body
    notes: Runs the user's shell at Perry's default macOS version. Typing, Backspace, history, Ctrl+C, colour output and full-screen programs such as top work.
  - pr: 629
    date: 2026-12-09
    perry: "9e29bc6e"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: Metal
    level: 3
    source: body
    notes: Opens a terminal window, starts the user's shell in a pty and draws its prompt with Ghostty's Metal renderer, at Perry's default macOS version. Typing and the rest of the terminal are untested.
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
    notes: Opens a terminal window, starts the user's shell in a pty and draws its prompt with Ghostty's Metal renderer. It runs only when Perry reports macOS 14; typing and the rest of the terminal are untested.
---

Ghostty's window, menus and SwiftUI views run on Perry's x86_64 SwiftUI,
which hosts them with `NSHostingView` and `NSViewRepresentable`. Its
renderer draws each frame with Metal into textures over IOSurfaces (#621),
and its shell runs through Darwin's `login -flp`, kqueue's `EVFILT_PROC`
and termios (#620).

It first ran only with `PERRY_OS_VERSION=14.5`: when Perry reports macOS
15 or later, Ghostty uses SwiftUI's macOS-only API, such as
`pointerStyle`, `onExitCommand` and `Image(nsImage:)`, which Perry's
SwiftUI lacked, and it crashed. Perry's SwiftUI has them since #626
and #629, so it runs at Perry's default, macOS 26.

Keys reach the shell through Ghostty's own key handling: typing,
Backspace, Up for history and Ctrl+C work, and so does colour output.
Ghostty's terminfo is in macOS's layout (`78/xterm-ghostty`), which
Linux's ncurses can't read, so `tput` and `top` failed until Perry gave
Linux programs a copy in Linux's layout (#631).
