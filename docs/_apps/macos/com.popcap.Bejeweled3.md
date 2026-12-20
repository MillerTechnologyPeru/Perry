---
name: Bejeweled 3
bundle_id: "com.popcap.Bejeweled3"
platform: macos
kind: game
tags: [C++, SexyAppFramework]
reports:
  - pr: 128
    date: 2026-11-09
    perry: "9137b869"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
    graphics: OpenGL
    level: 3
    source: body
    notes: Loads, draws in OpenGL, plays sound and reaches a Classic game board.
  - pr: 129
    date: 2026-11-09
    perry: "86dfce96"
    platform: macos
    cpu: i386
    hardware: Lenovo Duet 3
    os: Debian sid
    graphics: OpenGL
    level: 2
    source: screenshot
    notes: Runs under box86 on the Duet 3 to its main menu.
    screenshots:
      - url: https://github.com/user-attachments/assets/bdb2ef98-d0fb-471d-a5da-eda6e7d4b3df
        caption: Main menu
  - pr: 221
    date: 2026-11-19
    perry: "8ab75200"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    packaging: Packaging/macos/com.popcap.Bejeweled3/linux
    resolution: "1024x768"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "SteamAppId=78000"
    graphics: OpenGL
    fps: 60
    level: 5
    source: maintainer
    notes: Everything tested works, with Steam running.
    screenshots:
      - url: https://github.com/user-attachments/assets/e768e87b-81a1-42db-88c0-1a3de782b8d8
        caption: A Classic game at 60 frames a second
  - pr: 221
    date: 2026-11-19
    perry: "8ab75200"
    platform: macos
    cpu: i386
    hardware: Lenovo Duet 3
    os: Debian sid
    packaging: Packaging/macos/com.popcap.Bejeweled3/box86
    resolution: "1024x768"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    graphics: OpenGL
    fps: 60
    level: 5
    source: maintainer
    notes: Everything tested works under box86, in a window; full screen does not work.
    screenshots:
      - url: https://github.com/user-attachments/assets/1cdadf8f-5ee4-4b7d-bc69-568428236950
        caption: A Classic game through a level transition, at 60 frames a second
      - url: https://github.com/user-attachments/assets/98a37c0f-6591-4cd2-a69c-670263d4c166
        caption: A Classic game in a window, at 60 frames a second
  - pr: 221
    date: 2026-11-19
    perry: "8ab75200"
    platform: macos
    cpu: i386
    hardware: Retroid Pocket 5
    os: ROCKNIX 20261101
    packaging: Packaging/macos/com.popcap.Bejeweled3/portmaster
    resolution: "1920x1080"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    graphics: OpenGL
    fps: 60
    level: 5
    source: maintainer
    notes: Everything tested works under box86, with sound and a controller.
    screenshots:
      - url: https://github.com/user-attachments/assets/52a05b2a-72af-423b-95ad-121b2e6b75be
        caption: A Classic game full screen
  - pr: 225
    date: 2026-11-19
    perry: "d41ddf0c"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    packaging: Packaging/macos/com.popcap.Bejeweled3/linux
    resolution: "1024x768"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "SteamAppId=78000"
    graphics: OpenGL
    fps: 60
    level: 5
    source: maintainer
    notes: Everything tested works, started from the Packaging launcher, with MangoHud.
  - pr: 225
    date: 2026-11-19
    perry: "d41ddf0c"
    platform: macos
    cpu: i386
    hardware: Powkiddy X55
    os: ROCKNIX 20261101
    packaging: Packaging/macos/com.popcap.Bejeweled3/portmaster
    resolution: "1280x720"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    graphics: OpenGL
    level: 3
    source: body
    notes: Starts Classic games full screen under box86, from the PortMaster port; loading takes about 100 seconds.
  - pr: 882
    date: 2026-12-20
    perry: "f4476dc1"
    platform: macos
    cpu: i386
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: OpenGL
    level: 4
    source: maintainer
    notes: Steam installed Mac depot 78011, build 591, and Steam Runtime 4 (AppID 4183110). Tested a preview using the rebuilt i386 system provider with the wide-character stream fix. A Classic game scored 50 points and reopened through Steam with the saved board and score intact.
  - pr: 882
    date: 2026-12-20
    perry: "77f306e2"
    platform: macos
    cpu: i386
    hardware: Lenovo Duet 3 (ARM64, FEX 2612.1)
    os: Debian sid
    resolution: "1024x768"
    graphics: OpenGL
    level: 4
    source: maintainer
    notes: Steam installed Mac depot 78011 (manifest 8301509181825627731, build 591) and Steam Linux Runtime 4 ARM64 (AppID 4185400, version 4.0.20261110.268882). The i386 preview ran through FEX with an Intel Steam Runtime 4 root filesystem and connected to the native Steam client. The main menu rendered on the tablet at 2400x1440. An isolated X11 display was used to create a local test profile, start a Classic game, score 50 points, save, quit and relaunch through Steam. Continue restored the identical board and score. A subsequent Steam launch automatically discovered the Steam-installed FEX tool (AppID 3127680, build 27301661) and restored the same saved game with the configured Intel root filesystem. Intermittent heap corruption was observed during shutdown. Audio and optimized archive validation remain pending. The test used earlier providers with the rebuilt system provider and updated Steam dispatcher.
    screenshots:
      - url: https://github.com/user-attachments/assets/a87300c6-0b23-4d09-99e6-605c3e5952d8
        caption: A Classic game on ARM64 after scoring 50 points
      - url: https://github.com/user-attachments/assets/11799397-c2f8-4e56-9ee8-8d8f96f68ed5
        caption: The same board and score after reopening through Steam
---

Earlier standalone tests used `PERRY_UNIMPLEMENTED=continue` and
`PERRY_OBJC_UNRECOGNIZED=continue`. When launching from a standalone script,
set `SteamAppId=78000` with Steam running. The Steam compatibility tool sets
up the game environment for the client-managed launch.

On the Duet 3 and Retroid Pocket 5 it runs under box86 (built from
`bb716a2`; ROCKNIX's 0.3.9 crashes at start-up) with the i386 Debian
libraries Perry is built against, and a small preloaded library that gives
box86 glibc 2.38's `__isoc23_*` functions it lacks, and `capget` and
`capset` where no armhf libcap is installed. On the Retroid Pocket 5, a
PortMaster script starts it with gptokeyb mapping the left stick to the
mouse, and GLib and GStreamer are taken from the i386 libraries for sound.
