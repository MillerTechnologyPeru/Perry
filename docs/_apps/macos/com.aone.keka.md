---
name: Keka
bundle_id: "com.aone.keka"
platform: macos
kind: app
developer: aONe
tags: [ObjC, Swift]
reports:
  - pr: 781
    date: 2026-12-16
    perry: "ca0e1b55"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
    level: 3
    source: body
    notes: New Window opens the compression window with its format menu, method slider, split, password and option checkboxes. Its top edge is cut off, the AES-256 checkbox overlaps the repeated password field, and compressing a file was not tried.
    screenshots:
      - url: https://github.com/user-attachments/assets/5a37ffec-1b3d-43c0-b7c0-662d2faa8348
        caption: The compression window after New Window
  - pr: 939
    date: 2026-12-29
    perry: "1c7d06f5"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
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
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_OPEN=/workspace/kekatest/open/KekaTest.zip"
      - "PERRY_TASK_TRACE=1"
    level: 3
    source: body
    notes: Keka creates a ZIP and extracts ZIP and tar.gz archives with a scripted file chooser. Password labels are clipped, the file viewer is unavailable and notification delivery is unverified.
  - pr: 973
    date: 2026-12-29
    perry: "806c5770"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_OPEN=/workspace/kezip2/files.zip"
      - "PERRY_TASK_TRACE=1"
      - "PERRY_APPKIT_TRACE=1"
    level: 3
    source: body
    notes: ZIP creation and extraction finish with default selector handling and a scripted destination chooser. The file viewer is unavailable and sounds remain silent.
  - pr: 981
    date: 2026-12-29
    perry: "92981a86"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_OPEN=/workspace/kenative5/files"
      - "PERRY_TASK_TRACE=1"
      - "PERRY_APPKIT_TRACE=1"
      - "GSK_RENDERER=cairo"
      - "GDK_BACKEND=x11"
    level: 4
    source: body
    notes: ZIP creation and extraction are usable with interactive desktop choosers. A blank panel remains behind the chooser and automatic reveal lacks a file viewer.
  - pr: 1002
    date: 2026-12-29
    perry: "b6936adc"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_OPEN=/workspace/ke1002new/files"
      - "PERRY_TASK_TRACE=1"
      - "PERRY_APPKIT_TRACE=1"
      - "GSK_RENDERER=cairo"
      - "GDK_BACKEND=x11"
    level: 4
    source: body
    notes: Both the ZIP save and destination folder choosers open without a duplicate blank panel. Extracted files match the originals. Automatic reveal still needs a file viewer.
  - pr: 1228
    date: 2026-12-31
    perry: "326ceea1"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1300x850"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_OPEN=<absolute path to Archive Sample.zip>"
      - "PERRY_TASK_TRACE=1"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Keka extracted a ZIP and opened Thunar with the resulting folder selected. All files matched the original tree. The destination was supplied by a scripted Zenity response.
  - pr: 1231
    date: 2026-12-31
    perry: "9fd8ae6a"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1300x850"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_OPEN=<absolute path to Archive Sample.zip>"
      - "PERRY_TASK_TRACE=1"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: Dunst displays the extraction notification and its default action opens the extracted folder in Thunar. With saved preferences, disable automatic quitting to receive the notification.
  - pr: 1232
    date: 2026-12-31
    perry: "2965457f"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1300x850"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "GAME=<absolute path to Keka.app>"
      - "SDL_APP_ID=com.aone.keka"
      - "PERRY_APPKIT_OPEN=<absolute path to selected archive>"
      - "PERRY_TASK_TRACE=1"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    packaging: Packaging/macos/com.aone.keka/linux
    notes: Thunar offers Keka for ZIP, tar.gz and 7z. The launcher accepts one local archive at a time and rejects paths containing colons.
  - pr: 1255
    date: 2026-12-31
    perry: "7fe4cd94"
    platform: macos
    cpu: x86_64
    app_version: "1.6.8"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1300x850"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "SDL_FILE_DIALOG_DRIVER=zenity"
      - "PERRY_APPKIT_OPEN=<absolute path to Archive Sample.zip>"
      - "PERRY_TASK_TRACE=1"
      - "PERRY_APPKIT_TRACE=1"
    level: 4
    source: body
    notes: The extraction progress bar now honors Keka’s hue adjustment. All 3,000 extracted files matched the ZIP. Exact color on macOS remains unverified.
---

## Interactive ZIP retest in #981

The Intel slice ran without either continue flag. In the Zenity save
dialog, change the name to `My Archive.zip`. The dialog receives Keka's
title and ZIP filter. Zenity 4 rejects the custom button label, so the
dialog uses OK. On the second launch, set `PERRY_APPKIT_OPEN` to
`/workspace/kenative5/My Archive.zip` and choose a separate destination
in the folder dialog.

Both helpers exited successfully. The ZIP passed `unzip -t` and the
extracted 32 MiB binary and two text files matched byte for byte.
Desktop Open With and notifications were not tested.

## ZIP retest in #973

The Intel app received `/workspace/kezip2/files` via `PERRY_APPKIT_OPEN`
on the first launch and the resulting ZIP on the second. Each run used a
fresh offline profile and a scripted Zenity destination. The previous
build stopped on `setQualityOfService:` with default selector handling.
Both progress windows now appear and the helpers exit successfully.

The archive passed `unzip -t`. A recursive comparison of the extracted
tree matched the original 32 MiB binary and both text files, including
`café.txt` in a directory with a space. Native destination selection and
desktop notification presentation remain unverified.


## December 29

The x86_64 GUI ran in Xvfb with DejaVu fonts. PERRY_APPKIT_OPEN supplied
a folder or an archive on separate launches. A scripted Zenity response
selected the destination. Python verified the contents of the ZIP Keka
created. Both extracted trees matched the originals byte for byte, including
a filename with an accent and a directory with spaces.

The helper needed its C++ runtime available without LD_LIBRARY_PATH.
This run used Debian LLVM 19 libraries beside Perry with a local $ORIGIN
search path. The progress label used a substitute for the rounded system
face. The bundled keka7zz also passed strict ZIP and 7z round trips.
Desktop Open With and a native file chooser were not tested.

## December 16

Keka 1.6.8's universal release ran on its x86_64 slice in an Xvfb session.
Its asset catalogs' images and the SF Symbols it names were rendered on a Mac
with Scripts/extract-assets.sh into the app's copy beforehand.

New Window opened the compression window: the ZIP format menu, the method
slider from Store to Slow, the split menu, the password and repeat fields with
their lock and reveal buttons, and the option checkboxes. The window's top edge
is cut off, the "Password" label is shortened, and the AES-256 checkbox sits
over the repeat field. Compressing a file was not tried.

## Desktop file choosers in #1002

The Intel build previously showed a second, empty 480 × 320 window behind
Zenity. With the desktop chooser active, bringing the Cocoa file panel to
the front no longer opens a second window.

On X11, saving the input folder as `Archive Sample.zip` passed `unzip -t`.
A second launch with `PERRY_APPKIT_OPEN=/workspace/ke1002new/Archive Sample.zip`
opened a folder chooser. Both helper processes exited successfully.
Recursive comparison of the extracted tree found an exact match for
the 32 MiB binary, `Read Me.txt` and `café.txt` in their original folders.

## Showing the extracted folder in #1228

Open the ZIP from #1002 in Intel Keka 1.6.8 on an isolated X11 display
with a private D-Bus session. A scripted Zenity response selects an empty
destination. The ZIP contains a 32 MiB binary and two text files, including
a name with an accent. A recursive comparison matched the source tree on
both builds.

Previously NSWorkspace reported that no file viewer was available.
With busctl and Thunar installed, Keka now opens the destination in Thunar
and selects the extracted folder automatically. The desktop must provide
org.freedesktop.FileManager1. This run did not test notifications or the
desktop Open With menu.

## Extraction notifications in #1231

Keka 1.6.8 ran on x86_64 with a scripted ZIP destination, a private
X11 and D-Bus session, Dunst 1.12.2 and Thunar. On a fresh profile,
Thunar selected the extracted folder and Dunst showed “Extraction
complete”. After closing Thunar, middle-clicking the notification
invoked its default action and opened the folder in a new Thunar window.

With saved preferences and “Close Keka when no windows are open”
enabled, Thunar still selected the result but the session bus recorded
no Notify call in the ten seconds after extraction. Turning off that
setting restored the notification with the same saved preferences.
The extracted 32 MiB binary and two text files matched the originals
in all six runs. Desktop Open With remains untested.

## Open With in Thunar in #1232

Installed the Linux launcher and desktop entry in isolated profiles
and refreshed the desktop MIME cache. Right-clicking each archive and
choosing Open With “Keka” launched the Intel build with the selected file.
The ZIP held a 32 MiB binary and two text files. The tar.gz and 7z held
a folder named Project Notes with Café.txt and Read Me.txt inside.
The tar.gz filename also contained a space and an accented letter.

A scripted Zenity chooser supplied the destination. All three extraction
helpers exited successfully and the extracted trees matched the original
files byte for byte. Thunar selected each output folder automatically.
The test did not cover remote files or interactive destination selection.

## Extraction progress tint in #1255

Keka 1.6.8 on Intel macOS requests CIColorControls during setup and
CIHueAdjust with an angle of 2.5 radians during extraction. Perry now
applies these filters to the layer bitmap and includes their settings
in the image cache key. The extraction bar advances with an olive fill.
The exact shade remains unverified against macOS.

Opened Archive Sample.zip in a fresh profile on Xvfb with a scripted
Zenity destination. The ZIP contained 3,000 small text files under
Test Files. At the same progress position (114 solid fill pixels),
the fill changed from RGB (0, 122, 255) to (129, 131, 0). The empty
track stayed at (229, 229, 229). The extraction helper exited with
status zero and all 3,000 files matched the archive byte for byte.
The ZIP and 7z round trips in Scripts/test-keka.py also passed.

This covers the layer's own bitmap. Filtering whole sublayer groups
and live surfaces remains untested. The compatibility rating stays at 4.
