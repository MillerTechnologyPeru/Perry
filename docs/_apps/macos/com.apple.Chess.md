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
