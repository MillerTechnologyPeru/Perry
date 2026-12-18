// swift-tools-version: 6.2
import PackageDescription
import Foundation

// libPerryMusicKit.so: Perry's MusicKit on Android, over Apple's MusicKit for Android SDK. It is a package
// of its own (built by Scripts/build-android-musickit.sh, which makes Sources/AppleMusicSDK from the SDK's
// jars) so that swift-java and its swift-syntax are not in Perry's: Cacao's are other versions.
// PERRY_ANDROID_KIT names a checkout of PureSwift/Android, else its package is fetched.
let kit: Package.Dependency = ProcessInfo.processInfo.environment["PERRY_ANDROID_KIT"].flatMap { $0.isEmpty ? nil : $0 }
    .map { .package(path: $0) } ?? .package(url: "https://github.com/PureSwift/Android.git", branch: "master")

let package = Package(
    name: "PerryMusicKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "PerryMusicKit", targets: ["PerryMusicKit"]),
    ],
    dependencies: [
        kit,
        .package(url: "https://github.com/swiftlang/swift-java.git", branch: "main"),
    ],
    targets: [
        // The SDK's Java classes in Swift, made by wrap-java: not kept in Perry, the SDK is Apple's.
        .target(
            name: "AppleMusicSDK",
            dependencies: [
                .product(name: "SwiftJavaStatic", package: "swift-java"),
                .product(name: "AndroidContent", package: "Android"),
                .product(name: "AndroidOS", package: "Android"),
                .product(name: "AndroidApp", package: "Android"),
            ],
            exclude: ["swift-java.config"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "PerryMusicKit",
            dependencies: [
                "AppleMusicSDK",
                .product(name: "SwiftJavaStatic", package: "swift-java"),
                .product(name: "AndroidContent", package: "Android"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
