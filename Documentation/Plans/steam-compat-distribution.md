# Steam compatibility tool distribution

Status — implementation in progress. Baseline is Perry `0b82bdc50` on `master`.

## Goal

Publish installable Perry Steam Play compatibility tools for native Linux amd64 and arm64. A player should install a release archive, select Perry in a game's Steam compatibility settings, and let Steam obtain the macOS build and launch it using their existing account and game license. The amd64 archive includes i386 Perry for older Intel Mac games. The arm64 archive runs Apple-silicon Mach-O games using native arm64 Perry and Intel Mach-O games using the amd64/i386 Linux Perry payload under FEX.

The initial release is accepted when Age of Empires II: Definitive Edition opens its functioning Feral web launcher on arm64, and Batman: Arkham Asylum GOTY and Bejeweled 3 reach gameplay using i386 Perry on both an amd64 host and an arm64 host with FEX. AoE II DE gameplay remains a later compatibility milestone.

Use the Dell OptiPlex 7020 for amd64 acceptance and the Lenovo Duet 3 for arm64 acceptance. Both have an existing Steam installation. Verify the Duet’s native Steam client, kernel page size, FEX configuration, and runtime selection, then install the ARM64 archive alongside its existing compatibility tools. Run the licensed Mac builds through Steam on each device.

## Runtime and architecture decisions

Use **Steam Linux Runtime 4.0 (`steamrt4`)**, based on Debian 13 (trixie), for both archives. This aligns with the existing `swift:6.4.3-trixie` build image and i386 sysroot. Valve recommends runtime 4 for new Linux titles and Proton 11 uses it. The older sniper runtime is Debian 11, so supporting it would require a distinct older-ABI build and library stack. The Ubuntu 24.04 GitHub runners remain the hosts for the build containers. Debian 13 is the initial desktop test system, and SteamOS is a second runtime/driver integration target. Steam's container provides the user-space baseline across host distributions. [Valve runtime overview](https://github.com/ValveSoftware/steam-runtime) · [Runtime ABI bases](https://github.com/ValveSoftware/steam-runtime/blob/master/doc/goals.md)

| Archive | Linux host and client | Guest Mach-O | Required runtime AppID |
| --- | --- | --- | --- |
| `Perry-<version>-linux-amd64.tar.xz` | amd64 Steam, with i386 support | x86_64 and i386 | `4183110` |
| `Perry-<version>-linux-arm64.tar.xz` | Native arm64 Steam, native ARM Steamworks client | arm64 | `4185400` |
| Same arm64 archive, Intel execution path | Native arm64 Steam and FEX | x86_64 and i386 translated by FEX | `4183110` guest runtime; verify Steam FEX/pressure-vessel layering on the target client |

Valve publishes both a combined amd64/i386 SDK sysroot and an arm64 SDK sysroot. Build against and pin a tested SDK snapshot and OCI digest from `registry.gitlab.steamos.cloud/steamrt/steamrt4/sdk` (amd64) and `registry.gitlab.steamos.cloud/steamrt/steamrt4/sdk/arm64` (arm64). The [Valve image index](https://repo.steampowered.com/steamrt4/images/) and [example SDK snapshot](https://repo.steampowered.com/steamrt4/images/4.0.20261007.263973/?C=M&O=D) establish availability. Valve's Proton manifests provide the correct runtime IDs for [amd64](https://github.com/ValveSoftware/Proton/blob/proton_11.0/toolmanifest_x86_64.vdf) and [arm64](https://github.com/ValveSoftware/Proton/blob/proton_11.0/toolmanifest_arm64.vdf). The first build milestone starts with SDK snapshot `4.0.20261007.263973`. Registry manifest inspection confirmed the following architecture-specific digests. Compiler and package compatibility are still to be tested.

| SDK architecture | Verified image digest |
| --- | --- |
| amd64 | `sha256:07ebf46a62f722ccc3d99eb736584006070765d969e264e952d418a2c79c077b` |
| arm64 | `sha256:4db976e291fccb9ec32ec7b5773c13374a41b20429d0e283dfb04ed22cb917a0` |

The OptiPlex already has runtime 4 version `4.0.20261021.265997`. Its installed files and `usr-mtree.txt.gz` confirm both ELF classes, both copies of SDL3, and GLIBC symbol versions through `2.41` in both libc libraries. Some required libraries, including WPE WebKit and GStreamer, are absent from the runtime's manifest. Treat the runtime as a verified base and package the additional dependency closure.

### Intel games on ARM64

Use FEX user-mode emulation of **Linux ELF Perry and its Intel providers**. Keep native arm64 Perry for arm64 Mac apps. FEX translates both 32-bit and 64-bit Intel code, and Valve documents the use of native GPU API forwarding on Steam Frame. The two target Intel games have an i386 Mach-O executable, so their execution path must launch the i386 Linux loader inside the x86 environment. Reuse the optimized amd64 and i386 payloads already built by CI. [FEX project](https://github.com/FEX-Emu/FEX) · [Valve Steam Frame compatibility documentation](https://partner.steamgames.com/doc/steamhardware/steamframe/compatibility)

The preferred path keeps Steam native on arm64. Determine whether Steam automatically layers Valve's FEX tool (AppID `3127680`) over a custom Intel Perry tool with runtime `4183110`. Verify the actual interpreter, guest root filesystem and pressure-vessel graphics/IPC configuration. Use that path when supported. Otherwise provide an explicit FEX launcher with a supported FEX installation and matching amd64/i386 guest root filesystem based on trixie. Test whether the native client supplies a usable architecture-matched `steamclient.so` for an Intel game. If the native-client launch fails at Steamworks, investigate Valve's FEX integration and use the existing amd64 archive with an x86 Steam client running under FEX as a fallback to validate gameplay; document the Steam client mode for each result. A native ARM64 library cannot be loaded by the i386 process. [Valve FEX depot metadata](https://steamdb.info/app/3127680/depots/) · [FEX Steam instructions](https://wiki.fex-emu.com/index.php/Steam)

The current Perry loader dispatches armv7 on arm64 and i386 on amd64. Add architecture-aware selection in the Steam launcher before invoking Perry. When a universal binary provides a runnable native arm64 slice, prefer native execution. Otherwise choose the appropriate Intel loader and FEX environment, including for a launch script's child executable. The existing box86 compatibility report establishes a baseline for Bejeweled 3 on ARM; the release uses FEX. [Loader](../../Sources/PerryLoader/main.c) · [Existing ARM legacy-game packaging](../../Packaging/shared/box86/README.md)

## Game evidence and acceptance

| Game | Steam AppID and relevant macOS depot(s) | Architecture evidence | Required result |
| --- | --- | --- | --- |
| Age of Empires II: Definitive Edition | `813780`, executable depot `1022228` plus applicable content/language depots | Official Mac requirements specify Apple silicon and macOS 15.7; prior Perry tests used the Feral arm64 build. No supported Intel Mac build is advertised. Inspect `CFBundleExecutable` and all Mach-O slices on the ARM test device before the run. | Steam-authorized Feral web launcher displays its contents, responds to controls and closes cleanly; gameplay is tracked separately |
| Batman: Arkham Asylum GOTY | `35140`, app `35147`, data `35146` and applicable language depot | Local Steam-downloaded main executable verified with `file` as thin Mach-O i386; its Steam API dylib is universal i386/x86_64. | Steam check, launcher, intro, 3D level with sound/input, save/reopen, clean exit on amd64 and arm64/FEX |
| Bejeweled 3 | `78000`, English Mac content `78011` (locale alternatives available) | Local Steam-downloaded main executable verified as thin Mach-O i386; supplied Steam API library contains i386. | Menu, Classic board, level transition, sound/input and persistent score or progress, Steam session, clean exit on amd64 and arm64/FEX |

Sources — [AoE II DE store requirements](https://store.steampowered.com/app/813780/Age_of_Empires_II__Definitive_Edition/), [publisher announcement](https://support.ageofempires.com/hc/en-us/articles/360050470032-Age-of-Empires-II-Definitive-Edition-coming-to-Mac), [Mac executable depot](https://steamdb.info/depot/1022228/), [Batman depots](https://steamdb.info/app/35140/depots/), [Bejeweled depots](https://steamdb.info/app/78000/depots/).

The AoE II DE Mac executable is on the ARM test setup according to earlier reports; its current complete slice list has not been checked in this worktree. The Steam Windows edition is a separate build and the old AoE II installer in Downloads is unrelated to the Definitive Edition. The plan treats AoE II DE as arm64-only unless examination of the current macOS depot finds an Intel slice.

Existing compatibility records provide the baseline for regression testing.

- [AoE II DE](../../docs/_apps/macos/com.feralinteractive.ageofempires2.md) reached the Feral launcher and game window on Debian arm64. On the Duet 3 it initialized graphics and produced about 9 FPS with a black window. Metal presentation and memory use on an 8 GB device remain gameplay blockers. Restore the working web launcher first. Full gameplay, Metal presentation and performance on the Duet 3 are subsequent compatibility work.
- [Batman](../../docs/_apps/macos/com.feralinteractive.bmaa.md) reached gameplay with lighting and sound at about 38 FPS on the OptiPlex. Restore this result through Steam's actual installed tool on amd64 and test the same gameplay workflow under FEX on arm64.
- [Bejeweled 3](../../docs/_apps/macos/com.popcap.Bejeweled3.md) reached 60 FPS on the OptiPlex with Steam running, using its [packaging launcher](../../Packaging/macos/com.popcap.Bejeweled3/linux/run.sh). Verify the Steam compatibility tool reaches the same gameplay result on amd64 and arm64/FEX. Retain explicit compatibility settings where these reports document a need for them and disclose missing APIs in the report.

## Current implementation and gaps

- [Steam/compatibilitytool.vdf](../../Steam/compatibilitytool.vdf) already declares a macOS-to-Linux tool, and [Steam/perry-steam](../../Steam/perry-steam) handles launch verbs, game-scoped compatdata and logging. The current tool manifest lacks a required runtime ID. The launcher enables both diagnostic continue modes globally. Its preload shim handles some Unix launch scripts.
- [Scripts/install-steam-tool.sh](../../Scripts/install-steam-tool.sh) assembles a local x86_64 build with optional i386 providers and Swift libraries. It depends on a locally available Docker image and build directories, checks unresolved dependencies using host `ldd`, and only warns about incomplete dependency closure. It does not produce a portable release. Its copy list skips `libmetal2vulkan.so` (the current pattern is `libperry-*.so*`) and the `perry-shader-prepare` executable. The existing installed local Perry folder contains both ELF architectures, but its manifest still lacks `require_tool_appid`.
- [CI](../../.github/workflows/test.yml) already builds Darwin Swift runtimes and framework overlays for both architectures, tests both Linux architectures in Docker, and runs an arm64 release build. The x86 debug job calls the i386 SDK with `--sysroot-only` and builds C parts. It lacks a full i386 Swift provider build and a required gate for Steam packaging. `Scripts/build-i386-sdk.sh` currently defaults its source tag to `swift-6.4.2-RELEASE` while `Dockerfile` uses Swift 6.4.3. Align and prove the exact compiler/runtime pair.
- [Steam API bridge](../../Sources/PerrySteamAPI/provider.c) already looks for `sdk32`, `sdk64` or `sdkarm64` for the calling architecture, or accepts `PERRY_STEAMCLIENT`. Games' real Steam sessions, ownership and interfaces must continue through this provider. Verify that pressure-vessel exposes the correct client's libraries and IPC even when Perry changes `HOME` to the game's container.

## Implementation phases

### 1. Pin the Steam-compatible build environment

- [ ] Build a release variant of the current [Dockerfile](../../Dockerfile), using Valve's pinned SDK as the base, installing the pinned Swift toolchain and Perry's existing native dependency set. Reuse existing source versions and build steps. If the official Swift toolchain cannot be installed directly in that SDK, build in the pinned trixie image against the SDK sysroot and run the same ABI and closure checks inside runtime 4. Select one reproducible approach after that probe.
- [ ] Test the selected compiler, clang/lld version, pkg-config paths, both Linux ELF architectures and GLIBC/GLIBCXX symbol requirements against the pinned runtime. Check ARMv8.0 portability of Perry-built runtime code; test ARMv8.2 hardware with the existing instruction-rewriting support for guest code.
- [ ] Set a common i386 SDK source/toolchain version and cache the completed sysroot, accounting for its existing ~15 GB build requirement. Cache by architecture, SDK digest, exact Swift version and hashes of SDK/sysroot scripts, package versions and patches. Run cross builds from clean caches at least once.

### 2. Build the complete native and i386 payloads in CI

- [ ] Extend `.github/workflows/test.yml` or factor a reusable build workflow so amd64 and arm64 both have optimized release builds and the same architecture-correct macOS Swift runtime/overlay artifacts. Run release fixtures on both architectures. Keep the current fast C-only i386 test lane for normal feedback.
- [ ] Add a full i386 release job on amd64 with the full `build-i386-sdk.sh`, `build-i386-sysroot.sh`, the C loader/system/GL/QuickTime/AudioToolbox scripts and `build-i386-swiftpm.sh` for the complete supported i386 provider set. At minimum include Objective-C, Foundation, AppKit, CoreGraphics, QuartzCore, Carbon, libdispatch, C++ and Steam API plus the media, web and other providers found from the two games' dependency/import reports. Build any special i386 C++ ABI dependencies consistently. Cache the SDK; rebuild Perry products from the tested commit. Fail if required products or `Perrysteam_api` are absent. Export the exact same tested amd64/i386 binaries to the arm64 packaging job as FEX payloads.
- [ ] Promote key graphical, audio and ObjC i386 fixtures to mandatory packaged smoke tests. Retain `PERRY_REQUIRE_I386=1` and extend coverage beyond the existing C-only lane. Keep the armv7, PPC and iOS CI lanes as existing tests for their respective features. Add an ARM64/FEX smoke lane using pinned FEX and its matching x86 rootfs, running the packaged i386 loader, Objective-C/audio fixtures and a graphical fixture. Test x86_64 launch dispatch as well; use an ARM64 runner with working FEX JIT and user namespaces or a self-hosted runner if necessary.
- [ ] Give packaging jobs same-commit artifacts from these build jobs. Require the expected Darwin runtime for the published payload; the current test CI may tolerate an optional missing overlay, which would make distribution incomplete. Trigger package smoke on relevant PRs and master. Publish on release tags or a dispatch intended for publishing a release. Reuse the build artifacts to avoid compiling the same release twice.

### 3. Assemble a relocatable Steam payload

- [ ] Split assembly from installation in `Scripts/install-steam-tool.sh`. Add a non-interactive packaging entry point (for example `Scripts/package-steam-tool.sh`) with explicit architecture, version, build/artifact directories and output. Keep the existing installer as a wrapper over the same layout. Preserve modes and symlinks, record the revision and refuse incomplete packages.
- [ ] Package `perry`, `perry-shader-prepare`, the provider libraries, the appropriate compiled native Linux Swift libraries and Darwin Swift overlays, and all redistributable native libraries Perry actually uses. Include `libmetal2vulkan.so` and its ABI-compatible runtime, and the launch shim for the native host. On amd64 include `bin32/perry32` and its i386 loader, complete providers and corresponding i386 Swift and private libraries. On arm64 include native arm64 binaries plus the same separately isolated Intel `bin` and `bin32` trees and their Intel Darwin overlays for FEX. Select a pinned or Steam-provided supported FEX build and rootfs, documenting installation independently if Steam does not provide them. Keep each process and its libraries architecture-consistent.
- [ ] Establish a per-architecture allowlist and dependency inventory. Check ELF `DT_NEEDED` closure and symbol versions recursively in the matching **clean Steam Runtime 4 container**, then exercise runtime-loaded components. `ldd` in the build image can hide missing dependencies. Include the GStreamer plugin/scanner set, WPE WebKit and its web/network helpers, JavaScriptCore, custom C++/SQLite and other foreign libraries where needed. Determine helper paths such as GStreamer plugin location relative to the installed tool; rebuild or patch absolute build runpaths with `$ORIGIN` using a supported ELF tool. Supply only runtime-missing libraries; use the runtime glibc/ELF interpreter and the graphics drivers imported by pressure-vessel for the host GPU. For i386 use its runtime's matching interpreter and libc together, verified by a live 32-bit smoke. On FEX validate the guest amd64/i386 dependencies and native graphics/audio forwarding, with particular attention to 32-bit OpenGL and address-space requirements of perry32. Preserve the native driver stack and prove accelerated rendering; software mode may be used for CI fixtures. Avoid shipping a private replacement for the host graphics driver stack.
- [ ] Include version/build manifest, license notices and corresponding source or source availability required by redistributed components. Include metal2vulkan's pinned source and notices as a distinct dynamically loaded LGPL library. Record components, source revisions and provenance (run `Scripts/check-runtime-provenance.sh` for the Mach-O runtime). Keep game files, Valve client binaries, Apple system frameworks and user/account data out of the distributable. Steam installs the relevant runtime and game depots to each player's library.

Example layout of an extracted release directory:

```text
Perry-<version>-amd64/
  compatibilitytool.vdf
  toolmanifest.vdf
  perry-steam
  version
  build-info.json
  LICENSE
  licenses/
  bin/                perry, helpers, native provider and runtime libraries
  bin32/              i386 loader, providers and runtime (amd64 archive)
  x86/                Intel bin, bin32 and swift-runtime (arm64 archive)
  swift-runtime/      platform-specific Darwin Swift libraries and overlays
  libexec/            private media/web helpers where required
  share/              runtime resources and notices where required
```

### 4. Complete Steam launch integration

- [ ] Generate manifests per architecture. Keep `from_oslist` set to `macos` and `to_oslist` to `linux`; give releases an architecture/version-specific internal name and readable display name. Set `require_tool_appid` to the matching runtime and use a distinct `compatmanager_layer_name` of `perry`. The arm64 distribution may register a native Perry entry and a Perry Intel via FEX entry if Steam needs separate manifests to choose the respective runtime layers; share the package and compatdata paths. Preserve `commandline` with `%verb%`; implement only the session/reaper semantics the tested Steam client needs. Confirm exact client behavior in a launch trace before including `use_sessions`.
- [ ] Harden `Steam/perry-steam` for actual Steam command lines (including separators, quoted paths, bundle paths, Mach-O executables and documented launch scripts), supported verbs, architecture errors, exit/signal handling and helper lifetime. Make launch scripts from either client work with the shim and avoid leaking its preload into the child game. Ensure the 32-bit handoff preserves the game ID, compatibility data and working directory. Default to strict missing API behavior for new games once viable; preserve documented per-game behavior for the existing legacy games, with an opt-in diagnostic mode and log distinction. Keep game-specific changes small and driven by measured failures.
- [ ] Verify the actual installed tool is recognized by Steam and selection downloads the expected **macOS** depots using Steam's content log. Check `SteamAppId`, `SteamGameId`, `STEAM_COMPAT_DATA_PATH`, `STEAM_COMPAT_INSTALL_PATH` and Steam's selected runtime. Test user libraries on a separate mount, paths with spaces, Steam's Stop button and restart. Verify `sdk32`/`sdk64`/`sdkarm64` matches the game process ELF architecture and Steam API initialization succeeds through the real running Linux client. Test the native arm64 Steam session and the x86-client FEX fallback as separate configurations. Verify FEX preserves the same app IDs, Steam IPC, compatdata path, library mounts and signed-in client ownership/session. Resolve guest-app save paths and shader cache through compatdata so package upgrades preserve them.
- [ ] Run CI smoke tests on the unpacked archive through the runtime entry point, with redistributable Mach-O fixtures and fake command/Steam-session tests covering quoting, 32-bit dispatch, return codes, wrong architecture and missing dependencies. Run a graphical fixture with software rendering in CI, including through FEX on arm64. Real Steam account and game tests run on the maintainer devices outside untrusted PR workflows; no game library or credentials are CI artifacts.

### 5. Distribute and verify a release

- [ ] Produce both `tar.xz` files plus `SHA256SUMS`, component/build metadata and optional separate debug-symbol archives. Check archive content, architecture, relative paths and executable modes before uploading. Publish the files as ordinary GitHub Release assets tagged with the exact tested commit. Current Perry release `0.6.0` has no binary assets, so add a release job with narrowly scoped `contents: write` permission only for trusted publication. Retain PR artifacts for testing, and use predictable archive names for future download managers.
- [ ] Document installation in `README.md` and `Steam/README.md`. A native Steam user chooses the archive matching `uname -m`, verifies the checksum, extracts its top-level tool directory under `~/.steam/root/compatibilitytools.d/` (or the active Steam data directory), fully restarts Steam and selects the tool per game in Properties → Compatibility. Steam fetches the required runtime along with the selected game's licensed Mac depots. Document how to select native ARM64 or Intel via FEX, the supported guest runtime and any necessary FEX setup. Verify both tool entries appear where separate manifests are used. Verify updates and rollback by installing versioned tools side by side. Flatpak uses its own Steam data directory and additional sandbox/driver checks; test separately before advertising Flatpak support. Consider ProtonUp-Qt integration and a Flatpak extension after the archive format is stable. Official Steam delivery through SteamPipe would require a Valve-approved tool app and is a follow-up distribution channel. [Valve local tool installation](https://github.com/ValveSoftware/Proton) · [GE-Proton release workflow precedent](https://github.com/GloriousEggroll/proton-ge-custom) · [Example Flatpak extension](https://github.com/flathub/com.valvesoftware.Steam.CompatibilityTool.Proton-GE/blob/master/com.valvesoftware.Steam.CompatibilityTool.Proton.yml)
- [ ] Install the exact release archives on fresh test environments. Run the acceptance game workflows above on the OptiPlex and the Duet 3, including both Intel games under FEX on the Duet 3, collect screenshots and game/runtime build identifiers, and update the existing app database reports with packaging, environment, graphics/performance and remaining limitations. Include a Deck/SteamOS amd64 smoke and a native arm64 SteamOS or ARM Linux smoke to validate graphics and client integration. Report AoE II DE as launcher-compatible for the initial package and record remaining gameplay limitations. Verify the launcher contents render and its controls respond. Publish tested status per title and architecture.

## Implementation checkpoints

The initial implementation stages AMD64, i386 and ARM64 ELF payloads and uses
the pinned Steam Runtime 4 platform file inventory for dependency selection.
CI packages both optimized Linux builds, checks them from the pinned runtime,
and combines the tested Intel tree with ARM64. The Steam launcher dispatch
tests cover thin and universal Mach-O headers, native and FEX selection,
arguments containing spaces, propagation of the loader exit status, and
architecture-matched Steam client discovery.

A local preflight on the OptiPlex used earlier provider binaries with the new
dependency staging code. Steam Runtime 4 (4.0.20261021.265997) resolved all
staged AMD64 and i386 ELF dependencies. The i386 C, system, legacy Objective-C,
audio and window fixtures passed. The native Menagerie and Gossamer fixtures
passed, including Gossamer's JavaScript evaluations and red-pixel snapshot
with the nested WebKit sandbox enabled. The package carries the sandbox
helpers and preserves required Steam Runtime library and audio mounts.

The earlier provider binaries are a diagnostic baseline. Current-revision
release artifacts and the ARM64 FEX execution tests remain required.

Real-game and clean-client results are pending. Record those results in the
corresponding app compatibility reports after the packaged runtime tests pass.

## Completion criteria

Both archives install into a clean Steam client and use their declared runtimes. The amd64 archive includes the full i386 provider payload; the arm64 archive supports native ARM64 and Intel execution through FEX with the packaged Intel payload. Required CI tests and artifact dependency/architecture checks pass. Steam acquires and starts the correct Mac builds, Steam API initialization uses the genuine client, and Batman and Bejeweled 3 complete the specified gameplay/save workflows on amd64 and arm64/FEX with recorded evidence. AoE II DE opens its functioning Feral web launcher on arm64. Package upgrades preserve saves and launch data. Full AoE II DE gameplay is a follow-up milestone.
