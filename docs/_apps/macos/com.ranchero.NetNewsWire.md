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
  - pr: 522
    date: 2026-12-02
    perry: "acb5038a"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, downloading its feeds with their unread counts. Show Sites Drawer opens the sites list along the right edge of the window, with its Description box and the Open in Browser and Subscribe buttons. The article pane is blank, and the Headlines table's header reads 0 news items.
    screenshots:
      - url: https://github.com/user-attachments/assets/24eea324-080a-495b-9fd7-8fad89dbe3e8
        caption: The Sites Drawer open on the right of the main window
  - pr: 525
    date: 2026-12-02
    perry: "14a69250"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, downloading its feeds with their unread counts, and selecting a feed fills the Headlines table with its stories. The bottom-left button draws its image, where it drew a clipped title. The article pane is blank, and the Headlines table's header reads 0 news items.
    screenshots:
      - url: https://github.com/user-attachments/assets/b6c57493-f8f5-4b8b-b36a-67e6034c511c
        caption: Daring Fireball selected, with its headlines
  - pr: 533
    date: 2026-12-02
    perry: "83ac4491"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, downloading its feeds with their unread counts. A selected headline row now draws its blue highlight with the row's text over it, where it drew blank. The article pane is blank, and the Headlines table's header reads 0 news items.
    screenshots:
      - url: https://github.com/user-attachments/assets/1271840c-8b20-4044-92bc-df8b87482464
        caption: A headline selected in the Headlines table
  - pr: 535
    date: 2026-12-02
    perry: "2a655202"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, downloading its feeds with their unread counts. Choosing Preferences now opens the Preferences window on its General pane, with its toolbar of panes, where it aborted. The other panes are not checked, and some labels of the General pane truncate. The article pane is blank, and the Headlines table's header reads 0 news items.
    screenshots:
      - url: https://github.com/user-attachments/assets/33e71e63-fc94-46fe-b534-d6c0a9a719d5
        caption: The Preferences window on its General pane
  - pr: 536
    date: 2026-12-02
    perry: "a7cc0e4b"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, downloading its feeds with their unread counts. Every Preferences pane and inner tab opens, and the Colors pane's color wells show the app's colors, where all drew blue. Choosing a new color is not checked, and many Preferences labels truncate. The article pane is blank, and the Headlines table's header reads 0 news items.
    screenshots:
      - url: https://github.com/user-attachments/assets/26757651-91c4-45ad-927b-b9f2dead4f4a
        caption: The Colors preferences, with the app's colors in their wells
  - pr: 540
    date: 2026-12-03
    perry: "1ba96d6c"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, downloading its feeds with their unread counts. The Preferences views tried show their labels in full, wrapped where they have two lines, where many ended in an ellipsis. Choosing a new color in the preferences is not checked. The article pane is blank, and the Headlines table's header reads 0 news items.
    screenshots:
      - url: https://github.com/user-attachments/assets/4c77b218-2bb3-4ad1-b577-4d22325dd413
        caption: The General preferences, with their labels in full
  - pr: 545
    date: 2026-12-03
    perry: "c7e8bec4"
    platform: macos
    cpu: i386
    app_version: "3.1.7"
    hardware: HP Notebook
    os: Debian 13
    resolution: "781x658"
    level: 3
    source: body
    notes: Launches and keeps running, downloading its feeds. Selecting a headline shows the article, styled, below the Headlines table. The Info, About, Subscribe and New Smart List windows open. The favicon beside the feed name in an article is blank, and no page thumbnail has been seen drawn.
    screenshots:
      - url: https://github.com/user-attachments/assets/458fb627-147f-4eb1-886e-2e6068b841d8
        caption: A styled article under the Headlines table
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
subscriptions list shows their unread counts. The Sites Drawer opens over the window's edge, as Perry's windows have
no attached windows. Articles stay blank in a container without WPE
WebKit.
