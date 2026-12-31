---
name: Rex
bundle_id: "com.superlogical.rex"
platform: macos
kind: app
developer: Superlogical
reports:
  - pr: 949
    date: 2026-12-29
    perry: "d7b2a218"
    platform: macos
    cpu: x86_64
    app_version: "1.0.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: The main app crashes during Swift startup. The bundled server accepts local control requests but cannot create a terminal.
  - pr: 958
    date: 2026-12-29
    perry: "449030b5"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Launch stops on missing SwiftUI metadata for OpenWindowAction. The flat runtime lacks NSApplicationDelegateAdaptor.
  - pr: 958
    date: 2026-12-29
    perry: "449030b5"
    platform: macos
    cpu: x86_64
    app_version: "1.0.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: The flat runtime gets past glass container allocation but traps in the SwiftUI controlActiveState setter. The macOS runtime stops in LaunchReveal.Frame.
  - pr: 975
    date: 2026-12-29
    perry: "5ab330c8"
    platform: macos
    cpu: x86_64
    app_version: "1.0.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat x86_64 runtime>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: With default error handling the sidebar and pane views initialize past the missing selectors. SwiftUI still traps before an interactive window appears.
  - pr: 1037
    date: 2026-12-29
    perry: "1095498f"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: The GUI stops on missing OpenWindowAction metadata. Empty sessions and recursive file transfers work in the bundled server. Terminal creation fails.
  - pr: 1037
    date: 2026-12-29
    perry: "1095498f"
    platform: macos
    cpu: x86_64
    app_version: "1.0.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Swift cannot resolve the body of LaunchReveal.Frame before the first window. The bundled server manages empty sessions and transfers files.
  - pr: 1075
    date: 2026-12-30
    perry: "d563618c"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: The installed SwiftUI runtime lacks ten window imports and stops at OpenWindowAction. An isolated object matches all thirteen. The full framework build remains unverified.
  - pr: 1287
    date: 2026-12-31
    perry: "e1fafae2"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Rex stops at OpenWindowAction with the installed runtime. An isolated overlay object matches 21 window and settings imports. Offline server session and transfer tests passed.
  - pr: 1298
    date: 2026-12-31
    perry: "450ba91b"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Installed SwiftUI aborts at OpenWindowAction. An isolated object matches 57 selected imports including all 12 missing app body descriptors. Server tests pass.
  - pr: 1313
    date: 2026-12-31
    perry: "a6a0c85a"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Isolated overlay matches 59 selected imports including Escape handling. Installed SwiftUI still aborts at OpenWindowAction before the first window.
  - pr: 1318
    date: 2026-12-31
    perry: "efcc73fb"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: An isolated Intel build matches four ScrollView imports. The installed runtime still aborts at OpenWindowAction before the first window.
  - pr: 1327
    date: 2026-12-31
    perry: "91b77e0e"
    platform: macos
    cpu: x86_64
    app_version: "1.0.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: An isolated Intel build matches nine control group imports. The installed runtime still aborts at OpenWindowAction before the first window.
---

### Intel retest in [PR #975](https://github.com/MillerTechnologyPeru/Perry/pull/975)

Using the flat runtime described below, the search field accepts
`setAllowsWritingTools:` and three pane views accept `setAccessibilityHidden:`.
SwiftUI reports `Unavailable code reached` at offset `0x2b2749`.

A separate Intel test grants and unlocks a pseudoterminal through libSystem,
opens the slave by name and transfers a line. The bundled server still fails
to create a terminal in the earlier server test. Its three requests use raw
Darwin system calls and never reach the libSystem ioctl function.

### GUI launch with the Swift runtime

Both Intel releases ran with the x86_64 runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
The second configuration pointed `PERRY_SWIFT_RUNTIME` at a flat directory
with files from `platforms/maccatalyst` and the remaining files from
`platforms/macos`. Neither configuration reached an interactive window.

In 1.0.2 the split pane now creates its glass container. The software
renderer lays out the content but does not merge adjacent glass surfaces.
Version 1.0.0 (build 2275) stops before creating the split pane.

### Earlier server test

The x86_64 slice of Rex 1.0.2 stopped before opening a window, just after
a missing Swift concurrency call for ContinuousClock.Instant. This test
environment had no macOS Swift runtime.

The bundled Rex Server executable reports version 1.0.1. In a fresh,
network-isolated profile, `rex server start` and `rex server status`
succeeded over the local Unix socket. The listener identified the user by
peer credentials. `rex ls` returned an empty session list, `rex api list
--quiet` listed 107 methods and `rex server stop` shut down the server.

Creating a session with `rex new` failed. Direct Darwin system calls to
grant, unlock and name the pseudoterminal failed, leaving the terminal
path empty.

### Intel desktop and file transfers in #1037

Both desktop builds used the macOS runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259)
with default error handling. Neither showed a window. Version 1.0.0 stopped
at the SwiftUI metadata accessor for `OpenWindowAction`. In 1.0.2 the
`LaunchReveal.Frame` body references `Canvas<EmptyView>` with an opacity
modifier. Perry reports the SwiftUI type descriptor for `Canvas` unresolved.

Run `Scripts/test-rex.sh /path/to/Rex.app` with at least 2 GiB free in
the temporary filesystem after upload. Both bundles contained Rex Server
1.0.1. Each test ran offline with a private home and Unix socket, macOS
14.5 reported to the server and no external Swift runtime. The API created
a session without windows. Listing, inspecting and killing it worked.
Recursive upload and download preserved a UTF-8 file and 1,048,832 bytes
of binary data in a subdirectory. Both servers stopped normally.

A separate Intel fixture checked the child working-directory action
imported by the server. A directory change to `/` followed by a relative
change to `tmp` put the child in `/tmp` and left the parent unchanged.
Creating a terminal with `rex new` in 1.0.0 still failed with an empty
terminal path. The level describes the desktop app.

### Intel window actions in #1075

Rex 1.0.0 still stopped before opening a window with the installed runtime.
The first unresolved call was the metadata accessor for `OpenWindowAction`.
To compare a replacement SwiftUI binary with the imports of the Intel app,
run `Scripts/test-rex-windows.sh /path/to/Rex.app /path/to/SwiftUI.framework/SwiftUI`.

The installed framework exported three of the thirteen window symbols.
An isolated Mach-O object built with test interfaces exported all thirteen.
A host simulation with test controllers verified reuse of a single window,
separation of distinct opening values, rejection of mismatched values and
reopening after close. The lookup uses the initial value. Changes to the
binding do not update the lookup key. The Xcode SDK was unavailable, so
the complete framework and the desktop workflow remain unverified.

The bundled server passed the offline session and transfer checks in
`Scripts/test-rex.sh` again. The recursive copy preserved UTF-8 text and
1,048,832 binary bytes. This test does not create a terminal.

### Settings scenes in #1287

Rex 1.0.0 on Intel imports eight SwiftUI settings symbols in addition to
the thirteen window symbols checked in #1075. The installed runtime
exported three of the combined 21. The offline desktop launch still
aborted at `OpenWindowAction` before showing a window.

The macOS overlay now registers a Settings scene and opens it through
`EnvironmentValues.openSettings`. Launch skips settings when choosing
the initial window. Repeated requests show the existing settings window
until it closes.

I applied both overlay patches to a clean staging tree and parsed all
52 compatibility files for Intel macOS. An isolated x86_64 Mach-O object
built with test interfaces matched all 21 imports in
`Scripts/test-rex-windows.sh`. A host simulation with test controllers
checked the missing scene case, initial window selection, separate
settings presentation, reuse and reopening after close. The Xcode SDK
was unavailable. The full SwiftUI framework and the app's settings
window still need testing together.

The bundled Rex Server 1.0.1 passed `Scripts/test-rex.sh` offline using
a private Unix socket. The test created and removed a session without
windows and transferred UTF-8 text and 1,048,832 binary bytes in both
directions. It did not start a terminal. The terminal screenshot shows
the desktop launch diagnostics and the separate test results.

### Window behavior in #1298

The installed SwiftUI framework lacks 54 of 57 selected Rex 1.0.0
window and settings imports. Offline desktop launch exited 134 at
`OpenWindowAction` before the first window appeared.

The overlay now prioritizes a presented scene for the initial window,
skips suppressed scenes during launch, and supports command removal,
unified toolbars, restoration, background dragging and minimize controls.
Perry still opens only one initial window. AppKit accepts the restoration,
toolbar style and background drag settings but does not implement their
full effects.

Both staging patches applied without fuzz. All 55 staged compatibility
files parsed for Intel macOS. An isolated x86_64 Mach-O object built with
test interfaces matched all 57 imports in `Scripts/test-rex-windows.sh`,
including the 12 missing descriptors reported for the app body. Host
tests covered launch selection, settings reuse, modifier propagation and
restoring the minimize button on detach. A full macOS SDK build and
desktop launch with the new overlay remain unverified.

The offline Rex Server test passed session creation, inspection,
recursive UTF-8 and binary transfer, and teardown.

### Escape handling in #1313

The Intel Rex 1.0.0 desktop executable imports SwiftUI's onExitCommand
and its opaque result descriptor. The installed runtime lacks both.
Offline launch still exited 134 before the first window at the earlier
OpenWindowAction metadata lookup. The desktop rating remains Level 1.

The macOS overlay now monitors key presses while the modifier has an
action and a window. Plain Escape in that key window invokes the action
once per press. Hidden views and modified shortcuts pass through.
This is window scoped. If several visible handlers compete, monitor
order decides which receives Escape. SwiftUI focus hierarchy selection
is unverified.

Both staging patches applied and all 56 staged compatibility files
parsed for Intel macOS. Scripts/test-rex-windows.sh found 56 of 59
selected imports missing in the installed runtime. An isolated Intel
object compiled against test interfaces matched all 59, including the
12 missing App.Body descriptors. Host simulations checked repeats,
modified keys, other windows, visibility, replacing or clearing the
action, detaching, remounting and teardown. The Intel exit_command_monitor
fixture separately passed three times in strict mode through AppKit's
event queue. A full SwiftUI build and desktop test with the overlay
still require a macOS SDK.

The bundled Rex Server 1.0.1 passed Scripts/test-rex.sh offline on a
private Unix socket, including session creation, inspection, recursive
UTF-8 and binary transfers and teardown. This did not create a terminal.

### Mac scroll view in #1318

The Intel Rex 1.0.0 executable imports the SwiftUI ScrollView
initializer, metadata accessor, type descriptor and View conformance.
The installed runtime exports none of these four. The existing
compatibility implementation is guarded for iOS and visionOS.

The macOS overlay uses NSScrollView with a flipped NSHostingView
document. It proposes the viewport size on fixed axes and asks for
the ideal size on scrolling axes. The document fills at least the
viewport. Hiding indicators leaves the document scrollable.

Both staging patches applied and all 57 staged compatibility files
parsed for Intel macOS. Comparing the executable's undefined symbols
with the exports of an isolated x86_64 object built against test
interfaces matched all four ScrollView imports. Host simulations
checked both axes together and separately, disabled scrolling, hidden
indicators, resizing and reuse of the same document host.

The Intel scroll_host_document fixture passed three times in strict
mode. It checked constrained clip bounds, resizing and scrolling
with hidden indicators. The screenshot shows those tests and the
launch failure. A full SwiftUI build with the macOS SDK and actual
Rex scrolling remain unverified. Scroll phase callbacks and proxy
navigation are outside this change.

The installed runtime still aborted at OpenWindowAction metadata
before the first window (exit 134). Level 1 remains unchanged.
Scripts/test-rex.sh passed the bundled server's offline session and
recursive transfer checks on a private socket without a terminal.

### Control groups in #1327

Rex 1.0.0 imports the SwiftUI ControlGroup content builder, navigation
style and controlGroupStyle modifier. The existing ControlsMore.swift
implementation is guarded for iOS and visionOS. The macOS overlay
lays out the controls in an HStack and reads the style from the
environment. Navigation uses four points between controls. This is a
spacing approximation. Labeled groups and native toolbar styling are
outside this change.

Run Scripts/test-rex-controls.sh with Rex.app and the SwiftUI binary.
The installed framework lacks all nine Intel imports. An isolated
x86_64 macOS object built from the overlay with test interfaces matched
all nine symbol names. Both staging patches applied and all 58 staged
compatibility files parsed. A host simulation checked the default and
navigation spacing, control order, a custom style and one builder
evaluation. A full macOS SDK build and actual GUI behavior remain
unverified.

With the installed runtime, the offline Intel launch still aborted at
OpenWindowAction metadata before a window appeared (exit 134). The
screenshot shows diagnostics. Scripts/test-rex.sh passed session
creation, inspection, recursive text and binary transfer, and teardown
on a private socket. Level 1 remains unchanged.
