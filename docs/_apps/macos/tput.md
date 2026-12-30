---
name: ncurses
executable: "tput"
platform: macos
kind: tool
developer: Thomas E. Dickey
reports:
  - pr: 1106
    date: 2026-12-30
    perry: "cea36928"
    platform: macos
    cpu: x86_64
    app_version: "6.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1024x650"
    env:
      - "LC_ALL=C"
      - "TERM=xterm-256color"
      - "TERMINFO=/opt/local/share/terminfo"
      - "DYLD_LIBRARY_PATH=/opt/local/lib"
    level: 4
    source: body
    notes: Seven Intel utilities load in strict mode. The compiled xterm description retained extended capabilities, tput displayed colors and tset identified the terminal.
---

I mounted the signed MacPorts Sonoma x86_64 package for ncurses 6.6
at /opt/local in an offline container. In xterm, clear, infocmp, tabs,
tic, toe, tput and tset each reported ncurses 6.6.20251230 under
`perry --strict`. The previous build stopped at the mbtowc import
when loading libncurses.6.dylib.

I ran each ncurses command below through Perry in the same directory.

```sh
infocmp -x -1 xterm-256color > source
tic -x -o compiled source
TERMINFO="$PWD/compiled" infocmp -x -1 xterm-256color > restored
```

All 288 lines after the source path comment matched. Without -x, tic
omitted the meml and memu capabilities. The packaged database listed
1,861 entries with toe. The tset -q query returned xterm-256color.
The tput colors query returned 256, and setaf displayed nine colors.
The cursor command tput cup 4 9 produced ESC [ 5 ; 1 0 H.

This report covers the command-line utilities. I did not test a
full-screen application linked to this build.
