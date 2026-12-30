---
name: FFmpeg
executable: "ffmpeg"
platform: macos
kind: tool
developer: FFmpeg developers
reports:
  - pr: 1208
    date: 2026-12-30
    perry: "b1550555"
    platform: macos
    cpu: x86_64
    app_version: "9.0.2-tessus"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    level: 4
    source: body
    notes: Software encoding, decoding, seeking, scaling and transcoding work offline. All 48 decoded video frames and 96,000 audio samples in the two-second MP4 timeline matched host FFmpeg.
---

Use the Intel macOS binary from the
[imageio-ffmpeg 0.8.2 wheel](https://pypi.org/project/imageio-ffmpeg/0.8.2/#files)
for macosx_10_13_x86_64. The executable is
`imageio_ffmpeg/binaries/ffmpeg-macos-x86_64-v9.0.2`.

On x86_64 Linux with Python 3, bubblewrap, FFmpeg and ffprobe installed, run

```sh
python3 Scripts/test-ffmpeg.py .build/debug/perry /path/to/ffmpeg-macos-x86_64-v9.0.2
```

The Mac binary generates a 320 × 180 test pattern with a 440 Hz tone,
encodes H.264 and AAC into MP4, seeks to one second for a PNG preview
and transcodes to 160 × 90 VP9 and Opus in WebM. Both videos contain
48 frames. Linux FFmpeg 7.1.5 decoded 256 extra samples of AAC padding
without a time limit. All video and audio bytes within the two-second
timeline matched.

Perry warned about missing Accelerate and AVFoundation capture classes.
Device capture, hardware encoding and network inputs were not tested.
