---
name: Sloth
bundle_id: "org.sveinbjorn.Sloth"
platform: macos
kind: app
developer: Sveinbjorn Thordarson
tags: [ObjC]
reports:
  - pr: 755
    date: 2026-12-16
    perry: "19194771"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: Lists processes by name, each expanded to its open files, from Linux's lsof. Items' icons are blank where the system has no icon theme, and a few toolbar labels are cut short.
    screenshots:
      - url: https://github.com/user-attachments/assets/af53b279-5812-4b5d-af52-3617b0e2733e
        caption: Processes listed by name, each expanded to its open files
  - pr: 940
    date: 2026-12-29
    perry: "3745b15a"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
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
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_CLICKS=m:Find;t:probe;m:Noop;m:Noop;m:Noop;m:Noop;k:859,63"
    level: 3
    source: body
    notes: Find narrows the open files to one match and the clear button restores the list. Redrawing is slow in the debug build.
  - pr: 968
    date: 2026-12-29
    perry: "99a598cc"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Get Info shows ownership, permissions, volume, device and inode. The plain text description remains unknown and redraws are slow.
  - pr: 976
    date: 2026-12-29
    perry: "ca28f4c9"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The path bar follows selection and shows the full hierarchy for an open file with spaces in its name. Redrawing is slow.
  - pr: 986
    date: 2026-12-29
    perry: "439eed74"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Right-clicking a file or folder in the path bar opens the context menu. Copy Path puts the selected component’s full path on the clipboard. Redrawing remains slow.
  - pr: 1005
    date: 2026-12-29
    perry: "83769915"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Get Info displays the Launch Services type for text and PNG files. Redrawing remains slow.
  - pr: 1016
    date: 2026-12-29
    perry: "c3aa8896"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_KVO_TRACE=1"
    level: 4
    source: body
    notes: Search and live refresh track files opening and closing. Switching back to manual refresh stops the timer. The Regular Files filter takes effect immediately.
  - pr: 1057
    date: 2026-12-30
    perry: "d3f5b3c1"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: The search menu opens and both options refresh the existing query. The initial regex checkmark is missing.
  - pr: 1065
    date: 2026-12-30
    perry: "14ed5566"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "LP_NUM_THREADS=1"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: The search menu shows the saved Case Sensitive preference on first open. Turning it off restores a mixed-case match. The initial regex checkmark remains missing.
  - pr: 1229
    date: 2026-12-31
    perry: "c56e24c9"
    platform: macos
    cpu: x86_64
    app_version: "3.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1300x850"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Show in Finder and Command-double-click both select the open file in Thunar.
---

## December 29

Sloth ran in Xvfb with DejaVu fonts and Linux lsof scoped to two test
processes in a separate PID namespace. One process held PerrySlothProbe.txt
open. Searching for `probe` reduced 17 visible items to one out of 19.
Clearing the field restored all 17. Previously the query disappeared and
the list stayed filtered. Finder integration and Get Info were not tested.

## December 16

Sloth 3.6's universal release ran on its x86_64 slice in an Xvfb session, with
Linux's lsof in the container. After Sparkle's update question was answered,
its window listed 24 processes sorted by name, each expanded to its open files,
and the status line read "Showing 3349 out of 3457 items".

The container had no icon theme, so the items' icons were blank. The "Access
Mode", "Volumes" and "Update" labels were cut short.

## Get Info retest in #968

With Linux lsof scoped to two isolated processes, selecting the open
`PerrySlothProbe.txt` row and clicking Get Info shows 14 bytes, read/write
access, mode 0600, agent:agent and the same inode as stat. The panel now
shows Perry’s startup volume as Macintosh HD (OVERLAY) and the device as
`/dev/disk1s1`. Launch Services shows Unknown (public.plain-text).
This run used the default handling of unrecognized selectors. Finder
integration and unrestricted process enumeration remain untested.

## Path bar retest in #976

With Linux lsof restricted to two isolated processes, selecting
`PerrySlothProbe.txt` used to leave the path bar at `file:///`. It now
shows the path from the root through the containing folders to the file.
Selecting a shared library updates the bar to its path under `/usr/lib`.
A second run displays `Perry Sloth Probe.txt` with the spaces intact.
The test covers the displayed path. Clicking individual components and
revealing a file in Finder remain untested.

## Path bar context menu in #986

Right-clicking a path component previously terminated Sloth with an
unrecognized selector. With Linux lsof limited to two sandbox processes,
selecting the open test file and choosing Copy Path from its path bar
menu puts `/workspace/slclick2/Perry Sloth Probe.txt` on the X11 clipboard.
Choosing the same command on the parent folder copies `/workspace/slclick2`.
Both strings matched exactly. Finder actions remain untested.

## File kinds in #1005

With Linux lsof restricted to two sandbox processes, Get Info for
`Perry Sloth Probe.txt` now shows “Text (public.plain-text)” in place of
“Unknown (public.plain-text)”. In a second profile, `Sloth Image.PNG`
shows “Png Image (public.png)”. Both panels report the same byte count
and inode as stat. The tests used English descriptions and did not
exercise Finder integration.

## Live refresh in #1016

Sloth 3.6 ran on its x86_64 slice with Cairo bitmap rendering and
Linux lsof scoped to two processes in a separate PID namespace.
Previously, selecting Every 2 sec saved the preference but left a
closed file in the list until the next manual refresh.

With the shared defaults controller restored, searching for `probe`
showed one of 19 items. Opening a second matching file changed the
count to two of 20. Closing its descriptor returned the count to one
of 19 while the file still existed on disk. Both updates happened
without clicking Refresh or retyping the query.

Switching back to Manually stopped periodic reloads. Unchecking
Regular Files hid the remaining match and checking it restored the row.
This rating covers monitoring and filtering open files. System-wide
enumeration, privileged actions and Finder integration remain untested.

## Search options in #1057

Sloth 3.6 ran with default error handling in an isolated session with lsof limited to two processes. One held Perry Sloth Probe.txt open. Clicking the magnifying glass opened the search menu.

With `probe[.]txt$` in the field, turning Regular Expressions off cleared the match. Turning it back on restored the file and showed a checkmark. Enabling Case Sensitive cleared the match again. Each change refreshed the list without editing the query.

The initial menu omitted the checkmark even though regex matching worked. Updates took several seconds. This test did not cover a full system process list.

## Saved search options in #1065

Tested Sloth 3.6 offline with the x86_64 build, a fresh profile with
`searchFilterCaseSensitive` enabled and lsof restricted to two processes.
One held `Perry Sloth Probe.txt` open.

1. Search for `probe`. The list is empty because the file name uses an uppercase P.
2. Open the search menu. Case Sensitive is checked. The previous build left it unchecked.
3. Turn off Case Sensitive. The existing query finds the file.

The Regular Expressions option still lacks its initial checkmark.
Sloth's menu binds to `searchFilterSupportsRegex` while the filter and
action use `searchFilterRegex`. This test did not cover system-wide enumeration.

## Revealing an open file in #1229

Sloth 3.6 listed an open file named `Perry Sloth Probe.txt` under a
directory named `Sample Files`. Selecting the row updated the path bar.
Clicking Show in Finder opened the directory in Thunar with the probe
selected and the adjacent file unselected. After closing that window,
Command-double-clicking the row reopened it with the same selection.

The Intel build ran in a private X11 and D-Bus session with busctl and
Thunar providing file selection through org.freedesktop.FileManager1.
Linux lsof was limited to two processes in an isolated PID namespace.
System-wide enumeration and privileged operations remain unverified.
