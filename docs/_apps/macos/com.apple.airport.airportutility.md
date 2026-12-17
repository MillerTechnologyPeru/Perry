---
name: AirPort Utility
bundle_id: "com.apple.airport.airportutility"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 795
    date: 2026-12-16
    perry: "cb709122"
    platform: macos
    cpu: x86_64
    app_version: "6.3.9"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1920x1200"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: >-
      AirPort Utility opens from a fresh profile and automatically discovers a
      fourth-generation AirPort Time Capsule running firmware 7.8.1. The
      topology shows the base station with a green status indicator, and the
      device details popover and configuration workflows remain unverified.
    screenshots:
      - url: https://github.com/user-attachments/assets/e81d0044-fa02-4b96-b959-b0c9801e063d
        caption: AirPort Utility showing the discovered AirPort Time Capsule
---
