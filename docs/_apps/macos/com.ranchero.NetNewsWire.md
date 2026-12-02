---
name: NetNewsWire 3
bundle_id: "com.ranchero.NetNewsWire"
platform: macos
kind: app
tags: [ObjC]
reports:
  - pr: 500
    date: 2026-12-01
    perry: "a4f92508"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, showing its main window with the toolbar, Headlines table, article pane and style menu. The subscriptions list doesn't show, feeds can't download yet, and the split view's divider draws as a thick blue bar.
    screenshots:
      - url: https://github.com/user-attachments/assets/ff2977f7-17d9-478d-a7c6-eabb5456f75d
        caption: The main window, with its toolbar, Headlines table and article pane
  - pr: 509
    date: 2026-12-01
    perry: "be2fe6e0"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, and downloads its feeds in full. The subscriptions list shows every feed with its unread count (159 in Latest News). The Headlines table stays empty until a feed is selected, and the article pane is blank.
    screenshots:
      - url: https://github.com/user-attachments/assets/3ad75c83-7623-4315-a502-efd43f0a5d51
        caption: The main window, with the subscriptions list and its unread counts
---

The i386 Cocoa NetNewsWire 3, run under `perry32` in the `perry-dev`
image (Debian 13) on a Debian laptop. It crashed after about three seconds
until NSThread's perform-on-thread methods borrowed their receiver: its
`-[RSHTTPDownloader release]` sends `release` to the main thread, and a
retain and release around that call recursed until the thread's stack ran
out. It opened an empty style document (the Install Style panel) at launch
until Perry stopped giving document types the app only views as the
default type.

Feeds download over CFNetwork's HTTP read streams, which send their
requests, follow redirects and deliver a body of any size, and the
subscriptions list shows their unread counts. Articles stay blank in a
container without WPE WebKit.
