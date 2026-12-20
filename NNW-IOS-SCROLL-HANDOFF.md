# iOS NetNewsWire on Perry: idle redraw and slow list scrolling

Branch `feature/appkit` (pushed through `1c427d71`). iOS NetNewsWire launches and shows the Feeds list (compositional list layout, icons, unread counts). Two performance problems remain.

## Setup (Duet 3, `ssh coleman@192.168.4.22`)
- Run: `cd ~/perry-ios; TAPS="wait;wait;wait;drag:195,700,195,150;wait;wait;drag:195,150,195,700;wait;wait" SNAP=1 IOS_ENV="--setenv=PERRY_UNIMPLEMENTED=continue --setenv=PERRY_OBJC_UNRECOGNIZED=continue --setenv=PERRY_UIKIT_FPS=1" sh launch.sh NetNewsWire 40`
- Log `/tmp/netnewswire-ios.log`; snapshot `/tmp/netnewswire-ios.png(.txt)` (view tree dump).
- Deploy UIKit: build `PerryUIKit` in Docker (`docker run --rm --platform linux/arm64 -v "$PWD:/perry" -w /perry perry-dev swift build -c release --scratch-path .build/linux-appkit --product PerryUIKit`, Docker CLI at `/Applications/Docker.app/Contents/Resources/bin`), then scp `.build/linux-appkit/release/libPerryUIKit.so` to `~/perry-ios/bin/`.
- Overlay (`Darwin/UIKitAdditions`): `Scripts/build-overlay.sh UIKitAdditions .build/perry-ios-runtime`, copy `libswiftUIKitAdditions.dylib` to `~/perry-ios/swift-runtime/`.
- Do not pkill by pattern on the Duet; stop only `netnewswire-ios` via `systemctl --user stop`.

## Problem 1: idle redraw
With nothing happening the window still runs ~2 fps, each frame drawing 6 layers for 40-75 ms (`draw 75/76 (displaying layers 6/6), 0 update passes`). Something keeps invalidating layers. Find what (candidates: RefreshProgressView / activity indicator, cell image layers, a `setNeedsDisplay` loop, background-color writes as in the earlier AppKit `drawnBackground` fix). Goal: idle windows draw 0 frames.

## Problem 2: scroll cost
Dragging the feed list: peak ~18 fps, `layout` up to 358 ms, `draw` 15-75 ms. Compare with the ScrollBench UIKit table/collection (60 fps). Likely causes: per-scroll relayout of the compositional layout (`Sources/PerryUIKit/CompositionalLayout.swift`, `UICollectionView.measure`), self-sizing cell measurement on every scroll, cells redrawn per frame. Use shared code from `Sources/PerryScrollPhysics`.

## Also missing (lower priority)
`UICellConfigurationState` / `UIBackgroundConfiguration`, list swipe actions and separators, `UINavigationItem.setSubtitle:`, `toolbarItems` (logged as unrecognized, harmless).

## Constraints
No Claude/Co-Authored-By lines in commits or PRs; one commit per file; push with `git -c credential.helper='!gh auth git-credential' push https://github.com/MillerTechnologyPeru/Perry.git feature/appkit`; no force push.
