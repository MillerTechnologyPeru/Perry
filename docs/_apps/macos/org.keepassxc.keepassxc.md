---
name: KeePassXC
bundle_id: "org.keepassxc.keepassxc"
platform: macos
kind: app
developer: KeePassXC Team
tags: [C++]
reports:
  - pr: 943
    date: 2026-12-29
    perry: "56635ffe"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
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
    level: 3
    source: body
    notes: The welcome screen renders and Create Database opens the setup wizard. Keystrokes go to the main window instead of the wizard.
  - pr: 961
    date: 2026-12-29
    perry: "f4382d24"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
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
    level: 3
    source: body
    notes: The new database wizard accepts text in Description after clicking the field. It can open behind the main window and Continue does not visibly advance.
  - pr: 971
    date: 2026-12-29
    perry: "9566918c"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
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
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The update question and new database wizard stay in front. Description accepts text. Continue still leaves the first page visible.
  - pr: 984
    date: 2026-12-29
    perry: "791f9059"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Opens the update prompt and database wizard with default error handling. Description accepts text. Continue leaves the first page visible.
  - pr: 996
    date: 2026-12-29
    perry: "7b1f1fae"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Database Name takes input immediately. Tab moves focus to Description. Continue leaves the first wizard page visible.
---

Tested the macOS x86_64 release (2.8.0-1) under Xvfb with a fresh profile and DejaVu fonts. The update prompt responds to No. The wizard can drop behind the main window. Clicking the description field did not restore keyboard input. Database creation, unlocking and saving remain unverified. The bundled CLI prints version and help.

With [PR #961](https://github.com/MillerTechnologyPeru/Perry/pull/961),
bringing the wizard forward and clicking Description sends keystrokes
to its Qt view. The full sample text appeared. The test stopped on the
first wizard page. Saving and unlocking remain unverified.

## Modal dialog retest in #971

In a fresh offline profile, the update question opened above the main
window. Clicking No dismissed it. Create Database opened the wizard in
front and the Description field displayed `Sample data`. Neither dialog
needed to be raised manually. The content type icon lookup completed
without the previous selector warning. Clicking Continue left General
Database Information visible. Saving and unlocking remain unverified.

## Reader discovery retest in #984

On the Intel release, startup previously aborted at `SCardIsValidContext`.
With PerryPCSC installed, pcsc-lite reports that no smart-card service
is running. The update prompt and welcome screen appear with both
continuation flags unset.

Choosing No and then Create Database opens the first wizard page.
Description accepts “Sample data”. Clicking Continue leaves that page
visible. Escape dismisses the wizard. A physical reader, card operations,
database creation and unlocking remain untested.

## Wizard keyboard input in #996

With the Intel build in a fresh offline profile, choosing No at the
update prompt and clicking Create Database selected the default name.
Typing `Example` replaced it without clicking the field. Tab moved to
Description and typing `Sample data` filled that field.

Qt logged a second modal event loop after Continue. The wizard still
showed the first page after seven seconds. Escape dismissed it. Saving
and unlocking a new database remain unverified.
