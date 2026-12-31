---
name: Chess
bundle_id: "com.apple.Chess"
platform: macos
kind: game
developer: Apple
tags: [ObjC, C++]
reports:
  - pr: 482
    date: 2026-11-30
    perry: "95af8ff4"
    platform: macos
    cpu: i386
    app_version: "2.4.1"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "740x680"
    graphics: OpenGL
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 3
    source: body
    notes: Mac OS X 10.5's Chess draws its 3D board and pieces and starts its engine, Sjeng, as a child process under Perry; a piece can be picked up and dragged. After a move it can abort with a message sent to an object of an unknown class, and speech recognition is not there.
    screenshots:
      - url: https://github.com/user-attachments/assets/e271dfa0-5bfa-4eb5-bd1d-38a9f3646f79
        caption: The new game's board, drawn with GLU
  - pr: 507
    date: 2026-12-01
    perry: "23e4cdc0"
    platform: macos
    cpu: ppc
    app_version: "2.4.1"
    hardware: Apple iBook G4 (PowerBook6,7)
    os: Swift Linux
    resolution: "1024x768"
    graphics: OpenGL
    level: 3
    source: body
    notes: Chess's PowerPC slice draws its 3D board and pieces on the iBook's Radeon 9550 under wlmaker, with memory flat. Before the change GLU's quadrics read their slice and stack counts from the wrong registers, so Chess drew without end until it ran out of memory. Moves were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/9cf1d450-0a93-4b93-9923-1ff7b2fa26b9
        caption: The new game's board on the iBook G4
  - pr: 1258
    date: 2026-12-31
    perry: "e0c60f12"
    platform: macos
    cpu: x86_64
    app_version: "3.18"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: OpenGL
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_TASK_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: Darling’s Intel build draws the board and lets the player drag a pawn. Sjeng stops on _dbm_open and Chess aborts on the first move. Metal shader compilation fails.
  - pr: 1259
    date: 2026-12-31
    perry: "e2e18898"
    platform: macos
    cpu: x86_64
    app_version: "3.18"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    graphics: OpenGL
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_TASK_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "LP_NUM_THREADS=2"
    level: 4
    source: body
    notes: Played three moves and received three replies in two OpenGL sessions, with and without libdb1-compat. Requires the GameKit provider. Metal still fails at startup.
---

Copied from Mac OS X 10.5.8 (`/Applications/Chess.app`), whose source is
Apple's [Chess-109.0.3](https://github.com/apple-oss-distributions/Chess/tree/Chess-109.0.3).
It has ppc, ppc64, i386 and x86_64 slices; the x86_64 one starts with
`LC_UNIXTHREAD`, which Perry's 64-bit loader does not take, so the i386
slice ran.

The board is OpenGL with GLU (`gluPerspective`, `gluLookAt`, quadrics,
`gluProject` and `gluUnProject` for picking squares). The engine runs on
its own (`perry sjeng.ChessEngine`) and answers moves over xboard. The
Speech Recognition Manager (`SR…`) is not implemented, so spoken moves do
nothing.

## Intel Chess 3.18 in #1258

Tested the x86_64 Chess.app from [Darling's December 30 build](https://github.com/darlinghq/darling/releases/download/ci--rest-x86_64/rest.x86_64.c97f270ddd7e.tar.zst).
The bundle lives under gui/usr/libexec/darling/Applications in the archive.
Both Chess and its bundled sjeng.ChessEngine are Intel Mac executables.

With no Vulkan driver available Chess used OpenGL. I also tested with
UseMetalRenderer set to false in com.apple.Chess.plist. Previously
there was no board window. The host could supply four samples per pixel
and Chess requested eight. Perry now checks the EGL configurations and
uses the view's pixel format when the board expands to fill the window.

On three offline launches the board appeared with all 32 pieces.
I dragged the white pawn from e2 toward e4. On release, Sjeng stopped
on the missing _dbm_open function. Chess logged executeMove and aborted
while inserting a nil object into an NSArray. I could not complete a turn.
With a Vulkan software device and the default Metal preference, the
shader compiler rejected function_constant before play began.

The Intel opengl_multisample fixture failed before the change and passed
three times afterward on Xvfb with Mesa llvmpipe. Both eight and four
requested samples yielded four in the selected format and the live
context. The opengl_layer_handoff regression test also passed.

## Playing against Sjeng in #1259

In two fresh offline sessions of Chess 3.18 on x86_64, I dragged the pawn from e2 to e4 and developed the knights from g1 to f3 and b1 to c3. Sjeng answered each move. Both logs recorded six committed moves and the board showed the resulting positions. I stopped both sessions after Black’s third reply.

Perry now exposes Darwin ndbm calls to the bundled engine. With Debian’s optional libdb1-compat installed, standalone Sjeng read the original Berkeley DB 1.85 opening book and listed move frequencies after e4. Without the library, opening the book fails with ENOSYS and Sjeng can still play in Chess’s writable application support directory. The Intel ndbm fixture passed three times with binary keys, duplicate insert, replacement, iteration, deletion and read-only reopen.

These runs used OpenGL with software rendering and Perry’s GameKit provider loaded. With the provider missing locally, the first achievement attempt crashed Chess. With it loaded, Chess handled the signed-out error and continued. Metal shader compilation still fails on the software Vulkan setup. Launching Sjeng separately without the library in a read-only resources directory also failed when it tried to create its learning file. Full games, saved games, variants and online play remain untested.
