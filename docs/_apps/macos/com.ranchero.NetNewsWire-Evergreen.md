---
name: NetNewsWire for Mac
bundle_id: "com.ranchero.NetNewsWire-Evergreen"
platform: macos
kind: app
tags: [Swift, ObjC, C++]
reports:
  - pr: 67
    date: 2026-11-06
    perry: "6f5d03ca"
    platform: macos
    cpu: arm64
    app_version: "7.2.1"
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    notes: Launches and shows its sidebar, timeline and detail panes; the article pane is not shown yet.
  - pr: 72
    date: 2026-11-07
    perry: "9a0318bf"
    platform: macos
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    notes: Loads its feeds and shows a selected feed's articles in the timeline.
  - pr: 77
    date: 2026-11-07
    perry: "fc8f20d9"
    platform: macos
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 3
    source: body
    notes: The article pane shows the selected article through WPE WebKit.
  - pr: 81
    date: 2026-11-07
    perry: "44347d9c"
    platform: macos
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 4
    source: body
    notes: Article links open in the desktop's browser.
  - pr: 89
    date: 2026-11-07
    perry: "68615b9c"
    platform: macos
    cpu: arm64
    hardware: Lenovo Duet 3
    os: Debian sid
    level: 4
    source: body
    notes: Its timeline scrolls by touch with momentum, in frames of about 8 to 12 ms.
  - pr: 341
    date: 2026-11-24
    perry: "8e6d985f"
    platform: macos
    cpu: x86_64
    app_version: "7.3.1"
    hardware: HP Notebook
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1"
    level: 3
    source: body
    notes: The x86_64 build reaches its main window with its menus, toolbar, sidebar, timeline and article pane; its default feeds don't appear yet.
  - pr: 364
    date: 2026-11-24
    perry: "bf61cc47"
    platform: macos
    cpu: x86_64
    app_version: "7.3.1"
    hardware: HP Notebook
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1"
    level: 3
    source: body
    notes: The arrow keys move through the article list and between it and the article, and Tab moves between panes; only the list with the keyboard shows its selection in blue.
  - pr: 365
    date: 2026-11-24
    perry: "d4a5bce1"
    platform: macos
    cpu: x86_64
    app_version: "7.3.1"
    hardware: HP Notebook
    resolution: "1230x515@1"
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1"
    level: 4
    source: body
    notes: Its default feeds load with their icons, articles and unread counts, and the selected article shows in the article pane; a few feed icons in ICO format don't show.
    screenshots:
      - url: https://github.com/user-attachments/assets/ba9450c7-a0a1-4be1-b488-51ea55bb0005
        caption: A Daring Fireball article, with the article list focused
  - pr: 374
    date: 2026-11-24
    perry: "eaed83a8"
    platform: macos
    cpu: x86_64
    app_version: "7.3.1"
    hardware: HP Notebook
    resolution: "1230x515@1"
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1"
    level: 4
    source: body
    notes: Feed icons served as ICO files show, such as Julia Evans' and Michael Tsai's; inessential shows none, since its site serves an empty favicon.ico.
    screenshots:
      - url: https://github.com/user-attachments/assets/56670485-3a75-42f9-891a-4cf64dc4172b
        caption: Julia Evans' feed, with ICO icons in the sidebar
  - pr: 388
    date: 2026-11-24
    perry: "5d226456"
    platform: macos
    cpu: x86_64
    app_version: "7.3.1"
    hardware: HP Notebook
    os: Debian 13
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1"
    level: 4
    source: body
    notes: The article pane's header shows the feed's icon, which the app serves to its page through its own URL scheme.
  - pr: 955
    date: 2026-12-29
    perry: "81526c76"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Reads cached articles and marks them read with mouse and keyboard navigation. Starring failed, some toolbar icons were missing and live feed refresh was unverified.
  - pr: 1000
    date: 2026-12-29
    perry: "5562ed78"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: The toolbar star saves the selected article to Starred. Mark as Unstarred clears the flag. Tested offline with two cached articles. Live feed refresh remains unverified.
  - pr: 1001
    date: 2026-12-29
    perry: "80bf3678"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: Edit → Undo and Redo remove and restore an article star. Ctrl+Z and Ctrl+Shift+Z do the same in the focused timeline. Tested offline with cached articles. Live refresh remains unverified.
  - pr: 1003
    date: 2026-12-29
    perry: "3961e900"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
    level: 4
    source: body
    notes: Fetched an RSS feed over isolated HTTP. Toolbar search filters as you type and clearing it restores the timeline. A second profile verified incremental refresh and read flags. Public feed services remain untested.
  - pr: 1087
    date: 2026-12-30
    perry: "e4a3106a"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
    level: 4
    source: body
    notes: The local RSS feed loaded three articles. Selecting one rendered its body and reduced the unread count to two. Preferences still crashes with the installed Swift runtime.
  - pr: 1088
    date: 2026-12-30
    perry: "7ea171a1"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
    level: 4
    source: body
    notes: Escape dismissed Add Feed while the URL field had focus. After refocusing the main window I opened a local article and saw the unread count fall from three to two.
  - pr: 1097
    date: 2026-12-30
    perry: "cb7850e1"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
    level: 4
    source: body
    notes: Escape returned keyboard focus to the reader after Add Feed. Command-N reopened the dialog and keyboard navigation displayed an article without a focus workaround.
  - pr: 1098
    date: 2026-12-30
    perry: "2a1053c1"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
    level: 4
    source: body
    notes: Return submitted the Add Feed URL. The new subscription and its article remained available after restarting with the feed XML offline.
  - pr: 1099
    date: 2026-12-30
    perry: "05ef0405"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
    level: 4
    source: body
    notes: The sidebar and timeline now start below the toolbar. The first story was visible and clickable in both a fresh profile and the saved two-feed profile.
  - pr: 1197
    date: 2026-12-30
    perry: "59c4b79f"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
      - "GSETTINGS_SCHEMA_DIR=<GTK 4 schema directory>"
      - "GSETTINGS_BACKEND=memory"
      - "GSK_RENDERER=cairo"
    level: 4
    source: body
    notes: OPML import opened the file chooser and added a nested feed. Export preserved the folder and both unique subscriptions. The imported story reopened offline after restart.
  - pr: 1249
    date: 2026-12-31
    perry: "e0eeb772"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
      - "GSETTINGS_SCHEMA_DIR=<GTK 4 schema directory>"
      - "GSETTINGS_BACKEND=memory"
      - "GSK_RENDERER=cairo"
    level: 4
    source: body
    notes: With the flat runtime and a local effective icon bridge, Preferences showed labeled panes and local account details. Toolbar icons remain blank and the Name field is clipped.
  - pr: 1274
    date: 2026-12-31
    perry: "ab658119"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
      - "GSETTINGS_SCHEMA_DIR=<GTK 4 schema directory>"
      - "GSETTINGS_BACKEND=memory"
      - "GSK_RENDERER=cairo"
    level: 4
    source: body
    notes: Rename and New Folder sheets share the parent menu. The renamed feed, empty folder and cached stories survived restart. Uses the flat runtime and local icon bridge.
  - pr: 1275
    date: 2026-12-31
    perry: "6429c098"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
      - "GSETTINGS_SCHEMA_DIR=<GTK 4 schema directory>"
      - "GSETTINGS_BACKEND=memory"
      - "GSK_RENDERER=cairo"
    level: 4
    source: body
    notes: Dragging a single subscription into a folder persisted in OPML and the cached articles reopened offline. Uses the flat runtime and local icon bridge.
  - pr: 1276
    date: 2026-12-31
    perry: "112e4085"
    platform: macos
    cpu: x86_64
    app_version: "7.2.1"
    hardware: x86_64 cloud VM
    resolution: "1600x1000"
    os: Debian 13
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_URL_TRACE=1"
      - "NO_PROXY=127.0.0.1,192.0.2.1"
      - "GSETTINGS_SCHEMA_DIR=<GTK 4 schema directory>"
      - "GSETTINGS_BACKEND=memory"
      - "GSK_RENDERER=cairo"
    level: 4
    source: body
    notes: Two selected feeds moved together into one folder. The unselected feed stayed at the top level and all three URLs survived restart. Uses the flat runtime and local icon bridge.
---

The earlier x86_64 runs use the release from GitHub, a universal binary, in the
`perry-dev` image from the Dockerfile (Debian 13) on a Debian 12 laptop.
They need an x86_64 macOS Swift runtime (`PERRY_SWIFT_RUNTIME`) with
Perry's overlays and a `libswiftFoundation.dylib` built from
`Darwin/Foundation` for `x86_64-apple-macos15.0`. The app also needs the
images from `Scripts/extract-assets.sh`: it force-unwraps
`faviconTemplateImage`, a deepmap2 and vector rendition. Inside the
container, WebKit's web process can't make its bubblewrap sandbox, hence
`WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1`.

For #955 the unmodified 7.2.1 release ran under Xvfb with Perry's SQLite,
Network, UserNotifications and CoreSpotlight providers, WPE WebKit 2.48.3
and the Intel macOS Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
The toolbar loaded its custom symbol from Assets.car without extracted images.

A fresh profile listed ten default feeds. Refresh in an isolated network
did not reach a local RSS server. The offline reading test used a separate
profile with a local OPML subscription and two sample articles inserted
into its SQLite cache before launch. Both bodies rendered, and pressing
Down selected the second article. Both read flags persisted. The toolbar
star left the second article unstarred.

## Article stars in #1000

Repeated the Intel test from #955 with automatic updates disabled. Both
cached articles started read and unstarred. In Local news, clicking the
toolbar star on “Market returns to the square” added a star to its row.
The Starred smart feed listed only that article. Choosing Article →
Mark as Unstarred cleared its flag. A separate SQLite connection confirmed
the selected row changed from 0 to 1 and back to 0 while the other row
stayed at 0. Both read flags stayed set.

The timeline requires an undo manager to perform these commands. The
window now supplies one through the responder chain. Undo and Redo menu
actions were not verified.

## Undo and Redo in #1001

On the same Intel build and two-article fixture as #1000, Edit → Undo
was previously disabled after starring the second article. Undo now
clears the star and enables Redo Mark Starred. Choosing it restores
the star and enables Undo Mark Starred.

With the timeline focused in X11, Ctrl+Z and Ctrl+Shift+Z repeated
the cycle. A separate SQLite connection saw the second article’s
star flag change from 1 to 0 and back to 1 in both tests. The first
article remained unstarred and both read flags stayed set.

## RSS refresh and toolbar search in #1003

A loopback-only network causes NetNewsWire to skip refresh. A private
Linux network namespace with a virtual Ethernet pair and a default route
allowed the app to reach a local HTTP server at `192.0.2.1:8181` without
access to the internet. The server supplied RSS 2.0 with stable GUIDs.

With a fresh profile containing the subscription OPML and no article
database, NetNewsWire fetched three articles. Typing “riverside” in the
toolbar narrowed the timeline to the single matching title. Clicking the
clear button restored all three. This test used default error handling.

A separate profile using both continuation flags from #1001 started with
two fetched articles, one marked read. After the nine-minute refresh
interval, launching again fetched the changed feed. SQLite contained
three distinct articles with both original read flags intact. Selecting
the new article displayed its body and marked it read. SQLite integrity
checks passed. The test server did not provide a favicon on port 80.


## Browser lookup and account images in #1087

I repeated the isolated local RSS test from #1003 using a fresh profile,
the x86_64 app and default error handling. Local news showed three
unread stories. Selecting “Library extends weekend hours” displayed the
article body and reduced the count to two.

Command-Comma originally stopped at the missing NSWorkspace selector
for listing URL handlers. The desktop lookup now reports the registered
default web handler. Preferences still stopped with signal 4 in NetNewsWire
on the installed Swift runtime. That runtime predates the effective icon
change. The NSURL provider returned an NSImage in a separate Intel test,
but the Swift overlay still needs an integrated test.

The catalog decoder read the Feedly and local account images at both
scales directly from Assets.car. I could not verify the Accounts pane.

## Cancel Add Feed on Intel macOS (#1088)

With a local RSS feed selected, Command-N opened Add Feed. Pressing Escape
in the empty URL field hid the dialog without adding a subscription.
I explicitly returned X11 focus to the reader and selected “Market returns
to the square”. The article body appeared and the unread count dropped to
two. This run used an isolated network with a local HTTP server. The
Preferences crash from #1087 remains unresolved.

## Keyboard focus after closing Add Feed (#1097)

I tested the x86_64 app with a local RSS feed on an isolated Xvfb
display without a window manager. Previously Escape hid Add Feed but
X11 reported window 0 for keyboard focus. Command-N then had no effect.

On the updated build, Escape returned focus to Local news. Command-N
opened Add Feed again. With the reader focused, I ran
`Scripts/test-netnewswire-focus.sh` to check two more Command-N and
Escape cycles. The script uses xdotool and checks the focused window
after each shortcut. It failed on the previous build after the first
Escape and passed on the updated build.

I then pressed Tab and Down. The reader displayed the body of
“Library extends weekend hours” and the unread count fell to two.
The subscription list still contained one feed. The Preferences issue
from #1087 remains open.

## Subscribing from the keyboard (#1098)

I opened Add Feed with Command-N and typed a second RSS URL on the
isolated test network. Previously Return left the dialog open and the
server received no request until I clicked Add. With the updated build,
Return fetched studio.xml once. Studio news appeared in the sidebar
and All Unread increased from three to four.

I quit, removed studio.xml from the local server and reopened the same
profile. On My Mac was collapsed and the toolbar partly covered the
first row. After expanding the account and selecting Studio news,
I clicked its one article. The reading pane showed “Studio opens Friday”
and the complete body without fetching the feed again. Subscriptions.opml
contained each feed once and SQLite's integrity check passed.

The Preferences crash from #1087 remains unresolved.

## First rows below the toolbar (#1099)

I tested the x86_64 reader with an isolated local RSS feed and a copy
of the two-feed profile from #1098. Previously the toolbar obscured
the account headings and the first story title. The sidebar now starts
38 pixels lower and the timeline starts 33 pixels lower because its
container already leaves five pixels above it.

In the fresh profile I selected Local news and clicked the first story,
“Riverside trail opens on Friday”. The body appeared and the unread count
fell from three to two. In the saved profile both account headings were
visible. I selected Studio news and opened “Studio opens Friday” from
the top row with the feed XML still offline. The reading pane showed
the complete cached article. The Preferences issue from #1087 remains.

## Importing and exporting subscriptions in #1197

File → Import Subscriptions previously aborted when NetNewsWire asked
NSOpenPanel to set its download policy for iCloud files. The panel now
retains both the download and conflict resolution settings. This test
used local files and Zenity with the GTK 4 file chooser schemas installed.

I exported Local news, added a Studios folder with a Studio news feed
to a copy of the OPML, then imported that copy into a profile already
subscribed to Local news. All Unread rose from three to four. Opening
“Studio opens Friday” displayed the body and reduced the count to three.
I exported again and parsed the resulting OPML. Each feed URL appeared
once and Studio news was inside Studios.

I relaunched with the saved profile and an empty feed server directory.
The folder alone showed an empty list. Expanding Studios and selecting
Studio news let me reopen the complete cached story. This test did not
cover iCloud downloads or conflict resolution. The Preferences crash
from #1087 remains open.

## Preferences on Intel Macs in #1249

This test used the flat runtime from #987 and a **local test bridge**
for the effective icon change in #1087. The bridge forwards the
requested key to NSURL and puts the resulting image in the Swift
resource values. The published runtime alone still lacks that change.
An earlier version of the bridge intermittently stopped at the browser
lookup. The final two trials used string hashing for the resource keys.

Command-Comma opened General with chromium.desktop as the system
browser. The toolbar requested icons and labels but only showed an
empty selection rectangle. AppKit now reserves a label band and draws
General, Accounts and Advanced. The icon areas are still blank.

Selecting On My Mac in Accounts previously stopped at the missing
_baselineOffsetsAtSize: method on the hosted SwiftUI text field.
With baseline measurements in the hosting view, two fresh profiles
showed identical account details, including Type and the Active switch.
I switched to Advanced and back to General. The Name field is clipped.
No account was added or modified. The split runtime separately failed
to resolve the SwiftUI body of AccountsDetailView.

The Intel scroll_toolbar_overlap fixture failed at check 11 before
the change. It now passes when switching between icon-only, labeled
and default modes. The hosting_text_baselines fixture reproduced
the missing selector and now passes with two heights and a nontext view.

## Rename and New Folder in #1274

I used the Intel slice of NetNewsWire 7.2.1 with the flat Swift runtime and the local effective icon bridge described in #1249. A private HTTP server supplied one RSS feed containing three articles. The Rename and New Folder sheets each displayed a second File, Edit, View, Go, Article and Help menu. Rename measured 424 × 142 pixels.

With the updated provider I opened the contextual menu for Local news and chose Rename. The sheet measured 424 × 116 pixels and the parent kept its menu. I changed the name to Riverside Daily and pressed Return. File → New Folder also opened without a duplicate menu. I entered City Desk and confirmed with Return.

The saved OPML contained the original feed URL with the new title and an empty City Desk folder. I reopened a copy of the saved profile with an empty server directory. Both names remained in the sidebar. Opening “Riverside trail opens on Friday” displayed the cached article and reduced the unread count from three to two. The folder and feed were siblings. Dragging the feed into the folder did not move it in the earlier run.

The extended Intel full-screen menu fixture failed at check 9 before the fix and passed afterward, including redisplaying the sheet as an independent window with its own menu. The tab drag, indexed menu and toolbar overlap fixtures passed in strict mode.

## Moving a subscription in #1275

I used the Intel slice of NetNewsWire 7.2.1, the flat Swift runtime and the local effective icon bridge from #1249. The starting profile from #1274 had a feed named Riverside Daily and an empty City Desk folder as siblings under On My Mac.

Previously, dragging the feed onto the folder left the two rows unchanged. The outline now asks the data source for its pasteboard writer and makes a private pasteboard with the writer's representations, including the feed's property list. The data source can reject a drop or redirect it to another item and child index.

I selected Riverside Daily and dragged it onto City Desk. Expanding the folder showed the feed and all three articles. I parsed Subscriptions.opml and verified that the original feed URL occurred once, nested under City Desk. I reopened a copy of the profile with an empty feed server directory. The folder still contained the feed. “Riverside trail opens on Friday” opened with its cached body, and the unread count fell to two.

The Intel outline fixture covers a rejected drop, a copy outside the source's allowed operations and an accepted move redirected to child index zero. It checks that the general clipboard stays unchanged. The earlier provider failed at the first validation check. The updated provider also passed the external clipboard, pasteboard image and preparation, tab drag and attached sheet menu fixtures.

This covers one row dropped onto another row of the same outline. There is no drag preview, hover expansion, autoscrolling, multi-row drag or cross-window transfer in this path.

## Moving multiple subscriptions in #1276

I tested NetNewsWire 7.2.1 for Intel macOS using the flat Swift runtime and the local effective icon bridge from #1249. Three RSS feeds on an isolated HTTP server supplied five articles. I clicked Science Review, Command-clicked Riverside Daily, then dragged Riverside Daily onto the empty City Desk folder.

The previous build moved only Riverside Daily. With this change, a press on a selected row keeps the group together until a drag begins or the mouse is released. The drag supplies each writer’s pasteboard item in sidebar order. Releasing without dragging still selects one row.

I parsed Subscriptions.opml before and after reopening the saved profile with an empty feed server directory. Each URL appeared once. City Desk contained Riverside Daily and Science Review, while Travel Notes remained at the top level. Opening “Science Review weekly” displayed the cached article and reduced the folder’s unread count from four to three.

The Intel outline fixture failed at check 5 on the previous build. It now passes with reverse-order selection, two distinct item payloads, a redirected drop and a plain click. The attached sheet, tab drag, clipboard image, pasteboard preparation and external clipboard fixtures passed as well. This covers a local drag within one outline. Cross-window transfers, autoscrolling and hover expansion remain unsupported in this path.
