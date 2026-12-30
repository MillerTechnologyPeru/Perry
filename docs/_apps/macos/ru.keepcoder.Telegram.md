---
name: Telegram
bundle_id: "ru.keepcoder.Telegram"
platform: macos
kind: app
developer: Telegram Messenger LLP
reports:
  - pr: 953
    date: 2026-12-29
    perry: "ba2d1fad"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Opens a blank window with a menu bar and crashes before sign-in on a background thread.
  - pr: 988
    date: 2026-12-29
    perry: "9bf70f98"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: The offline sign-in window switches between QR instructions and the phone form. Both screens show upright text. Authentication and messaging remain untested.
  - pr: 1022
    date: 2026-12-29
    perry: "7d2b0f2f"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Telegram opens the QR and phone sign-in screens without a proc_pidinfo fallback. A missing glyph remains in the phone prompt.
  - pr: 1038
    date: 2026-12-29
    perry: "56855bb8"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "FONTCONFIG_FILE=/workspace/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: QR and phone sign-in screens open with default error handling. The phone prompt renders without a box at the line break. Sign-in and messaging remain untested.
---

The Intel slice of the native macOS download from telegram.org (build
283726) ran offline under Xvfb with a fresh profile. The macOS Swift
runtime came from [run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).

The app gets past IOSurface creation and concurrent bundle lookups. The
log reports an unresolved Swift NSSet initializer. A worker then calls
address zero with Telegram+0x5989 on the stack. No login prompt appeared.

## Sign-in retest in #988

The same Intel build reached the QR instructions in a fresh offline
profile with the standard Swift runtime from the run above. Clicking
Log in by phone number opened the form. Log in by QR Code returned to
the instructions. The QR area showed a spinner offline, and the phone
prompt had a missing glyph after “country code”. No account details
were entered.

With the flat runtime used for Ghostty in #987, the instructions were
upside down before the layer orientation fix and upright afterwards.
The retest left Objective-C selector continuation off. Function
continuation was still needed for `proc_pidinfo`,
`SecTrustedApplicationCreateFromPath` and the Swift NSSet initializer.

## Intel startup in #1022

Telegram requested its own 136-byte BSD process record at launch.
With `PROC_PIDTBSDINFO` implemented, the only function fallbacks observed
through the phone form were `SecTrustedApplicationCreateFromPath` and
the Swift initializer for `NSSet`.

The offline window displayed QR instructions and a spinner. Clicking
“Log in by phone number” opened the phone form. No account information
was entered. Authentication and messaging remain untested.

## Intel phone prompt in #1038

Tested Telegram 13.5.0 offline in a fresh profile under Xvfb with the
macOS runtime from the run above. Neither function nor selector
continuation was enabled. The QR instructions appeared with a spinner.
Clicking “Log in by phone number” opened the phone form. The English
prompt broke after “country code” without a visible box. Clicking
“Log in by QR Code” returned to the instructions.

The log showed no unimplemented calls or unrecognized selectors during
this sequence. The country selector did not open on the test click.
No phone number or account information was entered. The test did not
cover authentication, keychain persistence or messages.
