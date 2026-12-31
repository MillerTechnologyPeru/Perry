---
name: KeePassXC
bundle_id: "org.keepassxc.keepassxc"
platform: macos
kind: app
developer: KeePassXC Team
tags: [C++]
reports:
  - pr: 943
    date: 2026-12-29
    perry: "56635ffe"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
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
    level: 3
    source: body
    notes: The welcome screen renders and Create Database opens the setup wizard. Keystrokes go to the main window instead of the wizard.
  - pr: 961
    date: 2026-12-29
    perry: "f4382d24"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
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
    level: 3
    source: body
    notes: The new database wizard accepts text in Description after clicking the field. It can open behind the main window and Continue does not visibly advance.
  - pr: 971
    date: 2026-12-29
    perry: "9566918c"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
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
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: The update question and new database wizard stay in front. Description accepts text. Continue still leaves the first page visible.
  - pr: 984
    date: 2026-12-29
    perry: "791f9059"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Opens the update prompt and database wizard with default error handling. Description accepts text. Continue leaves the first page visible.
  - pr: 996
    date: 2026-12-29
    perry: "7b1f1fae"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 3
    source: body
    notes: Database Name takes input immediately. Tab moves focus to Description. Continue leaves the first wizard page visible.
  - pr: 1010
    date: 2026-12-29
    perry: "05b66ecb"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "GDK_BACKEND=x11"
      - "GSK_RENDERER=cairo"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
    level: 4
    source: body
    notes: Created a database, saved an entry and recovered it after locking and unlocking with PerryLocalAuthentication installed.
  - pr: 1233
    date: 2026-12-31
    perry: "c1a70df6"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: Copy Password sends text to X11. The ten-second timer clears that text and leaves a newer value from another application intact.
  - pr: 1240
    date: 2026-12-31
    perry: "785ca589"
    platform: macos
    cpu: x86_64
    app_version: "2.8.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 4
    source: body
    notes: Edits and clones saved automatically. Command-F filtered the reopened database. Save Database As worked with Zenity and the GTK settings below.
---

Tested the macOS x86_64 release (2.8.0-1) under Xvfb with a fresh profile and DejaVu fonts. The update prompt responds to No. The wizard can drop behind the main window. Clicking the description field did not restore keyboard input. Database creation, unlocking and saving remain unverified. The bundled CLI prints version and help.

With [PR #961](https://github.com/MillerTechnologyPeru/Perry/pull/961),
bringing the wizard forward and clicking Description sends keystrokes
to its Qt view. The full sample text appeared. The test stopped on the
first wizard page. Saving and unlocking remain unverified.

## Modal dialog retest in #971

In a fresh offline profile, the update question opened above the main
window. Clicking No dismissed it. Create Database opened the wizard in
front and the Description field displayed `Sample data`. Neither dialog
needed to be raised manually. The content type icon lookup completed
without the previous selector warning. Clicking Continue left General
Database Information visible. Saving and unlocking remain unverified.

## Reader discovery retest in #984

On the Intel release, startup previously aborted at `SCardIsValidContext`.
With PerryPCSC installed, pcsc-lite reports that no smart-card service
is running. The update prompt and welcome screen appear with both
continuation flags unset.

Choosing No and then Create Database opens the first wizard page.
Description accepts “Sample data”. Clicking Continue leaves that page
visible. Escape dismisses the wizard. A physical reader, card operations,
database creation and unlocking remain untested.

## Wizard keyboard input in #996

With the Intel build in a fresh offline profile, choosing No at the
update prompt and clicking Create Database selected the default name.
Typing `Example` replaced it without clicking the field. Tab moved to
Description and typing `Sample data` filled that field.

Qt logged a second modal event loop after Continue. The wizard still
showed the first page after seven seconds. Escape dismissed it. Saving
and unlocking a new database remain unverified.

## Database round trip in #1010

The Intel wizard advanced through Encryption Settings and Database
Credentials with the default database settings. The save dialog offered
the KDBX filter. The bundled CLI opened Example.kdbx and reported the
expected name, description, one group and zero entries.

In a separate offline profile, the GUI opened a copy of the file and
accepted the test password. Adding and saving a sample entry changed
the CLI count to one. Locking and unlocking restored the title and
username in the entry list.

Locking and reopening crashed without the PerryLocalAuthentication
provider. Installing it enabled both operations. Biometric authentication,
smart cards, browser integration and auto-type remain untested.

## Clipboard expiry in #1233

The Intel 2.8.0 command-line tool created a disposable database and a
sample entry. I opened and unlocked it in the GUI on a private X11
display without network access. Previously the countdown appeared,
but X11 offered no text to other applications.

After clicking Copy Password, xclip read the exact synthetic value
as UTF-8. After the ten-second countdown the clipboard no longer
advertised any text targets. On the second copy I replaced the value
using xclip. Thirteen seconds later the replacement was still present
and KeePassXC was running.

This checks the live X11 clipboard only. Perry sends plain text through
SDL without the macOS concealed-data marker. A clipboard history manager
may retain a copy after the timer expires.

## Editing, searching and saving a copy in #1240

I used the bundled Intel CLI to create a disposable database with
one synthetic entry. In the offline GUI, Control-E opened Edit Entry.
I changed the title to Sample revised, added Test note and clicked OK.
Without a separate Save, the CLI read back both fields. Choosing
Entries → Clone Entry and pressing Return added Sample revised - Clone
to the file on disk.

A fresh profile reopened a copy with both entries. At 800 pixels wide
the search field was hidden. After widening the window to 1420 pixels,
I selected a row, pressed Command-F and typed Clone. The single result
showed the cloned title and note. Escape restored both rows.
Command-E also opened Edit Entry.

Save Database As failed when Zenity exited with code -5. In a third
profile I added these settings for the locally installed GTK tools.

```sh
export XDG_DATA_DIRS="$R/share:/usr/share" GSETTINGS_BACKEND=memory
export GTK_A11Y=none GSK_RENDERER=cairo GDK_BACKEND=x11
export SDL_FILE_DIALOG_DRIVER=zenity
```

Here `$R` is the local install prefix containing Zenity and its data.
Control-Shift-S opened the KDBX chooser. I entered Review.kdbx and
pressed Return. The CLI opened that file and listed both titles.
I did not isolate which GTK setting made the difference.
