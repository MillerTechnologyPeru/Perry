---
name: Bean
bundle_id: "com.bean-osx.Bean"
platform: macos
kind: app
developer: James Hoover
tags: [ObjC]
reports:
  - pr: 929
    date: 2026-12-29
    perry: "28e0820b"
    platform: macos
    cpu: x86_64
    app_version: "3.7.8"
    hardware: AMD EPYC 9V74 virtual machine
    os: Debian 13
    resolution: "1280x900"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Bean opens, edits, saves and reopens TXT, RTF, RTFD and Bean documents without compatibility overrides. The status bar updates the word and character counts as you type.
---

The test runs under Xvfb. Each document retains its original text and
both edits across two launches, including accented and Japanese text
in the plain text file. Saving a new document creates an RTFD package.
Advanced formatting, embedded images and printing were not tested.
