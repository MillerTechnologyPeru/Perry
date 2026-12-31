---
name: iTerm
bundle_id: "net.sourceforge.iTerm"
platform: macos
kind: app
developer: iTerm Project
tags: [ObjC]
reports:
  - pr: 1280
    date: 2026-12-31
    perry: "a6f46711"
    platform: macos
    cpu: x86_64
    app_version: "0.11"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 2
    source: body
    notes: Darling build 0.11.1880 opens the About window on first launch. Dismissing it leaves no terminal window.
---

## First launch in #1280

I ran the Intel iTerm 0.11 build 0.11.1880 from
[Darling’s x86_64 distribution](https://github.com/darlinghq/darling/releases/download/ci--rest-x86_64/rest.x86_64.c97f270ddd7e.tar.zst)
with a fresh profile on an isolated X11 display. This is the original
iTerm project, separate from iTerm2.

The app previously aborted on `-[NSTextView setAlignment:range:]` while
formatting the credits. It now displays About iTerm with its icon, a
credits area and an OK button. Clicking OK closed the window. Command-N
left the display empty, and a second launch with the saved preferences
had no visible window. No shell appeared.

The Intel text_view_alignment fixture reproduced the exception on
the previous build. With this change it passed in strict mode. It
checks two paragraphs including a surrogate pair, preserves line spacing
across different style runs and leaves adjacent paragraphs unchanged.
The text_view_control and text_view_paragraph fixtures also passed.
