---
name: iWeb ’09
bundle_id: "com.apple.iWeb"
platform: macos
kind: app
developer: Apple
tags: [ObjC]
reports:
  - pr: 575
    date: 2026-12-07
    perry: "afac2b4b"
    platform: macos
    cpu: i386
    app_version: "3.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1440x1000"
    graphics: OpenGL ES 2
    level: 3
    source: body
    notes: Creates, edits, saves, and reopens a new site. Save loses follow-up text edits on a reopened page, and longer sessions can exhaust the i386 address space.
    screenshots:
      - url: https://github.com/user-attachments/assets/8a25102c-a290-422a-90ee-e6b792424ab9
        caption: Edited Welcome page after reopening
  - pr: 580
    date: 2026-12-07
    perry: "19be34d8"
    platform: macos
    cpu: i386
    app_version: "3.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1440x1000"
    graphics: OpenGL ES 2
    level: 4
    source: body
    notes: Saves an edited heading on a reopened site and publishes a one-page site to a local folder. Firefox renders the exported heading, photo, and Welcome navigation.
    screenshots:
      - url: https://github.com/user-attachments/assets/64806fd1-a60d-4871-97a1-428f7334fbf7
        caption: Published Welcome page in Firefox
  - pr: 584
    date: 2026-12-07
    perry: "9967db4a"
    platform: macos
    cpu: i386
    app_version: "3.0"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1440x1000"
    graphics: OpenGL ES 2
    level: 4
    source: body
    notes: Publishes a two-page site and republishes after renaming the second page. Firefox follows both links, both edited headings and all six images survive, and the old URL returns 404.
    screenshots:
      - url: https://github.com/user-attachments/assets/4df6a1f8-6b26-4bb2-928e-2a43605e0f93
        caption: Republished Welcome page with the Gallery link in Firefox
      - url: https://github.com/user-attachments/assets/681cec64-e39e-4fd3-bee1-a25301da521a
        caption: Renamed Gallery page with the saved heading and photo in Firefox
---

The test used iWeb 3.0 (build 300) from iLife ’09 in an offline Xvfb
session with normal Perry error handling. Command-S saved the edited
Welcome heading in the nested page XML inside `Domain.sites2`. After a
clean quit and relaunch, the heading and layout rendered again and the
index and page archive checksums matched the saved copies. The PowerPC
slice awaits a separate test.

The follow-up test edited the Welcome heading after reopening the site,
saved it again, and verified the new heading after relaunch. iWeb
published the site with the native folder picker in an offline Xvfb
session with the GTK portal disabled. The generated index redirected
to Welcome, and Firefox displayed the edited heading, photo, and
navigation. The test covered one page. FTP and MobileMe were untested.

The multipage test published two edited White-theme Welcome pages,
quit iWeb, reopened the site, and renamed Welcome 2 to Gallery in
the Page Inspector. After republishing to the same local folder,
Firefox followed the navigation in both directions and displayed
the edited headings. All three image files on each page matched the
first export byte for byte. The site feed retained both page IDs and
linked to Gallery, and the old URL returned HTTP 404.
