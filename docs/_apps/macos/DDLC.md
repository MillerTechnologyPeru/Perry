---
name: Doki Doki Literature Club (DDLC)
# Info.plist omits CFBundleIdentifier. Use CFBundleExecutable for the database key.
bundle_id: "DDLC"
platform: macos
kind: game
developer: Team Salvato
reports:
  - pr: 1167
    date: 2026-12-30
    perry: "382c1880"
    platform: macos
    cpu: x86_64
    app_version: "1.1.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    args: ["-EO", "/tmp/DDLC.app/Contents/Resources/autorun/DDLC.py"]
    env:
      - "PERRY_OS_VERSION=14.5"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "RENPY_RENDERER=sw"
      - "RENPY_DISABLE_SOUND=1"
      - "SDL_AUDIODRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 4
    source: body
    notes: The Intel Ren'Py executable ran the opening scene. Mouse clicks opened New Game, the name field accepted typing and Space advanced the dialogue. Saving to the first slot and loading it restored the scene and dialogue. Audio, later chapters and saves across restarts remain untested.
---

The bundle launcher is a shell script. Its Darwin branch runs
`Contents/MacOS/lib/darwin-x86_64/DDLC` with the arguments above.
`bash Scripts/test-ddlc.sh .build/debug/perry /path/to/DDLC.app` checks
the first two warning screens offline with a disposable profile and an
overlay for writes to the game directory.
