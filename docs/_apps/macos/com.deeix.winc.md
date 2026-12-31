---
name: Winc
bundle_id: "com.deeix.winc"
platform: macos
kind: app
reports:
  - pr: 944
    date: 2026-12-29
    perry: "387526a9"
    platform: macos
    cpu: x86_64
    app_version: "0.3.1030"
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
      - "LP_NUM_THREADS=2"
    level: 4
    source: body
    notes: Opens, edits, saves and searches local text with substitute fonts and automatic updates disabled. Use File → Save or Super+S. Ctrl+S leaves the file unsaved.
  - pr: 1198
    date: 2026-12-30
    perry: "e286db02"
    platform: macos
    cpu: x86_64
    app_version: "0.3.1030"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "LP_NUM_THREADS=2"
    level: 4
    source: body
    notes: Opened without font mounts or an update configuration. Saved, reopened and reloaded an external replacement on focus. The Security translocation query still needs permissive handling in this isolated test.
  - pr: 1234
    date: 2026-12-31
    perry: "3bc17393"
    platform: macos
    cpu: x86_64
    app_version: "0.3.1030"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "LP_NUM_THREADS=2"
    level: 4
    source: body
    notes: Winc opens with default error handling. Project folders reload nested changes while focused. Standalone files can stay stale until focus changes.
  - pr: 1237
    date: 2026-12-31
    perry: "5a7b2c86"
    platform: macos
    cpu: x86_64
    app_version: "0.3.1030"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_METAL=1"
      - "LP_NUM_THREADS=2"
    level: 4
    source: body
    notes: The optional terminal runs Bash in the project directory. A second terminal tab read back edits saved in Winc.
---

The x86_64 macOS editor ran under Xvfb. Its font search uses fixed system paths. The test session mapped DejaVu Sans and DejaVu Sans Mono to `/System/Library/Fonts/SFNS.ttf` and `/System/Library/Fonts/SFNSMono.ttf` respectively inside bubblewrap. Without those fonts Winc exited before drawing.

This build lacked the CFNetwork provider. The default update check exited when it could not find NSURLSession. The test profile used `{"update":{"autoCheck":false}}` in `~/Library/Application Support/winc/config.json`.

File → Save wrote the two-line document. A fresh profile reopened a copy of that file, Super+S saved another edit and Super+F found both occurrences of the search term. Repainting was slow. File watching and the integrated terminal were not tested.

### Opening and reloading local text (#1198)

Winc originally stopped before drawing because it could not read a system
font. Perry now tries installed DejaVu or Liberation faces for missing
`SFNS.ttf` and `SFNSMono.ttf` paths on reads. A file in the Darwin root
takes precedence. The Intel test also checked that the fallback did not
allow write access to writable copies of the host fonts.

After font loading, pointer handling exposed a missing NSWindow method.
With window lookup implemented, Winc opened in two fresh profiles without
font mounts, an update configuration or `PERRY_OBJC_UNRECOGNIZED`.
Both runs used an isolated network. Default error handling still stopped
at `SecTranslocateIsTranslocatedURL`. The local editing test used
`PERRY_UNIMPLEMENTED=continue` and did not exercise updates.

I clicked after `Oak trail`, appended ` and pine` and pressed Command-S.
A second profile opened a copy of the saved file. An atomic replacement
on disk changed the line to `River walk and pine`. The editor still showed
the old text after four seconds. Moving focus away and back displayed
the replacement and a reload message. I appended ` trees` and saved.
The file matched `River walk and pine trees` plus a newline byte for byte.

## Project file watching in #1234

Intel Winc 0.3.1030 opened offline with default error handling after
Perry implemented the Security query for app translocation. The previous
build stopped at that call. Both runs used the same local app bundle.

In a project, replacing example.txt on disk updated the focused tab.
The sidebar reflected a new file, a rename and removal. Appending
“ trees” and pressing Command-S saved the expected bytes. When launched
with a standalone file, Winc still showed the original text six seconds
after an external replacement.

Previously, a folder created under the project missed changes to its
contents. With recursive watches, editing Notes/item.txt updated the
open tab and adding other.txt updated the sidebar without switching
focus. After renaming Notes to Reference, the sidebar showed new files
under Reference. The open tab's breadcrumb still said Notes.

Perry limits recursive discovery to 4,096 watches per stream and skips
directory symlinks during traversal. The test used a small local tree.

## Integrated terminal in #1237

In an isolated profile I set `{"terminal":{"enabled":true}}` in
`~/Library/Application Support/winc/config.json` and pressed Alt-F12.
The terminal is disabled by default. This test used the host's Bash
with the Intel macOS editor and a disposable offline project.

In the first tab, `pwd` showed the project directory and
`cat example.txt` printed “Terminal probe”. After running
`echo from-terminal > result.txt`, I opened result.txt from the
sidebar. A second Bash tab read the same line with `cat result.txt`.
I appended “ edited” in Winc, saved with Command-S and repeated the
command with Up and Return. Both the terminal and a byte comparison
confirmed “from-terminal edited” followed by one newline.
