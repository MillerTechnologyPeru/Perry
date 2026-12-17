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

Libraries: `perry`, `Perryobjc`, `Perrydispatch` and `PerrySystem` all build and link for Android (AArch64, API 28). None has been run on a device or emulator yet.

Bionic gaps in `PerrySystem`, handled under `__ANDROID__`: `statx` and `renameat2` as raw system calls, `shm_open` and `shm_unlink` (Android has no POSIX shared memory, so they fail with `ENOSYS`), `getloadavg` from `/proc/loadavg`, thread cancellation (state is kept, nothing is cancelled), `fopencookie` replaced by Bionic's `funopen`, `qsort_r`, `confstr`, `gethostid`, `exp10`, `valloc`, and glibc's printf `%p` handler. `libgcc_s` is linked on Linux only.

Android build notes:
- Set `ANDROID_NDK_ROOT` as well as `ANDROID_NDK_HOME`; building a Swift module needs it.
- The Swift sources `import Glibc`. `Sources/AndroidGlibc` is a module named `Glibc` that re-exports `Android`, added to the Swift targets in Android mode only.
- Bionic's `mmap` returns a non-optional pointer, so call sites that check for nil assign it to an optional first.

## On a device
Tested on a Unihertz Titan 2 (Android 15, API 35, arm64, 4 KB pages, SELinux enforcing), run from `adb shell` in the `shell` domain. An iOS arm64 Mach-O that calls `malloc`, `strcpy` and `printf` loads, binds all its imports against `libPerrySystem.so` and runs:

```
adb shell 'cd /data/local/tmp/perry && LD_LIBRARY_PATH=. ./perry hello_ios'
hello from a Mach-O on Android (argc=1, pointer 0xb400007b4f24ac90)
```

What goes on the device, in one directory: `perry`, `libPerrySystem.so`, `libPerrydispatch.so`, `libPerryobjc.so`, and from the Swift SDK's `swift-resources/usr/lib/swift-aarch64/android`: `libswiftCore.so`, `libswiftAndroid.so`, `libswiftDispatch.so`, `libswiftSynchronization.so`, `libswift_Concurrency.so`, `libswiftSwiftOnoneSupport.so`, `libswift_Builtin_float.so`, `libswift_StringProcessing.so`, `libswift_RegexParser.so`, `libswift_math.so`, `libswift_Volatile.so`, `libdispatch.so`, `libBlocksRuntime.so`, plus `libc++_shared.so` from the NDK.

What SELinux allows in the `shell` domain, measured with a small test program:

| Operation | Result |
|---|---|
| anonymous RW, then `mprotect` to RX | allowed |
| anonymous `mmap` RWX | allowed |
| private file mapping, never written, then RX | allowed |
| private file mapping written to (fixups), then RX (`execmod`) | denied |
| `memfd` RW view and a separate RX view | allowed |

The loader writes fixups into `__TEXT` before it is made executable, so on Android it copies executable segments into anonymous memory instead of mapping them from the file. Data segments are still mapped from the file.

## In an app
The same Mach-O runs from an installed APK (`untrusted_app` domain, `targetSdkVersion` 35, `minSdkVersion` 28), and the table above is the same there. The APK has no Java: a `NativeActivity` whose library spawns `perry` and sends its output to logcat.

- Everything goes in `lib/arm64-v8a/` with `android:extractNativeLibs="true"`: `perry` as `libperry.so` (an executable in the app's native library directory is allowed to run), the Perry libraries and the Swift runtime libraries under their own names, and the Mach-O as `libhello_ios.so`.
- The launcher runs `<native library directory>/libperry.so <Mach-O>` with `LD_LIBRARY_PATH` and `PERRY_LIBRARY_PATH` set to that directory and `PERRY_CONTAINER` set to the app's data directory.
- The APK is built with `aapt2`, `zipalign -P 16` and `apksigner`, using the JDK bundled with Android Studio. No Gradle.

## Foundation and TextMate
`PERRY_ANDROID_PROVIDERS=PerryFoundation` adds the Foundation and CoreFoundation provider to the Android build (more targets can be listed, comma separated). It needs three things the Swift SDK does not give:

- libxml2's headers (the SDK has only `libxml2.a`), and SDL3 for the targets above Foundation. Both are built or unpacked into a prefix, `AndroidTools/sysroot-extra`: libxml2 2.11.5's headers with `xmlversion.h` generated from `xmlversion.h.in`, and SDL3 3.4.22 built with the NDK's CMake toolchain (`-DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-28`, installed into the prefix). The build passes `-Xcc -I<prefix>/include -Xlinker -L<prefix>/lib`.
- swift-cmark as a package, in place of the system library the Linux image has. Android mode adds it and `PerryFoundation/Markdown.swift` imports its own modules there.
- A stub of `PerryDesktopNotifications` with no D-Bus (`Sources/AndroidStubs`), and `Sources/AndroidCompat/perry_android.h`, forced into every C target's files, for `statx`, `renameat2` and `valloc`.

On the device add all the Swift SDK's runtime libraries (`libFoundation`, `libFoundationEssentials`, `libFoundationInternationalization`, `lib_FoundationICU`, `libswiftObservation` and the rest), and for C++ programs the Darwin `libc++.1.dylib` that `Scripts/build-libcxx.sh` builds, in a directory named by `PERRY_LIBRARY_PATH`. It is a Mach-O that Perry loads, so it needs no Android port. The app's `HOME` must be writable (the container is made under it): `HOME=/data/local/tmp/perry/home`.

TextMate 2 (arm64 slice of `/Applications/TextMate.app`, pushed to the device), run as above on the Titan 2: it loads, its Objective-C `+load` methods and C++ static initializers run, and `main` runs up to `NSApplicationMain`, which is unimplemented because there is no AppKit provider yet; the process then exits with status 0. Frameworks still missing: AppKit, AddressBook, ApplicationServices, AudioToolbox, Carbon, Quartz, Security, SystemConfiguration, WebKit, CFNetwork, CoreGraphics, CoreServices, CoreText and QuartzCore, and the libraries libcurl, libiconv, libsqlite3 and libz.

## Next
1. Build CoreGraphics, CoreText and QuartzCore, then AppKit, for Android over SDL3 and Cairo, FreeType, HarfBuzz and FontConfig, which also need building for Android.
2. Build the libz, libsqlite3, libiconv and libcurl providers (`CPerryWrapped` needs the same `dl_iterate_phdr` change that the loader has).
3. Show a window in an `Activity`, and test from an APK as above.
4. Test on a device with 16 KB pages.

## Host services
D-Bus is used by the desktop integration targets (PerryDesktop*, PerryIOBluetooth, PerryCoreLocation, PerryCoreWLAN, status bar, menus, dock), not by the loader. Replacing it with Android system services via AndroidKit and swift-java comes after the loader builds.

## Bionic differences that matter
- No `libpthread.so.0`, `librt.so.1` or `.so.6` sonames; use `libc.so`.
- No symbol versioning, so no `dlvsym`.
- `FILE*` is opaque; `stat`, `dirent` and `errno` differ and need layout asserts.
- Strict linker namespaces: bundle `libxml2`, `zlib` and `sqlite` in `jniLibs/<abi>/`.
- No SysV IPC, `nsswitch` or `backtrace`; locale and iconv are minimal.
- 16 KB page alignment.
