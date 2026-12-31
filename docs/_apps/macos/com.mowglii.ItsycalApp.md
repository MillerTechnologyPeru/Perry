---
name: Itsycal
bundle_id: "com.mowglii.ItsycalApp"
platform: macos
kind: app
developer: Sanjay Madan
tags: [ObjC]
reports:
  - pr: 745
    date: 2026-12-16
    perry: "0004aeae"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: Its status item opens the calendar window under it, sized by its constraints, showing the month with today outlined. The month's navigation buttons and the bottom bar's buttons have no images yet, as they are deepmap2 atlases in its asset catalog.
    screenshots:
      - url: https://github.com/user-attachments/assets/f690f36d-d77c-4ddf-8441-0da6e8a9bfb7
        caption: The calendar window opened from the status item
  - pr: 941
    date: 2026-12-29
    perry: "dfa9be31"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
    level: 3
    source: body
    notes: The calendar shows all seven buttons, Next and Today change months, and the gear opens Settings. Calendar access is denied and showing week numbers clips the last column.
  - pr: 967
    date: 2026-12-29
    perry: "c85a58f1"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
    level: 3
    source: body
    notes: Shows week numbers and all seven days together. Changing the calendar size and navigating months work. EventKit is unavailable and the Appearance panel clips some highlight controls.
  - pr: 998
    date: 2026-12-29
    perry: "f36c1d58"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: All seven weekday highlight controls fit and save independently. A fresh launch with the saved settings shades both weekend columns. EventKit remains unavailable.
  - pr: 999
    date: 2026-12-29
    perry: "27b57c94"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_KVO_TRACE=1"
    level: 3
    source: body
    notes: Changing weekday highlights in Appearance updates the open calendar without a relaunch. Verified weekend, cleared and Wednesday selections. EventKit remains unavailable.
  - pr: 1017
    date: 2026-12-29
    perry: "9ac2802e"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
    level: 3
    source: body
    notes: Pop-up titles in General align with their labels. Switching the first weekday to Monday updates the open calendar and persists across month navigation. EventKit remains unavailable.
  - pr: 1023
    date: 2026-12-29
    perry: "190ae60d"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Shift-H and Shift-L change months. Shift-J and Shift-K change years. Lowercase L moves the selection one day. Calendar events remain untested.
  - pr: 1031
    date: 2026-12-29
    perry: "0b56d939"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Go to Date opens, accepts day changes with the arrow keys and closes after applying the date. Both Return and the arrow button update the calendar. EventKit remains unavailable.
  - pr: 1036
    date: 2026-12-29
    perry: "9168b9d9"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Go to Date accepts eight digits in display order and rejects invalid leap days. Return and the arrow button select the typed date. Calendar events remain unavailable.
  - pr: 1042
    date: 2026-12-29
    perry: "f91258bd"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Go to Date accepts single-digit months and days before a separator. Return selected February 9, 2028 and the arrow selected March 1, 2029. An invalid leap day left the selection unchanged. EventKit remains unavailable.
  - pr: 1051
    date: 2026-12-30
    perry: "8eafde55"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Command-V in Go to Date accepts ISO and localized dates. An invalid leap day preserves a partially entered month. EventKit remains unavailable.
  - pr: 1053
    date: 2026-12-30
    perry: "af2e54c9"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Command-C copies the complete localized date in Go to Date. Pasting a copied leap day and pressing Return selects February 29, 2028. EventKit remains unavailable.
  - pr: 1058
    date: 2026-12-30
    perry: "559f5428"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Command-A selects a partial date for replacement. Typing a leap day and pressing Return selects it on the calendar. EventKit remains unavailable.
  - pr: 1064
    date: 2026-12-30
    perry: "f79ef212"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Typing 2028-02-29 in Go to date and pressing Return selects February 29, 2028. EventKit remains unavailable.
  - pr: 1070
    date: 2026-12-30
    perry: "c64a22ae"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Page Down advances January 31 to February 29 in 2028. Return selects that day in the calendar. EventKit remains unavailable.
  - pr: 1076
    date: 2026-12-30
    perry: "50ef4a95"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: EKEventStore now loads with restricted access. Calendar navigation works with empty event queries. Reading and writing events remain unavailable.
  - pr: 1083
    date: 2026-12-30
    perry: "19f1ed9e"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: Add Event shows a visible calendar access alert. Return dismissed it and Go to Date opened afterward. Calendar access remains restricted.
  - pr: 1086
    date: 2026-12-30
    perry: "5c884811"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: General, Appearance and About show their toolbar icons. Both pane changes worked. Calendar access remains restricted.
  - pr: 1090
    date: 2026-12-30
    perry: "eeafeb4c"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
    level: 3
    source: body
    notes: Selecting Imported Calendar in Preferences showed two local events in the agenda. Selecting December 31 narrowed the list to one event. Import is read-only and event details did not open.
  - pr: 1091
    date: 2026-12-30
    perry: "50f678e3"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
    level: 3
    source: body
    notes: Clicking agenda rows opened event details with local times, location and notes. The first popover had extra blank space. Calendar import remains read-only.
  - pr: 1092
    date: 2026-12-30
    perry: "3f7d642e"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The agenda showed an all-day holiday, a London meeting converted to local time and a floating appointment. The holiday detail displayed both dates.
  - pr: 1093
    date: 2026-12-30
    perry: "074a839c"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: A 75-minute meeting and a two-day holiday appeared in the agenda when the calendar specified DURATION. The meeting detail showed the correct end time.
  - pr: 1095
    date: 2026-12-30
    perry: "479da409"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The agenda showed counted daily and weekly events and skipped an excluded date. Both detail popovers displayed the frequency and count.
  - pr: 1096
    date: 2026-12-30
    perry: "5fbfbdcb"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The Imported Calendar checkbox appeared immediately below On My Computer. Checking it and closing Preferences displayed five events without scrolling.
  - pr: 1101
    date: 2026-12-30
    perry: "63456763"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: Reopening the pinned agenda showed daily and weekly meetings through their inclusive UNTIL dates. Both detail popovers showed the correct repeat end date. Import remains read-only.
  - pr: 1102
    date: 2026-12-30
    perry: "cc76737c"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: All four meetings appeared on first opening the pinned agenda. Clicking the final meeting opened its details without reopening the calendar. Import remains read-only.
  - pr: 1108
    date: 2026-12-30
    perry: "d5936c59"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: Two monthly meetings appeared in the agenda. Their detail popovers showed the repeat count and end date respectively. Import remains read-only.
  - pr: 1109
    date: 2026-12-30
    perry: "eb62aad3"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The agenda shows an annual birthday and a biennial meeting. Both popovers display the correct repeat interval. Calendar access remains read-only.
  - pr: 1110
    date: 2026-12-30
    perry: "80560c93"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The December 2026 agenda includes a birthday starting in 1985 and a biennial review. Neither series has an end date. Import remains read-only.
  - pr: 1117
    date: 2026-12-30
    perry: "674904c3"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: A weekly meeting on three weekdays appeared on Wednesday, Thursday and the following Monday. Its details showed Every Week. Import remains read-only.
  - pr: 1118
    date: 2026-12-30
    perry: "ab321a30"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The agenda showed a rescheduled Wednesday meeting and the unchanged Monday meeting. The cancelled Thursday meeting was absent. Import remains read-only.
  - pr: 1119
    date: 2026-12-30
    perry: "8bbf17e2"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: A single local event saves, survives relaunch and can be deleted from the agenda menu. The editor displays UTC and the popover delete button misses clicks.
  - pr: 1120
    date: 2026-12-30
    perry: "b959915a"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The event editor, agenda and details show the same local times after keyboard edits. Local writes still support only individual events.
  - pr: 1121
    date: 2026-12-30
    perry: "34511242"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: A daily local event and the deletion of one occurrence survive relaunch. Alarms and changes to all future occurrences remain unsupported.
  - pr: 1122
    date: 2026-12-30
    perry: "1610a2a8"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: Delete All Future Events preserves earlier meetings and exclusions after relaunch. The agenda temporarily leaves extra space above the calendar.
  - pr: 1130
    date: 2026-12-30
    perry: "55f0fe52"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: A local event with a 15-minute alert saves and survives relaunch. Perry stores the relative offset but does not deliver notifications.
  - pr: 1131
    date: 2026-12-30
    perry: "0ccc090c"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: A running Itsycal session delivered a saved 15-minute reminder to a private desktop notification service at the expected second.
  - pr: 1133
    date: 2026-12-30
    perry: "10c99c7f"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: An all-day event now spans the entire selected date in Local Calendar. The popover still displays the exclusive end date.
  - pr: 1134
    date: 2026-12-30
    perry: "2d47716a"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The Delete button in event details now opens confirmation. Cancel preserved the local calendar file and Delete This Event removed the entry.
  - pr: 1140
    date: 2026-12-30
    perry: "3aafcc11"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: Imported Calendar lists monthly events on the 30th and the last day after restart. Selecting December 31 still leaves space above the grid.
  - pr: 1141
    date: 2026-12-30
    perry: "a2ba7fb9"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The window shrinks and grows with the agenda while the date grid stays put. A thin strip of stale pixels remains above the title after shrinking.
  - pr: 1142
    date: 2026-12-30
    perry: "24eb1b15"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 3
    source: body
    notes: The transparent area above the calendar clears when the agenda shrinks on X11 with SDL 3.2.10 software rendering.
  - pr: 1143
    date: 2026-12-30
    perry: "5f130245"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "TZ=America/New_York"
    level: 4
    source: body
    notes: Usable offline with Local Calendar. Created, reopened and deleted an all-day event across three launches. Details show the exclusive end date. Sync untested.
  - pr: 1256
    date: 2026-12-31
    perry: "9dac917e"
    platform: macos
    cpu: x86_64
    app_version: "0.15.15"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x900"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "PERRY_EVENTKIT_LOCAL_DIR=<absolute path to a dedicated private directory>"
      - "PERRY_EVENTKIT_ICS=<absolute path to a local .ics file>"
      - "TZ=America/New_York"
    level: 4
    source: body
    notes: Imported Calendar displays repeated RDATE values once and honors EXDATE. Verified offline on December 30 and 31. Explicit periods remain unsupported.
---

## December 29

With the compression provider and LZFSE 1.0 installed, the unmodified
asset catalog supplies the navigation and toolbar images. The test in
`Scripts/test-itsycal.swift` verified seven distinct images at each of
1× and 2×. No Mac-side extraction was needed.

The pinned calendar opened from the status item in Xvfb on a private
session bus. Next advanced from December 2026 to January 2027 and Today
returned to December. Settings opened from the gear menu. Turning on
Show calendar weeks added the numbers but clipped dates on the right.
EventKit was unavailable in this build and the global shortcut binding
was skipped.

## December 16

Itsycal 0.15.15's universal release ran on its x86_64 slice in an Xvfb session
with no window manager, installed in /Applications. Its pin setting was turned
on because, without a window manager, focus comes and goes and Itsycal hides an
unpinned window. A StatusNotifierItem Activate call on its status item, sent
over a private session bus, opened the calendar window at 179×253 pixels under
the item. The window showed December 2026 with today outlined.

The month's previous, today and next buttons and the bottom bar's buttons were
0×0. Their images are deepmap2 atlases in Itsycal's Assets.car, which Perry
reads only after Scripts/extract-assets.sh has decoded them on a Mac.


## Week numbers retest in #967

On the pinned calendar, enabling Show calendar weeks in Settings raised
the width from 179 to 200 pixels. Saturday remained visible in December
2026 and after advancing to January 2027. Hiding week numbers restored
the original width. With week numbers enabled again, moving the calendar
size slider to the right produced a 272 × 321 window with all columns
visible. This test used a private session bus and software drawing in Xvfb.

## Weekday highlights in #998

In Settings → Appearance, the Highlight grid now measures 236 × 34 points.
Each weekday appears above its checkbox. Previously the grid occupied a
zero-sized frame and the rightmost controls extended beyond the window.

In an isolated X11 session, clicking each day in order changed the saved
`HighlightedDOWs` mask from 0 to 127 one bit at a time. Clearing Monday
through Friday left 65. The open calendar did not immediately repaint.
A new process using the saved preferences checked Sunday and Saturday
and shaded those columns in December 2026.

## Live weekday highlights in #999

With the December 2026 calendar pinned, selecting Sunday and Saturday in
Appearance shaded both weekend columns. Clearing those choices removed
the shading. Selecting Wednesday shaded only that column, all in one
process. Itsycal writes the weekday mask to standard user defaults and
reads it through a controller binding. The binding now observes direct
writes to the underlying key.

## General settings in #1017

On the Intel slice, the First day of week and Event list shows labels
previously sat above the selected values. The latter label overlapped
the calendar access notice. Both now align with their pop-up titles in
the same 285 × 472 window.

With the calendar pinned, changing Sunday to Monday immediately moved
December 1, 2026 to the second column. Advancing to January 2027 kept
Monday first and placed January 1 under Friday. The test used a private
session bus and Xvfb. The calendar access notice remains visible and
calendar events could not be tested.

## Keyboard navigation in #1023

In the pinned calendar, Right Arrow advanced December 2026 to January
2027 but Shift-L left December on screen. Itsycal reads the uppercase
letter from `charactersIgnoringModifiers` to distinguish changing
months from selecting individual dates.

With Shift preserved, Shift-L advanced to January 2027 and Shift-J
advanced to January 2028. Shift-K followed by Shift-H returned to
December 2026. Pressing lowercase L selected December 30 while the
outline for today remained on December 29. Right Arrow still advanced
one month.

The retest used Xvfb, a private session bus, software drawing and
default error handling. Calendar access remains unavailable.

## Go to Date in #1031

Previously, Command-Shift-T stopped the Intel build at
`-[NSDatePicker setLocale:]`. Ignoring the missing methods showed a
timestamp in a 346 × 346 popover. With default error handling, the
picker now shows a localized date in a 174 × 92 popover.

In a pinned calendar on December 29, 2026, press Command-Shift-T,
click the date and press Up three times. Return closed the picker
and selected January 1, 2027. Reopening it, pressing Down in the
date field and clicking the arrow selected December 31, 2026.
Only the calendar window remained visible after each selection.

The test used Xvfb and a private session bus. It covers stepping by
day. Direct numeric entry and calendar events were not tested.

## Numeric date entry in #1036

Tested the Intel slice in Xvfb with a fresh profile, a private session bus
and default error handling. Before this change, typing `02292028` in the
Go to Date field left December 29, 2026 unchanged.

1. Pin the calendar, press Command-Shift-T and click the date field.
2. Type `02/29/2028` and press Return. February 2028 appears with the
   29th selected.
3. Reopen the picker and type `02292027`. The invalid date leaves
   February 29, 2028 intact.
4. Type `1230`, press Backspace and type `12030`. Click the arrow button.
   December 2030 appears with the 31st selected.

Entry replaces the whole date and requires eight digits in the displayed
order. The Intel fixture also checked day-first input, time preservation,
Escape and minimum and maximum dates. The app test covered calendar
navigation only. EventKit access remains unavailable.

## Short date entry in #1042

The Intel app ran offline in Xvfb with a private session bus, a pinned
calendar and default error handling. With the month-first display,
typing `2/9/2028` in Go to Date previously showed `29/20/28__`.
Return kept December 29, 2026 selected.

1. Press Command-Shift-T, click the field and type `2/9/2028`.
   The field shows `02/09/2028`. Return selects February 9, 2028.
2. Repeat with `2-29-2027`. The invalid date leaves February 9 selected.
3. Enter `3.1.2029` and click the arrow. March 1, 2029 is selected.

A separator completes a single-digit month or day in display order.
The year still takes four digits. The Intel fixture also covers
day-first and year-first input. Calendar events remain unavailable.

## Paste in Go to Date in #1051

The Intel app ran offline under Xvfb with a private session bus and
default error handling. Before the change, pasting 2028-02-29 left
the date field at 12/30/2026.

1. Pin the calendar, press Command-Shift-T and click the date field.
   Paste 2028-02-29 with Command-V. The month-first field displays
   02/29/2028. Return selects February 29, 2028.
2. Reopen Go to Date and type 03. Paste 2027-02-29. The invalid
   date leaves 03 in place with the day and year still blank.
3. Paste 3/7/2029 and click the arrow. The calendar selects March 7.

The test covered date navigation only. Calendar events remain unavailable.


## Copy a date in #1053

Tested the Intel build offline in Xvfb with a pinned calendar, a private
session bus and default error handling. Previously Command-C in the date
field left the clipboard unchanged.

1. Press Command-Shift-T, focus the date field and type 2/29/2028.
2. Press Command-C. An external clipboard reader reports 02/29/2028.
3. Enter 3/1/2029, then press Command-V. The field returns to 02/29/2028.
4. Press Return. February 2028 appears with the 29th selected.

The strict fixture also checks day-first formatting and preserves the
clipboard during incomplete entry. This test covers calendar navigation.
EventKit access remains unavailable.

## Replace a partial date in #1058

The Intel build ran offline in Xvfb with a private session bus and default error handling.

1. Pin the calendar, press Command-Shift-T and focus the date field.
2. Type `12/` and press Command-A. The field highlights the partial entry.
3. Type `2/29/2028`. The field displays `02/29/2028`. Previously it showed `28/__/____`.
4. Press Return. The calendar displays February 2028 with the 29th selected.

The strict fixture also checks that selecting or deleting partial input preserves the committed date. Calendar event access remains unavailable.

## Type an ISO date in #1064

The x86_64 build ran offline with a private session bus and an isolated Xvfb display.

1. Open the pinned calendar and press Command-Shift-T.
2. Focus the date field and type `2028-02-29`. The completed date appears as `02/29/2028` in the US locale.
3. Press Return. The calendar shows February 2028 with the 29th selected.

The previous build kept December 30, 2026 selected after the same input.
The strict date picker test also covers invalid leap days, localized dates with hyphens, replacing a selection and deleting digits across the first separator.

## Navigate by month in #1070

Using the pinned calendar offline on an isolated Xvfb display with a private session bus,
I opened Go to Date with Command-Shift-T, focused the field and typed `2028-01-31`.
Page Down changed the field to `02/29/2028`. Previously it stayed on January 31.
Return opened February 2028 with the 29th selected.

The date picker fixture also checks Page Up across a year boundary, time of day
and minimum and maximum dates. This test covers navigation only.


## Restricted calendar access in #1076

Itsycal 0.15.15 previously launched with a missing EKEventStore class.
With the EventKit provider loaded, the store reports restricted access and
returns empty calendars and events. On an isolated Xvfb display with a
private session bus and networking disabled, I opened the pinned calendar,
pressed Command-Shift-T, entered `2028-01-31` and pressed Page Down.
The field showed `02/29/2028` and Return selected February 29.

The separate x86_64 eventkit_access fixture checked completion of all four
authorization requests and empty queries. Calendar sync, event editing,
alarms and recurrence remain unsupported.


## Calendar access alert in #1083

On an isolated 1600×900 Xvfb display without a window manager, I opened
the pinned calendar at the right edge and clicked the plus button.
The 621×212 access alert previously opened at x=2601, entirely off screen.
With the updated AppKit it appeared at (489, 229). I focused the alert
and pressed Return, then focused the calendar and opened Go to Date
with Command-Shift-T. Event creation remains unavailable.


## Preferences toolbar in #1086

On an isolated X11 display with networking disabled and a fresh profile,
I opened the pinned calendar and pressed Command-Comma. Previously the
toolbar showed text in place of the Appearance and About icons.
With version-zero Deepmap2 predictor decoding, all three icons appeared.
Clicking Appearance displayed the calendar options and clicking About
showed Itsycal 0.15.15 (2400). Some symbols next to links in About
still appear as empty squares. Calendar access remains restricted.

I compared the three decoded preferences images at 1× and 2× with the
PNGs in the Itsycal source tree. Alpha matched exactly. Premultiplied
color channels differed by at most one on a scale of 0 to 255.

## Read a local calendar in #1090

I tested Itsycal 0.15.15 on x86_64 with a new pinned profile and no network.
Set `PERRY_EVENTKIT_ICS` to the absolute path of a UTF-8 iCalendar file before
launching Perry. Open General preferences with Command-Comma and check
**Imported Calendar** under **On My Computer**. I had to scroll down past
an oversized header to see the checkbox. The calendar list was blank
before embedded controllers received their appearance callbacks.

With two standalone events, the window grew from 179×253 to 179×363.
Design review (December 30 at 16:00 UTC) showed at 11 AM local time.
Market visit (December 31 at 17:00 UTC) showed at noon. Selecting
December 31 left only Market visit in the agenda. The calendar had
extra blank space above the weekdays. Clicking an event did not open
its details. The plus button correctly reported no modifiable calendars.

This is a startup snapshot of one regular file up to 4 MiB. Use events
with a UID and explicit UTC DTSTART and DTEND values. Recurring series,
all-day events and local-time events are skipped. There is no sync,
editing, reminder access or alarm delivery. Without a selected file
the store remains restricted.

The Intel `eventkit_import.m` fixture uses `Tests/Fixtures/eventkit_import.ics`
to check leap-day ranges, sorting, escaped and folded text, and read-only
access. Its dates differ from the two December events used in the UI.

## Agenda details in #1091

I ran the x86_64 app offline with Imported Calendar already selected in a
pinned profile. Clicking Design review opened its December 30 details,
including Studio, 11 AM to noon and the note Review the draft.
Clicking Market visit showed December 31 from noon to 1 PM without the
other event’s notes. Switching back restored the first event’s details.

A second profile used an HTML description. The popover showed Café & tea
and Review the draft on separate lines. The first popover was much taller
than its contents. Reopening it reduced the blank space but wrapped the
title onto two lines. The HTML reader extracts visible UTF-8 or UTF-16
text and does not reproduce rich styling. The read-only import and
recurrence limits from #1090 still apply.

## All-day events and time zones (#1092)

I used the Intel build offline in New York time with Imported Calendar
selected. On December 30, Studio holiday appeared without a time. London
call was scheduled for 4 PM in London and appeared from 11 AM to noon.
Planning kept its floating 9:30 AM start on December 31.

The holiday had no explicit end. Its popover displayed Dec 30–31 even
though the agenda listed it only on December 30. The EventKit fixture
confirmed that a single day ends at the next local midnight, including
on 23-hour and 25-hour days. Named zones require a system time zone
identifier. Custom zone definitions, recurrence and edits remain unsupported.

## Events with a duration (#1093)

I opened the same offline calendar in two fresh pinned profiles with
Imported Calendar selected. Previously, only Planning appeared. With
duration support, Design review appeared on December 30 from 1 PM to
2:15 PM. Clicking it showed Studio and the same 75-minute interval.
Winter break appeared on both December 31 and January 1. Planning
kept its 9:30 AM start.

The detail popover still had excess space between the location and time.
Import remains read-only and recurring events are skipped.

## Daily and weekly series (#1095)

I opened the same local calendar in two fresh pinned profiles on Intel
Itsycal. Previously only Planning appeared. The updated agenda also
showed Standup at 9:30 AM on December 30, January 1 and January 2.
December 31 was excluded and showed only Studio review at 1 PM.

Clicking the January 1 meeting showed Every Day and a count of five.
Studio review showed Every Week and a count of three. Its title wrapped
onto two lines. The app quit normally with Command-Q.

The read-only import supports daily and weekly rules with COUNT,
optional INTERVAL and EXDATE exclusions. It limits expansion to 512
occurrences per series and 8,192 per snapshot. Series with detached
overrides, additional rule parts or no count are skipped.

## Selecting the calendar in Preferences (#1096)

I opened the pinned calendar in two fresh offline profiles with no
calendar selected. Command-Comma opened General preferences. Previously
the table measured its heading at a width of 10 pixels and kept the
218-pixel row after the table grew to 243 pixels. The checkbox was
below the visible area.

After resizing, On My Computer and Imported Calendar each occupied
23 pixels. I checked Imported Calendar directly and pressed Command-W.
The agenda showed five events across December 30 through January 2,
including the daily and weekly meetings from #1095. The calendar
remains a read-only snapshot.

## Recurring meetings with end dates (#1101)

I imported a local calendar with a daily Standup ending January 1
and a weekly Studio review ending December 31. I tested offline with
the imported calendar selected. The pinned agenda could initially
show a blank area below its heading, so I closed and reopened it
from the status item.

The agenda showed Standup and Planning on December 30. December 31
showed only Studio review because Standup excluded that date.
The final Standup appeared at 9:30 AM on January 1. The two detail
popovers displayed the respective repeat end dates.

Import remains read-only. Daily and weekly rules accept either COUNT
or UNTIL. Expansion is limited to 512 candidate dates per series and
8,192 per snapshot. Open-ended rules and detached overrides are skipped.

## Agenda on first open (#1102)

I launched the Intel app offline in fresh profiles with the same
calendar as #1101. Previously the first date heading filled the visible
agenda. All seven rows used the template height of 999 pixels, and a
click near the bottom still hit that heading.

On the first opening after the fix, three 21-pixel date headings and
four 34-pixel meetings filled 199 pixels. I clicked the final Standup
without closing the calendar. The popover showed January 1, 9:30 to
9:45 AM and a January 1 repeat end date. Command-Q exited normally.
The local calendar remains read-only.

## Monthly meetings (#1108)

I opened Itsycal offline with Imported Calendar selected. The same
local file previously showed only Planning. With monthly recurrence
support the agenda also showed Team lunch on December 30 at 9:30 AM
and Studio review on December 31 at 1 PM.

Team lunch started on October 30 and repeated three times. Its popover
showed Every Month and ×3. Studio review started August 31 and ended
December 31. Its popover showed the December end date. The title
wrapped onto two lines when switching between meetings.

The Intel EventKit fixture checks that meetings on the 31st skip short
months, retain local time across clock changes and honor exclusions.
Monthly rules need COUNT or UNTIL. BYDAY and BYMONTHDAY are unsupported.

## Annual events (#1109)

I opened the same local calendar in two fresh offline profiles with
Imported Calendar selected. Only Planning appeared before the change.
The updated agenda added an all-day Birthday on December 30 and
Studio review at 1 PM on December 31.

Birthday began in 2024 with a repeat count of three. Its details
showed Every Year and ×3. The popover displayed December 30–31 for
the one-day event, including the exclusive end date. Only December 30
listed the birthday. Studio review began in 2022 and repeated every
two years. Its details showed Every 2 Years and the December 31, 2026
end date.

The separate Intel EventKit fixture checks February 29 across 2100,
a non-leap century. Annual import requires COUNT or UNTIL and uses
the month and day from DTSTART. Open-ended birthdays are still skipped.

## Events without a repeat limit (#1110)

I opened the Intel app offline with Imported Calendar selected. The local
file contained Planning, a birthday starting December 30, 1985 and a
review every other year starting December 31, 2022. Neither repeating
event specified COUNT or UNTIL.

The December 2026 agenda showed all three events. The birthday popover
said Every Year and the review said Every 2 Years. Neither showed an end
date for the series. The birthday still displayed December 30–31 for a
single all-day occurrence.

The store expands ongoing daily, weekly, monthly and yearly events
for each requested date range. It keeps up to 8,192 ongoing series
and checks up to 512 candidate dates per series and 8,192 per query,
including exclusions and dates checked for overlap. Long queries can
therefore omit later occurrences. Import remains a read-only snapshot.

## Weekly meetings on multiple days (#1117)

I opened the Intel app offline with Imported Calendar selected. The local
file contained Planning and a 30-minute Team huddle beginning at 1 PM
on January 5, 2026 with the weekly rule `FREQ=WEEKLY;BYDAY=MO,WE,TH`.

Previously only Planning appeared. The updated agenda showed Team huddle
on Wednesday December 30, Thursday December 31 and Monday January 4.
The Wednesday and Monday popovers showed 1–1:30 PM and Every Week.
They did not list the individual weekdays.

The Intel EventKit fixture checked the weekday values, a Sunday week
start, alternating weeks, an excluded date, an inclusive end date and
a later query against an ongoing series. Import remains read-only.

## Changes to individual meetings (#1118)

I opened the Intel app offline with Imported Calendar selected. The local
calendar contained Planning and a weekly Team huddle on Monday, Wednesday
and Thursday at 1 PM. One exception moved the December 30 meeting to
3:30 PM. Another cancelled December 31.

Previously only Planning appeared. The December 30 popover now showed
Team huddle moved from 3:30 to 4 PM. The original 1 PM slot and the
cancelled meeting were absent. The January 4 popover showed Team huddle
at 1 PM with Every Week.

The Intel EventKit checks also covered an all-day move beyond the end
of a series and a move across query dates. Import remains read-only.
Series with conflicting changes to one occurrence, more than 512
exceptions or RANGE=THISANDFUTURE remain unsupported.

## Creating local events (#1119)

For this offline Intel run I set PERRY_EVENTKIT_LOCAL_DIR to an empty,
private directory inside the test container. Use an existing absolute
directory owned by the current user with no group or other write access.
Leave PERRY_EVENTKIT_ICS unset. Setting it selects read-only import
instead. Neither mode accesses system calendar accounts.

With Local Calendar selected, I clicked the plus button. The New Event
prompt now fits beside the calendar picker. I entered Planning and Studio,
left Repeat and Alert at None and clicked Save Event. The agenda showed
Planning from 9 to 10 AM. After quitting and launching again with the
same directory, the event popover showed the title, location and time.

I selected Delete from the agenda context menu and confirmed Delete This
Event. The agenda cleared and the local perry-events-v1.json file contained
an empty array. A separate Intel fixture also updated an event in place.

The date fields show UTC while the agenda uses local time. Clicking the
popover delete icon hit the surrounding clip view. Local writes support
individual events with immediate commits. Recurring event creation,
alarms and calendar sync remain unsupported.

## Local time in the event editor (#1120)

In the Intel app I opened the plus button with Local Calendar selected
and the time zone set to America/New_York. Previously the editor displayed
14:00 and 15:00 UTC while the agenda showed 9 and 10 AM. The editor now
opens at 9 and 10 AM on December 30, 2026.

I entered Planning, clicked Starts and pressed Up, Right, Up, Up. The
first Up advanced the hour and Right switched to minutes. The editor
showed 10:02 to 11:02 AM. After Save Event, the agenda and details showed
the same times. Converting both stored timestamps back to New York time
confirmed the date and one-hour duration.

The separate Intel picker test used a British locale and Tokyo time,
crossing midnight into February 29, 2024. Local calendar writes still
exclude recurring events and alarms.

## Saving a repeating event (#1121)

In the offline Intel app I selected Local Calendar, entered Planning,
set Repeat to Every Day, left End Repeat at Never and saved without an
alert. Previously Save Event stopped on the missing recurrence initializer.
The agenda now showed seven 9–10 AM meetings from December 30, 2026
through January 5, 2027.

After relaunching with the same directory, I opened December 31 and saw
Every Day in the details. I used the agenda context menu and selected
Delete Only This Event. A second relaunch showed six meetings, including
December 30 and January 1. December 31 stayed empty.

The Intel fixture also checked a 9 AM series across the spring clock
change in New York, occurrence counts, inclusive end dates and a query
two years ahead. Local queries check at most 512 candidates per series
and 8,192 per query. Editing a saved series, deleting all future instances
and setting alarms remain unsupported.

## Deleting future occurrences

In a private local calendar I opened the agenda menu for Planning and
confirmed January 3, 2027 in the deletion dialog. Delete All Future Events
removed January 3 through 5 from the visible week. December 30 and January
1 and 2 remained at 9 AM. December 31, previously excluded, stayed empty.
The calendar left extra space above the dates until I relaunched Itsycal.
The shortened series persisted. Editing a series and alarms remain unsupported.

## Local event alerts (#1130)

In the offline Intel app I entered Planning for 10 to 11 AM and chose
15 minutes before in the Alert menu. Previously Save Event terminated
the app at addAlarm:. The updated build saved the event and displayed
it in the agenda. I reopened its details after restarting Itsycal.
The local calendar file contained a relative offset of -900 seconds.

The Intel eventkit_local_alarm fixture also read back two offsets
after relaunch and checked removal by identity with duplicate offsets.
This covers relative alert storage in the opt-in local calendar.
Perry does not schedule or deliver the reminders.

## Delivering local reminders (#1131)

I moved the saved Planning event to a near-future time in the test
calendar, keeping its 15-minute alert. After launching Itsycal, I opened
the event from Today. The private notification service received one
Calendar notification titled Planning at Unix time 1798640721,
exactly 900 seconds before the event.

This checks delivery to the desktop service while the app runs.
Desktop banners were untested. Quitting stops the scheduler.
Set `PERRY_USER_NOTIFICATIONS_DESKTOP=0` to disable delivery.

## Saving an all-day event (#1133)

With Local Calendar selected, I clicked the plus button, entered Break,
checked All-day and saved. Both date pickers showed December 30, 2026.
The old build kept the hidden times of 10 and 11 AM in the local file.

The new build stored midnight on December 30 through midnight on
December 31 in America/New_York. Break appeared on December 30.
Selecting December 31 showed an empty agenda. The detail popover still
says December 30–31, which makes a one-day event look like two days.

The Intel eventkit_local_all_day fixture checked the first minute of
each event and the exclusive end. It passed twice in the same private
directory across the 23-hour and 25-hour days in New York, a pair of
identical midnights and two multi-day cases. This covers local saves.
Calendar sync remains untested.

## Deleting an event from its popover (#1134)

I launched Itsycal offline with a private copy of the local calendar
from #1133. I selected Break under Today and clicked the delete icon
beside the title. Previously the grid had a zero-size frame and the
clip view took the click. The grid now measures 304 by 45 points and
the button opens a confirmation dialog.

I clicked Cancel and verified that the event file was byte-for-byte
unchanged. I clicked the icon again and chose Delete This Event.
The popover closed, the agenda cleared and the file contained an
empty array. This checks the local calendar only. The all-day details
still show the exclusive end date.

## Explicit monthly dates in Imported Calendar (#1140)

I opened the x86_64 app offline with an iCalendar file containing
Planning and two ongoing monthly events. Prepare report started on
January 30, 2026 with `BYMONTHDAY=30`. Month close started the next
day with `BYMONTHDAY=-1`. Previously the agenda showed only Planning.

After restarting with the same file, I saw Prepare report and Planning
on December 30 and Month close on December 31. Selecting December 31
showed only Month close and left extra space above the dates.

The Intel eventkit_month_day fixture checks short months, exclusions,
repeat limits and signed positions. In New York the 21st day from the
end moves from February 8 to March 11 in 2026. Both occurrences kept
02:30 despite the missing hour on March 8. Import remains read-only
and supports one monthly position matching the start date.

## Resizing the agenda (#1141)

In Intel Itsycal with the calendar from #1140, I selected December 31,
January 1 and then December 30 again. The previous build kept the
397-pixel window and moved the dates down when the agenda shortened.

The updated window measured 179 pixels wide throughout. Its height
changed from 397 to 308 for Month close, then to 253 for the empty day
and back to 397 for the full agenda. The top left stayed at (1411, 2)
and the date grid stayed aligned. On Xvfb, a thin strip above the
rounded header showed part of the previous calendar after shrinking.
It cleared when the window expanded again.

## Clearing the header after resizing (#1142)

I repeated the #1141 date sequence on a black Xvfb desktop. The
rendered frame was transparent above the title, but the X11 screenshot
still showed the previous calendar. With SDL 3.2.10 the software
renderer can present through an accelerated texture that blends over
the old frame.

I counted non-black pixels in the first eight rows of the 179-pixel
window. Both shorter agendas previously left 1,432 pixels there.
Direct software presentation cleared the strip at all four sizes.
Setting `SDL_FRAMEBUFFER_ACCELERATION=1` explicitly reproduced the
old result. Window heights remained 397, 308, 253 and 397 pixels.
This covers calendar navigation with read-only imports on X11.

## Local Calendar across three launches (#1143)

Run `python3 Scripts/test-itsycal-calendar.py .build/debug/perry /path/to/Itsycal.app`
on Linux with the tools listed in the script. It uses a private Xvfb display,
a session bus, a new calendar directory and an isolated network. The pinned
calendar and Local Calendar selection are preset. The test uses the English
layout of Itsycal 0.15.15 and checks window sizes at 1600 × 900.

On x86_64 I saved an all-day event named Break. Its stored interval ran
from local midnight to the following midnight. I restarted the process
and opened Break under Today. Cancel left the event file byte-for-byte
unchanged. Delete This Event cleared both the agenda and the file's list.
The third launch still showed an empty calendar.

The local workflow is usable. The popover and confirmation dialog show
the exclusive end date, so a one-day event can look like two days.
This run did not cover external calendar sync or desktop reminders.

## Extra dates in Imported Calendar (#1256)

On x86_64 I opened Itsycal 0.15.15 offline on a private Xvfb display
with Imported Calendar selected. Study group started on December 23.
Its RDATE lines listed December 30 twice and December 31 once, with
an EXDATE for December 31. Lunch was a separate timed event on the 30th.

Previously only Lunch appeared. Using the same file, I now see one
Study group entry above Lunch on December 30. Selecting December 31
clears the agenda. The import is read-only. Explicit periods and
date lists mixing all-day and timed values remain unsupported.

The Intel eventkit_rdate fixture failed its first count check before
the change and passed afterward. It also covers a 23-hour day in New
York, overlap between a named zone and UTC, extra dates beyond COUNT,
and queries before the first rule date in an open series. Ten existing
EventKit checks passed. The offline rating stays at 4.
