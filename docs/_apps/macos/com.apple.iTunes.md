---
name: iTunes
bundle_id: "com.apple.iTunes"
platform: macos
kind: app
developer: Apple
tags: [C++]
reports:
  - pr: 718
    date: 2026-12-15
    perry: "0971ce91"
    platform: macos
    cpu: i386
    app_version: "7.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: Imports a WAV file and plays it with the library and transport controls visible. Drawing is slow and audio timing is uneven.
---

The Leopard i386 build ran offline under Xvfb with normal Perry error
handling. The playback test used the changes based on `45cae755` before
the rebase for [PR #718](https://github.com/MillerTechnologyPeru/Perry/pull/718).

Launch iTunes with a 16-second, 44.1 kHz stereo WAV as the open document.
Skip optional setup. The Music library lists **Perry Notes** with a
duration of 0:16. The imported file matches the original byte for byte.
The toolbar, source list, playlists, column headings and playback progress
render in the main window.

The 48 kHz stereo capture from the output unit before the GStreamer
sink spans 15.712 seconds. The dominant frequency in each of the 16
sample windows matches the expected tone. Gaps between audio renders
reached 1.13 seconds. Physical speaker output remains unverified.

A repeat test with the Play button produced three complete 16-second
captures, each matching all 16 tones. One additional attempt stopped
after 0.13 seconds. The interface can take tens of seconds to respond
to playback controls.

The setup assistant omits explanatory text and some sidebar labels are
clipped. Library persistence and PowerPC remain untested.
