---
name: CotEditor
bundle_id: "com.coteditor.CotEditor"
platform: macos
kind: app
developer: CotEditor Project
reports:
  - pr: 952
    date: 2026-12-29
    perry: "5203cc0a"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    args: ["sample.txt"]
    level: 3
    source: body
    notes: Opens an Untitled window with menus and status fields. Neither the supplied text nor typed characters appear.
  - pr: 952
    date: 2026-12-29
    perry: "5203cc0a"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Crashes in libswiftCore after an unresolved Foundation NotificationCenter.ObservationToken metadata request.
  - pr: 966
    date: 2026-12-29
    perry: "802cfc76"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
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
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=/workspace/cotmenu/sample.txt"
    args: ["/workspace/cotmenu/sample.txt"]
    level: 4
    source: body
    notes: Opens a plain text file, selects all, accepts multiline edits and saves them. A fresh launch reads back the saved text. The byte count stays stale until reopening.
  - pr: 1048
    date: 2026-12-30
    perry: "3ea2c3ca"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Directory lookup succeeds. Startup stops before the first window at the localizedStandard Swift comparator getter.
  - pr: 1048
    date: 2026-12-30
    perry: "3ea2c3ca"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Opens, edits, saves and reopens a UTF-8 document with default error handling. The status bar shows 51 bytes after saving and reopening.
  - pr: 1059
    date: 2026-12-30
    perry: "324c09d6"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: The standard string comparator now initializes. Launch stops at NotificationCenter.ObservationToken metadata before a window appears.
  - pr: 1059
    date: 2026-12-30
    perry: "324c09d6"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Opens a document, accepts replacement text and saves all 20 expected bytes.
  - pr: 1060
    date: 2026-12-30
    perry: "7d23496a"
    platform: macos
    cpu: x86_64
    app_version: "5.2.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: A Plain Text error alert appears. Dismissing it reaches the missing document objectSpecifier selector before the editor opens.
  - pr: 1060
    date: 2026-12-30
    perry: "7d23496a"
    platform: macos
    cpu: x86_64
    app_version: "6.2.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: A Plain Text error alert appears. Dismissing it reaches missing NSViewController.ViewLoading metadata before the editor opens.
  - pr: 1060
    date: 2026-12-30
    perry: "7d23496a"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Opens the text editor, replaces the document contents and saves two lines matching all 31 expected bytes.
  - pr: 1061
    date: 2026-12-30
    perry: "7b25484e"
    platform: macos
    cpu: x86_64
    app_version: "5.2.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
    level: 1
    source: body
    notes: Loads the Plain Text syntax definition without an alert. Stops before the editor opens at NSViewController.ViewLoading metadata.
  - pr: 1061
    date: 2026-12-30
    perry: "7b25484e"
    platform: macos
    cpu: x86_64
    app_version: "6.2.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
    level: 1
    source: body
    notes: Loads the Plain Text syntax definition without an alert. Stops before the editor opens at NSViewController.ViewLoading metadata.
  - pr: 1061
    date: 2026-12-30
    perry: "7b25484e"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to example.yml>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Opened and edited a YAML file in two fresh profiles. Both saves matched the expected 25 bytes.
  - pr: 1062
    date: 2026-12-30
    perry: "da2f09be"
    platform: macos
    cpu: x86_64
    app_version: "4.8.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
    level: 1
    source: body
    notes: With the local AppKit overlay, a window is created but layout aborts at the SwiftUI DocumentInspectorView body before editor content is verified.
  - pr: 1062
    date: 2026-12-30
    perry: "da2f09be"
    platform: macos
    cpu: x86_64
    app_version: "5.2.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
    level: 1
    source: body
    notes: With the local AppKit overlay, passes view loading and invalidation metadata. Stops at the NSColor resource initializer before the editor opens.
  - pr: 1062
    date: 2026-12-30
    perry: "da2f09be"
    platform: macos
    cpu: x86_64
    app_version: "6.2.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
    level: 1
    source: body
    notes: With the local AppKit overlay, passes view loading and invalidation metadata. Stops at the NSColor resource initializer before the editor opens.
  - pr: 1062
    date: 2026-12-30
    perry: "da2f09be"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to example.yml>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: With the local AppKit overlay, opening and editing a YAML file produced all 25 expected bytes on disk.
  - pr: 1063
    date: 2026-12-30
    perry: "f04187cc"
    platform: macos
    cpu: x86_64
    app_version: "5.2.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
    level: 1
    source: body
    notes: The local overlay resolves the catalog color and the app presents a document. Swift aborts while resolving the NavigationBar body before editing can be verified.
  - pr: 1063
    date: 2026-12-30
    perry: "f04187cc"
    platform: macos
    cpu: x86_64
    app_version: "6.2.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
    level: 1
    source: body
    notes: The local overlay resolves the catalog color and the app presents a document. Swift aborts while resolving the StatusBar body before editing can be verified.
  - pr: 1063
    date: 2026-12-30
    perry: "f04187cc"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to example.yml>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Opened example.yml, replaced both lines and saved. All 25 bytes matched the expected file.
  - pr: 1066
    date: 2026-12-30
    perry: "247bb3aa"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: The local Foundation overlay resolves ObservationToken metadata. Launch aborts when registering a main actor message observer before a window appears.
  - pr: 1066
    date: 2026-12-30
    perry: "247bb3aa"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to example.yml>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Replaced both lines in example.yml and saved. All 25 bytes matched.
  - pr: 1067
    date: 2026-12-30
    perry: "5f42b5b9"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
    level: 1
    source: body
    notes: Typed observer registration succeeds. After dismissing Plain Text and Anura load errors, Swift aborts resolving the StatusBar body during layout.
  - pr: 1067
    date: 2026-12-30
    perry: "5f42b5b9"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to example.yml>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Opened example.yml and replaced both lines. The saved file matched all 25 expected bytes.
  - pr: 1068
    date: 2026-12-30
    perry: "b6244038"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_BUNDLE_TRACE=1"
      - "PERRY_SWIFT_THROW_TRACE=1"
    level: 1
    source: body
    notes: The local URL bridge loads the Plain Text syntax and Anura theme without alerts. Swift still aborts resolving the StatusBar body before editing.
  - pr: 1068
    date: 2026-12-30
    perry: "b6244038"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to example.yml>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Edited and saved example.yml. Both replacement lines and the final newline matched.
  - pr: 1074
    date: 2026-12-30
    perry: "38394a88"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: The installed runtime still aborts resolving the StatusBar body. Isolated objects match eight imports. A full framework build remains unverified.
  - pr: 1074
    date: 2026-12-30
    perry: "38394a88"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to example.yml>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Edited and saved example.yml. Both replacement lines and the final newline matched.
  - pr: 1115
    date: 2026-12-30
    perry: "62cea11a"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Undo restored the selected line. Redo reapplied the replacement and Save wrote the expected byte.
  - pr: 1138
    date: 2026-12-30
    perry: "239b4db5"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Forward Delete removed the full decomposed character. Undo, redo and saving preserved the expected text.
  - pr: 1227
    date: 2026-12-31
    perry: "5fa3a14f"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Option–Forward Delete removes the whole word when a letter has a decomposed accent. Undo, Redo and Save preserved the expected text.
  - pr: 1230
    date: 2026-12-31
    perry: "fadf635b"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Control-T swaps adjacent characters and keeps a decomposed accent with its letter through Undo, Redo and Save.
  - pr: 1250
    date: 2026-12-31
    perry: "57fc6e51"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_CONTROL_AS_COMMAND=off"
    level: 4
    source: body
    notes: With Control shortcuts sent to the editor, repeated Control-K and Control-Y moved text and its newline together. Saved UTF-8 matched.
  - pr: 1268
    date: 2026-12-31
    perry: "a3cd5d88"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_CORETEXT_ENGINE=1"
      - "PERRY_APPKIT_OPEN=<absolute path to sample.txt>"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 4
    source: body
    notes: Shift-Option-Down stopped at the paragraph boundary. Replacement and save preserved the second line and both newlines.
---

The Intel builds from the official GitHub releases ran under Xvfb with the
macOS Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
On 2.5.7 the document nib now sets the split view divider color without
raising an exception. The window receives key events but the editor stays
blank. Versions 3.9.7 and 4.2.0 also pass the divider setup and then trap
inside CotEditor. Version 7.1.2 fails before opening a window.

## Editing retest in #966

CotEditor 2.5.7 names its editor nib through the view controller's
overridden nibName. The editor now receives keyboard input. Select All
and Save work through the menu shortcuts. Replacing a 19-byte file with
two lines and a trailing newline produced the expected 58 bytes on disk.
A fresh profile displayed both lines and the updated byte count.
The launch used PERRY_APPKIT_OPEN to deliver the document.

With the nib lookup change, the Intel builds of 3.9.7 and 4.2.0 still
trap at startup. Version 4.8.7 fails after unresolved NSView invalidation
metadata. Versions 5.2.3, 6.2.6 and 7.1.2 report an unimplemented
_toHalfWidth conversion in Swift Foundation with this launch path.

## Default error handling in #1048

Both Intel tests ran offline with fresh home directories. On 7.1.2
the first missing call changed from the Swift URL directory initializer
to the localizedStandard comparator. No editor window appeared.

On 2.5.7, opening a document previously stopped at setFont: on a mutable
attributed string. With the provider changes, the editor displayed the
19-byte sample. Command-A selected the text. Typing “CotEditor release
notes” and “Review the saved document.” with Return after each line
and pressing Command-S saved exactly 51 bytes. A second launch with
a fresh profile opened a copy and displayed both lines. Neither launch
logged an unimplemented function or unrecognized selector.

## Intel string comparison in #1059

Both versions ran offline with fresh profiles and default error handling.
In 7.1.2 the first missing Swift call moved from the localizedStandard
getter to the metadata accessor for NotificationCenter.ObservationToken.
The editor window still does not appear.

The x86_64 fixture reads the comparison options and forward order through
the guest overlay. It sorts file2 before file10, checks the reverse pair
and equality, and sorts apple before Banana. The initializer uses the
overlay's default locale behavior. Locale-specific collation remains unverified.

In 2.5.7, open sample.txt, press Command-A, type `file2 before file10`,
press Return and save with Command-S. The saved file matched all 20 bytes
including the trailing newline.

## Document errors in #1060

Tested offline on Intel with fresh profiles and default error handling.
Opening sample.txt in 5.2.3 and 6.2.6 previously raised an unrecognized
presentError: selector. Both now display “No original file for ‘Plain Text’
was found.” The alert body shows the message even without a window title
bar. X11 rendered the quotation marks poorly. Neither version reached
the editor, so both reports remain at level 1.

After Return, 5.2.3 raised an unrecognized objectSpecifier selector.
Version 6.2.6 stopped at the Swift metadata accessor for
NSViewController.ViewLoading.

The provider fixture verifies that the document and controller can each
replace the error and that both application recovery results propagate.
The separate native AppKit framework still fails this fixture.

In 2.5.7, Command-A, typing `Document save test` and `Second line` with
Return after each line, then Command-S saved exactly 31 bytes.

## YAML resources and document names in #1061

Both 5.2.3 and 6.2.6 requested Plain Text.yaml before the change.
With yml as the preferred extension, the file trace shows successful
opens of the bundled `Syntaxes/Plain Text.yml` in both apps. Neither
displayed the missing-file alert. Version 5.2.3 also passed the document
objectSpecifier call. Both reached document presentation and stopped at
missing Swift metadata for NSViewController.ViewLoading.

The Intel fixtures verify lookup by both extensions and the YAML MIME
type, plus the name and orderedDocuments key before and after a rename.
The provider supports local name references. Apple event execution was
outside this test.

On 2.5.7, open example.yml, press Command-A, type `name: Release` and
`version: 2` with Return after each line, then press Command-S. In two
fresh offline profiles the resulting file matched all 25 expected bytes.

## Swift view wrappers in #1062

These offline Intel runs used a local cross-build of the two new Swift
sources with minimal Objective-C declarations. The test library
re-exported the existing AppKit overlay. The full Xcode build was
unavailable. The wrapper logic fixture ran with stand-in views on Linux.

The local library exported all 17 wrapper symbols imported by 4.8.7
and all 22 imported by each of 5.2.3 and 6.2.6. Opening sample.txt in
4.8.7 created a 640 by 720 window. Layout aborted while resolving the
SwiftUI Body witness for DocumentInspectorView. No editor content was
confirmed. Both newer versions reached NSColor.init(resource:) and
stopped there.

In 2.5.7, open example.yml, press Command-A and type `name: Release`
and `version: 2` with Return after each line. Command-S saved exactly
25 bytes, checked against the expected text.

## Swift catalog resources and text layout in #1063

CotEditor 5.2.3 and 6.2.6 both previously stopped at the Swift color resource initializer. With a local x86_64 test overlay, both read the plain text syntax file and reach document presentation. Swift cannot resolve the SwiftUI body type for the navigation bar in 5.2.3 or the status bar in 6.2.6.

The resource probe loaded Accent Color and AppIcon from the 5.2.3 bundle. The text probes checked glyph advances, temporary highlighting ranges and writing preferences. Writing Tools stays inactive. Xcode was unavailable, so these runs used a cross-built overlay with bridging shims. The full SDK build remains unverified.

In 2.5.7, select all in example.yml, type the following lines with a final newline and save. The saved bytes matched exactly.

```yaml
name: Release
version: 2
```

## Notification observer tokens in #1066

On the x86_64 build of 7.1.2, opening sample.txt previously stopped at
the Swift metadata accessor for NotificationCenter.ObservationToken.
The app now reaches the typed addObserver overload for MainActorMessage
and aborts before displaying the editor.

A separate Intel fixture registered two block observers. Posting after
dropping one token copy produced two deliveries. Dropping the last copy
left one delivery. Removing the second token twice left none.

These offline runs used locally cross-built Swift overlays with minimal
headers and the existing runtime. The full Xcode build remains unverified.
Version 2.5.7 still opened example.yml and saved both replacement lines
from the test in #1063.

## Typed notifications and error presentation in #1067

The Intel build of 7.1.2 passed main actor observer registration while opening sample.txt.
It read the Plain Text syntax package but reported a load error. After dismissal,
the document view controller presented a second alert for Anura. Dismissing
that alert led to a SwiftUI StatusBar body lookup failure before editing.

The notification test checked separate subjects, observation of all subjects
and explicit removal. Another test verified error replacement, responder
forwarding and the recovery result. Legacy notifications posted off the main
thread are skipped by the typed observer bridge.

The offline runs used locally cross-built overlays and minimal bridging
headers. The full SDK build remains unverified. The 2.5.7 save test repeated
the YAML edit in #1063.

## Declared file and package types in #1068

CotEditor 7.1.2 checks the content type after reading a setting. Both the
Plain Text syntax package and Anura theme previously produced Cocoa error
262. In the Intel run, both resources opened without alerts. The app
continued through document state invalidation to the SwiftUI StatusBar
body lookup failure. No usable editor window was verified.

The offline run used a local Swift bridge to pass resource queries to
the updated NSURL provider. The staged Foundation patch applied and parsed
separately. A full SDK build remains unverified.

The Intel fixture checked imported files, exported packages and mismatched
extensions. A second fixture checked that state invalidation reaches attached
controllers without opening windows or marking an edit. Version 2.5.7 saved
the same 25-byte YAML sample as in #1063.

## SwiftUI status bar imports in #1074

CotEditor 7.1.2 with the installed x86_64 Swift runtime and the local URL
bridge from #1068 still stopped while resolving the status bar's body.
Its type references include a window background style and opaque results
for the container corner offset and subscription status task.

The Intel macOS build now includes these declarations. The window style
uses the environment background. Rectangular containers need no corner
offset. Without an App Store service the task reports an unsupported error.

To check a built runtime, pass the app executable, SwiftUI binary and
_StoreKit_SwiftUI binary to `Scripts/test-coteditor-status.sh`.
The local check matched eight imports against isolated Mach-O objects
compiled with test interfaces. A host test used a SwiftUI stand-in and
Perry's StoreKit overlay to check the error result and cancellation.
These checks do not establish that 7.1.2 opens with the new frameworks.
The Linux environment lacked the Xcode SDK for that build.

The 2.5.7 regression run saved the 25-byte YAML example, including its
final newline, using the installed runtime.

In Intel CotEditor 2.5.7, open sample.txt containing `Original` and a
trailing newline. Press Command-A and type `x`. Command-Z restored the
original text and selection. Shift-Command-Z returned the caret to the
end of `x`, and Command-S wrote exactly one byte (0x78). Previously
Command-Z left the replacement in place. This test covers 2.5.7 only.

## Deleting a decomposed accent in #1138

In x86_64 CotEditor 2.5.7, open a UTF-8 file containing `éclair` with
the first character encoded as U+0065 followed by U+0301 and a newline
at the end of the file. Press Command-A, Left and Forward Delete.
Previously this left U+0301 at the start of the file. The editor now
shows `clair`. Command-Z restored the accented character. Shift-Command-Z
removed it again and Command-S wrote exactly `63 6c 61 69 72 0a` in hex.
The 7.1.2 startup result is unchanged.

## Deleting an accented word in #1227

Open a UTF-8 file containing `éclair noir` and a final newline in Intel
CotEditor 2.5.7. Encode the first letter as U+0065 followed by U+0301.
Press Command-A, Left and Option–Forward Delete. Previously the editor
removed just the initial e and left a stray combining mark before clair.

The entire first word now disappears. Command-Z restores the phrase with
éclair selected. Shift-Command-Z removes that word again. Command-S writes
exactly six bytes, `20 6e 6f 69 72 0a`, preserving the space and newline.

The Intel text view fixture also checks word selection and movement over
a Deseret letter represented by a UTF-16 surrogate pair. This run covers
2.5.7 only. The 7.1.2 startup limitation in #1074 remains.

## Transposing characters in #1230

In Intel CotEditor 2.5.7, the sample file contained “éclair noir” with a
separate combining acute accent. With the caret after the first letter,
Control-T previously inserted a literal “t”. It now produces “célair noir”.
Undo restored the original word and Redo swapped the letters again.
The saved file matched the expected UTF-8 bytes, including the combining
accent and trailing newline. The app exited normally.

This result covers plain text in 2.5.7. The startup issue in 7.1.2 remains.

## Moving text with Control-K and Control-Y in #1250

Intel CotEditor 2.5.7 opened a two-line UTF-8 file containing “café noir”
and “fin”, with a final newline. With the caret after “café”, Control-K
removed “ noir”. A second Control-K removed the line break, joining
the lines as “caféfin”. End followed by Control-Y inserted both pieces
in order. Save produced exactly `caféfin noir\n\n` (15 bytes) and the
application quit normally.

Before this change, the same keystrokes inserted literal letters and
saved “cafékk noiry” on the first line.

This test used `PERRY_APPKIT_CONTROL_AS_COMMAND=off`. With the default
mapping, Control-Y invokes CotEditor’s Command-Y menu item, Input Yen
Mark. The menu mapping is unchanged.

The Intel text view fixture covers CRLF, emoji, selection replacement,
a new sequence after moving the caret, sharing between views and
read-only text. The 7.1.2 retest with the local URL bridge still stopped
while resolving the SwiftUI status bar before an editor appeared.

## Selecting to the paragraph boundary in #1268

In Intel CotEditor 2.5.7, open a UTF-8 file containing `café noir\nfin du jour\n`. Place the caret after `café`, press Shift-Option-Down, type ` blanc` and save.

Previously the selection extended into the next line and the file became `café blancu jour\n`. The editor now selects only ` noir`. The saved file matched `café blanc\nfin du jour\n` byte for byte, including both line breaks. CotEditor quit normally.

The Intel text_view_paragraph fixture previously exited at check 9. It now passes in strict mode, including Option-Up and Option-Down with and without Shift across an emoji and U+2028. The control, kill and undo fixtures also passed. This test covers 2.5.7 only. The 7.1.2 startup issue remains open.
