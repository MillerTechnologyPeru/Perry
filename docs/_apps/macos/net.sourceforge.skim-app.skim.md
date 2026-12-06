---
name: Skim
bundle_id: "net.sourceforge.skim-app.skim"
platform: macos
kind: app
tags: [ObjC]
reports:
  - pr: 554
    date: 2026-12-06
    perry: "c641d320"
    platform: macos
    cpu: i386
    app_version: "1.2.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1280x900"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: Opens and renders a multipage PDF with restored toolbar icons. Next, Previous, Back, and Forward work from the toolbar and Go menu. Search and annotations remain unsupported.
    screenshots:
      - url: https://github.com/user-attachments/assets/cbdc12fa-7718-41cd-b4f0-b93a5ddd7c0b
        caption: Restored toolbar and sidebar icons with a rendered PDF
      - url: https://github.com/user-attachments/assets/30b59508-2fc4-421c-8a87-9101bfa18315
        caption: Page 3 of 3 after Back
      - url: https://github.com/user-attachments/assets/132b404d-2b64-4ae8-995e-9803e01ae44b
        caption: Page 2 of 3 after Forward
---

Skim ran under `perry32` with Perry's normal error handling in a fresh
offline Xvfb session. The document window measured 1000×682 pixels and
rendered through SDL's OpenGL ES 2 backend.

The toolbar and Go menu each moved through **1 → 2 → 3 → 2 → 3 → 2**
using Next, Next, Previous, Back, and Forward. The rendered text and
status-bar page number matched after each step. The same application
binary also contains a PowerPC slice, which awaits a separate run.
