---
name: iTunes
bundle_id: "com.apple.iTunes"
platform: macos
kind: app
developer: Apple
tags: [C++]
reports:
  - pr: 721
    date: 2026-12-15
    perry: "f74d67ff"
    platform: macos
    cpu: i386
    app_version: "7.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x768"
    env:
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: Play, Pause, resume and replay respond at the visible button position on the desktop. Verified audio transitions in the iTunes PipeWire stream.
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

## Playback controls on the desktop

[PR #721](https://github.com/MillerTechnologyPeru/Perry/pull/721) was tested offline
with the Leopard i386 build and SDL software rendering on the OptiPlex.
Open the 16-second **Perry Notes** stereo WAV, skip optional setup and let
playback finish. Click Play, pause after two seconds, resume, then wait for
the track to end and click Play again. The desktop placed the window 27
pixels above its requested position. All eight clicks across two runs at the center of the
visible button worked.

| Action | Button changed | PipeWire audio changed |
| --- | ---: | ---: |
| Play | 155–160 ms | 148–190 ms |
| Pause | 146–148 ms | 45–79 ms |
| Resume | 144–150 ms | 125–148 ms |
| Replay after completion | 152–155 ms | 172–178 ms |

These are approximate times from mouse release with optimized
graphics and text libraries. The test sampled the button pixels and the
iTunes output stream. Both runs had intermittent audio gaps during
playback, including a 1.28-second gap during the first replay. Physical
speaker latency remains unverified.

## Earlier playback tests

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
