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
  - pr: 1079
    date: 2026-12-30
    perry: "78c0a5cf"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1400x900"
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
    notes: View shows Ctrl+Super+F for Enter Full Screen. Ctrl+F leaves the empty form unchanged. The combined shortcut sends the action but the window stays at its login size.
  - pr: 1080
    date: 2026-12-30
    perry: "dac60918"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: Under Xfwm the phone form fills the screen without a menu strip. On exit the window returns to 380 by 550 but the content remains cropped, as on the previous build.
  - pr: 1081
    date: 2026-12-30
    perry: "e02a87c7"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: The phone form and menu return after full screen. The restored window matches the original screenshot pixel for pixel. Sign-in and messaging remain untested.
  - pr: 1103
    date: 2026-12-30
    perry: "d294732d"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: The Invalid Country Code label now appears upright after typing a plus sign. The country picker still did not open offline. No phone number was submitted.
  - pr: 1112
    date: 2026-12-30
    perry: "f6ca1123"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: Command-V in the phone form now triggers the same country code validation as typing. The country list still did not open offline. No account details were entered.
  - pr: 1145
    date: 2026-12-30
    perry: "da1d53b9"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: The shield on the phone login screen now opens Proxy Settings without aborting in SharedCore. Tested offline without adding a proxy or signing in.
  - pr: 1146
    date: 2026-12-30
    perry: "54b13351"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: Add Proxy opens the SOCKS5 form. Selecting MTPROTO changes the fields and checkmark while the heading stays SOCKS5. Back returns to Proxy Settings without saving.
  - pr: 1147
    date: 2026-12-30
    perry: "a7cfc0c7"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: A growing proxy server field now measures a short hostname on one line. Select All and Copy returned the complete hostname, but the field still looked blank. Tested offline.
  - pr: 1148
    date: 2026-12-30
    perry: "4c3aa604"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: The phone prompt, server text, caret and selection are now visible. Copied example.invalid exactly. Typing two fours showed +4 and Invalid Country Code offline. No sign-in or connection tested.
  - pr: 1152
    date: 2026-12-30
    perry: "ccbb3fc7"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: Clicking inside the country code positions the caret and Backspace edits the correct digit. Country selection still failed offline. No number was submitted.
  - pr: 1181
    date: 2026-12-30
    perry: "930133d9"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: Double-clicking the country code selects the digits and preserves the plus sign during replacement. The picker still failed offline.
  - pr: 1216
    date: 2026-12-31
    perry: "7235acbd"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
    notes: Up moves to the beginning of the country code field and Shift-Down selects through the end. Tested offline without submitting a number.
  - pr: 1246
    date: 2026-12-31
    perry: "abec6d8c"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    level: 2
    source: body
    notes: Control-B and Control-D corrected a hostname. Tab advanced to Port and Username. Inactive fields still showed carets. Tested offline without saving a proxy.
  - pr: 1247
    date: 2026-12-31
    perry: "6160ac5f"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    level: 2
    source: body
    notes: Tabbing between Server, Port and Username left a single caret in the active row. Tested offline without saving a proxy.
  - pr: 1251
    date: 2026-12-31
    perry: "52967e6a"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    level: 2
    source: body
    notes: Control-A and Control-E moved to the start and end of the proxy server field with Control-to-Command mapping disabled. Tested offline.
  - pr: 1284
    date: 2026-12-31
    perry: "ecf3e60a"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    level: 2
    source: body
    notes: The SOCKS5 form accepted Tab through Server, Port, Username and Password. Scrolling manually exposed six masked characters. Focus alone still left Password clipped.
  - pr: 1290
    date: 2026-12-31
    perry: "6f7c87f9"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    level: 2
    source: body
    notes: Scrolling over the form margin revealed six password dots. Two Backspaces left four. After Back and Add Proxy the draft was empty. Tested offline without saving.
  - pr: 1296
    date: 2026-12-31
    perry: "5a02e670"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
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
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    level: 2
    source: body
    notes: Shift-Tab from Password wraps to Server and Tab advances to Port. The proxy form still needs manual scrolling and sign-in remains untested.
  - pr: 1303
    date: 2026-12-31
    perry: "1cdf4a9c"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Margin scrolling exposed the masked draft. Scrolling over Server still failed. AppKit now follows overridden responder links. No sign-in attempted.
  - pr: 1311
    date: 2026-12-31
    perry: "f08c982e"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Verified secure draft editing and clip view overrides. Wheel steps over Server still fail to reveal Password. No sign-in attempted.
  - pr: 1319
    date: 2026-12-31
    perry: "064613b1"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: Nested point scrolling and custom clip constraints passed. Wheel steps over Server still fail to reveal Password. No sign-in attempted.
  - pr: 1329
    date: 2026-12-31
    perry: "029e23dc"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "800x700"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 2
    source: body
    notes: The key loop now calls window overrides with the traversal direction. Telegram still skips Username on Shift-Tab from Password. No sign-in attempted.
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


## Intel menu shortcuts in #1079

I ran Telegram 13.5.0 offline with a fresh profile and the x86_64 runtime
from #1038. On the phone sign-in screen the View menu used to show Ctrl+F
for Enter Full Screen. Pressing it reached the text field and an invalid
country code appeared. The menu now shows Ctrl+Super+F.

With the menu closed, Ctrl+F left the phone form unchanged. Ctrl+Super+F
sent the full-screen action once. Xvfb showed the window moving to the
screen origin while staying 380 by 550 pixels. The country selector still
did not open in the initial test. No account details were supplied and
authentication and messaging remain untested.


## Full-screen menu in #1080

The fixed size reported in #1079 was specific to bare Xvfb. With Xfwm
running on Xvfb, Telegram 13.5.0 resized even on the previous build,
but the in-window menu remained visible in full screen.

In a fresh offline profile I opened the phone form and pressed Ctrl+Super+F.
The form filled the 800 by 700 display without the menu strip. Pressing
the shortcut again restored the original 380 by 550 window. On both
builds the form remained cropped and the menu was missing after exit.
On the updated build this was still visible after 42 seconds. A separate
Intel AppKit fixture checked that the content view regains the menu strip
on entry and gives it back on exit for two cycles. The fixture checks
geometry only. I did not sign in or test messaging.


## Restoring the phone form in #1081

The previous build cropped the form after exiting full screen. Xfwm
restored the window to 380 by 550, but SDL still reported 800 by 700
for both the window and the renderer. Saving the original frame alone
restored the layout but left a 150-pixel offset.

I tested the x86_64 Telegram 13.5.0 build in a fresh offline profile on
an 800 by 700 Xvfb display with Xfwm. I opened the phone form, pressed
Ctrl+Super+F to enter full screen and pressed the shortcut again to exit.
The menu returned and the form was centered. ImageMagick reported zero
different pixels between the original and restored 380 by 550 captures.
The X11 recovery path recreated the SDL window and focus returned.
I entered no account details. Country selection and messaging remain open.

## Country code validation in #1103

I opened the phone form in fresh offline profiles on x86_64 Telegram
13.5.0 with Xfwm. Typing a single plus sign changed the placeholder to
Invalid Country Code. The label previously appeared upside down.
It appeared upright on both runs with the QuartzCore change.

Clicking the country arrow still left the form unchanged. The log also
reported a missing SQLite table named t19. I did not enter a phone
number, click Next or test messaging. Command-Q exited with status zero.

## Pasting into the phone form (#1112)

I ran the x86_64 slice offline with Xfwm on an isolated X11 display.
In each fresh profile I opened the phone form, put a single plus sign
on the private clipboard, verified it from a second process and pressed
Command-V in the country code field. I waited six seconds before capture.

On the previous build the image stayed unchanged. With the updated text
field, Invalid Country Code and Next appeared. The capture matched the
one obtained by typing a plus sign pixel for pixel. An earlier run with
a shorter wait and an unverified clipboard showed no change.

The separate Intel text_field_paste fixture previously stopped at an
unrecognized paste: selector. It now checks Unicode insertion, the next
keystroke, Select All replacement, empty clipboard and disabled fields.
Run it with a disposable clipboard.

The country picker still did not open when I clicked the arrow or the
row offline. I did not submit a number, sign in or test messaging.


### Proxy Settings on the Intel build

With a fresh offline profile on build 283726, choose Log in by phone
number, wait for the shield in the top right and click it. Previously
SharedCore aborted while drawing a layer because Perry lacked
`CGContextGetTextMatrix`. The panel now shows Proxy Settings, Proxy
and Add Proxy. Allow time for the transition. An early click in one run
left the phone screen unchanged. In the successful run the panel was
still partly drawn after 12 seconds and fully visible four seconds later,
after pressing Escape. I did not verify dismissal or change any settings.

Separately, typing +44 offline showed Invalid Country Code without
visible digits. I did not submit a phone number or test messaging.

### Offline proxy editor on Telegram 13.5.0

Run `python3 Scripts/test-telegram.py .build/debug/perry /path/to/Telegram.app`
with the Intel Swift runtime. The test creates an isolated desktop and
profile without network access. It saves a screenshot of each step.

On build 283726 the test reached the QR login screen, phone form, Proxy
Settings and Add Proxy. Selecting MTPROTO moved the checkmark and replaced
the optional credentials section with a Secret field and sponsored channel
notice. Back returned to the settings panel. An initial test waiting for
the title to change timed out because it still read SOCKS5. The test now
checks the new fields instead.

In a separate run the server field received the keystrokes for
`example.invalid` in the trace but the hostname was invisible in the
capture. Editing remains unverified. Neither run saved a proxy, entered
credentials or attempted a connection.

### Server field layout and clipboard

On the Intel build, open Add Proxy as above. In the focused server field
type `example.invalid`, wait for the edits to finish, then use Command-A
and Command-C. Reading the isolated desktop clipboard returned all 15
characters before and after the change. Both runs exited with Command-Q.
No proxy was saved.

The field started with a zero-width text container. The original view
grew from 34 to 242 points high after typing. A diagnostic run using the
view's current width measured one line about 103 points wide within the
284-point row. The view stayed 34 points high. The final implementation
updates the tracked container width as the view resizes. The server
text is still invisible in the captures, so this is a partial fix.

The Intel `text_container_tracking` fixture checks layout after a resize,
horizontal insets, wrapping at a narrow width and a fixed width after
tracking is switched off.

### Visible editors in #1148

On the Intel build, the phone form now shows the plus sign, phone number
prompt and insertion point. In a separate offline run typing two fours
left +4 visible and showed Invalid Country Code. The trace sent the second
keystroke to a different field. I did not press Next.

In Proxy Settings → Add Proxy the same 15 characters from the previous
report now appear as `example.invalid` on one line. Command-A highlights
the whole hostname and Command-C returns it unchanged. The editor had
drawn its text into a layer behind the row background. Inserting view
layers relative to their siblings preserves existing background layers.

The Intel `view_layer_order` fixture checks the background, editor and
placeholder after insertion and reordering. The offline Telegram test
also checks the visible hostname before switching to MTPROTO. No proxy
was saved or used.

### Editing a country code in #1152

On the x86_64 Mac build, I opened the phone form in a fresh offline
profile and typed 12345 in the country code field. With +12345 visible,
I clicked between 2 and 3 (87, 371 in the 380 × 550 window) and pressed
Backspace. The previous build removed the last digit and showed +1234.
The updated build placed the caret after 2 and showed +1345 after
Backspace. Both runs displayed Invalid Country Code. I did not press
Next, submit a number or connect to Telegram.

In a separate baseline run the country arrow received the click but the
picker did not appear offline. This change only addresses caret placement
in single-line fields. The Intel fixture `text_field_click` also checks
clicks at the ends, insertion between two wide letters and Shift-click
replacement of text containing an emoji and a combining mark.

### Replacing the country code

In Telegram 13.5.0 for Intel Macs, open the phone login form and enter
`12345` after the plus sign. Double-click the middle digit and type `44`.
Previously the field read `+1244345`. It now highlights all five digits
and replaces them with `44`, leaving `+44`.

The offline session still displayed “Invalid Country Code” for `+44`.
Clicking the country row or its arrow did not open a picker. No phone
number was submitted. Sign-in and messaging remain untested.

### Selecting to the end of the country code

In the offline Intel build, type 12345 after the plus sign, press Up,
type 9, press Shift-Down and type 7. Previously the arrows had no effect
and the field ended at +1234597. Up now moves before the plus sign.
After inserting 9, Shift-Down highlights +12345. Replacing that selection
leaves +97 after Telegram reformats the field.

The form still showed Invalid Country Code. No number was submitted.
Sign-in and messaging remain untested.

### Keyboard editing in Add Proxy (#1246)

This test used an offline Intel build and a disposable profile. Open
the phone form, wait for the transition to finish and choose Proxy
Settings → Add Proxy. Type `example.invalidx` in the SOCKS5 server
field. Press Control-B to move before the trailing x and Control-D
to delete it. Control was kept separate from Command for this test.

The Intel text_view_control fixture stopped at check 2 before the
change. With the patch, the text view handles Control-B and Control-F,
extends or shrinks a selection with Shift and deletes forward with
Control-D. The test covers both a surrogate pair and a combining accent.

Before the fix the hostname became `example.invalidxbd`. The same
keystrokes now leave `example.invalid`. Tab moved to Port and then to
Username. The three rows retained the corrected hostname, 8080 and
sample. Previous rows still showed a caret after focus moved.

Two earlier runs with Cairo and a shorter wait timed out opening
Proxy Settings. The successful runs used the default renderer and
waited nine seconds after the phone form appeared. No proxy was
saved or used. Sign-in and messaging remain untested.

### Caret redraw in Add Proxy (#1247)

In the Intel app, open Proxy Settings → Add Proxy and enter
`example.invalidx` in Server. Use Control-B and Control-D to remove
the trailing x. Tab to Port, type 8080, then Tab to Username and
type sample. This repeats the offline test from #1246.

Previously each of the three rows retained an insertion point.
When a text view lost focus it cleared its editing state without
requesting a redraw. AppKit now invalidates that view when it
resigns first responder.

The Intel text_view_focus fixture stopped at check 3 before the
change. It now verifies that both editors request a redraw on a
focus change, the server text stays intact and leaving the port
field for the window also requests a redraw. The text view Control
bindings, text field selection and menu fallback tests passed.

Only the focused row now shows a caret. Compared with the previous
screenshots, the only differences within the Server and Port fields
after moving to Username were the two old caret positions. Username
was unchanged. The profile was disposable. No proxy was saved or
used, and sign-in and messaging remain untested.

## Paragraph navigation in #1251

In Proxy Settings → Add Proxy, enter `example.invalidx` in Server.
With Control-to-Command mapping disabled, press Control-A, type `p.`,
then press Control-E and Backspace. The field showed `p.example.invalid`.
Shift-Control-A selected the
whole address and typing `test` replaced it. Previously the field showed
`example.invalidxap.` after the attempted prefix and deletion.

The Intel text_view_paragraph fixture previously failed its first
caret check. It now verifies movement by UTF-16 offset across an emoji
and a line separator, reversing a selection around its anchor, CRLF
handling, an empty final paragraph and deletion to a paragraph break.
The kill, focus, Control binding and undo fixtures also passed in strict
mode.

The test used a disposable profile with networking isolated. No proxy
was saved and sign-in and messaging remain untested.

## Telegram proxy form focus in #1284

On Telegram 13.5.0 (x86_64), open Log in by phone number → Proxy Settings → Add Proxy. Leave SOCKS5 selected. Enter a dummy server, then Tab through Port and Username to Password. The original build moved focus to LoomSecureField while the bottom edge of the form still clipped the password row.

Perry now walks up to the enclosing clip view when a nested view requests scrolling. Editable text fields request visibility when they receive focus.

The Intel fixture `field_scroll_focus` exited 2 before the change and 0 afterward. It checks the scroll offset, a repeated request while visible, and revealing the field again after scrolling away. The existing `text_field_yank`, `text_view_control`, `text_view_paragraph` and `text_view_alignment` fixtures passed in strict mode.

The test ran with networking disabled and dummy values. No proxy was saved and no account login was attempted. Reef lists 13.2.0. This test covers 13.5.0.

**Remaining limitation.** Telegram’s LoomSecureField received the test keystrokes but stayed clipped even after waiting 30 seconds without scrolling. With the pointer over the form, scrolling down six wheel steps exposed the six masked characters. The fixed AppKit fixture demonstrates the standard control behavior. Telegram still requires manual scrolling and remains at level 2.

## Editing and discarding a SOCKS5 draft in #1290

Run `python3 Scripts/test-telegram.py .build/debug/perry /path/to/Telegram.app --secure-draft`
with the Intel macOS Swift runtime. This optional path uses a new offline
profile. The default test still covers switching to MTProto.

On Telegram 13.5.0, Tab moved from Server through Port and Username to
Password. The secure field starts at y = 440 in a 440-point Loom panel,
with no enclosing NSClipView. The form did not scroll automatically.
Wheel events over the Server editor failed to expose the password in
two runs. Six downward wheel steps in the left margin revealed six
dots. Two Backspace presses reduced the count to four.

Back returned to Proxy Settings. Reopening Add Proxy showed blank
fields, including the password placeholder after scrolling. The test
uses dummy values and never clicks Done. Sign-in and connections were
not tested. Reef lists 13.2.0, a different version.

## Backward navigation in #1296

Tested the Intel slice of Telegram 13.5.0 offline in a fresh profile.
Reef lists 13.2.0. Four older 13.2.0 download URLs in the Homebrew
cask history returned HTTP 404.

Follow the secure draft steps in #1290 through the six masked dots.
With Password focused, press Shift-Tab, End and X. The first responder
trace returns to the Server editor, skipping Username. Another Tab
advances to Port. End and Backspace changed 8080 to 808. The server
showed example.invalidx and the password retained six dots. The log
also reported missing SQL table t19. The focus order was the same
before and after the AppKit
changes. Telegram's custom form still needs manual scrolling. No proxy
was saved and no login or connection was attempted.

For ordinary AppKit fields, the Intel field_key_loop fixture failed at
the missing reverse link before the change. It now follows the explicit
order in both directions, skips disabled and hidden controls, and stops
on cycles. An X11 Shift-Tab test sent to an Intel NSWindow subclass
now reports U+0019 for both characters and charactersIgnoringModifiers.
The original build reported the wrong character. Eight regression
probes passed for field navigation, yank, selection, undo, scrolling,
zoom, tracking and window occlusion.

## Input forwarding in #1303

Tested Telegram 13.5.0 on Intel macOS in an isolated network namespace.
Reef lists 13.2.0. The test used disposable values and did not connect
to a proxy, submit credentials or sign in.

AppKit previously sent input events to the stored next responder even
when the app overrode `nextResponder`. The new Intel responder_forwarding
fixture failed on the previous provider. It now verifies that a wheel
event reaches the alternate responder, the next click follows an updated
route, nil and self end forwarding, and a two-hop key event retains its
identity. Nine existing field, scrolling, window and tracking checks
also passed.

This does not resolve Telegram's custom scrolling behavior. In the
SOCKS5 draft, six wheel steps over Server at (90, 345) did not expose
Password before or after the change. In the diagnostic run the editor
and its clip view returned the same responders as their stored links.
The test timed out waiting for the masked value.

Running `Scripts/test-telegram.py` with `--secure-draft` on a private
X11 display passed. Six wheel steps down over the left margin at
(26, 425) exposed six dots. Two Backspace presses left four. Going
back and reopening the form cleared the draft. Level 2 remains unchanged.

## Form field visibility in #1311

I tested Telegram 13.5.0 for Intel macOS on a private X11 display
with networking isolated. Reef lists 13.2.0. I used disposable form
values and never submitted the proxy settings or signed in.

While tracing the form I found that AppKit's scrollRectToVisible:
bypassed scrollToPoint: overrides and returned true for requests
that could not move the clip view. It now skips requests clamped to
the current position, calls the clip view through Objective-C and
checks whether the bounds actually moved.

The Intel field_scroll_focus fixture exited 9 on the previous provider.
It now passes in strict mode, including the case where the clip view
declines a scroll. Ten related input and window checks also passed.

Scripts/test-telegram.py with --secure-draft passed. Six wheel steps
over the left margin exposed six password dots. Two Backspace presses
left four. Going back and reopening the form restored the Username
and Password placeholders.

A separate run used six wheel steps over Server at (90, 345), spaced
650 ms apart. Password stayed below the viewport. A diagnostic trace
showed the text editor inside NSClipView and UnscrollableTextScrollView,
with the outer form in LoomMediaScrollContainer. The AppKit change
does not resolve that custom wheel behavior. Level 2 remains unchanged.

## Nested scrolling in #1319

The Intel field_scroll_focus fixture failed at check 14 on the
previous AppKit provider. Sending scrollPoint: to a row inside a
document did nothing because only the immediate parent was checked.
Perry now finds the nearest clip view, converts the point from the
row's coordinates and honors the clip's constrainBoundsRect: and
scrollToPoint: overrides. Wheel scrolling can pass to the next
responder if the clip declines to move.

The row at y=200 now maps y=5 to 205. A custom limit of 180 applies
to both point and rectangle requests. The expanded fixture and
scroll_host_document each passed three consecutive strict runs.
Ten related responder, text field, tracking and window checks passed.

A separate Intel AppKit probe used a flipped 300×800 document in a
300×200 scroll view. A wheel step reached AppKit on the previous
build but bypassed the custom clip. With the updated build the clip
constrained the step to two points and received scrollToPoint: in
three consecutive runs on a private X11 display.

I tested Telegram 13.5.0 for Intel macOS offline. Reef lists 13.2.0.
The proxy draft used disposable values. I did not submit the form or
sign in. A trace of the previous build showed wheel events going
from TGGrowingTextView through NSClipView to Telegram's
UnscrollableTextScrollView.

With the updated build I ran the secure draft test with an extra
six wheel steps at (90, 345) over Server before the margin check.
Password was still below the visible area. Scrolling at (26, 425)
over the margin revealed the six masked characters. Two Backspace
presses left four. Cancelling and reopening restored the empty
fields. Telegram remains Level 2 because the custom wheel behavior
persists and the signed-in interface is untested.

## Keyboard focus direction in #1329

While moving focus with Tab or Shift-Tab, NSWindow now dispatches
makeFirstResponder: to the guest window and reports NSSelectingNext
or NSSelectingPrevious during the request. A nested traversal restores
the outer direction. After traversal the window reports NSDirectSelection.

The Intel field_key_loop fixture failed at check 13 on the previous
AppKit build. Its window subclass did not see the Tab request.
The updated fixture passed in strict mode with explicit links, hidden
and disabled fields, default reading order, and a reverse request
inside a forward one. Twelve other Intel AppKit checks passed, covering
text editing, responder forwarding, scrolling and window behavior.

I repeated the secure draft steps on Telegram 13.5.0 for Intel macOS
through the masked Password field, then pressed Shift-Tab, End and X.
The responder trace returned to the same TGGrowingTextView that
received the original server name. Server showed example.invalidx,
Username still showed demo and Password retained six dots. The
custom proxy form still skips Username on reverse traversal, as in
#1296. The AppKit fixture verifies standard key loop dispatch only.

The test ran offline with disposable input. No proxy was saved and
no login was attempted. Reef lists 13.2.0. Level 2 remains unchanged.
