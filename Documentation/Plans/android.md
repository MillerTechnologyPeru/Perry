# Perry on Android

Perry's loader maps unencrypted arm64 Mach-O binaries into the host process. This plan covers running it inside an Android app process (Bionic libc) built with the official Swift SDK for Android.

## Toolchain
- Swift 6.4.4, open-source toolchain (not Xcode's). The Android SDK version must match the host toolchain exactly.
- SDK: `swift sdk install https://download.swift.org/swift-6.4.4-release/android-sdk/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE_android.artifactbundle.tar.gz --checksum 02cbb6152920de71709c135d21e4b6797ee136825f834ed68396246f4a20f770`
- Android NDK r30 LTS; `ANDROID_NDK_HOME` points at it.
- Triples: `aarch64-unknown-linux-android23` (device), `x86_64-unknown-linux-android23` (emulator).
- Build: `swift build --swift-sdk swift-6.4.4-RELEASE_android --triple aarch64-unknown-linux-android23 --static-swift-stdlib`
- A hello-world package builds to an AArch64 Android ELF with this setup.

## Probe results
`PERRY_ANDROID=1` trims `Package.swift` to the loader targets (PerryLoader, PerrySystem, PerryObjC, PerryDispatch and what they depend on), so resolution succeeds. The `perry` loader now builds and links for Android:

```
PERRY_ANDROID=1 swift build --swift-sdk swift-6.4.4-RELEASE_android \
  --triple aarch64-unknown-linux-android28 --product perry
```

The target is API 28, not 23: Bionic declares `posix_spawn`, which the loader uses, from API 28.

Bionic differences fixed so far:
- `dlinfo(RTLD_DI_LINKMAP)` is missing; the provider's base address comes from `dladdr` on its hook symbol (`symbols.c`).
- `sigabbrev_np` is glibc-only; Android reads `sys_signame` (`gdb_mi.c`).

Libraries:
- `Perryobjc` and `Perrydispatch` build for Android.
- `PerrySystem` (about 23,000 lines of C over glibc) does not yet. It needs Bionic replacements for `statx`, `renameat2`, `shm_open`, `getloadavg`, pthread cancellation (`pthread_setcancelstate`, `pthread_setcanceltype`, `pthread_testcancel`) and more.

Android build notes:
- Set `ANDROID_NDK_ROOT` as well as `ANDROID_NDK_HOME`; building a Swift module needs it.
- The Swift sources `import Glibc`. `Sources/AndroidGlibc` is a module named `Glibc` that re-exports `Android`, added to the Swift targets in Android mode only.
- Bionic's `mmap` returns a non-optional pointer, so call sites that check for nil assign it to an optional first.

## Next
1. Finish `PerrySystem`: replace or stub the Bionic gaps above, one file per commit.
2. Add `#if os(Android)` branches next to the `os(Linux)` ones where the shim is not enough.
3. Check `mmap` with `PROT_EXEC`, address placement and 16 KB page alignment against Android's SELinux policy.

## Host services
D-Bus is used by the desktop integration targets (PerryDesktop*, PerryIOBluetooth, PerryCoreLocation, PerryCoreWLAN, status bar, menus, dock), not by the loader. Replacing it with Android system services via AndroidKit and swift-java comes after the loader builds.

## Bionic differences that matter
- No `libpthread.so.0`, `librt.so.1` or `.so.6` sonames; use `libc.so`.
- No symbol versioning, so no `dlvsym`.
- `FILE*` is opaque; `stat`, `dirent` and `errno` differ and need layout asserts.
- Strict linker namespaces: bundle `libxml2`, `zlib` and `sqlite` in `jniLibs/<abi>/`.
- No SysV IPC, `nsswitch` or `backtrace`; locale and iconv are minimal.
- 16 KB page alignment.
