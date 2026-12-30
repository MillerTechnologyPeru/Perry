---
name: "osu!"
bundle_id: "sh.ppy.osu.lazer"
platform: macos
kind: game
developer: ppy
reports:
  - pr: 1159
    date: 2026-12-30
    perry: "fadb246b"
    platform: macos
    cpu: x86_64
    app_version: "2026.1223.1-lazer"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIO_DRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: CoreCLR now creates the extended writable view. Startup still crashes at address zero before a window appears.
  - pr: 1160
    date: 2026-12-30
    perry: "94cac5dd"
    platform: macos
    cpu: x86_64
    app_version: "2026.1223.1-lazer"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_TRACE=load"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIO_DRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: The bundled native library and ICU locale lookups work. Startup still crashes before a window opens.
---

### Intel launch

I verified the SHA-256 digest of osu.app.Intel.zip from the
[official release](https://github.com/ppy/osu/releases/tag/2026.1223.1-lazer).
The bundle reports only `lazer` and `0.0`, so the version above comes
from the release tag. [Darling](https://appdb.darlinghq.org/software/osu)
lists that version too. I ran the x86_64 executable with an isolated
home and no network.

The bundled CoreCLR 10.0.16 aborted when creating a writable view
over two executable pages. The first already had shared backing and
the adjacent page was private. The Intel fixture in
`Tests/Fixtures/osu_vm_remap.c` failed at the same extension step.
After the fix, writes to the extended view reached the original pages
and the earlier alias. A range with different protections was rejected.

The game now stops with signal 11 at a null instruction pointer. In
a separate run with `DOTNET_ReadyToRun=0` and `DOTNET_PerfMapEnabled=1`,
the first managed return address mapped to
`Interop+Globalization.GetLocaleName`. No game window appeared.
Gameplay and audio remain untested.


### Native library and locale lookup

The loader previously treated the bundled `libSystem.Native.dylib` as
a version of Apple's libSystem. Loading the actual library exposed
a missing ICU lookup for `u_charsToUChars`. Perry now resolves the
unversioned C names through the host ICU libraries.

I ran the Intel fixture `Tests/Fixtures/osu_native.c` with the absolute
path to the game's `Contents/MacOS/libSystem.Native.dylib`. It exited
with code 3 before the loader fix and 5 before the ICU fix. With both
changes it passed the process ID, UTF-16 conversion and locale checks.
A separate lookup test resolved 108 ICU names from the bundled
globalization library. Only the fixture's subset was exercised directly.

The offline game still exited with signal 11 before displaying a window.
With `DOTNET_ReadyToRun=0`, the managed stack included
`osu.Desktop.Program.Main` and reported an unhandled
`ArgumentNullException` at `System.Threading.Monitor.Enter`.
