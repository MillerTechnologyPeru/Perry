---
name: Firefox
bundle_id: "org.mozilla.firefox"
platform: macos
kind: app
developer: Mozilla
tags: [C++, ObjC]
reports:
  - pr: 796
    date: 2026-12-17
    perry: "f81a4fd1"
    platform: macos
    cpu: i386
    app_version: "3.6.28"
    hardware: HP Notebook
    os: Debian 12
    level: 3
    source: body
    notes: Runs with no environment flags. A fresh profile starts, the browser window opens, a typed address loads, and the Preferences and About windows render.
  - pr: 783
    date: 2026-12-16
    perry: "27d77c9d"
    platform: macos
    cpu: i386
    app_version: "3.6.28"
    hardware: HP Notebook
    os: Debian 12
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
    level: 3
    source: body
    notes: The browser window opens with its menus, toolbar and tabs, and loads a page typed into the address bar. Little beyond that has been tried.
---

[PR #783](https://github.com/MillerTechnologyPeru/Perry/pull/783) was tested
with the i386 build. On a new home folder Firefox makes its default profile,
opens the browser window and asks whether to be the default browser. After No,
typing `http://example.com/` in the address bar loads the page.

The default start page reports "Server not found", because its host no longer
resolves.

[PR #796](https://github.com/MillerTechnologyPeru/Perry/pull/796) added the
calls Firefox was missing, so it runs without `PERRY_UNIMPLEMENTED=continue` or
`PERRY_OBJC_UNRECOGNIZED=continue`. A fresh profile starts, `http://example.com/`
loads, and the Preferences and About windows render.
