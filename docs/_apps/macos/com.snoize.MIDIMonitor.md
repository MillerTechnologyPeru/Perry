---
name: MIDI Monitor
bundle_id: "com.snoize.MIDIMonitor"
platform: macos
kind: app
developer: Snoize
reports:
  - pr: 765
    date: 2026-12-16
    perry: "faa97222"
    platform: macos
    cpu: x86_64
    app_version: "1.3"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_APPKIT_QUIET_ALERTS=1"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 4
    source: body
    notes: The monitor window displays Note On and Note Off events from ALSA MIDI Through. MIDI Spy is unavailable, and a legacy AppKit nib selector needs the unrecognized-selector fallback.
    screenshots:
      - url: https://github.com/user-attachments/assets/144b0f90-b83c-4b3f-b59d-f13269294d09
        caption: Note On and Note Off from MIDI Through
---

The unmodified macOS build ran under Xvfb. A MIDI file played into the
ALSA MIDI Through port produced two Note On and two Note Off rows in the
monitor window. Perry resolved all CoreMIDI imports to its own provider.
The missing-function fallback was disabled.
