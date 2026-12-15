---
name: QuickTime Player
bundle_id: "com.apple.quicktimeplayer"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 723
    date: 2026-12-15
    perry: "0e55ffd5"
    platform: macos
    cpu: i386
    app_version: "7.5"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x768"
    env:
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Plays a local Motion JPEG movie with PCM audio and updates the transport controls during playback and seeking. The time field beside the slider is blank.
    screenshots:
      - url: https://github.com/user-attachments/assets/0586df85-b6f9-4913-a486-f3060a0a299e
        caption: Playing the test movie
      - url: https://github.com/user-attachments/assets/55d2a7f9-0f21-414c-9dca-744eee3c45ba
        caption: Paused at 2.167 seconds
      - url: https://github.com/user-attachments/assets/d9888820-193e-40ac-aad6-d2841f49f562
        caption: Seeking forward while paused
---

The [playback screenshots](https://github.com/MillerTechnologyPeru/Perry/pull/723#issuecomment-7749583895)
show QuickTime Player 7.5 with QTKit from the Leopard installer.
Both i386 and PowerPC slices are present. Only i386 was tested. Perry ran
offline under Xvfb with normal error handling. The local i386 AppKit build
used the earlier Core Text implementation because the cached build plan
lacked SwiftText.

Open a 12-second, 480×270 Motion JPEG movie with a timecode burned into
the video and a PCM audio track. Click Play, then pause. The icon changes
back to Play and two captures taken 1.25 seconds apart show the same
frame at 2.167 seconds. The PipeWire stream stops delivering samples.

Click farther along the timeline while paused. The picture advances to
8.208 seconds and stays there. Resume playback and click near the start
of the timeline. The picture jumps back and continues playing. Audio
resumes, the playhead advances, and the Play icon returns at the end.
Dragging the playhead back from the end displays the frame at 4.667 seconds.

The time field beside the slider stays blank. The times above come from
the movie itself. Other codecs, editing, export and physical speaker
output remain unverified.
