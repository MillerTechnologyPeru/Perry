---
name: VSCodium
bundle_id: "com.vscodium"
platform: macos
kind: app
developer: VSCodium contributors
reports:
  - pr: 946
    date: 2026-12-29
    perry: "dd8f0e65"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: Opens the workbench and selects the requested text file. Its content stays blank during loading and saving was not verified.
  - pr: 979
    date: 2026-12-29
    perry: "a6b83e1e"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: Opens the workbench without the two helper scheduling errors. The selected tab still shows a loading indicator and the test file stays unchanged after Command-S.
  - pr: 1014
    date: 2026-12-29
    perry: "3bb4bc8b"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: Displays the requested text file and accepts edits. Saving can remain pending for over a minute.
---

Electron previously stopped during window initialization when it looked up swipeWithEvent: on the parent of the content view. With a frame view in place, the menu bar, Restricted Mode banner, file tab, breadcrumbs and status bar appeared. Typing and pressing Command-S while the tab was loading left the test file unchanged. A separate run without --disable-gpu showed an unresponsive window alert.

This run used a fresh profile under Xvfb in a network-isolated container. Electron’s own sandbox was disabled for this test. Updates, telemetry and automatic extension checks were turned off in the profile. Online services and third-party extensions were not tested.

## Helper process retest in #979

The Intel build opened a temporary text file in a fresh, offline profile
with the same isolation and startup settings as above. The previous
build logged failures for both TASK_CATEGORY_POLICY and
TASK_SUPPRESSION_POLICY. Neither appeared on this run.

The workbench displayed the file tab, breadcrumbs and Restricted Mode
banner. Clicking the editor, pressing Command-Right, typing a space
followed by `saved` and pressing Command-S sent key events to the
renderer. The loading indicator remained and the file still contained
only `Intel Mac editor test` and its original newline.

## Intel editor retest in #1014

With the default renderer, waiting past the loading indicator revealed
the file contents. Command-S wrote a second line to disk. A separate
process with a fresh profile opened the same file and displayed both
lines. The main thread was sampled in Onyx2D while drawing a full
1200 × 826 image.

With `PERRY_BITMAP_RENDERER=cairo` the text was visible within 13 seconds
of launch on this debug build. Typing a second line updated the editor,
but the status bar continued to show “Writing into file…” and the file
on disk still contained only the original line after a minute.

Both runs used the offline Xvfb setup described above. Allow time for
the first load and check the saved file before closing the editor.
