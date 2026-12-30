---
name: OmniWeb
bundle_id: "com.omnigroup.OmniWeb6"
platform: macos
kind: app
developer: The Omni Group
tags: [ObjC]
reports:
  - pr: 1044
    date: 2026-12-30
    perry: "5f6ae9dd"
    platform: macos
    cpu: x86_64
    app_version: "6.0 test (637.0.0)"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: Loads two interface files and passes the logging callback and WebHistory setup. Startup stops at ABLocalizedPropertyOrLabel before a browser window appears.
---

### 6.0 test, build 637.0.0

Tested the Intel slice of the [OmniWeb test build](https://omnistaging.omnigroup.com/omniweb/releases/OmniWeb-v637.0.0-774bf8b67d-Test.dmg)
in a fresh offline profile with the local runtime described in #1030.
The first run stopped at `_NSSetLogCStringFunction` after loading the
first nib. Diagnostic runs exposed the missing WebView MIME registration
method and the unavailable WebHistory superclass of OWWebHistory.

With default error handling the updated build loaded both nibs (17 and
180 objects) before aborting in AddressBook at `ABLocalizedPropertyOrLabel`.
There was no browser window. Page rendering, navigation and persistent
history were not tested.
