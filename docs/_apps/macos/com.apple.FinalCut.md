---
name: Final Cut Pro X
bundle_id: "com.apple.FinalCut"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 737
    date: 2026-12-15
    perry: "acf9a7d8"
    platform: macos
    cpu: x86_64
    app_version: "10.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: The editor opens. Clicking File opens the menu and Escape dismisses it. Some toolbar icons are blank and Command-N did not open the new project dialog.
    screenshots:
      - url: https://github.com/user-attachments/assets/3a00ea35-3bbc-4484-9732-694e6ae2aff9
        caption: Editor with the Event Library, empty viewer and Project Library
      - url: https://github.com/user-attachments/assets/a4156e99-f8fb-4d74-ba71-320ac167040f
        caption: File menu showing New Project, New Event and Import
---

Build 179114 reached the editor without diagnostic fallbacks. The viewer
showed “No Sequence” and the Project Library offered to create a project.
The editor remained responsive after closing the File menu. Project
creation, import, editing, playback and export remain unverified.

The offline test used an incremental build of acf9a7d8 with the changes
from [PR #737](https://github.com/MillerTechnologyPeru/Perry/pull/737)
before the rebase. The test prefix included Apple ProKit 7, Leopard’s
Bom.framework and iLife ’11’s iLifeMediaBrowser 2.5 (466). The iLife ’09
version lacked `setTableTextFont:`.
