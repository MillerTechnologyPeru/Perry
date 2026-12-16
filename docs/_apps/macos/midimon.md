---
name: midimon
executable: "midimon"
platform: macos
kind: tool
developer: NetKeyer
reports:
  - pr: 763
    date: 2026-12-16
    perry: "1d1434db"
    platform: macos
    cpu: x86_64
    hardware: Dell OptiPlex 7020
    os: Debian 13
    args:
      - "--strict"
    level: 4
    source: body
    notes: Lists ALSA MIDI Through and prints Note On and Note Off events with their raw bytes through Perry's CoreMIDI provider.
---

The macOS executable was built from unmodified
[midimon source](https://github.com/NetKeyer/midimon/tree/a996cac4e62d462bbd4b09716d5b62136a25ed18).
With `perry --strict`, `midimon -l` listed MIDI Through and
`midimon -p "Midi Through" -r` reported the following events from a MIDI
file played into that ALSA port.

```text
Listening on: [0:0 Midi Through : Midi Through Port-0]
     0.111016    0:0   Note On    ch  1  C4   ( 60)  vel 100   [90 3C 64]
     0.612384    0:0   Note Off   ch  1  C4   ( 60)  vel 0   [80 3C 00]
```
