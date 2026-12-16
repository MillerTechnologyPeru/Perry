---
name: Firefox
bundle_id: "org.mozilla.firefox"
platform: macos
kind: app
developer: Mozilla
tags: [C++, ObjC]
reports:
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
