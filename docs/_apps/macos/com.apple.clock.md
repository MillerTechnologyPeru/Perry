---
name: Clock
bundle_id: "com.apple.clock"
platform: macos
kind: app
developer: Apple
tags: [ObjC, Swift]
reports:
  - pr: 758
    date: 2026-12-16
    perry: "f1444c59"
    platform: macos
    cpu: x86_64
    app_version: "1.1"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x880"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_UIKIT_RENDERER=software"
      - "PERRY_UIKIT_SCREEN=1024x880"
      - "PERRY_UIKIT_DISPLAY_SCALE=1"
      - "PERRY_UIKIT_APPEARANCE=dark"
      - "PERRY_APPKIT_APPEARANCE=dark"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: >-
      The Mac Catalyst app Clock 1.1 (62) from macOS Tahoe 26.7.4 opens all four tabs on x86_64.
      Cupertino and New York show local times. Adding Paris survived a relaunch.
      Stopwatch start, lap, pause and reset worked. A saved alarm rang, snoozed
      and rang again. A paused timer restored its label and remaining time,
      and its Recent card replayed the original duration. With ToneLibrary
      resources installed, captured audio matched Radial and Harp. None was
      silent. The Dock icon updated across a minute boundary in Cacao Dock
      in an isolated X11 session. The alarm sound picker previews tones
      and preserves the selection after reopening. The timer sound picker
      shows Radial (Default) and updates when another tone is selected.
      After Clock's foreground process exited, the timer played Breaking
      and the alarm played Radial, with both recordings matching ToneLibrary.
      Snooze worked from the background alarm, and reopening Clock resumed
      ownership of the pending snooze. With the worker loaded ahead of
      time, a timer alerted within a second of its deadline when Clock
      quit two seconds before it was due. Reopening Clock while a timer
      or alarm was ringing restored the alert. Acknowledging the timer
      and stopping the alarm cleared their saved alerts.
      A repeating alarm and a timer due together both appeared after
      quitting, both returned when Clock reopened, and each could be
      dismissed independently. The alarm remained enabled and scheduled
      its next occurrence. An alarm created in the editor with Monday
      and Wednesday selected survived a relaunch with both days saved.
      The new alarm sheet fits its field labels and shows the default
      nine-minute snooze duration.
      Right-clicking a city card opens Delete Clock, and the deletion
      persists across relaunch. Control+1 through Control+4 open the four
      tabs, and Control+Left and Control+Right move between them.
      The File and View menus are available through F10. Start
      Recent Timer in the File menu started a saved two-minute timer.
      The analog stopwatch displayed advancing hands and elapsed time.
      Recording a lap switched to the digital view, with the split and
      total aligned under their column headers. Stop and Reset worked.
      The extracted build shows a countdown for one active timer and
      a card grid for multiple timers. The sidebar in the native
      screenshots remains a visual difference. Expiry can log an
      unexpected timer state. Tested on the OptiPlex with incremental
      builds and both diagnostic continue modes unset.
    screenshots:
      - url: https://github.com/user-attachments/assets/a0a7eb1b-ae8c-47f9-be2c-d885bc3cf3a7
        caption: World Clock with Cupertino and New York across midnight
      - url: https://github.com/user-attachments/assets/5374537a-933b-4b07-97b7-05942260d9ec
        caption: Alarm playback with Harp selected and Stop and Snooze available
      - url: https://github.com/user-attachments/assets/9c8758a8-d21a-454c-828f-63ab5c21f2f0
        caption: Stopwatch running after recording a lap
      - url: https://github.com/user-attachments/assets/57e34f65-e92e-4e56-8dc7-9f1ddd123b60
        caption: Resumed countdown showing its label and expected finish time
      - url: https://github.com/user-attachments/assets/015b3f82-c6f3-44d5-ba64-fe6c2016ac8f
        caption: Dock tile at 2:05 in the plug-in host
      - url: https://github.com/user-attachments/assets/0839dc54-0b0b-417b-9d37-90021a2d5292
        caption: Dock tile at 2:06 after the next minute update
---
