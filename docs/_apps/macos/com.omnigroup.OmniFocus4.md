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
---

OmniFocus's first-run window is a SwiftUI `WelcomeView` in an
`NSHostingView`, inside a window controller whose nib comes from
`-windowNibPath` (#635). Perry's SwiftUI draws the hosting view's content
inside AppKit (#637), in the view's appearance, so the window is dark as
OmniFocus asks (#639), and updates it after the first frame (#648).

The welcome pictures, such as `Welcome/hero`, are in an asset catalog
compressed with CoreUI's deepmap2, which Perry can't decode; extracting
them on a Mac with `Scripts/extract-assets.sh` gives Perry PNGs to use
instead. Tested with the x86_64 SwiftUI runtime from CI.
