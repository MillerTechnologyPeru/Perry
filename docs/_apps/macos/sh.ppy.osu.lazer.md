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
  - pr: 1308
    date: 2026-12-31
    perry: "5f18478e"
    platform: macos
    cpu: x86_64
    app_version: "2026.1223.1-lazer"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIO_DRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_AUDIODRIVER=dummy"
      - "ALSOFT_DRIVERS=null"
      - "OPENBLAS_NUM_THREADS=1"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: Windowed OpenGL reaches first-run setup and the main menu. The default Metal path stops at functionConstantsDictionary and gameplay remains untested.
  - pr: 1309
    date: 2026-12-31
    perry: "c5c61aae"
    platform: macos
    cpu: x86_64
    app_version: "2026.1223.1-lazer"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIO_DRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_AUDIODRIVER=dummy"
      - "ALSOFT_DRIVERS=null"
      - "OPENBLAS_NUM_THREADS=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_METAL_MAC1=1"
      - "PERRY_METAL_TRACE=1"
    level: 3
    source: body
    notes: Automatic selects Metal and reaches the guest menu with the experimental Mac GPU profile. Without that setting texture upload fails on a missing iOS helper.
  - pr: 1310
    date: 2026-12-31
    perry: "46280ea4"
    platform: macos
    cpu: x86_64
    app_version: "2026.1223.1-lazer"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIO_DRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_AUDIODRIVER=dummy"
      - "ALSOFT_DRIVERS=null"
      - "OPENBLAS_NUM_THREADS=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_METAL_MAC1=1"
      - "PERRY_METAL_TRACE=1"
    level: 3
    source: body
    notes: Bundled .NET socket calls pass two isolated TCP loopback tests. The Metal menu still opens offline. Strict loading stops at _getgrouplist.
  - pr: 1320
    date: 2026-12-31
    perry: "9251fcb8"
    platform: macos
    cpu: x86_64
    app_version: "2026.1223.1-lazer"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_AUDIO_DRIVER=dummy"
      - "LIBGL_ALWAYS_SOFTWARE=1"
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_AUDIODRIVER=dummy"
      - "ALSOFT_DRIVERS=null"
      - "OPENBLAS_NUM_THREADS=1"
      - "LP_NUM_THREADS=2"
      - "PERRY_METAL_MAC1=1"
      - "PERRY_METAL_TRACE=1"
    level: 3
    source: body
    notes: Bundled .NET group and peer lookups passed. The offline Metal menu opened and Quit exited cleanly. Strict loading stops at _lchflags.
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

### Intel graphics startup in #1308

I tested the official 2026.1223.1-lazer Intel Mac release offline in
an isolated network namespace. Build PerryAccelerate with OpenBLAS
and use the AppKit provider with `PERRY_NATIVE_FRAMEWORKS=off`. A run
with native frameworks selected stopped at the Carbon keyboard lookup
`TISCopyCurrentKeyboardLayoutInputSource`.

For the OpenGL run I created a fresh home and set these values in
`~/Library/Application Support/osu/framework.ini` before launch.

```ini
Renderer = OpenGL
WindowMode = Windowed
VolumeUniversal = 0
```

Before the vImage change the process exited 139. A .NET performance
map placed the fault in RawCachingGlyphStore.createCachedPageInfo.
The texture loader queries vImageBuffer_Init with kvImageNoAllocate.
Perry returned the total byte count, which need not be a valid
alignment. It now clears the data pointer and returns the 16-byte
alignment used for row padding. The font cache populated and the
first-run language picker rendered. Escape dismissed the setup screen.

The default Metal path is still blocked. Veldrid previously aborted
on setTextureUsage:. The selector now updates the same value as
setUsage:. Metal initialized and compiled shaders, then stopped at
the missing selector functionConstantsDictionary on _MTLFunction.

The Intel metal_texture_usage and vimage_buffer_alignment fixtures
went from exits 134 and 1 to zero in strict mode. The existing remap
and unwind checks also passed. The osu_native fixture passed in normal
mode. Strict loading of libSystem.Native.dylib still reports _connectx.

On a second OpenGL launch with the same profile I dismissed setup
and clicked the central logo. The menu showed Settings, Play, Edit,
Browse and Exit, with the guest account panel open. Both launches
used a private X11 display and software rendering. The first run
ended at the test timeout. Gameplay, audio, sign-in and online
features remain untested. Level 3.

Command-Q requested the exit confirmation dialog on the second run.
The test did not confirm it, so a clean exit is unverified.

### Intel Metal startup in #1309

The official 2026.1223.1-lazer Intel Mac build reached the guest menu
using Metal on a private X11 display with networking isolated. I kept
the AppKit provider and PerryAccelerate setup from #1308 and enabled
`PERRY_METAL_MAC1=1`. In a separate home I left the renderer on Automatic
and set these values in `~/Library/Application Support/osu/framework.ini`.

```ini
WindowMode = Windowed
VolumeUniversal = 0
```

With the same Mac GPU setting and profile, the previous Metal provider
exited 134 on the missing functionConstantsDictionary selector.

The new build without the Mac GPU setting reported iOS GPU family 3
(v3) and aborted on a missing metal_mono_workaround framework during
texture upload. The Mac archive contains no such framework. Enabling
the experimental Mac profile in the same home changed the reported
feature set to macOS GPU family 1 (v1). Escape dismissed the first-run
language picker. Clicking the logo exposed Settings, Play, Edit, Browse
and Exit. The timed test stopped after 65 seconds. Gameplay, audio,
sign-in and clean shutdown are unverified. Level 3 remains unchanged.

The Intel metal_function_dictionary fixture compiled a fragment
function with no constants. It previously aborted on the missing
selector. In strict mode the returned dictionary now has zero entries
and a missing key returns nil. The Metal texture usage and vImage
alignment fixtures passed too. None of the 19 cached shader sources
contained a function_constant declaration. The provider returns an
empty dictionary, matching Darwin Metal. Reflection for constants
in precompiled libraries remains unsupported.

### Intel native socket calls in #1310

I ran the x86_64 osu_native fixture against the official Mac app's
`Contents/MacOS/libSystem.Native.dylib` in a private network namespace
with only loopback enabled. The previous provider aborted on the first
SystemNative_Connectx call (exit 134). The updated provider passed
repeatedly (exit 0), including the earlier process ID and ICU checks.

The fixture accepts two TCP connections on 127.0.0.1. The first has no
initial data. The second supplies four bytes of idempotent data and
checks both the byte count and the payload at the peer. After each
SystemNative_Disconnect call the client no longer has a peer.

This uses ordinary connect and sendmsg. TCP Fast Open, source or
interface selection and multiple connection IDs are unsupported.
Strict loading now stops at `_getgrouplist` (exit 127).

With the same isolated, muted Metal profile as #1309 I dismissed
welcome, clicked the logo and reached the guest menu. Command-Q
opened the exit confirmation. Return accepted it and the process
exited with status 0 before the timeout. No external servers were
contacted. Sign-in, gameplay and audio remain untested. Level 3.

### Intel group and peer identity calls in #1320

I tested the x86_64 libSystem.Native.dylib bundled with osu!
2026.1223.1-lazer in an isolated network namespace. The previous
provider aborted at _getgrouplist (exit 134). The expanded osu_native
fixture now passes with the default group database and with a private
/etc/group containing two supplemental memberships for osu-fixture.

The test calls SystemNative_GetGroupList with zero capacity and retries
with space for the reported groups. For the multi-group case it also
checks a one-element buffer and the untouched following element. Darwin
returns zero on success and the count through the pointer. A separate
Intel probe verified base group 511 and supplemental groups 512 and 513.

SystemNative_GetPeerID returned the effective user of a Unix socket
pair. The invalid descriptor check preserved the output. The separate
probe also verified the peer group and failure on an unconnected
socket. The system fixture passed in strict mode with the existing
local peer options. The bundled library's strict load now stops at
_lchflags (exit 127).

Without PERRY_NATIVE_FRAMEWORKS=off the app aborted during keyboard
layout lookup. The offline GUI retest used the same muted Metal
profile and AppKit provider setting as #1310.
The guest menu and the account panel appeared. Command-Q displayed
the exit confirmation and Return closed the app with status 0.
No credentials were entered. Gameplay, sign-in and audio remain
untested. Level 3 remains unchanged.
