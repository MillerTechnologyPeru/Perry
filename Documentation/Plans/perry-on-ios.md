# Perry on iOS: running arm64 macOS apps

Status: plan, nothing built. Goal: an iOS (and Mac Catalyst) app that hosts
Perry and runs arm64 macOS apps on an iPhone or iPad.

## What is different from Linux

On Linux, Perry replaces everything under a Mach-O program: the loader, libSystem,
libobjc, libdispatch, Foundation, and the frameworks. On iOS most of that is
already there and is the real thing:

- Same CPU, same calling convention, same thread-pointer layout
  (`TPIDRRO_EL0`), same kernel traps. None of the Linux shims apply: no
  thread-pointer rewriting, no libPerrySystem, no errno or struct translation.
- libSystem, libobjc, libdispatch, CoreFoundation, Foundation, the Swift
  runtime, CoreGraphics, QuartzCore, Metal, AVFoundation, Security and the
  rest exist on iOS with the same ABI as on macOS.
- What macOS has and iOS lacks is the Mac-only layer: AppKit, Carbon bits,
  CoreServices pieces (LaunchServices, FSEvents), IOKit user clients, OpenGL
  (CGL/NSOpenGL), some of ApplicationServices, and a handful of private
  symbols.

So Perry on iOS is a much thinner product: **a loader plus PerryAppKit and a
few Mac-only frameworks, built for iOS and backed by UIKit, Core Animation and
Metal instead of SDL and Cairo.** Every import that iOS already exports binds
straight to the system.

The hard part is not the frameworks. It is that iOS only executes pages its
code-signing monitor accepts.

## The code-execution constraint

Perry's loader today copies each segment into anonymous memory and
`mprotect`s it executable (`Sources/PerryLoaderCore/image.c`), and writes stub
code into RWX pages at run time (`symbols.c`). Neither is allowed on a stock
iPhone. Three routes exist, and research found no fourth:

| Route | How | Needs |
| --- | --- | --- |
| A. Signed by the host | Guest code is covered by the app's own signature | Nothing at run time |
| B. Debugger-blessed memory | StikDebug attaches; code is copied into pages it marks executable | `get-task-allow`, StikDebug each launch |
| C. Interpretation | No native execution | Nothing; far too slow, not planned |

### How NXNative does it (route A)

NXNative (github.com/seedds/nxnative) does not load games at run time at all.
A Mac-side tool rewrites each Switch NSO/NRO offline into a patched blob and
links it into the app's executable as `__TEXT` sections, so the sideloader's
signature covers the game code. The rewriter replaces what cannot run as-is
(uses of `x18`, `tpidr_el0`, counters, SVC wrappers) with branches to stubs
appended to the blob; relocations are applied by its loader at start. No JIT,
no interpreter, no `dlopen`. It installs with AltStore, Sideloadly or
LiveContainer and needs no developer account. (Its SVC dispatch is not
documented; the rest is from its README and rewriter notes.)

The lesson for Perry: **convert on the Mac, sign with the app, do nothing
dynamic on the device.** A macOS app needs far less rewriting than a Switch
game, because it is already a Darwin arm64 Mach-O.

### How LiveContainer does it (route A, with dyld)

LiveContainer turns a guest executable into a dylib (`MH_EXECUTE` to
`MH_DYLIB`, `__PAGEZERO` shrunk), re-signs it with the same certificate the
host is signed with, `dlopen`s it and jumps to its entry point. dyld does the
mapping, rebasing and binding. Its JIT mode skips the re-signing, but that
bypass stops working on iOS 26.

### What StikDebug gives (route B)

- iOS 17.4 to 18.x, and devices without TXM: attaching and detaching the
  debugger is enough; the app can then make anonymous memory executable.
- iOS 26 on TXM devices (A15/M2 and later by one report): `MAP_JIT` fails and
  `mprotect` to executable silently does nothing. The app must ask the
  attached debugger for a region through a breakpoint protocol
  (`brk #0xf00d`, x16 = command), then write code through a second writable
  mapping made with `vm_remap`.
- In every case code is copied into anonymous memory; mapping an unsigned file
  executable is not confirmed anywhere. TestFlight and App Store builds cannot
  use it.

## Decision: the JIT route

Chosen 2026-11-20: load apps on the device with JIT (StikDebug) rather than
converting and signing them on a Mac. The user picks a Mac app in Files and
Perry runs it; no Mac-side packer, no re-signing per app. The signed route
(A) stays documented below as the fallback if TXM closes the door.

What this changes:

- **dyld still does the loading; Perry's Mach-O loader is still skipped.**
  Perry's loader could copy segments into JIT memory, but it cannot register
  the guest's Objective-C and Swift metadata with the system runtime: there
  is no public way to hand `libobjc` an image dyld did not load. So the guest
  must go through `dlopen`.
- **Conversion moves onto the device.** At import, Perry patches a copy of
  each Mach-O in its container: arm64 slice, `MH_EXECUTE` to `MH_DYLIB`,
  `__PAGEZERO` reduced, platform macOS to iOS, Mac-only library names
  rewritten to Perry's frameworks, and an ad-hoc signature.
- **Getting dyld to map unsigned code.** dyld maps each segment with `mmap`
  of the file and attaches the signature with `fcntl(F_ADDFILESIGS_RETURN)`;
  the kernel refuses unsigned or foreign-signed files. With JIT available,
  those two calls are hooked inside dyld: the hook answers the `fcntl` as
  accepted and satisfies the executable `mmap` by copying the file's bytes
  into JIT memory at the address dyld asked for. This is the "restoring dyld
  memory loading" technique LiveContainer's JIT mode uses.
  - iOS 17.4 to 18.x and non-TXM devices: after StikDebug attaches, anonymous
    memory can be made executable, so the hook is `mmap` anonymous, copy,
    `mprotect` RX.
  - iOS 26 on TXM devices: LiveContainer's bypass does not work there as
    written. The hook has to ask the debugger to bless the region
    (`brk #0xf00d`, x16 = 1, x0/x1 = address and size) and write the bytes
    through a `vm_remap` alias. Whether the debugger will bless a region at
    an address dyld already chose, rather than one it allocates itself, is
    the main open question and decides whether this route works on new
    devices at all.
- **Missing symbols.** With no packer to pre-generate stubs, imports that
  neither iOS nor Perry exports are bound at import time to a table of
  trapping functions in a Perry framework (a fixed pool of numbered stubs,
  signed with the app), not to code written at run time.
- **Apps that JIT themselves** (JavaScriptCore, LuaJIT, Mono) can work on
  this route, through the same blessed-region calls.
- **Limits.** Needs `get-task-allow`, so sideloaded builds only (no
  TestFlight or App Store), and StikDebug must attach at every launch.

Simulator and Catalyst need none of the hooks: the simulator runs ad-hoc
signed code, and a Catalyst build can `dlopen` an ad-hoc signed dylib with
library validation disabled. So milestones 1 to 4 are unchanged and exercise
the on-device converter; the JIT work is all in milestone 5.

Revised device milestones:

4a. **Jailbroken iPhone (available as a fallback and first real device).**
   A jailbreak normally turns off library validation and allows ad-hoc
   signed or unsigned code, so the converted guest can be `dlopen`ed with no
   dyld hooks and no debugger, as in the simulator. This separates "does
   Perry's AppKit work on real hardware" from "can we get code past TXM",
   and stays usable if the StikDebug route fails on a given device.

Test devices for the device milestones (2026-11-20):

| Device | Chip, iOS | State | Use |
| --- | --- | --- | --- |
| iPhone SE (2nd gen) | A13, 17.2.1 | Jailbroken (Dopamine, rootless) | 4a: first real device, plain `dlopen` |
| iPhone SE (3rd gen) | A15, 18.6.2 | Stock | 5: StikDebug, plain attach path |
| iPhone 13 mini | A15, 27.2 | Stock | 6: TXM protocol |
| iPhone 18 Pro | 27.x | Stock | 6: TXM protocol |
| iPad (11-inch, A16) | A16, iPadOS 27 | Stock | The target. 6: TXM protocol |

The jailbroken iPhone 4S and iPod touch are armv7 and cannot run arm64 Mac
apps. The SE (2nd gen) is on iOS 17.2.1, below StikDebug's 17.4 minimum, so
it is only the jailbreak device; it must never be updated. On a rootless
jailbreak the host app is installed as a normal app and signed with the
entitlements the jailbreak honours; which ones it needs is the first thing to
check there. The target iPad is the 11-inch A16 model. A16 is on both reported TXM lists,
and it runs iPadOS 27, so it needs the TXM protocol: milestone 6 is on the
critical path for the target, not an extra. StikDebug's support for 27 is
unverified.

## Later: Intel Mac apps on iPad

Wanted in future (2026-11-20). x86_64 code cannot be loaded by dyld or run by
the CPU, so this is a different stack from the arm64 one above, and it is the
strongest reason for having chosen JIT:

- **A translator.** An x86_64-to-arm64 dynamic recompiler in the app, writing
  into JIT memory (the same StikDebug regions). box64's ARM64 dynarec is the
  candidate; Perry already runs i386 Mac apps on the Duet under box86.
- **Perry's own loader, again.** Perry's Mach-O loader maps the x86_64 image
  as data for the translator; nothing is made executable directly.
- **Perry's own runtime and frameworks.** The guest's Objective-C metadata is
  x86_64 and cannot be registered with the system `libobjc`. So the guest
  gets Perry's runtime, Foundation, QuartzCore, CoreGraphics and AppKit, as
  on Linux, built for iOS as arm64 host libraries the translator calls into
  through wrappers. This is the full Linux-style stack with SDL3 as the
  window; the system-framework shortcut of the arm64 route does not apply.

What to keep in mind now so this stays open: keep PerryAppKit's SDL3 backend
and its Perry-QuartzCore/CoreGraphics path building for iOS as a second
configuration next to the system-frameworks one, and keep the JIT region
code separate from the dyld hooks so the translator can use it.

## Design

(Written before the decision above; this section describes route A, now the fallback.)

**Convert on the Mac (`perry-ios-pack`).** Input: a macOS `.app`. Output: an
iOS app bundle (or `.ipa`) containing the Perry host, with the guest inside.

1. For the main executable and every bundled dylib and framework, take the
   arm64 slice (arm64e is out of scope: pointer authentication keys differ).
2. Rewrite the Mach-O so iOS's dyld will load it: `MH_EXECUTE` to `MH_DYLIB`
   with an install name, `__PAGEZERO` reduced, `LC_BUILD_VERSION` platform
   macOS to iOS (or Mac Catalyst for the first milestone), `LC_MAIN` kept so
   the host can find `main`.
3. Rewrite load commands that name Mac-only libraries (AppKit, Carbon,
   CoreServices, OpenGL, IOKit and so on) to Perry's replacement frameworks
   in the bundle. Libraries iOS has keep their names.
4. List every import that neither iOS nor a Perry framework exports, and bind
   those to a `PerryMissing` framework generated for that app (one trapping
   or logging function per symbol). This replaces the run-time stub pages.
5. Place the result in `Frameworks/`, copy the guest's resources into a
   `Guest.app` folder, and sign everything with the host's identity.

**Host at run time.** The host app `dlopen`s the converted executable, sets up
`argv`, the main bundle (`NSBundle.mainBundle` and `CFBundleGetMainBundle`
must answer with the guest's bundle), `NSProcessInfo`, the working directory
and a home directory inside the sandbox, then calls the guest's `main`. The
guest's `NSApplicationMain` lands in PerryAppKit, which runs inside the host's
`UIApplication` run loop.

**No Perry loader or runtime on the main path.** dyld loads the converted
guest; the guest's classes register with the system `libobjc`. Perry's Mach-O
loader is only for the StikDebug mode (milestone 6).

**Window and input through SDL3.** PerryAppKit keeps its SDL3 backend
(SDL3Swift), as on Linux: SDL3 supports iOS and gives the window, touch as
mouse, keyboard, game controllers, audio and a Metal or OpenGL ES surface, so
the windowing and event code is shared with the Linux build. What cannot be
shared is the layer tree: UIKit, which SDL uses on iOS, loads the system
QuartzCore, and two classes named `CALayer` cannot both register in one
runtime. So on iOS the guest and PerryAppKit use the system's Core Animation
and CoreGraphics, and each NSWindow's root layer is added to the `UIView` SDL
creates; Perry's own compositor, QuartzCore and Cairo-backed CoreGraphics stay
Linux-only.

**Frameworks.** PerryAppKit is the bulk of the work. It already exists for
Linux on top of Perry's own Foundation, QuartzCore and CoreGraphics. On iOS it
has to sit on the system's Foundation, Core Animation and CoreGraphics
instead, and draw into a `UIView`/`CALayer` rather than an SDL window. The
practical way to find out how much of it carries over is to build it against
the iOS SDK and see what breaks; expect the ObjC-interop layer
(`PerryObjCInterop`, which registers classes with Perry's own runtime) to need
a second backend that registers with the real `libobjc`.

## Milestones

1. **Mac Catalyst, loader only.** A Catalyst host that `dlopen`s a converted
   command-line macOS tool (no AppKit) and runs its `main`. Proves the Mach-O
   conversion, platform patching and signing with dyld doing the loading.
   Catalyst is the right first target: it runs on the Mac, most Mac-only
   libraries are actually present, and there is no code-signing wall.
2. **iOS Simulator (Apple silicon).** Same test. The simulator loads arm64
   simulator-platform Mach-Os, so the platform patch becomes "iOS Simulator".
   Proves nothing depends on Catalyst's extra libraries.
3. **PerryAppKit on the system frameworks.** Build PerryAppKit and the
   ObjC-interop layer for iOS; get a one-window AppKit sample (a fixture built
   from source) on screen in the simulator, with mouse from touch and a
   keyboard.
4. **A real app in the simulator.** A small prebuilt arm64 Mac app from the
   existing Mac queue (TextMate or MacDown are already known quantities on the
   Duet). Fill in the Mac-only symbols it needs.
5. **Real device, signed.** Run the packer's output on an iPhone or iPad,
   signed with a development certificate. No JIT. This is the shipping path.
6. **Real device, StikDebug (only if needed).** A developer mode that loads an
   unconverted app from Files: Perry's own loader copies segments into
   debugger-blessed memory. Needed only if on-device loading without a Mac is
   wanted, or if an app generates code itself (JavaScriptCore's JIT, LuaJIT,
   Mono). Must implement both the plain attach path and the iOS 26 TXM
   protocol, and cannot ship through TestFlight or the App Store.

## Risks and open questions

- **Platform check in dyld.** Whether iOS's dyld loads a dylib whose only
  change is the platform field, in every iOS version, needs testing at
  milestone 2; it may also check minimum OS versions and `LC_SOURCE_VERSION`.
- **Pre-bound system symbols.** Mac binaries bind to macOS install names such
  as `/usr/lib/libSystem.B.dylib` (fine) and
  `/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit` (rewritten).
  Symbols that exist on macOS but not iOS inside shared libraries (parts of
  libSystem, CoreFoundation, Security) will only show up per app.
- **Two Objective-C runtimes.** On Linux Perry owns the runtime. On iOS the
  guest's classes register with the system runtime, so PerryAppKit's classes
  must too. The cost of the interop backend is the largest unknown.
- **OpenGL.** Mac games mostly use OpenGL through CGL/NSOpenGL. iOS has no
  desktop OpenGL; this needs ANGLE or a GL-on-Metal layer, or is left out.
- **Sandbox.** No `fork`/`exec`, no helper tools, no writes outside the
  container. Apps that spawn processes will not work.
- **arm64e and Rosetta-only apps** are out of scope. Universal apps use their
  arm64 slice.
- **Entitlements.** The guest's entitlements are not applied; iCloud, push
  and keychain groups will not work as on the Mac.
- **Distribution.** Converting and re-signing other people's apps is for
  personal use with apps the user owns; the packer runs on the user's Mac
  with the user's certificate.

## First concrete steps

1. Write `Scripts/perry-ios-pack` far enough to convert a command-line tool:
   slice, `MH_DYLIB`, `__PAGEZERO`, platform, sign.
2. Make a minimal Catalyst host target that loads it and calls `main`.
3. Record what dyld says. That decides how much of the above is real.
