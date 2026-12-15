---
name: Final Cut Pro
bundle_id: "com.apple.FinalCutPro"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 727
    date: 2026-12-15
    perry: "669238e6"
    platform: macos
    cpu: i386
    app_version: "6.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "SDL_RENDER_DRIVER=software"
    level: 2
    source: body
    notes: The Licensing window renders all four fields, labels, buttons and the focus ring. Typing, Backspace and Tab work. Testing stopped before license submission.
    screenshots:
      - url: https://github.com/user-attachments/assets/5dcd3518-f14a-4646-9657-2affc2e9f6bd
        caption: Licensing window with focus in the Organization field
---

The [Licensing window](https://github.com/MillerTechnologyPeru/Perry/pull/727#issuecomment-7750513841)
shows sample text in the first name, last name and organization fields.
Backspace corrected a typing error, and Tab moved the focus ring between
fields. The serial number field stayed empty. License validation, the
editor and media workflows remain untested.

Final Cut Studio 2 supplies both i386 and PowerPC slices. Only i386 was
tested. Perry ran offline under Xvfb with normal error handling, ProKit,
the Studio support frameworks and Leopard’s QTKit and Bom frameworks.
ProKit uses Bom to read its theme archive. The local AppKit build used
the earlier Core Text implementation because the cached i386 build plan
lacked SwiftText.
