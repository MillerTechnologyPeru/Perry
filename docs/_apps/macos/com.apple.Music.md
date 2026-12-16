---
name: Music
bundle_id: "com.apple.Music"
platform: macos
kind: app
developer: Apple
tags: [ObjC, Swift]
reports:
  - pr: 778
    date: 2026-12-16
    perry: "64e8d4d6"
    platform: macos
    cpu: x86_64
    app_version: "1.6.6"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LP_NUM_THREADS=2"
    level: 1
    source: body
    notes: >-
      This offline test used the Music 1.6.6 Intel slice from macOS Tahoe
      26.7.4 and the matching Apple frameworks staged in a local Darwin root.
      An incremental Perry build ran Music and AMPLibraryAgent in separate
      processes. Music registered with the agent, opened the Music library
      domain, and initialized the player view controller. The PR's tested
      startup reached the track slider before stopping. A separate
      AVFoundationCF fixture played a local MP3 through the OptiPlex analog
      audio device. The main Music window, song import, and playback in Music
      remain unverified.
---
