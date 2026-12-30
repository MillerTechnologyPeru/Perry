---
name: pearCalc
bundle_id: "com.pearworks.pearCalc"
platform: macos
kind: app
developer: pearworks
reports:
  - pr: 1164
    date: 2026-12-30
    perry: "d9c6c467"
    platform: macos
    cpu: x86_64
    app_version: "0.6.5a"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: The calculator and pearEval produced the expected results for six expressions. Arrow keys now browse commands without executing them. Desktop integrations remain untested.
---

### Intel calculator and command selection

I tested the [developer's 0.6.5a archive](https://www.pearworks.com/apps/pearcalc_V0_6_5a.zip)
in an offline profile. Both pearCalc and its pearEval helper are x86_64
Mac executables. The short version string includes 0.6.5a and the build
number is 0.6.5. [Darling's report](https://appdb.darlinghq.org/software/pearcalc)
says this version does not start.

Perry opened the small calculator window. I checked the displayed
answers and the helper's standard output against the same expected values.

| Input | Result |
| --- | --- |
| `2+3*4` | 14 |
| `(2+3)*4` | 20 |
| `sqrt(144)` | 12 |
| `2^10` | 1024 |
| `cos(0)` | 1 |
| `15/4` | 3.75 |

Before the change, Up and Down left the last answer in the field. With
the updated combo box, Up, Up and Down selected `quote`, `quit` and
`quote` without running them. Typing `12+30` replaced the selection.
Return displayed 42 and Command-Q exited cleanly. The launcher, text
replacement and Services menu were not tested.

Run the following command with bubblewrap, ImageMagick, Tesseract and xdotool installed.

```sh
xvfb-run -a -s "-screen 0 1280x800x24" Scripts/test-pearcalc.sh \
  .build/debug/perry /path/to/pearCalc.app /tmp/pearcalc-shots
```
