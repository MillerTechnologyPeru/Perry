---
name: TextEdit
bundle_id: "com.apple.TextEdit"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 482
    date: 2026-11-30
    perry: "95af8ff4"
    platform: macos
    cpu: i386
    app_version: "1.5"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "535x450"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 3
    source: body
    notes: Mac OS X 10.5's TextEdit opens an untitled rich text document at launch and takes typing. The window is titled "TextEdit" rather than "Untitled", and the ruler and some text view settings are not there yet.
    screenshots:
      - url: https://github.com/user-attachments/assets/ba5de40a-6d78-4280-9235-1e5e4fae00ca
        caption: The untitled document, typed into
  - pr: 740
    date: 2026-12-15
    perry: "76442c8a"
    platform: macos
    cpu: x86_64
    app_version: "1.20"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "778x476"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: Tahoe TextEdit opens an Untitled document with its default TextKit 2 layout. Typing, Backspace and arrow-key edits render without diagnostic fallbacks. Saving and reopening remain unverified.
    screenshots:
      - url: https://github.com/user-attachments/assets/368f75ae-84a2-4e6f-aa09-96bf6f33c187
        caption: Blank Untitled document with the insertion point visible
      - url: https://github.com/user-attachments/assets/d06e0993-b8ce-4d8d-b958-db170de1f0ef
        caption: Two typed lines before correcting “Tahox”
      - url: https://github.com/user-attachments/assets/556a7df4-39c0-4368-866b-beb28a879d70
        caption: The second line after correction to “Tahoe 26.”
  - pr: 744
    date: 2026-12-15
    perry: "0bae2f04"
    platform: macos
    cpu: x86_64
    app_version: "1.20"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "778x476"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_APPEARANCE=dark"
    level: 3
    source: body
    notes: The toolbar formats selected text and subsequent typing. Swatches, the color wheel, brightness, opacity and clearing highlights work without diagnostic fallbacks.
    screenshots:
      - url: https://github.com/user-attachments/assets/c01b2390-813f-4866-96d9-20abaa7c6b77
        caption: Blank rich text document with the formatting toolbar and tab ruler
      - url: https://github.com/user-attachments/assets/3074860b-08cb-4e49-bd57-7cb6c02537ec
        caption: Centered heading, highlighted text and a custom color applied with the wheel
      - url: https://github.com/user-attachments/assets/74209376-76e0-4dad-b015-0c574247f8a5
        caption: Text color palette alongside the Colors panel with brightness and opacity controls
  - pr: 1269
    date: 2026-12-31
    perry: "c2df030a"
    platform: macos
    cpu: x86_64
    app_version: "1.9"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_OPEN=<absolute path to test.rtf>"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 4
    source: body
    notes: Darling build 309 opened, edited, saved and reopened a two-line RTF with bold and regular text. Requires the Perry AppKit provider.
  - pr: 1271
    date: 2026-12-31
    perry: "5937f788"
    platform: macos
    cpu: x86_64
    app_version: "1.9"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_OPEN=<absolute path to test.txt>"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 4
    source: body
    notes: Converted plain text to RTF, saved a bold heading and reopened the result. Original and existing sibling files were preserved. Requires the Perry AppKit provider.
---

## macOS Tahoe 26.7.4

[PR #740](https://github.com/MillerTechnologyPeru/Perry/pull/740) tested
TextEdit 1.20 (415) on x86_64. The blank document filled the window before
the first keystroke. Typing on two lines, moving the caret and correcting
“Tahox” to “Tahoe 26.” worked with the default TextKit 2 layout. Both
diagnostic continue modes were unset.

The test used an incremental build based on cf351e38 with the changes
from the PR before rebasing. At that point the highlight menu was empty.

[PR #744](https://github.com/MillerTechnologyPeru/Perry/pull/744) tested
the rich text toolbar and ruler in dark mode. Font family, style, size,
underline, strikethrough, paragraph alignment, list prefixes and tab stops
worked in an untitled document. The swatches and Colors panel changed
selected text. After adjusting brightness and opacity, typing continued
in the chosen color. Choosing No Color after typing highlighted “abc”
left “def” unhighlighted on the same line.

This run used a cached incremental build before rebasing, with both
diagnostic continue modes unset. Lists use plain text prefixes. The
Colors panel supports the wheel, brightness and opacity. Saving and
reopening formatted documents remain unverified.

## Mac OS X Leopard

Copied from Mac OS X 10.5.8 (`/Applications/TextEdit.app`, build 244). It
names its document types after pasteboard types (`NSRTFPboardType`,
`NSStringPboardType`), as AppKit did before UTIs, and opens its untitled
document through its own `NSDocumentController` subclass, which marks it
transient for a file opened later to replace.

The nearest published source is Apple's TextEdit 1.6 sample code (Mac OS X
10.6); 1.5's matches it in these respects except that 1.6's `defaultType`
returns UTIs.

## TextEdit 1.9 (309) on Intel macOS in #1269

I tested the x86_64 TextEdit.app from [Darling's December 30 archive](https://github.com/darlinghq/darling/releases/download/ci--rest-x86_64/rest.x86_64.c97f270ddd7e.tar.zst), under `gui/usr/libexec/darling/Applications`. This is a separate build from TextEdit 1.20 and the 10.0 Public Beta listed by Darling.

With the installed native frameworks the application stopped at the dockMenu outlet. With `PERRY_NATIVE_FRAMEWORKS=off`, the previous provider skipped that outlet and crashed while inserting the missing base URL key during document loading. The updated provider connected the outlet and opened this test.rtf using `PERRY_APPKIT_OPEN` set to its absolute path.

```rtf
{\rtf1\ansi{\fonttbl{\f0 Helvetica;}}\f0\fs28\b North trail\b0\par Cedar grove}
```

The heading appeared in bold 14-point Helvetica and the second line in regular text. I pressed Command-Up, typed `Upper `, saved with Command-S and quit. A fresh profile opened a byte-identical copy of the saved file. “Upper North trail” was bold and “Cedar grove” remained on its own line in regular type. Both processes exited normally.

The two new Intel fixtures passed in strict mode, as did the paragraph, Control, kill and undo fixtures. The earlier build aborted in the Dock menu fixture and returned 4 when it read raw markup in the RTF test. The level 4 result covers basic RTF editing with the provider setting above. The installed native AppKit is unchanged. Desktop Dock interaction, complex formatting and attachment round trips remain unverified.

## Make Rich Text in #1271

I opened a UTF-8 test.txt containing “Trail guide” and “Café at noon” on separate lines in the Intel build of TextEdit 1.9 (309) distributed by Darling. Command-Shift-T previously aborted in `performActivityWithSynchronousWaiting:usingBlock:`. With the updated Perry AppKit provider the same shortcut displayed the formatting toolbar and changed the window title to test.rtf. I selected the first line, clicked Bold and pressed Command-S. A fresh profile opened a byte-identical copy of test.rtf with the heading in bold and the accented second line in regular type.

Perry preserves the original when an in-place autosave changes the file format and extension. I compared test.txt byte for byte after conversion. In a separate run with an existing test.rtf, TextEdit wrote test 2.rtf and left both existing files unchanged. All three runs exited normally.

The new Intel fixture passed in strict mode along with four existing fixtures for the Dock menu, RTF, menu actions and paragraph navigation. Document activities and file access have independent queues. This test covers the provider with native frameworks disabled. Separate recovery files, untitled draft autosave, package conversions and the reverse conversion remain unverified. A draft without a destination reports an error and stays edited.
