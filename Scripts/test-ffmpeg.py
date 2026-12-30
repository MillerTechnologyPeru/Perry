#!/usr/bin/env python3
"""Test an Intel macOS FFmpeg binary on Linux with Perry, bubblewrap and host FFmpeg.

Usage: python3 Scripts/test-ffmpeg.py .build/debug/perry /path/to/mac/ffmpeg
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def output(*args):
    return subprocess.check_output(args, timeout=60)


def check_streams(path, video, audio, width, height):
    info = json.loads(output("ffprobe", "-v", "error", "-count_frames",
                             "-show_streams", "-of", "json", path))
    v, a = info["streams"]
    actual = (v["codec_name"], v["width"], v["height"], int(v["nb_read_frames"]),
              a["codec_name"], int(a["sample_rate"]), a["channels"])
    if actual != (video, width, height, 48, audio, 48000, 1) or int(a["nb_read_frames"]) <= 0:
        raise RuntimeError(f"Unexpected streams in {path.name}: {actual}")
    print(f"PASS {path.name}  {video} {width}x{height}, 48 frames, {audio} 48000 Hz mono")


def test(perry, binary, work):
    home = work / "home"
    home.mkdir()
    launch = ["bwrap", "--die-with-parent", "--unshare-net", "--unshare-pid",
              "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc",
              "--bind", work, work, "--chdir", work, "--setenv", "HOME", home,
              "--setenv", "PERRY_CONTAINER", home, "--setenv", "TMPDIR", work,
              perry, binary, "-nostdin", "-v", "error"]
    print(output(*launch, "-version").decode().splitlines()[0])
    clip = work / "clip.mp4"
    output(*launch, "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=24:duration=2",
           "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=2",
           "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", clip)
    check_streams(clip, "h264", "aac", 320, 180)

    # Some older decoders emit the padded tail of the final AAC packet.
    # Compare only the two seconds covered by the MP4 timeline.
    for stream, fmt, size in [("v", "rawvideo", 48 * 320 * 180 * 3 // 2),
                             ("a", "s16le", 96000 * 2)]:
        args = ["-i", clip, "-map", f"0:{stream}:0", "-t", "2", "-f", fmt, "-"]
        data = output(*launch, *args)
        reference = output("ffmpeg", "-v", "error", *args)
        if len(data) != size or data != reference:
            raise RuntimeError(f"{fmt} decode differs from host or has wrong length")
        print(f"PASS {fmt}  {size:,} bytes match host FFmpeg")

    frame = work / "frame.png"
    output(*launch, "-ss", "1", "-i", clip, "-vf", "scale=160:90", "-frames:v", "1", frame)
    rgb = output("ffmpeg", "-v", "error", "-i", frame, "-pix_fmt", "rgb24", "-f", "rawvideo", "-")
    if len(rgb) != 160 * 90 * 3 or min(rgb) == max(rgb):
        raise RuntimeError("Unexpected or blank preview")
    print("PASS seek to 1 second and extract scaled PNG")
    webm = work / "scaled.webm"
    output(*launch, "-i", clip, "-vf", "scale=160:90", "-c:v", "libvpx-vp9",
           "-c:a", "libopus", webm)
    check_streams(webm, "vp9", "opus", 160, 90)


if __name__ == "__main__":
    if len(sys.argv) != 3 or os.uname().machine != "x86_64":
        sys.exit(__doc__)
    with tempfile.TemporaryDirectory() as directory:
        test(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve(), Path(directory).resolve())
