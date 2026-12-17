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
    perry: "d6f077e2"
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
      dialog accepted the test URL and Music fetched the local M3U playlist
      with HTTP 200. With matching AppIntents and MediaPlayer frameworks
      staged, Music initialized its Now Playing controller and completed the
      MediaRemote route lookup. It then aborted when creating the macOS
      SwiftUI NSHostingView, before Music played the track. A separate
      AVFoundationCF fixture played an MP3 through the OptiPlex analog output.
    screenshots:
      - url: https://github.com/user-attachments/assets/9b05822f-370b-4457-b178-63eff0e4a3ef
        caption: Music opens its Welcome screen in Perry
      - url: https://github.com/user-attachments/assets/2b3b7e2c-6ab0-4f32-ad9e-0cc9d602fb99
        caption: Open Stream dialog with the local test URL and the enabled OK button
  - pr: 791
    date: 2026-12-16
    perry: "15d2b905"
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
    level: 3
    source: body
    notes: >-
      Tested offline with an incremental Perry build and the matching macOS
      Tahoe 26.7.4 AMPLibraryAgent running as a separate process. File → Import
      copied tagged MP3 files byte-for-byte into the library's media folder.
      Songs showed the imported titles, artist, album, and duration after
      quitting and reopening Music. Both normal and selected song titles
      were legible. Recently Added opened and allowed switching back to Songs,
      although its collection grid remained blank. The startup alert -42408
      still appeared in the offline profile and could be dismissed.
---
