---
name: MacDown
bundle_id: "com.uranusjr.macdown"
platform: macos
kind: app
tags: [ObjC]
reports:
  - pr: 104
    date: 2026-11-09
    perry: "72113371"
    platform: macos
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    notes: Opens a Markdown file with a highlighted editor and live preview; typing was not tried.
  - pr: 111
    date: 2026-11-09
    perry: "0dd2c0d8"
    platform: macos
    cpu: x86_64
    app_version: "0.7.3"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    level: 3
    source: body
    notes: Opens a Markdown file in its editor and live preview, with its menu bar.
  - pr: 113
    date: 2026-11-09
    perry: "d8cf94d1"
    platform: macos
    cpu: x86_64
    app_version: "0.7.3"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    level: 4
    source: body
    notes: Shows its theme and syntax highlighting, and typed text reaches the live preview.
  - pr: 474
    date: 2026-11-30
    perry: "848884f8"
    platform: macos
    cpu: x86_64
    app_version: "0.7.3"
    hardware: HP Notebook
    os: Debian 12
    env:
      - "WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1"
    level: 4
    source: body
    notes: Opens a Markdown file, colours the syntax of text as it is typed, renders it in the live preview and saves it. The update prompt's app icon is blank.
    screenshots:
      - url: https://github.com/user-attachments/assets/12db6c61-98f1-46a3-8788-9860966eecc4
        caption: Typed Markdown, highlighted and previewed
---

In a container without user namespaces, WebKitGTK can't start its sandbox
and the preview's web process aborts the app, so it runs there with
`WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1`, as `Scripts/docker-test.sh`
sets it.
