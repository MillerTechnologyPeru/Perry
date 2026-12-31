---
name: iTerm
bundle_id: "net.sourceforge.iTerm"
platform: macos
kind: app
developer: iTerm Project
tags: [ObjC]
reports:
  - pr: 1280
    date: 2026-12-31
    perry: "a6f46711"
    platform: macos
    cpu: x86_64
    app_version: "0.11"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 2
    source: body
    notes: Darling build 0.11.1880 opens the About window on first launch. Dismissing it leaves no terminal window.
  - pr: 1300
    date: 2026-12-31
    perry: "f3f9643f"
    platform: macos
    cpu: x86_64
    app_version: "0.11"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 3
    source: body
    notes: Two Bash tabs run commands and preserve independent state. Requires a custom bookmark and Core Text for readable output. Default login remains unverified.
  - pr: 1301
    date: 2026-12-31
    perry: "adfa211f"
    platform: macos
    cpu: x86_64
    app_version: "0.11"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 3
    source: body
    notes: Default rendering shows the Bash prompt and command output. Two tabs preserved independent state. A custom bookmark is still needed for this test.
---

## First launch in #1280

I ran the Intel iTerm 0.11 build 0.11.1880 from
[Darling’s x86_64 distribution](https://github.com/darlinghq/darling/releases/download/ci--rest-x86_64/rest.x86_64.c97f270ddd7e.tar.zst)
with a fresh profile on an isolated X11 display. This is the original
iTerm project, separate from iTerm2.

The app previously aborted on `-[NSTextView setAlignment:range:]` while
formatting the credits. It now displays About iTerm with its icon, a
credits area and an OK button. Clicking OK closed the window. Command-N
left the display empty, and a second launch with the saved preferences
had no visible window. No shell appeared.

The Intel text_view_alignment fixture reproduced the exception on
the previous build. With this change it passed in strict mode. It
checks two paragraphs including a surrogate pair, preserves line spacing
across different style runs and leaves adjacent paragraphs unchanged.
The text_view_control and text_view_paragraph fixtures also passed.

## Intel iTerm shell sessions in #1300

Darling's iTerm 0.11.1880 now opens a terminal and runs two interactive
Bash sessions. The previous build showed only About iTerm. This covers
the original iTerm project.

Perry now asks the application delegate to open an untitled session on
an empty launch even when the app declares no document types. It keeps
legacy menu representations, exposes the NSActionCell control view field
used directly by the tab bar, and starts a child with a controlling
terminal through `forkpty`.

### Reproduction

Use the Intel app from #1280 with a disposable home on an isolated X11
display. Run once to create preferences and close the app. In
`Library/Preferences/net.sourceforge.iTerm.plist`, set the default
bookmark's Command under Bookmarks → Entries → 0 → Data to
`/bin/bash --noprofile --norc` and its Working Directory to the
disposable home. Relaunch with `PERRY_CORETEXT_ENGINE=1`.

1. Set `SESSION=first` and run `echo "$SESSION $((345+678))" | tee first.txt`.
2. Press Command-T. Run `echo "${SESSION:-second} $((31*7))" | tee second.txt`.
3. Run `exit` in the second tab. In the original tab run `echo "$SESSION" | tee back.txt`.

The two Bash processes produced `first 1023` and `second 217`. The
original tab retained `first` after the second exited. The three files
were checked outside the terminal.

Level 3. The default bookmark started login but I did not verify a shell
through it. Without the Core Text engine, input reached Bash and wrote
the correct result, but the text was unreadable. Display updates can lag
behind input.

### Regression tests

The four Intel fixtures for untitled launch, menu representations, the
action cell field and forkpty failed on the prior build and passed after
the changes. The launch test also passed with a delegate veto and with an
explicit file. The PTY test covered default and raw terminal settings,
window size and child output. Existing menu action, text alignment and
window zoom tests passed.

## Default text rendering in #1301

Intel iTerm 0.11.1880 draws each character with a zero-sized rectangle
and no drawing options. The origin specifies a baseline. Treating it as
the line's upper edge in a flipped view pushed the glyphs into the next
row, where almost all their pixels disappeared.

With the Bash bookmark from #1300 and `PERRY_CORETEXT_ENGINE` unset,
the prompt, typed command and result are readable. Running
`echo $((345+678)) | tee result.txt` displayed 1023 and wrote the same
number to disk. The previous renderer wrote the correct file but showed
only a cursor and fragments of text.

The two-tab test from #1300 also passed with the default renderer.
The files contained `first 1023`, `second 217` and `first` after returning
to the original session. The second tab screenshot caught the command
before its output appeared. Display updates still lag and the default
login bookmark remains unverified. Level 3.

The Intel string_drawing_baseline fixture failed on the prior build.
All eight cases passed with the default renderer and again with the
Core Text engine. These cover plain and attributed strings in both
coordinate orientations with zero and nonzero rectangle heights.
The menu, action cell, launch, PTY, alignment and zoom checks passed.
Both this test and #1300 used a 1280×900 display. This entry corrects
the display size previously listed for #1300.
