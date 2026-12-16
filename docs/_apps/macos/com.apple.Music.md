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
    perry: "bcefcaea"
    platform: macos
    cpu: x86_64
    app_version: "1.6.6"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1440x900"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LP_NUM_THREADS=2"
    level: 2
    source: body
    notes: >-
      Music 1.6.6 from macOS Tahoe 26.7.4 opened its Welcome screen, menus,
      and Open Stream dialog under an incremental Perry build with matching
      Apple frameworks staged locally. Music and AMPLibraryAgent ran in
      separate processes and opened the Music library domain. The main
      library area remained mostly blank. Local MP3 and WAV imports reached
      the queue, and a library save returned error -50. The Open Stream
      dialog displayed the test URL, but OK remained disabled. A separate
      AVFoundationCF fixture played a local MP3 through the OptiPlex analog
      output. Playback in Music remains unverified.
    screenshots:
      - url: https://github.com/user-attachments/assets/9b05822f-370b-4457-b178-63eff0e4a3ef
        caption: Music opens its Welcome screen in Perry
      - url: https://github.com/user-attachments/assets/bcc6df1d-8813-4437-94a3-dee42f209f37
        caption: Open Stream dialog with the local test URL entered
---
