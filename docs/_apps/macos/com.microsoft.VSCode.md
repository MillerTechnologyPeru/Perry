---
name: Visual Studio Code
bundle_id: "com.microsoft.VSCode"
platform: macos
kind: app
developer: Microsoft
reports:
  - pr: 947
    date: 2026-12-29
    perry: "dd8f0e65"
    platform: macos
    cpu: x86_64
    app_version: "1.150.0"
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
    notes: Opens the workbench and accepts typing in an untitled editor after a delay. The requested file remained on a loading indicator. Saving was not verified.
  - pr: 972
    date: 2026-12-29
    perry: "bd9138d3"
    platform: macos
    cpu: x86_64
    app_version: "1.150.0"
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
    notes: Opened and saved a local text file in Restricted Mode. The display lagged behind the edit and a second profile stalled loading the file.
  - pr: 1015
    date: 2026-12-29
    perry: "f2b90a89"
    platform: macos
    cpu: x86_64
    app_version: "1.150.0"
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
    level: 4
    source: body
    notes: Edited and saved a local file, reopened it in a fresh profile, found and replaced text and verified both saves on disk. Saves took several seconds.
  - pr: 1026
    date: 2026-12-29
    perry: "5471cffd"
    platform: macos
    cpu: x86_64
    app_version: "1.150.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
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
      - "sample.json"
    level: 4
    source: body
    notes: Built-in JSON formatting, diagnostics and symbol navigation worked in Restricted Mode. Saved edits reopened in a fresh profile. Some launches still lost helper processes.
---

The x86_64 macOS build previously stopped during Electron window initialization. With the AppKit changes from #946, the requested sample.txt tab, breadcrumbs, status bar and side panel appeared. Command-N opened an untitled tab and the typed text appeared on line one. The same text also appeared in the side panel. Command-S did not produce a confirmed save.

This run used a fresh profile under Xvfb in a network-isolated container. Electron’s own sandbox was disabled for this test. Updates, telemetry and automatic extension checks were turned off in the profile. Online services and third-party extensions were not tested.

## Local file retest in #972

In a fresh offline profile the requested file displayed
`Perry text editor test`. After clicking the line, pressing Command-Right,
typing a space followed by `saved` and pressing Command-S, the file on disk
matched `Perry text editor test saved` plus a newline byte for byte.

The window continued to show the old text. Opening the saved file from
another fresh profile left the tab on a loading indicator. Both runs used
the Intel macOS build with Electron’s sandbox disabled in isolated PID
and network namespaces. The repeated Mach importance receiver errors
were absent. Extensions and online services remain untested.

## Offline text editing in #1015

With the Cairo bitmap renderer from #1014, the Intel editor displayed
the requested file and redrew the changes in Restricted Mode. I typed
`Saved from VS Code` on line two and pressed Command-S. The saved file
matched the expected contents byte for byte.

A second process with a fresh profile opened a hard link to the same
file. Both lines appeared. Command-F found one match for `Saved`.
I closed Find, replaced the selection with `Reopened` and pressed
Command-S again. The file matched the following text with no final newline.

```text
Intel Mac editor test
Reopened from VS Code
```

Each save took several seconds. Both profiles logged an unresponsive
extension host and the first logged a timeout in the pre-save event.
The rating covers local text editing in the isolated setup above.
Extensions, debugging and online services remain unverified.

## Built-in JSON support in #1026

After the worker changes in #1025, the Intel build activated
`vscode.json-language-features` in two fresh profiles. Both used the
arguments above, with updates, telemetry and chat turned off. The
network was isolated. The built-in JSON extension remained available
with installed extensions disabled. Neither continuation flag was set.

1. Open `sample.json` containing `{"name":"Intel","enabled":true,"count":3}`
   and a newline. Wait for the status bar to switch from Plain Text to JSON.
2. Press Shift-Option-F and Command-S. The file expanded to five lines
   with four-space indentation and no trailing newline.
3. Delete the comma after `true` and press F8. The editor underlined the
   next key and reported “Expected comma” with code 514.
4. Undo the deletion, change the count to 4 and save. The error count
   returned to zero. All 60 bytes matched the expected formatted file.
5. Press Command-Shift-O. The picker listed all three properties.
   Selecting `enabled` moved the cursor to line 3. A second profile
   opened a hard link to the saved file and listed the same symbols.

In a separate launch with installed extensions enabled and chat left
at its default, three helper processes exited before the extension host
logged activation. The cause is unknown. This rating covers local editing.
