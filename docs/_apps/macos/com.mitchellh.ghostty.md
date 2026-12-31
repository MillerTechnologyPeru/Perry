---
name: Ghostty
bundle_id: "com.mitchellh.ghostty"
platform: macos
kind: app
developer: Mitchell Hashimoto
tags: [Swift]
reports:
  - pr: 631
    date: 2026-12-09
    perry: "0c81d38a"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: Metal
    level: 3
    source: body
    notes: Runs the user's shell at Perry's default macOS version. Typing, Backspace, history, Ctrl+C, colour output and full-screen programs such as top work.
  - pr: 629
    date: 2026-12-09
    perry: "9e29bc6e"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: Metal
    level: 3
    source: body
    notes: Opens a terminal window, starts the user's shell in a pty and draws its prompt with Ghostty's Metal renderer, at Perry's default macOS version. Typing and the rest of the terminal are untested.
  - pr: 620
    date: 2026-12-09
    perry: "ee6e327b"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    graphics: Metal
    env:
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: Opens a terminal window, starts the user's shell in a pty and draws its prompt with Ghostty's Metal renderer. It runs only when Perry reports macOS 14; typing and the rest of the terminal are untested.
  - pr: 987
    date: 2026-12-29
    perry: "4999e7a1"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Bash accepts input and history recall, reports the resized terminal dimensions and displays colour in a flat runtime with Mac Catalyst SwiftUI. The split macOS runtime aborts opening the terminal.
  - pr: 993
    date: 2026-12-29
    perry: "1bba5154"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: New Window and New Tab start independent Bash sessions. New Tab falls back to a separate window. The Edit menu shows Undo disabled.
  - pr: 994
    date: 2026-12-29
    perry: "5026af0c"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: New Tab opens a clickable tab strip. Both Bash sessions keep their history and exiting the second restores the first window. The ghost emoji is missing from the tab labels.
  - pr: 1006
    date: 2026-12-29
    perry: "9e94a06f"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Split Right and Split Down start independent shells. Resizing the window is still needed to show the panes and restore the remaining terminal after exit.
  - pr: 1007
    date: 2026-12-29
    perry: "2fa8bc9b"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: Usable with the flat runtime from #987. Split Down and Split Right open independent shells and restore the original terminal on exit without resizing. Tab title emoji remain a known issue.
  - pr: 1245
    date: 2026-12-31
    perry: "97c77a8c"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: Both tabs displayed the emoji and the following title with system Fontconfig and Noto Color Emoji installed. Switching tabs restored the first shell output. Tested with the flat runtime from PR 987.
  - pr: 1253
    date: 2026-12-31
    perry: "8c2cfc69"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: Dragged active and background tabs in both directions. Both Bash sessions retained their PIDs and output. Tested with the flat runtime from PR 987.
  - pr: 1254
    date: 2026-12-31
    perry: "e62abab6"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Both split dividers resized the terminal grids while preserving both shells. Closing each split restored the original geometry. Tested with the flat runtime from PR 987.
  - pr: 1260
    date: 2026-12-31
    perry: "0a4c2c28"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Nested splits started three shells. Zoom restored the left shell and its grid but also picked it after selecting the lower-right terminal. Tested with the flat runtime from PR 987.
  - pr: 1261
    date: 2026-12-31
    perry: "5d812f05"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: F6 zoomed the selected split and restored all three shells. The default menu shortcut can still zoom the wrong pane. Tested with the flat runtime from PR 987.
  - pr: 1270
    date: 2026-12-31
    perry: "70c14cba"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Command shortcuts create and resize splits without aborting. Zooming the lower pane still needs a direct binding. Flat runtime from PR 987.
  - pr: 1272
    date: 2026-12-31
    perry: "996d1be0"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Edit opens without aborting. Select All highlights terminal output and enables Copy. External clipboard exchange and search remain unresolved. Flat runtime from PR 987.
  - pr: 1273
    date: 2026-12-31
    perry: "2cf3438a"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Edit menu paste and copy exchanged UTF-8 text with another X11 client. Search remains unresolved. Flat runtime from PR 987.
  - pr: 1278
    date: 2026-12-31
    perry: "a328b4d3"
    platform: macos
    cpu: x86_64
    app_version: "1.4.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: Metal
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Command shortcuts exchanged UTF-8 with an X11 client and transferred selected cells between independent shells on the flat Intel runtime.
---

Ghostty's window, menus and SwiftUI views run on Perry's x86_64 SwiftUI,
which hosts them with `NSHostingView` and `NSViewRepresentable`. Its
renderer draws each frame with Metal into textures over IOSurfaces (#621),
and its shell runs through Darwin's `login -flp`, kqueue's `EVFILT_PROC`
and termios (#620).

It first ran only with `PERRY_OS_VERSION=14.5`: when Perry reports macOS
15 or later, Ghostty uses SwiftUI's macOS-only API, such as
`pointerStyle`, `onExitCommand` and `Image(nsImage:)`, which Perry's
SwiftUI lacked, and it crashed. Perry's SwiftUI has them since #626
and #629, so it runs at Perry's default, macOS 26.

Keys reach the shell through Ghostty's own key handling: typing,
Backspace, Up for history and Ctrl+C work, and so does colour output.
Ghostty's terminfo is in macOS's layout (`78/xterm-ghostty`), which
Linux's ncurses can't read, so `tput` and `top` failed until Perry gave
Linux programs a copy in Linux's layout (#631).

## Terminal resize in #987

The Intel release launched offline in Xvfb with both continuation flags
unset. The flat runtime used the macOS files from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259)
with SwiftUI, Accessibility, DeveloperToolsSupport, TipKit, PrivateFrameworks
and libswiftUIKit.dylib from the Mac Catalyst directory taking precedence.
The standard split runtime aborted resolving `TerminalSplitLeaf.Body`.

In Bash, `stty size` returned 35 rows and 99 columns. After resizing the
window from 800 × 626 to 1000 × 540, recalling the command with the Up
key returned 30 rows and 124 columns. `tput colors` reported 256 and
`tput setaf 2` turned the next output green. Window tab grouping and
writing custom Finder icons remain unsupported.

## Multiple terminals in #993

With the same flat runtime as #987 and a fresh offline profile,
File → New Window opened a second terminal. Running `echo shell $$`
in each window returned different shell PIDs, 39 and 60.

File → New Tab previously aborted when registering a Swift undo handler.
It now opens another working terminal with shell PID 110. The tab
appears in a separate window because `addTabbedWindow:ordered:` remains
unsupported. Edit → Undo was disabled during the window test.

## Tab switching in #994

File → New Tab opened a second Bash session in the same visible window.
Clicking between the two titles switched between shell PIDs 41 and 61.
The first shell retained its command output. The tab strip added 28
pixels to the window while keeping the terminal at 35 rows by 99 columns.

Running `exit` in the second tab restored the first shell and the
original 800 × 626 window. The ghost emoji rendered as an empty box
in the tab titles. The test used the flat runtime described in #987.

## Split terminals in #1006

With the flat runtime from #987, Split Right started a second Bash
session but left the content blank. Resizing from 800 × 626 to 802 × 626
displayed both panes. The left shell printed PID 42. After clicking
the right pane, its shell printed PID 63 and reported 35 rows by 49
columns.

Running `exit` in the right pane left stale output. Resizing back to
800 × 626 restored PID 42 with its history and a 35 × 99 terminal.
Split Down followed by a resize to 800 × 672 kept that shell above
a new shell with PID 154 and 18 rows by 99 columns. Automatic redraw
on split and close remains unresolved.

## Live split terminals in #1007

With the flat Swift runtime described in #987 and both continuation
flags unset, the same 800 × 626 window stayed open throughout this test.
Bash reported PID 42 and 35 rows by 99 columns. Split Down opened
PID 64 with 17 rows by 99 columns. Clicking the bottom pane and running
`exit` restored the original terminal. Split Right then opened PID 122
with 35 rows by 49 columns. Exiting that shell again restored PID 42,
35 rows by 99 columns, with earlier output intact.

Both splits and both closes redrew automatically. The usable rating
covers this runtime configuration. The standard split runtime and
the tab title emoji issue from #994 were not retested.

## Mixed emoji and text in #1245

With the flat runtime from #987, system Fontconfig and Noto Color Emoji
installed, the ghost appeared in both tab titles but the following
letters disappeared. The earlier test in #994 used a DejaVu-only font
configuration that lacked the emoji.

AppKit now returns to the original font for ASCII after the fallback
glyph. Ctrl-T opened a second tab and both titles displayed 👻 Ghostty.
The second shell printed PID 67. Clicking the first tab restored its
output with PID 45. This test used the default text renderer on Xvfb.
It did not cover the standard split runtime or systems without a font
for the emoji.

The Intel text_after_fallback fixture failed at check 2 before the fix.
The combined title width now matches the individual widths within one
point, including after a second font change. The fixture passed with
both the default and Cairo bitmap renderers.

## Reordering tabs in #1253

In Intel Ghostty 1.4.0, Ctrl-T opened a second Bash session. Previously,
dragging that tab to the left kept the second session on the
right. AppKit now moves the pressed tab within its group as it crosses
another tab. It waits for mouse-up to switch windows so that dragging
a background tab keeps delivering events to the original window.

On a fresh offline run, the first shell printed PID 44 and the second
printed PID 59. Dragging the active tab left moved its highlight and
kept PID 59 visible. Clicking the right tab restored PID 44. Dragging
the background tab from left to right selected it on release, and the
next command printed PID 59 again. Exiting that shell restored the first
terminal's output and removed the tab strip.

The Intel window_tab_drag fixture failed at check 2 before the change.
It passed three consecutive strict runs with the fix, including a drag
across two neighbors, keyboard cycling, a drag outside the strip and
ordinary clicks. The toolbar overlap, paragraph navigation and font
fallback fixtures passed as well.

This used the flat Swift runtime from #987 with system Fontconfig on
a private Xvfb display. The test covered reordering within a window.
It did not cover detaching tabs or moving them between windows.

## Dragging split dividers in #1254

In Intel Ghostty 1.4.0, the original Bash session reported 35 rows and
99 columns. Ctrl-D opened Split Right. Both shells started at 35 rows
and 49 columns. Dragging the divider from x=399 to x=558 changed the
widths to 69 and 29 columns. The drag needed to start on the visible
one-pixel divider. Starting at x=400 sent the press to the right terminal
and left both widths unchanged.

Ctrl-Shift-D opened Split Down. Both shells started at 17 rows and
99 columns. Dragging from y=325 to y=435 changed the heights to 23 and
11 rows. Neither drag changed the shell PIDs. After exiting each new
shell, the original session returned to 35 rows and 99 columns.

Use the flat Swift runtime described in #987, system Fontconfig and
Perry's default menu and Control shortcut mapping. Run on a private
display with the default Ghostty window size.

```sh
xvfb-run -a -s "-screen 0 1280x900x24" python3 Scripts/test-ghostty-splits.py \
  .build/debug/perry /path/to/Ghostty.app --screenshots /path/to/captures
```

The test opens a disposable home without network access. It reads each
shell's PID and `stty size` through a shared temporary directory. The
screenshots are optional. The standard split Swift runtime remains
untested in this check.

## Nested splits and zoom in #1260

In Intel Ghostty 1.4.0, Ctrl-D followed by Ctrl-Shift-D in the right pane
created three Bash sessions. The left shell had 35 rows and 49 columns.
The two on the right each had 17 rows and 49 columns.

With the left shell selected, Ctrl-Shift-Return expanded it to the
original 35 rows and 99 columns. Pressing the shortcut again restored
all three shell IDs and grid sizes. Exiting the lower shell restored
the right shell to full height. Exiting the right shell restored the
original session to its starting size.

**Check the prompt before typing after zoom.** When I selected the
lower-right pane and ran a command there, zoom still expanded the left
shell. A separate click in the lower-right pane just before the shortcut
also produced this result. The cause is unresolved.

Use the isolated display and flat Swift runtime from #1254. Add
`--nested left` to the command above to check zoom and restoration.
Use `--nested lower` to reproduce the wrong shell selection. The test
compares Bash process IDs and `stty size` output and reports a failure
if a different shell fills the window.

One run timed out waiting for the upper shell during setup. On retry,
the selected lower shell was PID 75 and the zoomed shell was PID 42,
which belonged to the left pane. This is a diagnostic test and does
not fix the selection issue. Only the flat runtime was tested.

## Zooming the selected split with F6 in #1261

For Intel Ghostty 1.4.0 on the flat Swift runtime from #987, add this
line to the Ghostty configuration if F6 is available.

```ini
keybind = performable:f6=toggle_split_zoom
```

Click inside the desired terminal and press F6. Press F6 again to
restore the layout. This uses Ghostty’s own binding on the terminal
that receives the key. The default Ctrl-Shift-Return shortcut still
invokes the Zoom Split menu action and can enlarge the left pane
after a command ran in the lower-right pane.

To repeat the test, run the command in #1254 with
`--nested lower --direct-zoom`. The script creates the binding only
in the disposable test home. Omit `--direct-zoom` to check the default
shortcut, or use `--nested left --direct-zoom` to test the left pane.

The lower-right shell grew from 17 rows and 49 columns to 35 rows
and 99 columns with the same process ID. After the second F6, all
three shell IDs and grid sizes matched their starting values. Exiting
the two right-hand shells restored the original full-window session.
The left-pane check also passed, growing from 35 rows and 49 columns to 35 rows and 99 columns.

## Command shortcuts for Intel Ghostty 1.4.0 in #1270

Previously Command-D and Command-Shift-Return aborted on the missing
`-[NSMenu performActionForItemAtIndex:]`. The strict Intel menu_action_index
fixture reproduced the abort. It now verifies the sender, notification
order, disabled and actionless items, invalid indexes and re-enabling.

Using the flat runtime from #987, run the split test from #1254 with
`--command`. The X11 Super key sends Command. Command-D and Command-Shift-D
created separate Bash sessions. Dragging the dividers changed the widths
from 49 and 49 columns to 69 and 29 and the heights from 17 and 17 rows
to 23 and 11. Closing the extra sessions restored the original shell at
35 rows and 99 columns.

Command-Shift-Return zoomed and restored the left pane with
`--command --nested left`. With `--command --nested lower`, the default
menu action still expanded the left shell (PID 41) instead of the selected
lower-right shell (PID 77). Check the shell before typing.

To use the same keys on the selected terminal, set this Ghostty binding.

```ini
keybind = performable:super+shift+enter=toggle_split_zoom
```

The test creates that binding in a temporary profile with
`--command --nested lower --direct-zoom`. The selected shell (PID 79)
grew from 17 rows and 49 columns to 35 rows and 99 columns. A second
press restored all three shell IDs and sizes. The standard split Swift
runtime remains unverified with these changes.

## Edit menu in #1272

I launched Ghostty 1.4.0 with the flat Intel Swift runtime and a fresh home directory on a private X11 display. The terminal opened with a 35-row, 99-column shell. Clicking Edit previously aborted during menu validation with an unrecognized `-[NSWindowTabGroup isOverviewVisible]` selector.

With this change the Edit menu opened and displayed the clipboard commands and Find submenu. Perry reports the overview as hidden because it draws a tab strip and has no separate overview UI. The updated Intel tab drag fixture reproduced the abort on the previous build and passed in strict mode with the change, including checks for a single window and a three-tab group. The indexed menu, document activity and Dock menu fixtures also passed.

I ran `clear; echo Pinecone` and chose Edit → Select All. The terminal highlighted the output and prompt. Reopening Edit enabled Copy and the app dispatched `copy:`. The external Tk clipboard reader timed out waiting for the selection owner. In another run I tried Edit → Paste with “Café 42” on the X11 clipboard. The shell read an empty line. Command-F also left input at the shell prompt. Clipboard exchange and interactive search remain open issues.

## Clipboard exchange in #1273

Ghostty 1.4.0 reads plain text through pasteboard items and publishes it as UTF-8 data. Previously Perry returned an empty item list and kept those writes inside the process. In #1272 the shell received an empty line and the external clipboard reader timed out.

I used a separate Tk client on a private X11 display and launched the Intel Mac app with the flat Swift runtime. In Bash I ran `read -r value`, chose Edit → Paste and pressed Return. I wrote the value to a file, checked its UTF-8 bytes and displayed it with `clear; cat /tmp/result`. After Edit → Select All and Edit → Copy, the Tk client read the displayed text followed by a newline and the selected `>` prompt. This worked with “Café 42” and again in a fresh profile with “Résumé 73”. The final build returned exactly `Résumé 73\n>` to the external client.

The expanded Intel pasteboard fixture failed at the first snapshot check on the previous build. It passed with this change, including an external change to “Tokyo 東京”, preservation of the earlier snapshot, removal of stale private formats, and a named pasteboard with invalid UTF-8. The image, pasteboard preparation, tab drag and indexed menu fixtures also passed.

This covers a single text item through the Edit menu. Multi-item paste, file URLs and keyboard clipboard shortcuts remain unverified with this build. Interactive search is still unresolved.

## Keyboard clipboard and pane selection in #1278

I ran `Scripts/test-ghostty-splits.py` with `--command --clipboard` on a
private 1280×900 X11 display using the flat Intel Swift runtime from
#987. The clipboard test requires Python tkinter and replaces the
display's clipboard contents.

Command-D split the original 99-column terminal into two 49-column
panes with different Bash processes. Command-V pasted “Café 42” from
a separate Tk client into the left pane. After Command-A and Command-C,
the client received the text, a newline and the prompt character `>`.
The test processes Tk events and waits for the exact clipboard value
because a single early read returned the previous text.

Dragging over the seven cells and pressing Command-C copied just
“Café 42”. Command-V pasted it into the right pane. The test checks
both the shell PID and the UTF-8 bytes on each paste, so sending the
second paste back to the first shell would fail the test.

This covers single-line plain text. File URLs, multiple clipboard
items and interactive search remain unverified in this workflow.
