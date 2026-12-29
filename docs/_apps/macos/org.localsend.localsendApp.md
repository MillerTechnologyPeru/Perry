---
name: LocalSend
bundle_id: "org.localsend.localsendApp"
platform: macos
kind: app
developer: LocalSend
reports:
  - pr: 956
    date: 2026-12-29
    perry: "703a47d9"
    platform: macos
    cpu: x86_64
    app_version: "1.19.1"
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
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
    level: 1
    source: body
    notes: Dart starts but the status bar icon lookup crashes. Supplying the bundled PNG opens a native menu over an empty Flutter window.
---

The x86_64 slice of the universal macOS release ran with Mesa lavapipe
and the Swift runtime from [run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
The app requests a deepmap2 image in `setupStatusBarItem`. To test past
that point, copy the app's own
`Contents/Frameworks/App.framework/Resources/flutter_assets/assets/img/logo-32-black.png`
to `Contents/Resources/Assets.car.images/StatusBarItemIcon@1x.png`.

With this workaround the LocalSend menu responded. The main controls
did not appear. One run started the server and then crashed in
`libswift_Concurrency`. Networking was isolated and no files were sent.
