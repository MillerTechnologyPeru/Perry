---
name: Search
bundle_id: "com.officecommun.search"
platform: macos
kind: app
developer: Office Commun
reports:
  - pr: 1158
    date: 2026-12-30
    perry: "f2ac2210"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: Aborts before a window opens while resolving SearchApp.Body. Browsing was not tested.
  - pr: 1257
    date: 2026-12-31
    perry: "a44eefef"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: The installed runtime still aborts before a window opens. The isolated overlay exports the two HSplitView symbols. Full framework launch unverified.
  - pr: 1262
    date: 2026-12-31
    perry: "524659ac"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: Installed runtime still aborts at SearchApp.Body. Isolated object exports 22 window and grid symbols. Full framework untested.
  - pr: 1267
    date: 2026-12-31
    perry: "937bc9e6"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: Isolated object exports all 25 selected symbols including LazyVStack. Installed runtime still aborts before opening a window.
  - pr: 1283
    date: 2026-12-31
    perry: "d2541e6e"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: The isolated object exports all 28 selected imports including Canvas. The installed runtime still aborts before opening a window.
  - pr: 1288
    date: 2026-12-31
    perry: "91e571b5"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1440x900"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: The installed runtime stopped at SearchApp.Body. An isolated object matched all 30 selected imports including both CommandMenu symbols. No visible window.
  - pr: 1293
    date: 2026-12-31
    perry: "b59d693e"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: Search still stops at SearchApp.Body with the installed runtime. An isolated object matched 36 imports including six hover symbols. The Intel tracking fixture passed.
  - pr: 1297
    date: 2026-12-31
    perry: "c65c4da4"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: The installed runtime lacks four SwiftUI descriptors referenced by SearchApp.Body. Launch aborts before a window appears.
  - pr: 1306
    date: 2026-12-31
    perry: "7bb2bc57"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: The isolated task overlay supplied nine imports. The installed runtime still aborted at SearchApp.Body before opening a window.
  - pr: 1314
    date: 2026-12-31
    perry: "d0e35a64"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: WKBackForwardListItem resolves and isolated WebKit history tests pass. Installed SwiftUI still aborts at SearchApp.Body.
  - pr: 1321
    date: 2026-12-31
    perry: "4d20424b"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: Isolated WebKit find and history tests passed. The local Swift overlay resolved the find import. SearchApp.Body still blocks startup.
  - pr: 1330
    date: 2026-12-31
    perry: "f95d1169"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x800"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: Strict viewport and cropped PDF exports passed. The isolated build matches the Swift createPDF symbol. SearchApp.Body still blocks startup.
---

### Intel startup and window style

I tested [Search for Intel Mac](https://searchbrowser.app/download/intel)
build 202612281226 twice with separate home directories and networking
disabled. Both launches exited with status 134. Swift failed to demangle
the associated type witness for `Body` in `Search.SearchApp: App`.
Perry reported 354 unresolved imports and 143 missing weak imports
in the main executable.

The installed SwiftUI framework lacked all nine imports for Window,
HiddenTitleBarWindowStyle and Scene.windowStyle. Run
`Scripts/test-search-windows.sh Search.app SwiftUI.framework/SwiftUI`
to compare a new framework with the executable.

An isolated Intel Mach-O object built with test interfaces exported all
nine symbols. A host test applied the hidden title bar preference to two
scene items. The full SwiftUI build needs the macOS SDK. Startup with
the new framework and the appearance of the title bar remain unverified.

### Horizontal split view in #1257

Search 1.0.31 for Intel Mac imports the HSplitView initializer and type
descriptor. The Intel SwiftUI overlay now lays out equal panes and
stores divider positions as proportions. A drag is limited to the
neighboring dividers. Pane minimum sizes and persistence across
launches are not implemented.

I repeated the offline launch with a fresh profile and the installed
Swift runtime. It exited with status 134 while resolving SearchApp.Body,
before a window opened. The installed framework lacks all 11 window
exports checked by Scripts/test-search-windows.sh. An isolated x86_64
Mach-O object built with test interfaces exported all 11. This check
only covers the selected symbols.

On Linux, Scripts/test-search-split.swift passed the split, resize,
pane count and drag limit checks. The full SwiftUI framework build
requires Xcode. Actual divider interaction, browser startup with the
new overlay and web navigation remain unverified.

### Intel grid imports in #1262

Search 1.0.31 imports eleven symbols for GridItem, LazyVGrid and
PinnedScrollableViews. The Intel macOS build now includes the grid
layouts and option set from the SwiftUI dependency. The grid builds
all children eagerly and ignores pinned headers and footers.

Both patches applied to the staged sources without fuzz. The Swift
frontend parsed the staged compatibility files for x86_64 macOS.
On Linux, I exercised the vertical grid layout with test views.
Fixed, flexible and adaptive widths, resizing, alignment and row
heights passed.

Run `Scripts/test-search-windows.sh Search.app SwiftUI.framework/SwiftUI`
to check all 22 selected imports. The installed runtime lacked all 22.
The previous isolated object lacked the eleven grid exports. A new
Intel Mach-O object built with test interfaces for the dependencies
and layout bodies exported all 22. This checks symbol spelling only.

A fresh offline launch with the installed runtime still exited with
status 134 while resolving SearchApp.Body. The screenshot shows the
terminal results. No app window opened. Building the full framework
with Xcode and testing the grid in Search remain outstanding.

### Intel vertical stacks in #1267

Search 1.0.31 imports the LazyVStack initializer, type descriptor and View conformance. The Intel macOS overlay now uses VStack for the layout, preserving alignment, spacing and content. Rows are eager and section pinning is unsupported. The mobile implementation still uses its existing viewport.

The staged patches applied without fuzz and the Swift frontend parsed all 52 staged compatibility files for x86_64 macOS. A host test with stand-in views checked custom alignment and spacing, defaults and reuse of the same content across body evaluations.

Run `Scripts/test-search-windows.sh Search.app SwiftUI.framework/SwiftUI` to check the 25 selected imports. The previous isolated object missed the three stack exports. A new Intel Mach-O object built with test interfaces exported all 25. This only checks symbol spelling.

The installed runtime lacked all 25 and an offline launch exited with status 134 while resolving SearchApp.Body. No browser window opened. The full Xcode framework build and in-app layout remain unverified.

### Intel Canvas in #1283

Search 1.0.31 and Rex 1.0.0 both import the Canvas initializer for
EmptyView symbols, the type descriptor and the View conformance. The
Intel macOS overlay now hosts the renderer in a flipped NSView. It
passes the current environment and full bounds size, fills the dirty
rectangle black for opaque canvases and restores the graphics state
after rendering. Drawing is synchronous. Symbol resolution and
color-mode conversion remain unsupported.

Both SwiftUI patches applied without fuzz. The Swift frontend parsed
all 52 staged compatibility files for x86_64 macOS. A host test with
stand-in views and graphics contexts checked redraw after a renderer
change, resized bounds, opaque and transparent drawing, graphics state
restoration and the absence of a current context.

Run `Scripts/test-search-windows.sh Search.app SwiftUI.framework/SwiftUI`
to compare the 28 selected imports. The prior isolated object missed
the three Canvas exports. An Intel Mach-O object built with the new
overlay and test interfaces exported all 28. This verifies symbol names
only. Xcode was unavailable for a full framework build.

With the installed Intel runtime an offline launch still aborted with
status 134 while resolving SearchApp.Body. The installed SwiftUI binary
lacks all 28 selected exports. The screenshot shows terminal diagnostics.
No Search window opened and in-app rendering remains unverified.

### Mac command menus in #1288

Search 1.0.31 imports the CommandMenu type descriptor and the
initializer taking a localized string key. The macOS overlay now
creates a top-level command group. It keeps the title as Text until
the menu bar resolves it and preserves the placement identifier
across reads of the same menu's body.

I launched the Intel binary offline on a fresh profile. The installed
runtime still aborted with status 134 while resolving SearchApp.Body.
No browser window appeared. This run does not isolate the cause of
the failure.

Run `Scripts/test-search-windows.sh Search.app SwiftUI.framework/SwiftUI`
to check the 30 selected imports. The installed framework lacked all
30. An isolated Intel Mach-O object with test interfaces exported all
30. Both staging patches applied without fuzz and the Swift frontend
parsed all 53 staged compatibility files for Intel macOS.

A host simulation using Perry's command operation and stand-in views
checked that localized keys and literal titles remained distinct, two
menus with the same title kept separate content, and resolving the
same menu again preserved its placement without rebuilding content.
The Xcode SDK was unavailable. The full framework build and visible
menu behavior in Search remain unverified. The screenshot shows the
terminal diagnostics and checks.

### Pointer tracking in #1293

Search 1.0.31 imports both SwiftUI hover methods and the hover region
modifier. The Intel macOS overlay uses an AppKit tracking view behind
the content. It passes clicks through and reports entry, movement and
exit. Continuous hover translates local points by the geometry origin
in the requested coordinate space. Rotated and scaled coordinate spaces
were not tested.

The Intel AppKit fixture `tracking_visible_rect` exited 1 before the
change and 0 afterward. Moving over the clipped portion of the view
no longer triggers entry. Hiding its parent also suppresses callbacks.
The field focus, window and application occlusion, and reversed Bézier
path fixtures passed in strict mode.

Run `Scripts/test-search-windows.sh Search.app SwiftUI.framework/SwiftUI`
to compare the 36 selected imports. An isolated Intel Mach-O object
built with test interfaces exported all 36. The Swift frontend parsed
54 staged compatibility files. A host simulation with stand-in views
checked duplicate movement, coordinate offsets, replacement callbacks,
teardown and hit testing.

On a fresh offline profile, the installed SwiftUI framework lacked
all 36 selected symbols. Swift aborted with status 134 while resolving
`Search.SearchApp.Body` before a browser window appeared. The screenshot
shows terminal diagnostics. The full framework build needs Xcode.
In-app hover behavior and the cause of the startup failure remain
unverified.

### SearchApp.Body dependencies in #1297

Search 1.0.31 on Intel still aborts with status 134 before a browser
window appears. The installed runtime cannot resolve the associated
type for Search.SearchApp. Level 1.

Run `perry --report Search.app` or `perry --report=json Search.app` with
the Intel Swift runtime. The main image has 353 unresolved imports and
143 missing weak imports. The new `swiftui-app-body-missing` list narrows
the search to four missing descriptors referenced from the startup type.

- SwiftUI.Window
- SwiftUI.HiddenTitleBarWindowStyle
- SwiftUI.Scene.windowStyle (opaque result)
- SwiftUI.CommandMenu

Both reports agreed with an independent check of the Mach-O binding
slots in the associated type at offset 0x10b0528. The isolated object
from #1293 exports all four names with test interfaces. A full SwiftUI
build and a successful launch remain unverified. These are direct
symbolic references only. Other types and code may have further dependencies.

Linked the Intel swiftui_app_body fixture with both dyld info and
chained fixups. Only the missing scene was flagged in each report.
A resolved reference, an unrelated missing view and a second associated
type were excluded. The fixture also covers a zero stride and embedded
zero bytes in symbolic references.

### View tasks in #1306

I launched Search 1.0.31 offline on Intel with a fresh profile. The
installed SwiftUI framework still lacks the four startup descriptors
listed in #1297. Search exited 134 resolving SearchApp.Body before
opening a window. Level 1 remains unchanged.

The Intel overlay now stages the existing task modifiers from
Compat/Controls.swift. They forward the action, priority and optional
identity to the view lifecycle implementation. The compatibility
wrappers ignore the task name and executor preference.

Run `Scripts/test-search-tasks.sh Search.app SwiftUI.framework/SwiftUI`.
The installed framework lacked one required initializer and eight weak
imports. An isolated Intel Mach-O object built from the staged task
declarations with test interfaces exported all nine. I compared the
LLVM calling conventions and arguments of both value initializers.
A test host checked action forwarding, priorities and IDs. All 55
staged compatibility files passed parsing for Intel macOS.

The Swift 5 test build warned about initializing the actor-isolated ID
from a nonisolated initializer. Swift 6 language mode would reject
that assignment. Full framework compilation with Xcode, task cancellation
in a live view and launching Search with this overlay remain unverified.
The screenshot shows terminal diagnostics.

### WebKit navigation history in #1314

Search 1.0.31 imports WKBackForwardListItem. The Intel executable
contains selectors for the back and forward lists, adjacent entries,
the initial URL and navigation to a selected item. On a fresh offline
launch the missing class warning cleared. The installed SwiftUI runtime
still failed to resolve SearchApp.Body before the first window (exit
134). Level 1 remains unchanged.

AppKit now reads history from WPE WebKit. The same entry keeps its
Objective-C identity when its relative index changes. A retained entry
can still provide its title and URLs after removal. Navigation only
accepts items in the receiving view's current history.

I linked Tests/Fixtures/webkit_back_forward.m against Intel macOS
AppKit and WebKit and ran it with --strict on a private display with
networking isolated. The previous provider aborted at backForwardList.
The updated provider passed three runs with seven local data URL loads
each. The fixture checks empty history, titles and URLs, list order,
relative indexing, a jump back two pages, forward navigation, and a
new branch. It rejects both the discarded forward entry and an entry
from a second view that visited the same URL.

These checks exercise WebKit independently. Browser controls inside
Search and history across process restarts remain unverified.

### Find in page in #1321

Search 1.0.31 for Intel macOS imports WKFindConfiguration and the
Swift WKWebView.find method. The previous AppKit provider failed the
Intel webkit_find fixture at class resolution (exit 127). Perry now
uses the page's WPE find controller. The controller reports matches
without request identifiers, so each view submits one search at a time
and preserves the options passed with each request.

I ran Tests/Fixtures/webkit_find.m with blocks enabled in strict mode
on an isolated display without external networking. Three runs passed
all eight queued requests on a local data URL. They covered case,
backward search, wrapping, empty text, configuration copies, misses
and asynchronous callback order. The history fixture passed three
times with seven page loads each.

Both build scripts passed bash syntax checks. I lacked the macOS SDK,
so I cross-compiled a local Intel test overlay using minimal headers
and an explicit NSString conversion for the test importer. The
export matched Search's Swift find import. A separate Swift bridge
test performed case-sensitive and insensitive searches through Perry.
The normal Xcode build remains unverified.

The installed runtime still lacks libswiftWebKit.dylib. With the local
overlay both the library and WKFindConfiguration warnings cleared.
Both offline launches aborted at SearchApp.Body (exit 134) before
the first window. The screenshot shows terminal results. Search's
own Find controls remain untested and the rating stays at Level 1.

## Search 1.0.31 on Intel macOS — WebKit PDF export

Search imports `WKPDFConfiguration` and the Swift `WKWebView.createPDF` completion handler. The previous provider stopped the strict Intel PDF fixture at the missing class (exit 127). With the updated provider, Search resolves that class. Its offline launch still aborts while decoding `Search.SearchApp.Body` (exit 134) before opening a window. The installed runtime lacks `libswiftWebKit.dylib`. Search stays at Level 1.

- Ran the x86_64 macOS WebKit fixtures three times each in strict mode with networking disabled. The PDF fixture loaded local HTML, checked configuration copying and received asynchronous results for the viewport, a crop, an empty rectangle and an out-of-bounds rectangle. Find completed eight requests and history completed seven loads per run.
- Rendered the output with Poppler at 72 dpi on each run and checked dimensions and colors. The 480×280 page contained the expected red region on blue. The 120×60 crop at (100, 20) isolated that red region.
- Matched the Swift export to the Intel executable's import using an isolated cross-build with test interfaces and an explicit NSData conversion for the minimal importer. The full overlay still needs a macOS SDK build and an in-app test.

The PDF embeds the visible WPE frame as a raster image. Offscreen areas and selectable text remain unsupported. The transparency option skips the white backing fill. Alpha preservation was not verified.
