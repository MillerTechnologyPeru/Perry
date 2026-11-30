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
---

Copied from Mac OS X 10.5.8 (`/Applications/TextEdit.app`, build 244). It
names its document types after pasteboard types (`NSRTFPboardType`,
`NSStringPboardType`), as AppKit did before UTIs, and opens its untitled
document through its own `NSDocumentController` subclass, which marks it
transient for a file opened later to replace.

The nearest published source is Apple's TextEdit 1.6 sample code (Mac OS X
10.6); 1.5's matches it in these respects except that 1.6's `defaultType`
returns UTIs.
