---
name: Bean
bundle_id: "com.SevenYearsDreaming.Bean"
platform: macos
kind: app
developer: James Hoover
tags: [ObjC]
reports:
  - pr: 257
    date: 2026-11-21
    perry: "6f05abc3"
    platform: macos
    cpu: i386
    app_version: "2.4.5"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "791x699"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 3
    source: body
    notes: Launches and shows its full Cocoa UI, the document window with its menu bar, toolbar and editing area, which fills the window once the scroll view grows its text view to the clip view's width. The page draws dark rather than as a white sheet.
    screenshots:
      - url: https://github.com/user-attachments/assets/421cafa6-848f-4ad2-8ee3-216359953ca0
        caption: The untitled document window, its editing area filling the width
  - date: 2026-11-23
    perry: "6eb937e2"
    platform: macos
    cpu: ppc
    app_version: "2.4.5"
    hardware: QEMU mac99 (PowerPC G4)
    os: Swift Linux
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "SDL_VIDEO_DRIVER=wayland"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: maintainer
    resolution: "1280x800"
    notes: Its PowerPC slice launches on 32-bit PowerPC Linux and shows the document window with its menu bar, toolbar, white page and status bar. The page keeps its first size when the window grows, and the status bar's counts read "(null)" beside a stray number.
    screenshots:
      - url: https://github.com/user-attachments/assets/010b94ea-2f9e-4cdb-82e3-926b5dedd5ba
        caption: The PowerPC slice's document window, maximized, its page still at its first size
  - date: 2026-11-25
    perry: "43712cc5"
    platform: macos
    cpu: ppc
    app_version: "2.4.5"
    hardware: QEMU mac99 (PowerPC G4)
    os: Swift Linux
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "SDL_VIDEO_DRIVER=wayland"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: maintainer
    resolution: "1280x800"
    notes: Its PowerPC slice draws in the same colors as its i386 slice, black menu text and the toolbar's own icon colors, now that QuartzCore's layer images and Cacao's textures keep their bytes in order on big-endian machines. The status bar's counts still read "(null)" beside a stray number.
    screenshots:
      - url: https://github.com/user-attachments/assets/07ca2a7c-35ea-445c-be66-070a874b399e
        caption: The PowerPC slice's document window in its true colors, beside a sway terminal
  - pr: 473
    date: 2026-11-30
    perry: "ce8baee7"
    platform: macos
    cpu: i386
    app_version: "2.4.5"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "791x699"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 3
    source: body
    notes: Draws its page as a white sheet, counts words and characters in the status bar, and zooms with its slider, the field beside it reading "123%". The Preferences window's toolbar switches between its panes, and with View's horizontal scroll bar on, a new document scrolls sideways when zoomed past the window.
    screenshots:
      - url: https://github.com/user-attachments/assets/9a55aab1-f889-42b7-bcbd-7bf05376d855
        caption: A document at 220%, its text on a white page, scrolled with the horizontal scroller
  - pr: 482
    date: 2026-11-30
    perry: "95af8ff4"
    platform: macos
    cpu: i386
    app_version: "2.4.5"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "791x699"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 3
    source: screenshot
    notes: Opens its untitled document and takes typing on its white page, the status bar counting words and characters as they are typed. A new document's view starts scrolled partway down its page rather than at the top.
    screenshots:
      - url: https://github.com/user-attachments/assets/863363bd-2407-42b0-b93b-f4db6a2138bf
        caption: Two lines typed on the page, with 22 words and 111 characters counted
  - pr: 552
    date: 2026-12-06
    perry: "1cc6fe05"
    platform: macos
    cpu: i386
    app_version: "2.4.5"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1280x900"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: Launches without the continue overrides, opens an untitled document, and updates the word and character counts as text is entered. The document still opens partway down the page.
---

A small i386 Cocoa word processor, nib-based on AppKit with some Carbon.
It launches under `perry32` and brings up its document window with the full
menu bar and toolbar. Its text view loaded narrower than the window until
the scroll view was taught to grow a filling document view to its clip
view's width; the editing area now fills the window. The page still draws
dark rather than as a white sheet. Needs `PERRY_UNIMPLEMENTED=continue` and
`PERRY_OBJC_UNRECOGNIZED=continue`, and the i386 build itself needs the
`NSView.encode(with:)` overflow fix to compile.

Its PowerPC slice runs under `perry` built for 32-bit PowerPC Linux, in a
sway session on an emulated G4 (QEMU's mac99), with the loader
translating between Darwin's ppc calling convention and Linux's (see
[Documentation/powerpc.md](https://github.com/MillerTechnologyPeru/Perry/blob/master/Documentation/powerpc.md)).
The window comes up with the right colors only with a Mesa that labels its
software-rendered Wayland buffers by their byte order; stock Mesa on
big-endian hands them to the compositor with red, green, blue and alpha
mixed up, so grey draws lavender and black blue. Inside the window, its
menu text and toolbar icons came out faint and recolored until
QuartzCore exchanged red and blue in layer images by their bytes rather
than as little-endian words, and Cacao gave SDL its pixels as `RGBA32`
and `BGRA32`, the bytes on any machine, rather than as `ABGR8888`, which
is those bytes only on a little-endian one. When the window grows,
the page and its margins stay at their first size and the vertical
scroller sits partway down. The status bar shows "Words: (null)" and
"Chars: (null)", and a stray number beside the line count.

Under `perry32` on Debian the i386 slice now draws a white page, where it
was teal because `kCFBooleanFalse` read as true and turned on Bean's
alternate colors. The zoom field reads "123%" now that a Mac OS X 10.0
number format takes its percent sign literally, and the slider beside it,
once a stand-in that drew its value as text, is a real NSSlider. Zooming
scales the page through the view's bounds rather than its frame, and a
nib's 64-bit numbers are no longer cut to 32 bits, which had left the
slider's minimum NaN. In Preferences (at the bottom of the Edit menu, where
Perry moves it), the toolbar's buttons switch panes now that a toolbar item
gives back the very identifier object Bean compares by pointer. With
"Horizontal scroll bar" checked, new documents keep their horizontal
scroller and scroll sideways when zoomed. Bean's preferences are kept in
`~/.perry/Containers/com.SevenYearsDreaming.Bean/`.

The latest i386 test used `perry32` with a fresh container in an offline
Xvfb session. After scrolling to the top, the page showed **Bean in Perry**
and the status bar reported three words and 13 characters. The PowerPC
slice of the same bundle awaits a separate test on the offline iBook.

[Untitled document with typed text and live counts](https://raw.githubusercontent.com/MillerTechnologyPeru/Perry/443c91f0099fc892cf643135e78db4feb1b866eb/Screenshots/bean-i386/untitled-document.png)
