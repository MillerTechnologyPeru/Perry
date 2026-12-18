---
name: iTunes
bundle_id: "com.apple.iTunes"
platform: macos
kind: app
developer: Apple
tags: [C++]
reports:
  - pr: 721
    date: 2026-12-15
    perry: "f74d67ff"
    platform: macos
    cpu: i386
    app_version: "7.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x768"
    env:
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: Play, Pause, resume and replay respond at the visible button position on the desktop. Verified audio transitions in the iTunes PipeWire stream.
  - pr: 718
    date: 2026-12-15
    perry: "0971ce91"
    platform: macos
    cpu: i386
    app_version: "7.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: Imports a WAV file and plays it with the library and transport controls visible. Drawing is slow and audio timing is uneven.
  - pr: 762
    date: 2026-12-16
    perry: "cb1ce777"
    platform: macos
    cpu: i386
    app_version: "7.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x768"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: >-
      The library window draws with its toolbar, sidebar, Store pane, scroll bars and search field in place.
      Play, pause, resume, volume, sorting, the sidebar and selecting a song work, but the Movies view is black
      and clicking the search field or opening grid view stops iTunes.
    screenshots:
      - url: https://github.com/user-attachments/assets/994da049-b1f1-474e-98f6-6df5e6bb1edb
        caption: Library with a song playing and the volume turned down
      - url: https://github.com/user-attachments/assets/194d6f86-1303-4ed7-b47c-d1710792f3aa
        caption: Toolbar before play, playing, paused, still paused and playing again
      - url: https://github.com/user-attachments/assets/02a61388-0e01-4d4f-b769-668b8e6a9c4b
        caption: Library sorted by Album
      - url: https://github.com/user-attachments/assets/129b3614-6200-41ed-937c-149385c10115
        caption: Movies view, black where its content should be
      - url: https://github.com/user-attachments/assets/5e2d9902-e915-4567-a815-df9b80e59594
        caption: Library with the song selected
  - pr: 782
    date: 2026-12-16
    perry: "82fcfe89"
    platform: macos
    cpu: i386
    app_version: "7.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x768"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: >-
      The search field takes typing and filters the library. Pressing Backspace once the field is empty
      stops iTunes, and so does the album view button.
    screenshots:
      - url: https://github.com/user-attachments/assets/ad75e7bd-e74d-4f18-aad4-2bbb4bf8af39
        caption: 'Searching for "perry" finds the song'
      - url: https://github.com/user-attachments/assets/cbf9d451-b2bc-48dc-a195-af9601b7a4d0
        caption: 'Searching for "perryzzz" finds nothing'
      - url: https://github.com/user-attachments/assets/f5fc175a-6278-439a-a1d9-5561a889fe35
        caption: Escape clears the search and the song is listed again
  - pr: 784
    date: 2026-12-16
    perry: "49c5b4d8"
    platform: macos
    cpu: i386
    app_version: "7.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x768"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: >-
      The album view opens and Cover Flow draws its artwork, but Cover Flow covers the whole window,
      so the other views can't be seen again after it.
    screenshots:
      - url: https://github.com/user-attachments/assets/c6249764-b6fa-47a9-a753-f123ff2a08e0
        caption: Album view with the song selected
      - url: https://github.com/user-attachments/assets/c8406265-55e9-4f2c-a57a-6d9dd68155b5
        caption: Cover Flow draws the artwork, over the whole window
  - pr: 794
    date: 2026-12-16
    perry: "5f768f9b"
    platform: macos
    cpu: i386
    app_version: "7.7"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1024x768"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: >-
      Cover Flow is a panel over the song list, and the list, album and Cover Flow views can be switched
      between. Backspace in an empty search field no longer stops iTunes.
    screenshots:
      - url: https://github.com/user-attachments/assets/b7101fca-1843-4046-b955-da6e8d4088b7
        caption: Cover Flow in its panel over the song list
      - url: https://github.com/user-attachments/assets/7e88f2c4-1060-4eb6-b0fc-8132607edfc4
        caption: Album view after Cover Flow, with the bottom bar whole
  - pr: 844
    date: 2026-12-18
    perry: "f5694830"
    platform: macos
    cpu: x86_64
    app_version: "12.6.5"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1280x800"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: >-
      The main window opens on the Welcome page, with its toolbar, navigation bar and buttons drawn.
      After "No Thanks" the library opens, with the attached iPhone under Devices. Playback, syncing
      and the iTunes Store were not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/f2329a76-14ea-41e4-998e-ca71cdb9c23c
        caption: The Welcome page
      - url: https://github.com/user-attachments/assets/69a9c2ae-74e7-4a6a-a7f0-bc787526685c
        caption: The Welcome page with an iPhone attached, its button beside "Music"
      - url: https://github.com/user-attachments/assets/7e6e2ff0-0606-4a0d-9f84-a73c03a45413
        caption: The library after "No Thanks", with the iPhone under Devices
      - url: https://github.com/user-attachments/assets/abf2a5ab-edcc-4073-8ac8-962cd581226c
        caption: The iPhone's Summary page, with its serial number blurred
  - pr: 857
    date: 2026-12-18
    perry: "f238b346"
    platform: macos
    cpu: x86_64
    app_version: "12.6.5"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1280x800"
    env:
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: >-
      The iPhone's Summary page scrolls, and the Music pop-up menu and Up Next popover open and close.
      The margin around a menu is see-through, which shows black without a compositor. The For You tab
      still stops iTunes, and there is no menu bar.
    screenshots:
      - url: https://github.com/user-attachments/assets/c42d6a87-e00b-457c-b78a-a95d67861eea
        caption: The Music pop-up menu, its margin black without a compositor
      - url: https://github.com/user-attachments/assets/3ec08f83-7969-4bbe-9b40-1fc582b91f7e
        caption: The iPhone's Summary page scrolled to Options, its serial number blurred
---

## Scrolling and menus in iTunes 12.6.5

[PR #857](https://github.com/MillerTechnologyPeru/Perry/pull/857) was tested
with iTunes 12.6.5's x86_64 build under Xvfb on the OptiPlex, offline, with
an iPhone 4S attached. The build was an older tree with this change added,
not master.

| Step | Result |
| --- | --- |
| Open the Music pop-up menu | The menu draws, on a black margin where it was grey |
| Open the Up Next popover | It opens and closes |
| Open the iPhone's Summary page and scroll down three times | It scrolls to Options and draws cleanly |

Scrolling the Summary page used to stop iTunes. Xvfb has no compositor, so
the see-through margin iTunes leaves around its menus for a shadow shows
black; a desktop with a compositor wasn't tried. Clicking the For You tab
still stops iTunes, after it asks for WebKit's C API, which Perry lacks, and
no menu bar is drawn, so
About iTunes and Preferences weren't opened. Nothing on the iPhone was
synced, backed up or changed.

## iTunes 12.6.5 on x86_64

[PR #844](https://github.com/MillerTechnologyPeru/Perry/pull/844) was tested
with iTunes 12.6.5's x86_64 build under Xvfb on the OptiPlex, offline, with
its licence already accepted. It builds on
[PR #836](https://github.com/MillerTechnologyPeru/Perry/pull/836), which
sends iTunes the Apple event it launches with, and
[PR #835](https://github.com/MillerTechnologyPeru/Perry/pull/835), without
which iTunes made its main window and never showed it.

| Step | Result |
| --- | --- |
| Start iTunes | The main window opens on the Welcome page |
| Look at the toolbar | The transport buttons, volume slider, Apple logo, list button and search field are drawn |
| Look at the navigation bar | The arrows, the "Music" menu and the Library, For You, Browse and Store tabs are drawn |
| Attach an iPhone and start iTunes | The same window, with the iPhone's button beside "Music" |
| Click "No Thanks" | The library opens: its sidebar with the iPhone under Devices, and the empty Music page |
| Click the iPhone's button beside "Music" | Its Summary page opens, with its capacity, iOS version, backup options and storage bar |

Before PR #844 the top of the window was cut off, because Perry decoded none
of the images in iTunes' asset catalog. The picture on the empty Music page
is cut off at the window's right edge, which wasn't compared with a Mac.
Scrolling the Summary page stops iTunes, because Perry's views lack
`scrollRect:by:`. Nothing on the iPhone was synced, backed up or changed.
Playback and the iTunes Store were not tried. 23 of the catalog's images are still not decoded, and are drawn from
another scale where the catalog has one.

## Switching between the views

[PR #794](https://github.com/MillerTechnologyPeru/Perry/pull/794) was tested
with the Leopard i386 build under Xvfb on the OptiPlex, with a library
holding the 16-second **Perry Notes**, which has no artwork. It builds on
[PR #793](https://github.com/MillerTechnologyPeru/Perry/pull/793), which
draws Cover Flow in its place.

| Step | Result |
| --- | --- |
| Click the Cover Flow button | Cover Flow opens over the list, with the sidebar, toolbar and bottom bar around it |
| Click the list or album view button | Cover Flow goes away and that view is drawn |
| Switch between the three views again | Each opens every time, and iTunes keeps running |
| Backspace and Delete in an empty search field | Nothing happens, and iTunes keeps running |
| Type "perry" with Cover Flow open | The song is found, 1 of 1 |

The machine was busy, and a view took up to 16 seconds to change. An album
with artwork, flipping through several albums, full-screen Cover Flow,
playback in these views and the visualizer were not tested.

## The album view and Cover Flow

[PR #784](https://github.com/MillerTechnologyPeru/Perry/pull/784) was tested
with the Leopard i386 build under Xvfb on the OptiPlex, with a library
holding the 16-second **Perry Notes**, which has no artwork.

| Step | Result |
| --- | --- |
| Click the album view button | The list moves over for an artwork column, which is blank |
| Click the Cover Flow button | iTunes' own picture for a song without artwork is drawn, with its reflection and the song's name |
| Click the list view button | iTunes keeps running, but Cover Flow still covers the window |

The album view button used to stop iTunes. Cover Flow should be a panel over
the list: iTunes gives its place with `AGL_BUFFER_RECT`, which Perry doesn't
act on. An album with artwork, playback in these views and the visualizer
were not tested.

## The search field

[PR #782](https://github.com/MillerTechnologyPeru/Perry/pull/782) was tested
with the Leopard i386 build under Xvfb on the OptiPlex, with a library
holding the 16-second **Perry Notes**. A picture was taken after each step.

| Step | Result |
| --- | --- |
| Click the search field | It gets its focus ring |
| Type "perry" | The song is found, 1 of 1 |
| Type "zzz" after it | Nothing is found, 0 of 1 |
| Backspace three times | The song comes back |
| Left arrow twice, then "x" | The letter goes in the middle, "perxry" |
| Escape | The field is cleared and the song is listed |
| Type "z z", with a space | Nothing is found, and playback does not start |
| Backspace three times | The field is empty and the song is listed |

Clicking the search field used to stop iTunes. Pressing Backspace once the
field is empty still does, through a fault in AppKit's text view that this
change does not fix. The album view button now stops at QuickTime's
`RectMatrix`, which is missing; that was tried with an earlier build of this
work that also had [PR #779](https://github.com/MillerTechnologyPeru/Perry/pull/779),
and without it iTunes stops sooner, at `CGLSetOption`. Cover Flow, the
Movies view and playback were not tried again.

## Drawing and the sidebar

[PR #762](https://github.com/MillerTechnologyPeru/Perry/pull/762) was tested
with the Leopard i386 build under Xvfb on the OptiPlex, with a library
holding the 16-second **Perry Notes**. A picture was taken after each click.

| Step | Result |
| --- | --- |
| Start and cancel the setup assistant | The library window opens |
| Play, pause, resume | Plays, stops at 0:01 and stays there, then goes on from 0:02 |
| Volume | The slider moves |
| Album column | The list sorts by Album |
| Movies | iTunes keeps running, but the view is black |
| Music | The library comes back |
| Select the song | Its row is highlighted |

Clicking the sidebar used to stop iTunes. Clicking the search field still
does, because `TXNClick` is missing, and so does grid view, because
`QuadToQuadMatrix` is missing. Both were last tried before this change,
which doesn't add them. Audio output, the iTunes Store, importing a CD, a
real display and PowerPC were not tested.

## Playback controls on the desktop

[PR #721](https://github.com/MillerTechnologyPeru/Perry/pull/721) was tested offline
with the Leopard i386 build and SDL software rendering on the OptiPlex.
Open the 16-second **Perry Notes** stereo WAV, skip optional setup and let
playback finish. Click Play, pause after two seconds, resume, then wait for
the track to end and click Play again. The desktop placed the window 27
pixels above its requested position. All eight clicks across two runs at the center of the
visible button worked.

| Action | Button changed | PipeWire audio changed |
| --- | ---: | ---: |
| Play | 155–160 ms | 148–190 ms |
| Pause | 146–148 ms | 45–79 ms |
| Resume | 144–150 ms | 125–148 ms |
| Replay after completion | 152–155 ms | 172–178 ms |

These are approximate times from mouse release with optimized
graphics and text libraries. The test sampled the button pixels and the
iTunes output stream. Both runs had intermittent audio gaps during
playback, including a 1.28-second gap during the first replay. Physical
speaker latency remains unverified.

## Earlier playback tests

The Leopard i386 build ran offline under Xvfb with normal Perry error
handling. The playback test used the changes based on `45cae755` before
the rebase for [PR #718](https://github.com/MillerTechnologyPeru/Perry/pull/718).

Launch iTunes with a 16-second, 44.1 kHz stereo WAV as the open document.
Skip optional setup. The Music library lists **Perry Notes** with a
duration of 0:16. The imported file matches the original byte for byte.
The toolbar, source list, playlists, column headings and playback progress
render in the main window.

The 48 kHz stereo capture from the output unit before the GStreamer
sink spans 15.712 seconds. The dominant frequency in each of the 16
sample windows matches the expected tone. Gaps between audio renders
reached 1.13 seconds. Physical speaker output remains unverified.

A repeat test with the Play button produced three complete 16-second
captures, each matching all 16 tones. One additional attempt stopped
after 0.13 seconds. The interface can take tens of seconds to respond
to playback controls.

The setup assistant omits explanatory text and some sidebar labels are
clipped. Library persistence and PowerPC remain untested.
