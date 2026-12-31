# Perry

<img width="512" height="512" alt="image" src="https://github.com/user-attachments/assets/c344e6fe-ffd1-4a93-a661-b2754f971134" />
 
Run iOS and macOS apps on Linux and Android, natively.
 
Perry loads prebuilt Mach-O binaries into a Linux process and binds their
imports to Linux shared libraries ("providers") that implement Apple's
libraries and frameworks behind the Darwin ABI. There is no CPU emulation
and no Darwin kernel layer: an app's own code runs on the host CPU, and
everything it calls is ordinary Linux code, mostly written in Swift.
 
> Frameworks are Linux ELF code; only the ABI boundary is Darwin.

Discord: https://discord.gg/eNJhAapWhg
 
## Steam compatibility tool

See [Steam installation and distribution](Steam/README.md) for the AMD64 and ARM64 packages, runtime requirements and FEX setup.

## What runs
 
| Mach-O binary | Linux host | Loader | Notes |
| --- | --- | --- | --- |
| arm64 iOS and macOS | arm64 | `perry` | C, Objective-C, C++, Swift and SwiftUI |
| armv7 and armv6 iOS | arm64 with AArch32 at EL0 | `perry32` | C, Objective-C and C++; iOS 2 through 10; no Swift |
| x86_64 macOS | x86_64 | `perry` | AppKit apps and games |
| i386 macOS | x86_64 | `perry32` | Cocoa, Carbon and QuickTime era apps and games |
| ppc macOS | 32-bit PowerPC, G4 or later | `perry` | Mac OS X 10.3 to 10.5 Cocoa and Carbon apps |
 
`perry` reads a program's architectures and hands 32-bit ones to `perry32`
(beside it, or at `$PERRY32`). arm64e and FairPlay-encrypted (`cryptid != 0`)
binaries are rejected with a clear error; Perry runs unencrypted Mach-O apps
and executables only.

The [compatibility database](https://millertechnologyperu.github.io/Perry/compatibility/)
lists the apps and games tested so far and how far each one gets.
 
## Frameworks
 
Providers are named by convention: `UIKit.framework/UIKit` maps to
`libPerryUIKit.so`, `/usr/lib/libSystem.B.dylib` to `libPerrySystem.so`.
 
| Area | Provided | Built on |
| --- | --- | --- |
| System | libSystem, libobjc, libdispatch, libc++, CommonCrypto, libcompression, unified logging, Mach ports | glibc, Linux libdispatch, LLVM libc++ built as Apple's, OpenSSL |
| Foundation | Foundation and CoreFoundation, toll-free bridged; CFNetwork and `NSURLSession`; Bonjour | swift-foundation, ICU, swift-corelibs `URLSession` over libcurl, Avahi |
| Network | Network.framework: `NWConnection`, `NWListener` and connection groups over TCP, UDP, TLS and WebSocket, framers, paths, reports | Linux sockets and epoll; TLS through Secure Transport's OpenSSL |
| Swift | Swift apps; Combine; SwiftUI; CryptoKit, WidgetKit, ActivityKit, AppIntents, StoreKit, WeatherKit and other Swift-only frameworks | OpenCombine, OpenSwiftUI |
| UIKit | Views, controls, Auto Layout, storyboards and nibs, table and collection views (compositional layouts, diffable data sources), navigation, search, text, scroll physics, touch, keyboard and game pad input | QuartzCore compositor on SDL3 |
| AppKit | Windows, menus, nibs (keyed, NIBArchive and typedstream), documents, bindings, tables and outlines, toolbars, text views, Auto Layout; Carbon, QuickTime and AGL for pre-Cocoa games | The same compositor on SDL3 |
| Graphics | CoreGraphics, CoreText, CoreImage, ImageIO, QuartzCore, asset catalogs, SF Symbols | Silica over Cairo, FreeType, Fontconfig, libpng, libjpeg-turbo, giflib, libwebp, libheif |
| GPU | OpenGL ES 1, 2 and 3, desktop OpenGL, GLKit; Metal and MetalKit; SceneKit, SpriteKit and GameplayKit, in iOS and Mac apps; OpenCL | The host's GL drivers; Vulkan through metal2vulkan; swift-sprite for SpriteKit's physics and particles |
| Media | AVFoundation, AVKit, AudioToolbox, CoreAudio, OpenAL, MediaPlayer, VideoToolbox, CoreMedia, CoreVideo | GStreamer, OpenAL Soft |
| Web | `WKWebView`, `SFSafariViewController`, `ASWebAuthenticationSession`; JavaScriptCore | WPE WebKit, WebKitGTK's JavaScriptCore |
| Data | Core Data, SQLite, libxml2, zlib, bzip2, Expat, xar, iconv | CoreModel, and Linux's builds of the same libraries behind ABI thunks |
| Security | Keychain, keys, certificates, trust evaluation, Secure Transport, LocalAuthentication | swift-crypto, swift-certificates |
| Location and maps | CoreLocation, MapKit on iOS and macOS, SwiftUI `Map` | GeoClue, MapLibre |
| Devices | CoreBluetooth, GameController (MFi), IOKit's HID manager, CoreTelephony, SystemConfiguration | BlueZ over D-Bus, SDL3 |
| Services | GameKit, StoreKit, CloudKit, UserNotifications, CoreSpotlight, Intents, CallKit, PushKit, CarPlay, WatchConnectivity and others | Local stand-ins: no Apple account, store or push service |
| Steam | `libsteam_api.dylib` | The Linux Steam client's `steamclient.so` |
| Math | Accelerate: vDSP, vForce, vImage, BLAS, LAPACK | OpenBLAS |
 
## Quick start
 
On arm64 or x86_64 Linux with Swift 6.4:
 
```sh
swift build
.build/debug/perry path/to/App.app [arguments...]
```
 
The `Dockerfile` (Debian 13) lists the system libraries the providers bind
to, including SQLite 3.54 built with Apple's options and libc++ built with
Apple's ABI choices. To build and test in that image, from a Mac or Linux
host of either architecture:
 
```sh
Scripts/docker-test.sh [swift test arguments...]
```
 
### 32-bit programs
 
`perry32` and its providers are a second build for a 32-bit target:
 
- armv7 iOS: `Scripts/build-armv7-*.sh`, described in
  [Documentation/armv7.md](Documentation/armv7.md)
- i386 macOS: `Scripts/build-i386-*.sh`

### PowerPC

ppc Mac programs run on 32-bit big-endian PowerPC Linux, where `perry` and
its providers are themselves ppc Linux code, built with a powerpc-linux-gnu
cross toolchain by `Scripts/build-ppc-*.sh` and SwiftPM. The loader
translates between Darwin's ppc calling convention and Linux's at every
boundary. See [Documentation/powerpc.md](Documentation/powerpc.md).

### Metal
 
Metal runs on Vulkan 1.3 through `libmetal2vulkan.so`, a separate library
that the Metal provider opens at run time. Shaders an app passes as Metal
source are compiled the first time they are seen, by a stock `clang` (17 or
later) that Perry runs; see
[Documentation/metal-source.md](Documentation/metal-source.md) for what it
takes. Without a clang, or for what it does not take,
`Scripts/compile-metal-sources.sh` compiles them on a Mac, and
`Scripts/extract-unity-metal-sources.py` finds a Unity game's ahead of time. See
[Documentation/Plans/metal-on-vulkan.md](Documentation/Plans/metal-on-vulkan.md).
 
## Usage
 
```sh
perry [--report[=json]] [--strict] <executable | App.app> [arguments...]
```
 
- `--report` loads and binds without running, then prints dependencies,
  unresolved and weak-missing imports by library, and the Objective-C
  classes, protocols and selectors the program refers to. This is the API
  to-do list for an app. On x86_64, `swiftui-app-body-missing` lists missing
  imports referenced indirectly by SwiftUI's `App.Body` metadata. Check these
  first if Swift fails to demangle the associated type during startup.
  `--report=json` prints the same information as one JSON object.
- `--strict` fails on the first unresolved non-weak import.
Each app gets a home directory at `~/.perry/Containers/<bundle id>`.
 
| Variable | Effect |
| --- | --- |
| `PERRY_SWIFT_RUNTIME` | Directory with Swift runtime and frameworks, compiled on macOS against Darwin Swift; without it, `swift-runtime` beside `perry`, if present |
| `PERRY_NATIVE_FRAMEWORKS` | Set to nothing (or `0`), a 64-bit Mac app has AppKit, QuartzCore, Core Text and Core Image from the providers rather than the Swift runtime's Mach-O ones; an app that uses WebKit, MapKit, SceneKit or another framework only the providers have gets them anyway |
| `PERRY_LIBRARY_PATH` | Extra directories to search for providers |
| `PERRY_CONTAINER` | The app's home directory |
| `PERRY_DOCUMENTS`, `PERRY_LIBRARY`, `PERRY_CACHES`, `PERRY_PREFERENCES`, `PERRY_TMP` | Keep those container directories elsewhere, as a port keeps saves beside it |
| `PERRY_DEVICE_MODEL`, `PERRY_OS_VERSION` | The device and system version reported to the app |
| `PERRY_UIKIT_SCREEN`, `PERRY_UIKIT_DISPLAY_SCALE`, `PERRY_UIKIT_ORIENTATION` | Screen size, scale and orientation |
| `PERRY_UIKIT_GAMEPAD_TOUCH` | Play touch games with a game pad |
| `PERRY_BITMAP_RENDERER=cairo` | Use Cairo for bitmap contexts to speed up full-window software redraws. The default is Onyx2D. |
| `PERRY_CXX_MALLOC_ZONES=1` | Use the first registered Darwin malloc zone for scalar allocations inside libperry-c++ when an app puts its own zone first. Requires rebuilding the runtime image. |
| `PERRY_CORETEXT_ENGINE=1` | Shape Core Text's lines, and strings, labels and text views: ligatures, kerning, fallback fonts, right-to-left text and Unicode line breaks; and, in iOS apps, fill frames of any shape (Mac apps' always do). Off by default while apps are compared |
| `PERRY_LOCATION` | A fixed location for CoreLocation |
| `PERRY_UNIMPLEMENTED=continue` | An unresolved function reports itself once and returns 0 |
| `PERRY_OBJC_UNRECOGNIZED=continue` | Likewise for unrecognized selectors |
| `PERRY_TRACE=load,bind,init` | Trace loading (`all` for everything) |
| `PERRY_CRASH_REPORT=1` | Print registers and frames on a fatal signal |
| `PERRY_PROFILE=<path>` | Sample the main thread's stacks; `Scripts/perry-profile.py` reports them |
 
`perry --help` lists the most used, and `perry --settings` lists all of
them, by group, from `Sources/PerryInterface/perry_settings.def`.
A new variable goes in that table, or the tests fail.
 
`DYLD_INSERT_LIBRARIES` loads Mach-O libraries with the program, as dyld
does.
 
## How it works
 
**Loader.** `perry` maps Mach-O images itself: chained fixups and classic
dyld opcodes, two-level namespaces, export tries with re-exports,
`@rpath`, initializers, thread-local variables, C++ unwinding and run-time
loading. Images are placed from 4 GB up, below 2^47, because Darwin's
runtimes keep pointers in 47 bits.
 
**Providers.** A provider exports ELF symbols under the exact Mach-O names
(`_printf`, `_OBJC_CLASS_$_UIView`), so binding is a `dlsym` by name, and
only symbols the provider itself defines count. A Darwin name can never
bind to an unrelated glibc symbol by accident.
 
**ABI at the boundary.** Where Darwin and Linux disagree, a provider
converts: variadic arguments (on the stack on Apple's arm64), `errno`
numbering, struct layouts (`stat`, `dirent`, `FILE`, pthread types, socket
addresses), flag values, and on armv7 the alignment and register rules
described in [Documentation/armv7.md](Documentation/armv7.md). Functions
whose ABI is identical are a single branch to the Linux one.
 
**Objective-C.** `libPerryobjc` is an Objective-C runtime written in Swift,
with `objc_msgSend` in assembly. It reads the metadata clang and ld64 emit
and handles categories, protocols, `+load`, ARC, weak references,
exceptions and forwarding.
 
**Frameworks in Swift.** Foundation, UIKit, AppKit and the rest are Swift
code that defines Objective-C classes through macros, with no Objective-C
compiler involved:
 
```swift
@ObjCClass("NSMutableString")
public class NSMutableString: NSString {
    @ObjCMethod("appendString:")
    func append(_ other: String) { storage.value += other }
}
```
 
**Wrapped C libraries.** Libraries that exist on both systems (libxml2,
zlib, SQLite and others) bind to the Linux build, with thunks only where
the ABI differs.
 
<!-- TODO: move the current README's per-framework design notes (Foundation,
     libdispatch, URL loading, Security, Core Data, UIKit, wrapped libraries,
     the macro reference) to Documentation/Design.md and link it here. -->
 
## Testing
 
Tests build Mach-O fixtures with upstream LLVM's `clang` and `ld64.lld`
(`$PERRY_LLVM_BIN`), and are skipped without them. Fixture apps under
`Tests/Fixtures/Darwin` are built on a Mac against the real SDK, where
their output is recorded with Apple's frameworks; Perry's output must
match it byte for byte.
 
```sh
Scripts/build-darwin-fixtures.sh   # on a Mac
Scripts/docker-test.sh --filter DarwinFixtureTests
```

With `PERRY_REQUIRE_FIXTURES=1`, a missing tool or fixture fails the run
instead of skipping its tests. `.github/workflows/test.yml` sets it on
arm64, where a Mac job's fixtures are downloaded; x86_64 builds everything
and runs the tests that need no arm64 program.

`Scripts/perry-bench.sh` runs the Stopwatch fixture, which times message
sends, retains, allocation, weak loads and string bridging, and startup. It
writes each case's median nanoseconds as JSON, and with `-c` compares them
with `Tests/Benchmarks/baseline.json`. CI reports the comparison in the
arm64 job's summary and never fails on it.
 
## Limits
 
- No arm64e and no encrypted binaries
- No Swift on 32-bit; SwiftUI is OpenSwiftUI, which covers part of Apple's
- Services that need Apple's servers (the App Store, Game Center, iCloud,
  push, Siri) answer as signed out or unavailable
- Coverage is driven by the apps brought up so far, so an untested app
  will usually hit missing API first; `--report` shows what
## Related projects
 
- [PureSwift](https://github.com/PureSwift) provides Silica, Cairo, SDL,
  CoreModel and other packages Perry builds on.
  
## License
 
MIT. The loader is written from Apple's published Mach-O format
descriptions. `libmetal2vulkan` is LGPL and stays a separate, replaceable library.
