# Perry for Steam Play

Perry runs the Mac versions of Steam games on Linux. Steam Runtime 4.0
(steamrt4, Debian 13) supplies the common Linux libraries and graphics
drivers. Steam downloads the game's Mac depots and the required runtime
when you select the compatibility tool.

## Installing

1. Download the Perry release archive corresponding to your Linux
   architecture (`uname -m` reports `x86_64` for AMD64 and `aarch64` for ARM64).
2. Verify the download with the release's `SHA256SUMS`.
3. Extract the archive to the compatibility tools directory belonging to
   your Steam installation, commonly `~/.steam/root/compatibilitytools.d/`
   or `~/.local/share/Steam/compatibilitytools.d/`.
4. Fully quit and restart Steam. In the game's Properties, select
   Compatibility and force the versioned Perry tool.
5. Launch the game. Perry stores game-specific data in
   `steamapps/compatdata/<AppID>/perry` and writes diagnostics to
   `steamapps/compatdata/<AppID>/perry.log`.

Versioned tool directories can coexist. Selecting an older tool version
uses the same Steam compatibility data. A game may require additional
Perry compatibility work.

## ARM64 and Intel games

The ARM64 tool prefers native ARM64 Mach-O slices. For an Intel game it uses
the bundled AMD64 and i386 Perry binaries with FEX. Install Steam's FEX tool
(AppID 3127680) or a supported system FEX emulator. Perry discovers FEX on
PATH and in the Steam libraries. Set `PERRY_FEX` to the full path of FEX or
FEXInterpreter to select a particular installation. Configure the FEX x86
root filesystem with both AMD64 and i386 Steam Runtime 4 libraries, using
FEX's configuration or `FEX_ROOTFS`. When running an
Intel Steam client under FEX, the AMD64 Perry archive is the alternative
installation path.

For an i386 game the tool has FEX run OpenGL in the host's library when the
FEX installation includes its GL libraries, as Steam's does, so the ARM GPU's
own driver draws it. FEX forwards GLX but not EGL, so the game then runs on
X11 (or Xwayland). Set `FEX_THUNKCONFIG` to choose FEX's forwarding yourself;
an empty value turns it off.

Steam Runtime 4 AppIDs are 4183110 (AMD64/i386) and 4185400 (ARM64).
The Intel payload needs an architecture-matched Linux Steam client API
library and FEX graphics/IPC integration for a signed-in native ARM64 Steam
client. Client integration and real-game results are recorded in the app
compatibility database as they are tested. The archives contain neither
game depots nor Steam account data.

## Building locally

The release CI builds native Perry in the repository's Docker image,
builds the i386 SDK and providers on AMD64, and packages the matching Darwin
Swift runtime overlays. The pinned Steam Runtime 4 platform's filesystem
manifest determines which additional Linux libraries Perry ships.
`Scripts/package-steam-tool.py --help` lists the staging inputs.
`Scripts/install-steam-tool.sh` uses that same packaging entry point with
a local build. For ARM64, provide the unpacked same-revision AMD64 payload
in `INTEL_PAYLOAD`. Build paths and the Docker image can be overridden
with `BUILD`, `SWIFT_RUNTIME`, `PERRY_IMAGE`, `I386_BUILD` and
`I386_SYSROOT`.

Packages are intended for the native desktop Steam client. Flatpak testing
and SteamOS hardware-specific compatibility are tracked separately.
