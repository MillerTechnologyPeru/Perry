---
name: OmniFocus
bundle_id: "com.omnigroup.OmniFocus4"
platform: macos
kind: app
developer: The Omni Group
tags: [Swift, ObjC]
reports:
  - pr: 648
    date: 2026-12-11
    perry: "347bbc71"
    platform: macos
    cpu: x86_64
    app_version: "4.10.2"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    level: 2
    source: body
    notes: Shows its SwiftUI welcome window in Dark Aqua, and Continue steps through its three pages to Set Up. The welcome pictures are missing and each page's text is cut off at the end.
  - pr: 957
    date: 2026-12-29
    perry: "abf78b65"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Resolves framework colors but aborts while resolving WelcomeView.Body in macOS SwiftUI. With the alternate SwiftUI library the File menu opens over a blank window.
  - pr: 1008
    date: 2026-12-29
    perry: "ecf973d4"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "LP_NUM_THREADS=2"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
    level: 2
    source: body
    notes: With the flat runtime and both continuation flags, Continue advances through three welcome pages to Set Up. Artwork is missing. Default error handling stops at WidgetKit.
  - pr: 1030
    date: 2026-12-29
    perry: "e12765ca"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: With a local Intel WidgetCenter build, the first Continue opens page two with default error handling. The second stops at RBAnimation. Artwork is missing. The full Xcode overlay build remains unverified.
  - pr: 1039
    date: 2026-12-29
    perry: "a1bda31d"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Both Continue buttons work with default error handling. Set Up opens Omni Account. Transitions are immediate, artwork is missing and the account field is misaligned. Sign-in and task editing remain untested.
  - pr: 1069
    date: 2026-12-30
    perry: "aded9e32"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: The Account Name field now fills the remaining width and the recovery link is visible. Onboarding artwork is missing. Sign-in and task editing remain untested.
  - pr: 1085
    date: 2026-12-30
    perry: "b8736e64"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: The three welcome illustrations render directly from the framework catalog. Set Up opened the empty account form and Command-Q exited cleanly. Task editing remains untested.
  - pr: 1100
    date: 2026-12-30
    perry: "be11a6e3"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Arrow keys now move the caret and edits follow it in the Omni Account name field. Tested offline without submitting the form. Task editing remains untested.
  - pr: 1113
    date: 2026-12-30
    perry: "dbba68ee"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Select All, Copy, Cut and Paste worked in the account name field with sample text. Verified clipboard contents from a second process. No form was submitted.
  - pr: 1116
    date: 2026-12-30
    perry: "c4c1ce20"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Shift-Left highlighted two characters in the account name. Cut copied just those characters and Paste restored the text. Tested offline without submitting the form.
  - pr: 1123
    date: 2026-12-30
    perry: "114f66bb"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Option-Shift-Left selected the final word in Set Up. Cut and Paste preserved the selection text. Tested offline without submitting the form.
  - pr: 1132
    date: 2026-12-30
    perry: "d30e0c74"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Control-K removed the suffix and Command-Delete cleared the prefix in the account name field. Checked offline without submitting Set Up.
  - pr: 1135
    date: 2026-12-30
    perry: "753b0fd6"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: In Set Up, Undo restored a cut word and its selection. Redo removed the word again. Tested offline without submitting the form.
  - pr: 1139
    date: 2026-12-30
    perry: "2845c17b"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Control-T corrected a typo in Account Name. Undo and Redo reversed and reapplied the swap offline.
  - pr: 1153
    date: 2026-12-30
    perry: "0433ec9a"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Dragging across a word in Account Name now selects it for replacement. Undo operates one typed character at a time. No sign-in or task editing tested.
  - pr: 1196
    date: 2026-12-30
    perry: "21f2098c"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: One Undo restored the selected word after a four-character replacement in Account Name. Redo restored the replacement. Tested offline without signing in.
  - pr: 1203
    date: 2026-12-30
    perry: "e0dd7e5d"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Double-clicking and dragging across two words selects both in Account Name. Replacement, Undo and Redo work offline.
  - pr: 1206
    date: 2026-12-30
    perry: "a74ea345"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Control-Y restores the suffix deleted with Control-K in Account Name. Command-Z undoes the restoration. Tested offline with a local WidgetCenter build.
  - pr: 1223
    date: 2026-12-31
    perry: "832497c0"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Control-P and Shift-Control-N select the full account name. Typing replaces it and Undo restores the selected text. Tested offline with the local WidgetCenter build.
  - pr: 1305
    date: 2026-12-31
    perry: "ccb881bb"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Shift-Option-Left now selects a contraction as one word. Replacement and Undo passed in the offline account form with the local WidgetCenter build.
  - pr: 1323
    date: 2026-12-31
    perry: "42b7cdc2"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Undo after Option-Delete restores the caret in Account Name. Verified offline with the local WidgetCenter build.
---

### Restoring text in Set Up

On the Intel build of OmniFocus 4.9.3, type `sample project notes` in
Account Name. Press Option-Left and Control-K. The field shows
`sample project` with a trailing space. Previously Control-Y left
the field unchanged. It now restores `notes`, and Command-Z removes
that word again. Command-Q exited cleanly.

This test used the same local WidgetCenter runtime as #1203. The
setup form was never submitted. Sign-in and task editing remain
untested.


### 4.9.3

The Intel build passes the lookup of named colors in OmniFocusUI.framework.
The macOS SwiftUI library from [run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259)
lacks the `TabView` type descriptor and selection initializer.

A second test used the same x86_64 Mac executable and a flat runtime
directory containing the files from `platforms/maccatalyst` and the
remaining files from `platforms/macos` in that artifact. This resolved
both imports. The File menu opened, but the welcome area remained empty
even after resizing. Setup was not reached.

### 4.9.3 retest in #1008

With the SwiftUI hosting fix from #1007 and the flat runtime above,
the welcome window now shows text and a working Continue button. The
first two pages lack artwork, and some text sits against the page control.
The third page describes sync and licensing and offers Set Up. Account
setup, trials and task management were not tested.

With default error handling, launch now passes the launch data calls
and stops at WidgetCenter metadata. With only
`PERRY_UNIMPLEMENTED=continue`, the second Continue click stops at
`-[RBAnimation addBezierDuration:controlPoint1:controlPoint2:]`.
Both continuation flags were needed to reach the third page.

### 4.9.3 with WidgetCenter in #1030

The same flat runtime as #1008 stopped at WidgetCenter metadata before
showing a window. Adding an x86_64 Mach-O test build of the WidgetFamily,
WidgetInfo and WidgetCenter code from Perry's Darwin overlay resolved
all three WidgetCenter calls seen at launch. The local build used Swift
IR retargeted to macOS on Linux and omitted the SwiftUI view extension.
The macOS build script now includes the full WidgetKit overlay. Building
it with Xcode and testing that artifact remain outstanding.

With default error handling the first Continue showed the feature list.
The second raised an unrecognized selector exception for
`-[RBAnimation addBezierDuration:controlPoint1:controlPoint2:]`. A separate
launch with only `PERRY_OBJC_UNRECOGNIZED=continue` reached Set Up and
also logged a missing RBDisplayListInterpolator method. Setup, sync
and task editing were not tested.

### 4.9.3 retest in #1039

Using the local WidgetCenter build described in #1030, the Intel app
showed the welcome text, feature list and sync page in order without
either continuation flag. The display list changed without animation.
Set Up opened the Omni Account window with a caret beside Account Name,
close to the right edge of the input area. The welcome illustrations
were still missing.

The test ran offline and stopped at the empty account form. No trial
was started. Authentication, sync and the task editor remain untested.

### 4.10.2

OmniFocus's first-run window is a SwiftUI `WelcomeView` in an
`NSHostingView`, inside a window controller whose nib comes from
`-windowNibPath` (#635). Perry's SwiftUI draws the hosting view's content
inside AppKit (#637), in the view's appearance, so the window is dark as
OmniFocus asks (#639), and updates it after the first frame (#648).

The welcome pictures, such as `Welcome/hero`, are in an asset catalog
compressed with CoreUI's deepmap2, which the tested build could not decode; extracting
them on a Mac with `Scripts/extract-assets.sh` gives Perry PNGs to use
instead. Tested with the x86_64 SwiftUI runtime from CI.

### 4.9.3 account layout (#1069)

With the local WidgetCenter test build from #1030 and default error handling,
I selected Continue twice and then Set Up in a fresh offline profile.
The Account Name field grew from 4 to 310 pixels. The 104-pixel label,
8-pixel gap and field fit the 422-pixel row exactly. The recovery link
is visible. I stopped at the empty form without signing in or starting
a trial. Sync and task editing remain untested.


### 4.9.3 welcome artwork and quit (#1085)

I launched the x86_64 build offline with a fresh profile and the local
WidgetCenter runtime from #1030. Welcome, the interface overview and
the sync page displayed their illustrations from OmniFocusUI.framework
without extracted PNGs. The previous run reported missing images for
`Welcome/hero`, `Welcome/modern-interface` and `Welcome/data-privacy`.

After Continue, Continue and Set Up, I left the account form empty.
Command-Q previously raised an exception for the missing NSMenuItem
parentItem selector. With menu parent lookup implemented, the process
returned zero. I did not sign in, start a trial or test task editing.

### 4.9.3 field editing (#1100)

I opened Set Up offline with the local WidgetCenter runtime from #1030.
After typing `sample` in the Omni Account name field, I pressed Left
twice and typed `x`. Previously this produced `samplex`. The caret now
moves between the p and l and the field shows `sampxle`. Backspace,
Right and forward Delete left `sampl`. Command-Q exited cleanly.

I did not submit the form, start a trial or test task editing.

### 4.9.3 clipboard editing (#1113)

I opened Set Up in fresh offline profiles using the local WidgetCenter
runtime from #1030. On a private X11 display I typed sample, pressed
Left twice and pasted Example. The account field displayed sampExamplele.

Previously Command-A and Command-X left the field unchanged and the
clipboard still contained Example. With the updated build, Cut emptied
the field and a second process read sampExamplele from the clipboard.
Command-V restored the text. In a separate run Command-C copied the
whole selection and left the field unchanged. Both runs exited cleanly
with Command-Q.

The Intel text_field_cut fixture also checked that Copy and Cut leave
a secure field and the previous clipboard contents unchanged. The test
covers whole-field selection. I did not submit the form, start a trial
or test task editing.

### 4.9.3 partial text selection (#1116)

In a fresh offline profile with the local WidgetCenter build from #1030,
I opened Set Up and typed `sample` in the account name field. I pressed
Left twice, then Shift-Left twice. Previously Cut left the field and
clipboard unchanged. Now the field highlights `mp`. Command-X left
`sale` and a second process read `mp` from the clipboard on a private
X11 display. Command-V restored `sample` and Command-Q exited cleanly.

This check covers editing in the setup form. I did not submit the form,
start a trial or test task editing.

### 4.9.3 word selection (#1123)

In a fresh offline profile I opened Set Up with the WidgetCenter test
build from #1030. I typed `sample project` into the account name field
and pressed Option-Shift-Left. The previous build highlighted only
the final `t`. The updated build highlighted `project`. After Command-X,
a second process read `project` from the private X11 clipboard. Command-V
restored the original text. I quit without submitting the form.

This covers keyboard editing in setup. Sign-in, trial activation and
task editing remain untested.

### 4.9.3 deleting text on either side of the caret (#1132)

I used a fresh offline profile and the WidgetCenter test build from
#1030. In Set Up, I typed `sample project` in Account Name. Control-A
followed by Control-Shift-F left the whole field selected on both builds.
I pressed Control-E and Option-Left to put the caret before `project`.

Previously Control-K left the text unchanged and Command-Delete removed
only the space. With this change Control-K removed `project` and
Command-Delete cleared the rest. Command-Q exited cleanly.

The app menu still takes precedence for Control-A. I did not submit the
form, sign in, start a trial or test task editing.

### 4.9.3 undoing a cut in Set Up (#1135)

I launched OmniFocus offline with the WidgetCenter test build from
#1030. In Account Name, I typed `sample project`, selected the final
word with Option-Shift-Left and cut it with Command-X.

On the previous build, Command-Z left the field unchanged. It now
restores `sample project` with `project` selected. Command-Shift-Z cuts
the word again. The trace recorded the Cut, Undo and Redo menu actions.
I quit without submitting the form or starting a trial. Task editing
remains untested.

### 4.9.3 transposing characters in Set Up (#1139)

Using the same offline setup as #1135, I typed `sample por` in Account
Name and pressed Control-B followed by Control-T. The previous build
left the typo unchanged. The field now reads `sample pro`. Command-Z
restored `sample por` and Command-Shift-Z reapplied the correction.
I quit without submitting the form. Task editing remains untested.


### 4.9.3 selecting a word by dragging in Set Up (#1153)

In an offline profile with the same WidgetCenter test build as #1139,
I typed `sample project` in Account Name. I dragged from the start of
`project` to just past its end and typed `plan`. Previously the field
showed `sample planproject`. With this build the drag highlighted
`project` and typing replaced it, leaving `sample plan`.

Command-Z removed the last character, leaving `sample pla`. In a
repeat run, four presses restored `sample project` with the original
word selected. I quit without submitting the form or starting a trial.
Task editing remains untested.

The Intel `text_field_click` fixture also checks reversing a drag across
its starting point and replacing text containing an emoji and a combining
accent. These checks cover single-line editing.

### Undoing a typed replacement (#1196)

In the Omni Account form, type `sample project` in Account Name. Drag
across `project` and type `plan`. With 600 ms between keystrokes, one
Command-Z previously left `sample pla`. With this build, Command-Z
restored `sample project` with `project` selected. Shift-Command-Z
restored `sample plan`.

The Intel text field fixture checks that cursor movement, deletion and
Undo followed by new typing separate edits. It also covers a selection
containing an emoji and combining accent, search fields and secure
fields. The OmniFocus test stopped before submitting the account form.
Sign-in and task editing remain untested.

### Extending a word selection in #1203

In Account Name, type `sample project notes`. Double-click `project`, hold the second click and drag left into `sample`. Previously only the end of `sample` and the following space were selected. Typing `plan` produced `sampplanproject notes`.

The same gesture now selects `sample project`. Typing `plan` leaves `plan notes`. Command-Z restores the original phrase with both words selected. Shift-Command-Z restores `plan notes`. This test used the same local WidgetCenter build as #1196. The account form was never submitted. Sign-in and task editing remain untested.

### Selecting the account name with Control shortcuts (#1223)

In the Omni Account form, type `sample project notes`, press Control-P
and then Shift-Control-N. Type `plan` and press Command-Z.

Previously the field appended `plan` to the original phrase and Undo
cleared the entire field. Control-P now moves to the start, and
Shift-Control-N selects through the end. Typing leaves just `plan`.
Undo restores `sample project notes` with the full phrase selected.

The test used the same local WidgetCenter build as #1206. I closed the
form without submitting it. Sign-in and task editing remain untested.

### Selecting contractions in the account field (#1305)

In OmniFocus 4.9.3, enter `team don't` in Account Name, press
Shift-Option-Left and type `meeting`. Previously the selection covered
only the final `t`, leaving `team don'meeting`. The whole contraction
now gets selected and typing produces `team meeting`. Command-Z
restores the original text with `don't` selected.

I ran both builds offline on Intel with a fresh home and the local
WidgetCenter build from #1223. Both quit normally without submitting
the form. Sign-in and task editing remain untested. Level 2 is unchanged.

### Undo after deleting a word in Account Name

In OmniFocus 4.9.3 on Intel, type `team project`, press Option-Delete,
press Command-Z, then type `s`. Previously Undo selected the restored
word and typing replaced it, leaving `team s`. The caret now returns to
the end of the original text and the field reads `team projects`.

Both runs used fresh offline profiles and the local WidgetCenter build
from #1223. Both quit normally without submitting the form. Sign-in
and task editing remain untested, so the rating stays at Level 2.
