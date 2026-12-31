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
  - pr: 1073
    date: 2026-12-30
    perry: "7e49bd02"
    platform: macos
    cpu: x86_64
    app_version: "1.150.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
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
      - "index.html"
    level: 4
    source: body
    notes: The editor saves UTF-8 text and warns about a competing edit without overwriting the newer file. This run covers local editing with installed extensions disabled.
  - pr: 1221
    date: 2026-12-31
    perry: "3c17c4ab"
    platform: macos
    cpu: x86_64
    app_version: "1.150.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "notes.txt"
    level: 4
    source: body
    notes: Pasting two lines from X11, undoing, redoing and saving preserved the exact UTF-8 bytes. Paste sometimes stalled during startup.
  - pr: 1244
    date: 2026-12-31
    perry: "a9ce7503"
    platform: macos
    cpu: x86_64
    app_version: "1.150.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=0"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
    level: 4
    source: body
    notes: Suspend, resume, interrupt and split terminals worked after a fresh launch. The first pane stalled during startup.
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

## External edits in #1073

I ran the #1071 save-conflict check with the Code executable and the
`com.microsoft.VSCode` window class, with chat disabled. The test used an
isolated offline profile and Xvfb. Electron's sandbox was disabled inside
bubblewrap. The built-in HTML extension loaded in Restricted Mode.

1. Open an HTML file containing `<h1>Plan</h1>` and `<p>Café</p>` on separate lines.
2. Append `Saved` on its own line and press Command-S. The UTF-8 bytes match.
3. Append `Local` in the editor and change `Plan` to `External version` on disk.
4. Press Command-S again. The warning offers Compare and Overwrite. The
   disk copy still matches the external version byte for byte.

A separate x86_64 Mach-O fixture verified that polling a paused vnode
watch no longer discards writes. It covers explicit disable, automatic
disable after delivery and re-registering a watch. The GUI test checks
the visible save behavior independently of the kernel event sequence.

## Clipboard and edit history in #1221

Run `Scripts/test-vscodium.py` with the Visual Studio Code bundle and
`--vscode --paste-draft` on a private Xvfb display. The test uses an
offline bubblewrap container, a fresh profile with chat disabled and
Electron's sandbox disabled inside the container.

1. Select both lines of notes.txt and paste from a separate X11 client.
   The editor shows “Pasted café” followed by “Tokyo 東京 🐧” on line two.
2. Press Command-Z. The original Plan and Café lines return. Right Arrow
   clears the selection so the test can read the text.
3. Command-Shift-Z restores the pasted text. The original bytes on disk
   are still intact. Command-S writes the exact two lines in UTF-8.

Two early attempts timed out waiting for Paste. The successful run allowed
eight seconds after the text first appeared before sending shortcuts.

### Integrated terminal in #1244

Using the shell lookup and session changes from #1243, Ctrl-backtick
opened Bash in an empty Intel VS Code window. With
`PERRY_APPKIT_CONTROL_AS_COMMAND=off`, Ctrl-Z stopped sleep 90.
Running bg and jobs -r showed the job running again. After fg, Ctrl-C
interrupted it with exit status 130.

Splitting a fresh terminal created a second pseudo-terminal. The first
shrank from 153 to 66 columns and the second reported 66 columns, both
with 15 rows. The right shell wrote hello to shared.txt in the temporary
home. The left shell read it back and the host file matched.

The first launch left a blank terminal pane. The retry used a fresh
profile and waited for default profile extension initialization.
Both ran offline on Xvfb with CPU affinity 0,1, updates and telemetry
disabled and no startup editor. No project was opened.

With ELECTRON_RUN_AS_NODE=1, the Code executable also passed five
consecutive runs of Scripts/test-vscodium-terminal.cjs. The test checks
the foreground process group from inside the job, resize, suspend,
background and foreground execution, and the interrupt status.
