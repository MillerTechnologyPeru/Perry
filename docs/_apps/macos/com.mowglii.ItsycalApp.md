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
---

Itsycal 0.15.15's universal release ran on its x86_64 slice in an Xvfb session
with no window manager, installed in /Applications. Its pin setting was turned
on because, without a window manager, focus comes and goes and Itsycal hides an
unpinned window. A StatusNotifierItem Activate call on its status item, sent
over a private session bus, opened the calendar window at 179×253 pixels under
the item. The window showed December 2026 with today outlined.

The month's previous, today and next buttons and the bottom bar's buttons were
0×0. Their images are deepmap2 atlases in Itsycal's Assets.car, which Perry
reads only after Scripts/extract-assets.sh has decoded them on a Mac.
