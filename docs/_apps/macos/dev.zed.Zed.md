---
name: Zed
bundle_id: "dev.zed.Zed"
platform: macos
kind: app
developer: Zed Industries
reports:
  - pr: 942
    date: 2026-12-29
    perry: "722b4b5a"
    platform: macos
    cpu: x86_64
    app_version: "1.32.0"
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
      - "PERRY_METAL=1"
      - "PERRY_METAL_TRACE=1"
      - "LP_NUM_THREADS=2"
    graphics: Metal
    level: 3
    source: body
    notes: Opens a local text file, draws the editor and accepts mouse clicks. Typed text does not reach the document.
  - pr: 970
    date: 2026-12-29
    perry: "1fd1cafd"
    platform: macos
    cpu: x86_64
    app_version: "1.32.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "PERRY_METAL_TRACE=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_METAL2VULKAN=<debug>/libmetal2vulkan.so"
      - "VK_DRIVER_FILES=<Mesa>/share/vulkan/icd.d/lvp_icd.json"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    graphics: Metal
    level: 4
    source: body
    notes: Local text editing is usable in Restricted Mode. Typing, undo, redo, saving, reopening and Find work. Software rendering is slow.
  - pr: 1199
    date: 2026-12-30
    perry: "ae42bd33"
    platform: macos
    cpu: x86_64
    app_version: "1.32.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_METAL2VULKAN=<debug>/libmetal2vulkan.so"
      - "VK_DRIVER_FILES=<Mesa>/share/vulkan/icd.d/lvp_icd.json"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    graphics: Metal
    level: 4
    source: body
    notes: Two fresh profiles opened with default error handling. Select All Matches, editing, saving, undo and redo worked in Restricted Mode. On Xvfb the first frame required switching focus away and back.
  - pr: 1235
    date: 2026-12-31
    perry: "4c0562f8"
    platform: macos
    cpu: x86_64
    app_version: "1.32.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_METAL2VULKAN=<debug>/libmetal2vulkan.so"
      - "VK_DRIVER_FILES=<Mesa>/share/vulkan/icd.d/lvp_icd.json"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    graphics: Metal
    level: 4
    source: body
    notes: Nested project files reload while focused. Save conflicts offer Cancel, Overwrite and Discard Edits. The first frame still needs a focus change on Xvfb.
  - pr: 1236
    date: 2026-12-31
    perry: "c8d3b524"
    platform: macos
    cpu: x86_64
    app_version: "1.32.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_METAL2VULKAN=<debug>/libmetal2vulkan.so"
      - "VK_DRIVER_FILES=<Mesa>/share/vulkan/icd.d/lvp_icd.json"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    graphics: Metal
    level: 4
    source: body
    notes: Zed displays the project prompt without switching focus. Opening a nested file, typing and saving work in Restricted Mode.
  - pr: 1238
    date: 2026-12-31
    perry: "dda0dbf0"
    platform: macos
    cpu: x86_64
    app_version: "1.32.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_METAL2VULKAN=<debug>/libmetal2vulkan.so"
      - "VK_DRIVER_FILES=<Mesa>/share/vulkan/icd.d/lvp_icd.json"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    graphics: Metal
    level: 4
    source: body
    notes: Resizing and splitting the integrated terminal work in Restricted Mode. Both shells and the editor saw changes to a shared project file.
---

The Rust-based x86_64 macOS build renders the file, menus, toolbar and project trust prompt through metal2vulkan and Mesa lavapipe under Xvfb. A second run at 1100×720 confirmed that choosing Stay in Restricted Mode dismisses the prompt and clicking the line moves the caret. The window refused GPUIView as first responder. Key events went to the window and the file remained unchanged after Save. Rendering was slow on software Vulkan.

The bundled CLI printed its version and the main executable printed help. Both commands exited successfully.

## Keyboard retest in #970

With the same Intel release in Xvfb at 1100 × 720, selecting Stay in
Restricted Mode and clicking the first line now sends keys to GPUIView.
Typing a character and saving changed the file. Backspace, Return and
typing a second line worked. Undo and Save restored the earlier text.
After Redo and Save the file matched the expected two lines byte for byte.

A fresh profile opened the saved file and Find highlighted the single
match for `saving`. Testing used metal2vulkan with Mesa lavapipe and
no network. Trusted projects, language servers and extensions were untested.

### Editing multiple matches with default error handling (#1199)

Zed aborted during startup. A diagnostic run logged an unrecognized
`encodeRestorableStateWithCoder:` on GPUIWindow. With the base responder
methods in place, I opened the Intel Mac editor twice offline with both
`PERRY_UNIMPLEMENTED` and `PERRY_OBJC_UNRECOGNIZED` unset.

On Xvfb, the menu appeared above a black editor. Moving keyboard focus
away from the window and back revealed the project prompt. I chose
Stay in Restricted Mode in each fresh profile.

1. Open a file containing `North trail`, `River trail` and `Orchard` on
   separate lines with a final newline. Click in `trail` and press Command-F.
2. Click Select All Matches and type `path`. Command-S changed both
   occurrences. Undo and Save restored the original bytes. Redo and Save
   restored the edited bytes.
3. Open a copy in the second profile. Find highlighted both occurrences
   of `path`. Replacing them with `walk` and saving preserved the third
   line and final newline.

The first run also enabled Metal and display link tracing. The second
ran without those traces. This covers local editing. Window restoration
across launches, extensions and trusted workspaces remain unverified.

### Nested files and save conflicts in #1235

Zed 1.32.0 ran offline in Restricted Mode with default error handling.
As before, moving focus away and back revealed the initial project
prompt on Xvfb. Replacing Notes/example.txt on disk updated the open
tab without another focus change. A new sibling appeared in the project
tree and its later rename was visible there.

With a local draft and a different external edit, Command-S previously
aborted because NSAlert returned a null window. The conflict dialog
now opens. Cancel preserved “Lake path in spring” in the editor and
“Lake path in fall” on disk. Saving again and choosing Overwrite wrote
the draft, including the unchanged lines and final newline, byte for
byte. In another conflict, Discard Edits reloaded “External revision”
and left the external file unchanged.

These checks used the SDL X11 message box and Mesa lavapipe. The dialog
blocks the editor while open. Trusted projects and extensions were not
tested.

### Initial project window in #1236

Intel Zed 1.32.0 ran offline on Xvfb with Mesa lavapipe and default
error handling. Previously the menu appeared over a black editor.
Captures four and ten seconds after the first focus event still showed
no project prompt.

With the initial window visibility notification, two fresh profiles
showed the Unrecognized Project prompt by the four-second capture.
Neither run required a focus change. In the first profile I chose Stay
in Restricted Mode, expanded Notes and opened example.txt. Appending
“ in spring” to the first line and pressing Command-S saved the expected
bytes, including the other two lines and the final newline.

The test covers startup and local editing on the virtual display.
It did not test trusted projects or visibility behind other windows.

## Split terminals in #1238

I used Control-` to open the terminal and chose Stay in Restricted
Mode for a disposable offline project. The Intel macOS app ran host
Bash. Running `grep trail Notes/example.txt > paths.txt` created a
sidebar entry. Opening it showed the two matching lines.

After I dragged the terminal divider up, repeating `stty size` with
Up and Return showed 21 rows instead of 14, still at 93 columns.
Split Right opened a second shell. There, `wc -l paths.txt` reported
two lines. After `echo Pine >> paths.txt` in the right pane, the open
editor displayed Pine on line three and the left pane counted three
lines. The file matched the expected bytes including the final newline.
