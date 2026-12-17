#!/bin/zsh
# Builds an Android app, an APK, that runs a Mach-O app bundle with Perry in an
# SDL activity, and installs it. The bundle and the Darwin libc++.1.dylib go in
# the app's files directory (see Documentation/Plans/android.md).
#
#   PERRY_ANDROID_OUT       the build's products (libPerry*.so and perry), as Scripts/... builds them
#   PERRY_ANDROID_SYSROOT   the prefix with SDL3 and the graphics libraries built for Android
#   ANDROID_NDK_HOME        the NDK
#   ANDROID_SDK_ROOT        the Android SDK (build-tools, platforms), default ~/Library/Android/sdk
#   SDL_SOURCE              SDL3's source, for SDLActivity's Java
#   JAVA_HOME               a JDK (Android Studio's)
#   ANDROID_SERIAL          the device, when more than one is connected
set -eu
root=${0:A:h:h}
out=${PERRY_ANDROID_OUT:?}; sysroot=${PERRY_ANDROID_SYSROOT:?}; ndk=${ANDROID_NDK_HOME:?}; sdl=${SDL_SOURCE:?}
sdk=${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}
tools=$(print $sdk/build-tools/*(On[1]))
platform=$(print $sdk/platforms/android-*(On[1]))/android.jar
llvm=$ndk/toolchains/llvm/prebuilt/darwin-x86_64
swiftlibs=$(print $HOME/Library/org.swift.swiftpm/swift-sdks/swift-*_android.artifactbundle/swift-android/swift-resources/usr/lib/swift-aarch64/android(On[1]))
work=${PERRY_ANDROID_WORK:-$root/.build/android-app}
export PATH=$JAVA_HOME/bin:$PATH
rm -rf $work; mkdir -p $work/java/org/libsdl/app $work/java/dev/perry/app $work/classes $work/dex $work/lib/arm64-v8a

# Java: SDL's activity classes and Perry's.
cp $sdl/android-project/app/src/main/java/org/libsdl/app/*.java $work/java/org/libsdl/app/
cp $root/Android/App/PerryActivity.java $work/java/dev/perry/app/
javac -nowarn -source 8 -target 8 -bootclasspath $platform -d $work/classes $(find $work/java -name '*.java') 2>&1 | grep -v '^Note\|warning' || true
[ -f $work/classes/dev/perry/app/PerryActivity.class ] || { echo "javac made no PerryActivity"; exit 1; }
$tools/d8 --min-api 28 --lib $platform --output $work/dex $(find $work/classes -name '*.class')

# Native: the shim, Perry, the providers and what they use. Some libraries
# share a name with one of Android's own, which would be loaded in their
# place: a same-length name takes theirs, in the library and in what needs it.
$llvm/bin/aarch64-linux-android28-clang -shared -fPIC -O1 -o $work/lib/arm64-v8a/libmain.so $root/Android/App/main.c -llog -ldl
python3 -I - $sysroot $out $work/lib/arm64-v8a <<'PY'
import glob, os, sys
sysroot, out, dest = sys.argv[1:4]
rename = {b"libexpat.so": b"libpxpat.so", b"libjpeg.so": b"libpjpg.so", b"libheif.so": b"libhefx.so"}
def patch(source, target):
    data = open(source, "rb").read()
    for old, new in rename.items():
        assert len(old) == len(new)
        data = data.replace(old + b"\0", new + b"\0")
    open(target, "wb").write(data)
for source in glob.glob(out + "/libPerry*.so") + glob.glob(out + "/libperry*.so"):
    patch(source, os.path.join(dest, os.path.basename(source)))
for name in ["cairo", "de265", "fontconfig", "freetype", "gif", "harfbuzz", "pixman-1", "png16", "sharpyuv", "webp", "webpdemux", "webpmux", "SDL3"]:
    patch(f"{sysroot}/lib/lib{name}.so", f"{dest}/lib{name}.so")
for old, new in [("libexpat", "libpxpat"), ("libjpeg", "libpjpg"), ("libheif", "libhefx")]:
    patch(f"{sysroot}/lib/{old}.so", f"{dest}/{new}.so")
PY
cp $out/perry $work/lib/arm64-v8a/libperry.so
cp $swiftlibs/*.so $work/lib/arm64-v8a/
rm -f $work/lib/arm64-v8a/lib{Testing,XCTest,_TestingInterop}*.so
cp $llvm/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so $work/lib/arm64-v8a/
for library in $work/lib/arm64-v8a/*.so; do $llvm/bin/llvm-strip --strip-unneeded $library 2>/dev/null || true; done

# The package: aligned for 16 KB pages, signed with a debug key.
keystore=${PERRY_ANDROID_KEYSTORE:-$HOME/.android/perry-debug.jks}
mkdir -p ${keystore:h}
[ -f $keystore ] || keytool -genkeypair -keystore $keystore -storepass android -keypass android -alias debug -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Perry Debug" >/dev/null 2>&1
$tools/aapt2 link -o $work/base.apk -I $platform --manifest $root/Android/App/AndroidManifest.xml --min-sdk-version 28 --target-sdk-version 35
cp $work/dex/classes.dex $work/classes.dex
cp $work/base.apk $work/app.apk
(cd $work && zip -q -0 -r app.apk lib classes.dex)
$tools/zipalign -f -P 16 4 $work/app.apk $work/aligned.apk
$tools/apksigner sign --ks $keystore --ks-pass pass:android --key-pass pass:android --out $work/Perry.apk $work/aligned.apk 2>&1 | grep -v WARNING || true
echo "built $work/Perry.apk"
${ADB:-adb} install -r -t $work/Perry.apk
