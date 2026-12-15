---
name: Transmission
bundle_id: "org.m0k.transmission"
platform: macos
kind: app
developer: Transmission Project
tags: [ObjC]
reports:
  - pr: 274
    date: 2026-11-22
    perry: "faba4457"
    platform: macos
    cpu: i386
    app_version: "2.42"
    hardware: Dell OptiPlex 7020
    resolution: "515x333"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    os: Debian 13
    level: 3
    source: body
    notes: Shows its legal alert, then its main window with the menu bar, the full toolbar, the filter bar and the status bar, and idles at about 2% CPU. Adding a torrent was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/2ffc4cf2-830e-4d29-8b81-be0845b24d5f
        caption: The main window with its toolbar icons, Quick Look's included
  - pr: 680
    date: 2026-12-11
    perry: "afaa9c4d"
    platform: macos
    cpu: x86_64
    app_version: "2.42"
    hardware: Dell OptiPlex 7020
    resolution: "515x351"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    os: Debian 13
    level: 3
    source: body
    notes: Shows its legal alert, then after I Accept its main window with the menu bar, the full toolbar, the status bar and the transfer list. A torrent opened with PERRY_APPKIT_OPEN shows its Add window; Add puts it in the list, where it verifies the local data and seeds, drawn with its progress bar. Quitting with it active asks to quit in Transmission's sheet, and Quit ends the app. Tested on afaa9c4d with #680.
  - pr: 710
    date: 2026-12-15
    perry: "b7b926cb"
    platform: macos
    cpu: i386
    app_version: "2.22"
    hardware: HP Notebook
    resolution: "515x351"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_APPKIT_QUIET_ALERTS=1"
    os: Debian 12
    level: 3
    source: body
    notes: Shows its main window with the toolbar, filter bar and status bar, and runs a two-minute test without crashing. Adding a torrent, its other windows and networking were not tried.
---

The BitTorrent client's last release for Leopard, run as its i386 slice under
`perry32`. Getting it to its main window took a section-slide overflow fix in
the Objective-C runtime (#270), the i386 System and loader builds brought up
to date, bringing in `kqueue` and the libobjc fallback for Sparkle's
`objc_msgSend` bound to WebKit (#273), and toolbar items that pass their image
to their button (#274). Its `libcrypto.0.9.7` calls and the keychain are
stubs, and `NSLevelIndicatorCell` and `NSPredicateEditorRowTemplate`, which
its peer and filter views subclass, are missing. The non-PIE executable loads
at 0x1000, so the host needs `vm.mmap_min_addr` at 4096.

Its x86_64 slice, run under `perry`, was built for 10.5 too. Its plain
`fstat` expects the layout from before 64-bit inodes, which Perry gave only
32-bit programs until #658; libevent's DNS setup wrote past its buffer and
crashed the engine thread. libevent's kqueue check needed a failed change
returned as Darwin returns it (#659). Growl asks for the app's icon family
through Icon Services, which 64-bit programs didn't have (#664). Sparkle
removes defaults observers it never added and catches the
`NSRangeException` (#665), which needs unwinding through a framework that
has only `__eh_frame` and a personality routine it bound to WebKit (#666).

Its peer encryption, base64 and random numbers come from `libcrypto.0.9.7`,
whose big numbers, Diffie-Hellman (a structure Transmission fills in), RC4
and BIOs Perry takes from Linux's OpenSSL (#671). Its kqueue check passes
because programs from 10.6's SDK and earlier get failed changes back flagged
`EV_ERROR` alone, as their kernels gave them (#668). Each torrent is one
cell across its row, which a 10.5 table delegate gives for no column (#674),
and quitting with active transfers asks in an `NSBeginAlertSheet`, which
x86_64 programs get from #680, while a signal ends the app from the run
loop so the sheet can show (#673).
