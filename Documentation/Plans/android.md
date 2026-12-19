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

## AppKit, CoreGraphics and a window
`PERRY_ANDROID_PROVIDERS=PerryFoundation,PerryQuartzCore,PerryCoreGraphics,PerryAppKit` builds the graphics providers. They need more than the Swift SDK has, all built with the NDK (CMake with its Android toolchain file, or Meson with a cross file for `aarch64-linux-android28-clang`; API level 28) into the same prefix: Cairo 1.18, pixman (`-Da64-neon=enabled`), FreeType, HarfBuzz, FontConfig (expat for XML), expat, libpng, libjpeg-turbo, giflib (compiled directly, it has no build files for this), libwebp, libheif with libde265. `PKG_CONFIG_PATH` points at `<prefix>/lib/pkgconfig`.

Three dependencies are copies, named by environment variables, because their manifests leave Android out:

- `PERRY_ANDROID_SILICA`: Silica with `.android` added to the platform conditions of its Cairo renderer.
- `PERRY_ANDROID_SOCKET`: Socket with `UnixSocketAddress` on Android, which D-Bus uses.
- `PERRY_ANDROID_CACAO`: Cacao with `CacaoWayland` replaced by a file that offers no protocol, as a compositor without them does. Android has no Wayland.

The desktop integration targets (menus, status items, appearance, dock) then build as they are, since D-Bus builds and finds no bus.

Android's own libraries share three names with these: `libexpat.so`, `libjpeg.so` and `libheif.so`. A process that loaded ours first broke the system's `libhwui`. The app build gives ours same-length names (`libpxpat.so`, `libpjpg.so`, `libhefx.so`) in the libraries and in what needs them.

A window needs an activity, so the app is SDL's: `Scripts/build-android-app.sh` builds `Android/App`, a `PerryActivity` that extends SDL3's `SDLActivity`, and `libmain.so`, whose `SDL_main` sets up the environment and calls `main` of `libperry.so`, loaded with `dlopen` (an executable can be). The bundle (`TextMate.app`) and `darwin/libc++.1.dylib` go in the app's private files directory, copied with `run-as` (the app cannot read files `adb shell` puts in external storage). Output goes to logcat under the tag `Perry`.

What an app's process needed to run TextMate 2 (the arm64 slice of `/Applications/TextMate.app`):

- `getpwuid(getuid())` gives an app's user no home directory and some users no entry: the entry is made, with `HOME` as its home.
- `/tmp` does not exist: a Unix socket under `/tmp` is made under `TMPDIR`, as is the Mach service registry. A socket file the program could not unlink there is removed when nothing listens on it.
- AppKit starts SDL video without `DISPLAY`; an app always has one.
- `PERRY_UNIMPLEMENTED=continue`, since libcurl, FSEvents and the other missing providers are not needed to show a window.

On the Titan 2 (Android 15, `untrusted_app`), TextMate's window shows: the title bar «untitled», the gutter, the text view and the status bar, drawn by CoreGraphics through Cairo and presented by SDL's OpenGL ES renderer. Input, the keyboard, windows that are not full screen and the remaining providers are not done.

## Next
1. A window that follows the activity through rotation, resize and pause. Touch, typed text and the screen's density (SDL's pixels over its content scale, as points) work in TextMate on a device.
2. Build the libz, libsqlite3, libiconv and libcurl providers (`CPerryWrapped` needs the same `dl_iterate_phdr` change that the loader has), then CFNetwork, Security, SystemConfiguration and CoreServices (FSEvents).
3. A size that fits: the APK is 160 MB with the Swift runtime and Foundation's ICU data.
4. Test on a device with 16 KB pages.

## Native views (the view host)
Perry's AppKit draws a window into SDL's surface. An `android.view.View` (a `WebView`, an `EditText`, a map, a Darwin app's custom view that stands for a platform widget) can be shown in that window at an NSView's frame with `AndroidViewHost` (`Sources/PerryAppKit/AndroidViewHost.swift`, `#if os(Android)`) and its Java half, `Android/App/PerryViewHost.java`. `Scripts/build-android-app.sh` compiles every `Android/App/*.java`.

```swift
// In a provider, an NSView subclass or any code that has an NSView in a window:
let host = AndroidViewHost(view: nsView) { activity in   // runs on the UI thread
    EditText(activity)                                    // nil: no view yet
}                                                         // the host is nil when there is no activity
host?.run { activity, view in                             // UI thread, with the view
    view?.as(EditText.self)?.setHint("Name".javaCharSequence)
}
host?.onFocusChange = { focused in … }                    // main thread
host?.remove()                                            // when the NSView goes away
```


What the host does:
- **Threads.** Perry's code runs on SDL's thread; View calls need the UI thread. Every closure given to `AndroidViewHost` (`create`, `run`) is posted to the UI thread and never waited for (pausing the activity makes the UI thread wait for SDL's, so waiting the other way round could deadlock).
- **swift-java.** Views are swift-java wrappers (`@JavaClass` / `@JavaMethod`, from swiftlang/swift-java's `SwiftJava`). `Sources/PerryAppKit/AndroidViewKit.swift` declares the classes the host and its probe use (`Context`, `Activity`, `View`, `ViewGroup`, `LinearLayout`, `TextView`, `EditText`, `Button`, `CompoundButton`, `CheckBox`): a subset of AndroidKit's (PureSwift/Android, MIT), copied with the methods Perry calls. A provider adds the classes and methods it needs the same way (copy the declaration from AndroidKit's `Sources/AndroidView`, `AndroidWidget` and so on), in its own file; the Java signature comes from the Swift types, and `String.javaCharSequence` makes a `CharSequence`. A wrapper calls through the JNIEnv of the thread that made it, so make and use wrappers inside one closure and do not keep them. The JNI the host itself needs (the Java class, its native methods) is `AndroidBridge` in `AndroidViewHost.swift`. `Package.swift` adds swift-java (`SwiftJavaStatic`) to PerryAppKit on Android; `PERRY_ANDROID_SWIFTJAVA` is a copy of it that accepts swift-syntax 603 and 604, as for AndroidKit. A provider with Java of its own adds the file to `Android/App/` and calls it through its own `@JavaClass`.
- **Placement.** Each frame Perry draws, `Windows.drawIfNeeded` calls `AndroidViewHosts.syncAll()`: the NSView's bounds in the window's coordinates, flipped to the top left, times SDL's coordinate scale (the screen's density), and its `visibleRect()` the same way, are sent to `PerryViewHost.update` when they changed, which Java applies in one batch on the UI thread. Resize, rotation, the soft keyboard's padding (`PerryActivity` pads the layout, SDL's surface shrinks, Perry's window and the NSView follow, and the host places the view again), scrolling and moving the NSView all go through that.
- **Clipping and touches.** The view is in a frame (a `FrameLayout`) that is the size of the part of the NSView that shows, in the activity layout above SDL's surface. The frame clips the view, so a scroll view's clip view clips it too; a touch inside the frame goes to the native view, anywhere else to SDL's surface below it, and so to Perry. A view that the NSView's window, an ancestor or the NSView hides, or that has no area, or whose window is not the front one (or is miniaturized), is `GONE`; `alphaValue` is applied.
- **Keyboard.** A native view (or a view in it) that gets focus tells `onFocusChange(true)`; Perry's own text input waits (`NSWindow.updateTextInput` does nothing) so SDL's does not take the keyboard from it. A click Perry gets (one the native view did not take) clears the native focus and gives it back to SDL's surface, and text input restarts. SDL's own text input takes the focus back from a native field when it starts, so the host takes it back for the field and asks for the keyboard again.
- **Lifecycle.** `onResumedChange` follows the activity's pause and resume. When the activity is destroyed its views are dropped; if it is made again in the process (it is not, with the manifest's `configChanges`), `create` runs again and `onRecreate` hears. When the process is recreated Perry starts again and so do the hosts.
- **Limits.** The native view is always above everything Perry draws: a Perry menu, popover or sheet over it is hidden by it. There is one activity and one surface, so only the front window's hosts show. A view's drawing is not in Perry's snapshots.

Tested on the Fire tablet (ATSPWI) in landscape and portrait: the probe's widgets show at the NSView's frame in both orientations and follow rotation; a tap on the CheckBox toggles it; a tap on the EditText takes the keyboard from TextMate, the keyboard shows and typing goes to the EditText; the probe moves above the soft keyboard as the window shrinks. Not tested: the scroll clip mode (`=scroll`), several hosts at once, a WebView, pausing and resuming the activity with a host shown, a second device. Native views cannot be given click callbacks from Swift without Java (an `OnClickListener` is an interface): a provider that needs one adds a Java class.

The probe: with `PERRY_ANDROID_VIEW_PROBE=1` in the app's `environment` file (KEY=VALUE lines in its files directory), the front window gets an NSView in its bottom right corner with a native `LinearLayout`, an `EditText`, a `CheckBox` and a `Button` made through swift-java (`Sources/PerryAppKit/AndroidViewProbe.swift`). `=scroll` clips it to half its height, as a scroll view's clip would.

## Host services
D-Bus is used by the desktop integration targets (PerryDesktop*, PerryIOBluetooth, PerryCoreLocation, PerryCoreWLAN, status bar, menus, dock), not by the loader. Replacing it with Android system services via AndroidKit and swift-java comes after the loader builds.

## MusicKit
MusicKit on Android is Apple's [MusicKit for Android](https://developer.apple.com/musickit/) SDK, which Perry does not carry: it is downloaded with an Apple ID, and the developer gives its folder (or .zip) to the build, `PERRY_ANDROID_MUSICKIT=<path> Scripts/build-android-app.sh`. Without it the app has no MusicKit, as on Linux: `MusicAuthorization` answers denied.

With it, `Scripts/build-android-musickit.sh` unpacks the SDK's two .aar files, makes Swift bindings of their Java classes with swift-java's `wrap-java` (from the jars; the bindings are not kept, the SDK is Apple's), builds `libPerryMusicKit.so` and fetches the libraries the SDK uses and does not declare (Kotlin's standard library and coroutines, Gson, and AndroidX with AppCompat and its resources, for the sign-in's screens), as their Maven POMs list them (`Scripts/resolve-android-dependencies.py`), each checked against the repository's checksum. `libPerryMusicKit.so` is a package of its own (`Android/MusicKit`), not a target of Perry's: swift-java's swift-syntax is not Cacao's. It is the provider of `MusicKit.framework`: C functions named as a provider's (`_perry_musickit_*`) that `Darwin/MusicKit` reaches by symbol, over `PerryMusicKit.java` (the tokens, the sign-in, the activity) and the SDK's `MediaPlayerController` through the bindings.

Done and run on a device (Android 16, from a Mach-O app): the provider loads, the Java VM and activity reach it, authorization and subscription answer from the tokens, and the SDK's player is made, loads its native library and prepares an album (it reaches the audio focus request; it stays stopped with made-up tokens).
- The developer token (a JWT signed with a MusicKit key) is `PERRY_MUSICKIT_DEVELOPER_TOKEN` or `files/musickit-developer-token`. The user's Music User Token is `PERRY_MUSICKIT_USER_TOKEN` or `files/musickit-user-token` (the SDK's "already-obtained MUT"), with `PERRY_MUSICKIT_STOREFRONT` or `files/musickit-storefront`.
- The SDK's own sign-in: `MusicAuthorization.request()` starts its `StartAuthenticationActivity` (AppCompat, merged into the app with its resources, assets and manifest entries) and the result comes back through `PerryActivity.onActivityResult`. On a device with Apple Music installed the activity starts and stays up without a crash; its screen was black in a screenshot, and signing in, and the result, were not run.
- `Darwin/MusicKit` has `ApplicationMusicPlayer` (`shared`, `queue`, `play`, `pause`, `stop`, skip, `state`, `playbackTime`) over the provider's player functions, with `Album`, `Playlist` and `Station` as containers by `MusicItemID`: the SDK plays a container by its id, so one is played at a time. It builds; no Swift app has run it on a device.
- Not run: playback with real tokens (none to hand). The catalog (Apple Music API requests: searching, fetching items and their tracks) and the current entry's metadata are not in the Swift API; the provider has `_perry_musickit_current_item` for the latter.

## Bionic differences that matter
- No `libpthread.so.0`, `librt.so.1` or `.so.6` sonames; use `libc.so`.
- No symbol versioning, so no `dlvsym`.
- `FILE*` is opaque; `stat`, `dirent` and `errno` differ and need layout asserts.
- Strict linker namespaces: bundle `libxml2`, `zlib` and `sqlite` in `jniLibs/<abi>/`.
- No SysV IPC, `nsswitch` or `backtrace`; locale and iconv are minimal.
- 16 KB page alignment.
