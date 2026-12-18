# MusicKit for Android

`libPerryMusicKit.so`: Perry's MusicKit on Android, over Apple's MusicKit for Android SDK. It is a SwiftPM package of its own, built by `Scripts/build-android-musickit.sh <the SDK's folder or .zip>` (or by `Scripts/build-android-app.sh` with `PERRY_ANDROID_MUSICKIT`), because swift-java and its swift-syntax are not Perry's package's.

- `Sources/PerryMusicKit/Bridge.swift`: the provider's functions, by their Mach-O names.
- `Java/dev/perry/app/PerryMusicKit.java`: tokens, sign-in and the activity.
- `swift-java.config`: the SDK's classes that `wrap-java` makes Swift for. The SDK is Apple's, so the Swift made from it (`Sources/AppleMusicSDK`) is made when built and not kept.

See Documentation/Plans/android.md, "MusicKit".
