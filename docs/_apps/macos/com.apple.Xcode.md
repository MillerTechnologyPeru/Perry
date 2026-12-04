---
name: Xcode 2.5
bundle_id: "com.apple.Xcode"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 549
    date: 2026-12-04
    perry: "3045a1a4"
    platform: macos
    cpu: i386
    app_version: "2.5"
    hardware: HP Notebook
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 2
    source: body
    notes: With missing functions and methods skipped, the New User assistant opens and pages from Welcome to File Management. After Finish, New Project raises Xcode's "already running modal" assertion. Without the two settings it quits at launch.
    screenshots:
      - url: https://github.com/user-attachments/assets/1ac7742a-5f73-4a6a-95dc-264cb3b6fc55
        caption: The New User assistant's Welcome page
---

The i386 Xcode from Apple's Xcode 2.5 developer disk, run under `perry32`
in the `perry-dev` image (Debian 13) on a Debian laptop, with its
`DeveloperTools` folder mounted at `/Developer`.

Core Data's i386 provider needs a Swift compiler with
[the typed-error fix](https://github.com/swiftlang/swift/pull/94316):
Swift 6.4.3 crashes building it. PDFKit, vmutils, AppleScriptKit and
OSAKit have no provider.
