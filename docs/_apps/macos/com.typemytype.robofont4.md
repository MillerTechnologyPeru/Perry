---
name: RoboFont
bundle_id: "com.typemytype.robofont4"
platform: macos
kind: app
developer: TypeMyType
tags: [ObjC]
reports:
  - pr: 1052
    date: 2026-12-30
    perry: "f6aa05c0"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: Python gets past wcsrchr and PyObjC finds __NSCFType. CoreFoundation import fails during bundle loading before the editor opens.
  - pr: 1182
    date: 2026-12-30
    perry: "ab097424"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: PyObjC now imports AppKit. VanillaGroupViewSubclass fails to register because draggingEnded has a different return type. No editor window opened.
  - pr: 1183
    date: 2026-12-30
    perry: "82efa7f1"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: The app imports Vanilla and NSRulerMarker and reaches SearchKit setup. SKIndexCreateWithMutableData is unavailable. No font editor opened.
  - pr: 1184
    date: 2026-12-30
    perry: "e780a849"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: After continuing past RFURLScheme and NSWindow.document errors, RoboFont displays its own Opening progress window for Ring.ufo. No editor appeared.
  - pr: 1185
    date: 2026-12-30
    perry: "25feca7e"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: The first launch reaches the Mechanic extension prompt without dismissing exceptions. After declining, RoboFont registers 13 document types. No editor appeared.
  - pr: 1186
    date: 2026-12-30
    perry: "d42a7c4e"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Ring.ufo reaches document presentation and creates a 700 × 500 window. A CFAttributedStringRef length error interrupts setup before the editor appears.
  - pr: 1187
    date: 2026-12-30
    perry: "637e61b9"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: The font overview gets through tab and rule editor configuration. A missing predicate row template initializer blocks the editor. The error reporter still shows the attributed string length exception.
  - pr: 1188
    date: 2026-12-30
    perry: "ac82634f"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Predicate template setup succeeds. The glyph collection stops while reading color defaults, and the error reporter displays the CFAttributedStringRef length alert.
  - pr: 1189
    date: 2026-12-30
    perry: "8de7796b"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Glyph collection setup advances past the insertion shadow, filter toggle and view images. Reading the current filter predicate blocks the editor.
  - pr: 1190
    date: 2026-12-30
    perry: "d22cbdb4"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Opening Ring.ufo reaches the large font warning. The external editor menu still blocks the font overview.
  - pr: 1191
    date: 2026-12-30
    perry: "4558dd00"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The UFO document and Font Info open. A family name change survives reopening despite a save alert. The glyph area remains blank.
  - pr: 1192
    date: 2026-12-30
    perry: "eae1e918"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: List view displays the glyph and its metrics. The family name saves without an alert and survives reopening. The grid is blank and opening the glyph raises a cellSize error.
  - pr: 1193
    date: 2026-12-30
    perry: "15153362"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The glyph window gets through toolbar and layer color setup. Opening O still fails during outline setup. Font metadata saves successfully.
  - pr: 1194
    date: 2026-12-30
    perry: "62e434da"
    platform: macos
    cpu: x86_64
    app_version: "4.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_LIBRARY_PATH=<local providers including Quartz>:<debug build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_APPKIT_OPEN=<path to Ring.ufo>"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: The glyph grid and outline editor open. Keyboard edits to both contours survive saving and reopening. Some toolbar icons and point markers render incorrectly.
---

Launched the Intel slice of [RoboFont 4.6](https://robofont.com/download/)
offline with a local UFO 3 font containing one glyph. The original launch
aborted at `_wcsrchr`. With the Perry libffi provider built locally, Python
3.12 then reached PyObjC and failed to locate `__NSCFType`.

After registering the class at startup, the app displayed a fatal error
dialog. The traceback ends in `objc._lazyimport._loadBundle` during
CoreFoundation setup with `ImportError: Bundle could not be loaded`.
Direct NSBundle lookup and loading passed in a standalone fixture.
Opening the font, editing outlines and saving remain unverified.

### PyObjC framework loading

Retested RoboFont 4.6 offline with the same one-glyph UFO. The bundle
identifier previously arrived as an empty string. Reading the characters
from the NSString subclass let PyObjC load CoreFoundation. It then needed
the legacy `NSCFType` class for opaque signatures. With both classes
available separately, the app imported AppKit and reached line 63 of
`RoboFont.py`.

The bundled Vanilla library declares a Boolean result for `draggingEnded:`.
Perry's NSView reports a void result. PyObjC raises `BadPrototypeError`
when registering `VanillaGroupViewSubclass`. The fatal alert remains,
and opening, editing and saving a font are still unverified.

### Intel launch with Quartz and ruler markers

Retested the unmodified 4.6 app offline with Ring.ufo. Leaving the optional
`draggingEnded:` method to destination subclasses lets PyObjC register
Vanilla's views. Loading Perry's Quartz provider gets past ImageKit.
A Rust extension then called `pthread_equal` with an all-ones thread
handle. Comparing that value without accessing a thread header avoids
the crash.

The app now imports `NSRulerMarker` and starts loading its scripting
window. CoreServices raises `AttributeError` for
`SKIndexCreateWithMutableData` during SearchKit setup. The fatal alert
still appears. Opening, editing and saving the font remain unverified.

### Opening a local UFO on Intel macOS

RoboFont 4.6 now imports SearchKit, Launch Services and Security and loads
its text styles and font overview classes. In an offline session with
`Ring.ufo`, the application delegate reached URL scheme setup. PyObjC
reported that it expected an unsigned long and received `RFURLScheme`.
Choosing Continue let RoboFont register 13 document types and begin
opening the font.

When the loading window became main, the notification handler raised
`AttributeError` for `NSWindow.document`. Choosing Continue again
revealed a 250 × 60 window with a progress bar and “Opening…”.
The font editor did not appear during the 85-second launch test.
Outline editing and saving remain unverified.

### First launch and document setup

Launched the x86_64 build of RoboFont 4.6 offline with a fresh profile and a local copy of Ring.ufo. The RFURLScheme and window document exceptions from #1184 no longer interrupt startup. I chose No at the optional Mechanic extension prompt. RoboFont registered the UFO document type and created a 250 × 60 window, but the font editor did not appear. Opening, editing and saving a glyph remain unverified.

### Opening Ring.ufo

With a fresh offline profile, I declined the optional Mechanic extension. The opening window now gets past the overlapping window positions that stalled #1185. The URL resource query returns its output values through PyObjC and the document controller starts presenting the file.

The trace records a new 700 × 500 window. Before it becomes usable, RoboFont reports that an object of type CFAttributedStringRef has no length. Choosing Continue leads to a fatal error dialog. Editing and saving remain unverified.

### Font overview setup

On a fresh offline launch of the Intel build with Ring.ufo, I declined the optional Mechanic extension. The app created a 700 × 500 window and displayed the same CFAttributedStringRef length alert as in #1186.

A separate diagnostic run traced the exceptions before RoboFont tried to log them. Setup now gets past setTabPosition: and setCanRemoveAllRows:. The next failure is the missing NSPredicateEditorRowTemplate initializer initWithCompoundTypes:. The editor remains unavailable.

### Glyph collection setup

I launched the unmodified Intel build offline with a fresh profile and Ring.ufo, then declined the optional Mechanic extension. The app created the 700 × 500 window but stopped before displaying the editor. The visible alert still reports a CFAttributedStringRef length error.

A separate diagnostic run got through compound and comparison template creation and the request for template views. The first exception that interrupted the font overview was “No attribute shadow” in the glyph collection’s _colorsFromDefaults method. Editing and saving remain unverified.

### Reading the font overview filter

I launched the Intel build offline with a fresh profile and a local copy of Ring.ufo. After I declined the optional Mechanic extension, RoboFont created a 700 × 500 window but displayed the CFAttributedStringRef length alert before showing the editor.

A separate diagnostic run got past the shadow factory, rule editor toggle and view image lookups. The first exception interrupting the overview now occurs in getQuery when the predicate editor lacks the predicate getter. The length exception follows during error reporting. Editing and saving remain unverified.

### Opening a UFO package

I launched the unmodified Intel build offline with a fresh profile and a copy of Ring.ufo. I declined the optional Mechanic extension. RoboFont displayed “Opening Large Fonts” even for this one-glyph font. After I clicked OK, the app reported a CFAttributedStringRef length error before displaying the editor.

A separate diagnostic run got past filter queries, row removal and the workspace file lookup. The external UFO editor menu then tried to iterate over None in toolbarExternalUFOEdit.pyc at line 78. The length error followed while reporting that exception. Editing and saving remain unverified.

### Editing font metadata

I opened a copy of Ring.ufo offline in the unmodified Intel app with a fresh profile. I declined Mechanic, acknowledged Opening Large Fonts and clicked Load All Glyphs. The document displayed menus, toolbar buttons and column headings. The glyph area remained blank even after switching to grid view.

In Font Info under General and Identification, I changed the family name from Ring to RingTrial, clicked OK and chose File → Save. RoboFont displayed a CFAttributedStringRef length error. The new name appeared in fontinfo.plist and in Font Info after I reopened a copy of the saved package with another fresh profile. The original test font was unchanged.

A separate diagnostic launch showed a ValueError in _internalFontDidSave before the length error in the error reporter. This test establishes that the metadata edit persisted. Glyph editing, reliable saves and export remain unverified.

### Saving and reopening a family name change

I opened a copy of Ring.ufo offline with a fresh profile in the unmodified Intel build. I declined Mechanic, acknowledged Opening Large Fonts and clicked Load All Glyphs. Clicking the list button at the bottom left displayed O with width 600, Unicode 004F and two contours. Switching back to the grid removed the column headings, but the grid remained blank.

I changed the family name from Ring to RingTrial in Font Info and chose File → Save. The document remained responsive without a save alert. Both fontinfo.plist and Font Info in a new profile showed RingTrial when I reopened a copy of the saved package.

Double-clicking the O row in list view raised an unrecognized cellSize selector on OC_BuiltinPythonNumber. I could not edit the outline. Export remains unverified.

### Opening an outline from the list

I opened a copy of Ring.ufo offline in the unmodified Intel build with a fresh profile. I declined Mechanic, acknowledged Opening Large Fonts, clicked Load All Glyphs and switched to list view. Double-clicking O displayed a CFAttributedStringRef length error. Clicking Continue led to a fatal error dialog. The outline editor did not become usable.

In separate diagnostic launches, setup passed the segmented control sizing call, the drawing preference and the layer color assignments. The next exception that interrupted setup occurred in updateGlyphPathInLayer at glyphLayer.pyc line 577. PyObjC expected an unsigned long and received a CGFontRef. The length error followed during error reporting.

In another fresh profile I changed the family name to RingTrial in Font Info. File → Save wrote that value to fontinfo.plist without an alert. The grid remained blank and export is unverified.

### Editing and reopening an outline

I launched the unmodified Intel build offline with a fresh profile and a copy of the one-glyph Ring.ufo. I declined the optional Mechanic extension. The grid showed the rectangular O immediately without the large font warning. I switched to list view and double-clicked O to open the outline editor.

I used Select All Contours, Shift+Right and Save. The saved GLIF showed that all eight points moved ten units to the right. In a second fresh profile I opened a copy of the saved UFO. Its left and right side bearings were 70 and 50, previously 60 and 60. I opened O again, selected both contours, pressed Shift+Left and saved. All eight points returned to their original coordinates. The advance width stayed at 600 and the vertical coordinates stayed unchanged throughout.

The editor is usable for this keyboard workflow. Some toolbar icons are blank and a black rectangle covers a corner of the outline. I could not confirm a point edit by dragging. Export and larger fonts remain untested.
