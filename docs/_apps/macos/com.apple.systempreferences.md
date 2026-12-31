---
name: System Preferences
bundle_id: "com.apple.systempreferences"
platform: macos
kind: app
developer: Darling
tags: [ObjC]
reports:
  - pr: 1282
    date: 2026-12-31
    perry: "8b209dd4"
    platform: macos
    cpu: x86_64
    app_version: "14.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1280x900"
    env:
      - "PERRY_NATIVE_FRAMEWORKS=off"
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 4
    source: body
    notes: All five Darling panes opened. General restored the accent color and document closing preference after relaunch. Some menu labels truncate.
---

## Programmatic preference panes in #1282

I ran the Intel System Preferences 14.0 build from
[Darling’s x86_64 distribution](https://github.com/darlinghq/darling/releases/download/ci--rest-x86_64/rest.x86_64.c97f270ddd7e.tar.zst).
I copied its five bundles from `System/Library/PreferencePanes` to
`~/Library/PreferencePanes` in a disposable profile. The app can list
the icons without the framework, but clicking General previously
showed an alert because the pane’s superclass was missing.

With the PreferencePanes provider, I opened General, Keyboard, Language &
Region, Date & Time and Darling in one session, using Show All between
panes. Selecting Keyboard in Darling’s sidebar displayed its options.
Command-Q exited with status zero.

In General I selected the purple accent and enabled “Ask to keep changes
when closing documents”. Both controls kept their values after Show All
and reopening General. A new process with the saved profile reopened
General with both choices intact. The app’s preferences plist contained
`AppleAccentColor = 5` and `NSCloseAlwaysConfirmsChanges = true`.
This checks persistence within the profile. Effects on other apps and
the host desktop remain unverified. Some long menu labels truncate.

The Intel preference_pane fixture passed in strict mode. It checks the
bundle, main view, focus chain, selection state and both deferred
unselection notifications. The provider covers programmatically built
panes. Loading a main view from a nib and dynamic help menus remain
unsupported.
