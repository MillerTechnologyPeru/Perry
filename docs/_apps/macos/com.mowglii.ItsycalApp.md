---
name: Itsycal
bundle_id: "com.mowglii.ItsycalApp"
platform: macos
kind: app
developer: Sanjay Madan
tags: [ObjC]
reports:
  - pr: 745
    date: 2026-12-16
    perry: "0004aeae"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: Its status item opens the calendar window under it, sized by its constraints, showing the month with today outlined. The month's navigation buttons and the bottom bar's buttons have no images yet, as they are deepmap2 atlases in its asset catalog.
    screenshots:
      - url: https://github.com/user-attachments/assets/f690f36d-d77c-4ddf-8441-0da6e8a9bfb7
        caption: The calendar window opened from the status item
  - pr: 941
    date: 2026-12-29
    perry: "dfa9be31"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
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
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
    level: 3
    source: body
    notes: The calendar shows all seven buttons, Next and Today change months, and the gear opens Settings. Calendar access is denied and showing week numbers clips the last column.
  - pr: 967
    date: 2026-12-29
    perry: "c85a58f1"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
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
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
    level: 3
    source: body
    notes: Shows week numbers and all seven days together. Changing the calendar size and navigating months work. EventKit is unavailable and the Appearance panel clips some highlight controls.
---

## December 29

With the compression provider and LZFSE 1.0 installed, the unmodified
asset catalog supplies the navigation and toolbar images. The test in
`Scripts/test-itsycal.swift` verified seven distinct images at each of
1× and 2×. No Mac-side extraction was needed.

The pinned calendar opened from the status item in Xvfb on a private
session bus. Next advanced from December 2026 to January 2027 and Today
returned to December. Settings opened from the gear menu. Turning on
Show calendar weeks added the numbers but clipped dates on the right.
EventKit was unavailable in this build and the global shortcut binding
was skipped.

## December 16

Itsycal 0.15.15's universal release ran on its x86_64 slice in an Xvfb session
with no window manager, installed in /Applications. Its pin setting was turned
on because, without a window manager, focus comes and goes and Itsycal hides an
unpinned window. A StatusNotifierItem Activate call on its status item, sent
over a private session bus, opened the calendar window at 179×253 pixels under
the item. The window showed December 2026 with today outlined.

The month's previous, today and next buttons and the bottom bar's buttons were
0×0. Their images are deepmap2 atlases in Itsycal's Assets.car, which Perry
reads only after Scripts/extract-assets.sh has decoded them on a Mac.


## Week numbers retest in #967

On the pinned calendar, enabling Show calendar weeks in Settings raised
the width from 179 to 200 pixels. Saturday remained visible in December
2026 and after advancing to January 2027. Hiding week numbers restored
the original width. With week numbers enabled again, moving the calendar
size slider to the right produced a 272 × 321 window with all columns
visible. This test used a private session bus and software drawing in Xvfb.
