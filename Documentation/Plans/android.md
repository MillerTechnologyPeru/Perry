# Perry on Android

Perry's loader maps unencrypted arm64 Mach-O binaries into the host process. This plan covers running it inside an Android app process (Bionic libc) built with the official Swift SDK for Android.

## Toolchain
- Swift 6.4.4, open-source toolchain (not Xcode's). The Android SDK version must match the host toolchain exactly.
- SDK: `swift sdk install https://download.swift.org/swift-6.4.4-release/android-sdk/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE_android.artifactbundle.tar.gz --checksum 02cbb6152920de71709c135d21e4b6797ee136825f834ed68396246f4a20f770`
- Android NDK r30 LTS; `ANDROID_NDK_HOME` points at it.
- Triples: `aarch64-unknown-linux-android23` (device), `x86_64-unknown-linux-android23` (emulator).
- Build: `swift build --swift-sdk swift-6.4.4-RELEASE_android --triple aarch64-unknown-linux-android23 --static-swift-stdlib`
- A hello-world package builds to an AArch64 Android ELF with this setup.

## Probe results (first Perry build)
`swift build --product perry` for Android fails during package resolution, before any compile:
`product 'CoreMIDI' required by target 'PerryCoreMIDI' not found in package 'Media'`.
SwiftPM validates every target in the manifest, so the Linux-only providers (Media's CoreMIDI, DBus, libGL, WPE, GStreamer) block the build even though the loader does not need them.

## Next
1. Add an Android mode to `Package.swift` (like the existing `PERRY_*` switches) that keeps only the loader targets: PerryLoaderCore, PerryLoader, PerrySystem, PerryObjC, PerryDispatch and their dependencies.
2. Build again and list the Glibc-only compile errors (`stat`, `dirent`, `errno`, `pthread`, `dlopen("libpthread.so.0")`).
3. Add `#if os(Android)` branches next to the `os(Linux)` ones (27 files use `os(Linux)` or `canImport(Glibc)`).
4. Check `mmap` with `PROT_EXEC`, address placement and 16 KB page alignment against Android's SELinux policy.

## Host services
D-Bus is used by the desktop integration targets (PerryDesktop*, PerryIOBluetooth, PerryCoreLocation, PerryCoreWLAN, status bar, menus, dock), not by the loader. Replacing it with Android system services via AndroidKit and swift-java comes after the loader builds.

## Bionic differences that matter
- No `libpthread.so.0`, `librt.so.1` or `.so.6` sonames; use `libc.so`.
- No symbol versioning, so no `dlvsym`.
- `FILE*` is opaque; `stat`, `dirent` and `errno` differ and need layout asserts.
- Strict linker namespaces: bundle `libxml2`, `zlib` and `sqlite` in `jniLibs/<abi>/`.
- No SysV IPC, `nsswitch` or `backtrace`; locale and iconv are minimal.
- 16 KB page alignment.
