#!/bin/zsh
# Builds Perry's MusicKit for Android: libPerryMusicKit.so, over Apple's MusicKit for Android SDK, which
# Perry does not carry (it is downloaded, behind an Apple ID, from https://developer.apple.com/musickit/):
# the Swift bindings of the SDK's Java classes are made here, from its jars, with swift-java's wrap-java,
# and are not kept. Without the SDK there is no MusicKit on Android: the framework answers as it does on
# Linux, with no Apple Music.
#
# Usage: Scripts/build-android-musickit.sh <the SDK's folder or .zip> [work directory]
#
#   SWIFT_JAVA          a checkout of swift-java (https://github.com/swiftlang/swift-java), else one is cloned
#   PERRY_ANDROID_KIT   a checkout of PureSwift/Android, else its package is fetched
#   ANDROID_NDK_HOME    the NDK
#   JAVA_HOME           a JDK (Android Studio's)
#   ANDROID_SDK_ROOT    the Android SDK, for android.jar (default ~/Library/Android/sdk)
#   PERRY_ANDROID_SWIFT_SDK  the Swift SDK for Android (default swift-6.4.4-RELEASE_android)
#
# Makes, in <work directory>/out (default .build/android-musickit/out): libPerryMusicKit.so, the SDK's
# jars (classes-*.jar), its native libraries (lib/arm64-v8a), its manifest additions (manifest.xml)
# and resources (res-*), which Scripts/build-android-app.sh puts in the app.
set -eu
root=${0:A:h:h}
source_sdk=${1:?usage: $0 <the MusicKit for Android SDK, a folder or .zip> [work directory]}
work=${2:-$root/.build/android-musickit}
sdkroot=${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}
android_jar=$(print $sdkroot/platforms/android-*/android.jar(On[1]))
swift_sdk=${PERRY_ANDROID_SWIFT_SDK:-swift-6.4.4-RELEASE_android}
export PATH=${JAVA_HOME:?}/bin:$PATH

# The SDK: its two .aar files, taken apart.
mkdir -p $work/sdk
if [ -d $source_sdk ]; then cp -R ${source_sdk:A}/. $work/sdk/; else unzip -q -o $source_sdk -d $work/sdk; fi
playback=$(print $work/sdk/**/MediaPlayback-*.aar(N[1])); auth=$(print $work/sdk/**/MusicKitAuth-*.aar(N[1]))
[ -f "$playback" ] && [ -f "$auth" ] || { echo "no MediaPlayback and MusicKitAuth .aar files in $source_sdk"; exit 1; }
rm -rf $work/aar $work/out; mkdir -p $work/aar/playback $work/aar/auth $work/out
unzip -q -o $playback -d $work/aar/playback; unzip -q -o $auth -d $work/aar/auth
cp $work/aar/playback/classes.jar $work/out/classes-playback.jar; cp $work/aar/auth/classes.jar $work/out/classes-auth.jar
mkdir -p $work/out/lib; cp -R $work/aar/playback/jni/arm64-v8a $work/out/lib/
cp $work/aar/playback/AndroidManifest.xml $work/out/manifest-playback.xml; cp $work/aar/auth/AndroidManifest.xml $work/out/manifest-auth.xml
cp -R $work/aar/auth/res $work/out/res-auth; [ -d $work/aar/playback/res ] && cp -R $work/aar/playback/res $work/out/res-playback
echo "MusicKit for Android: ${playback:t}, ${auth:t}"

# What the SDK's classes use and its .aar files do not declare (Gradle would fetch these): Kotlin's standard
# library and coroutines, Gson, and the AndroidX libraries of its player. Each is checked against the
# repository's own checksum. (The sign-in's screens need more of AndroidX, AppCompat's, which is not here.)
fetch() {   # <url>: the file in $work/deps, checked
    local file=$work/deps/${1:t}
    mkdir -p $work/deps
    if [ ! -f $file ]; then
        curl -sfL -o $file $1 && [ "$(shasum -a 1 < $file | cut -d' ' -f1)" = "$(curl -sfL $1.sha1)" ] || { rm -f $file; echo "could not fetch $1"; exit 1; }
    fi
    print -r -- $file
}
central=https://repo1.maven.org/maven2; google=https://maven.google.com
n=0
for url in $central/org/jetbrains/kotlin/kotlin-stdlib/1.9.23/kotlin-stdlib-1.9.23.jar \
           $central/org/jetbrains/kotlinx/kotlinx-coroutines-core-jvm/1.7.3/kotlinx-coroutines-core-jvm-1.7.3.jar \
           $central/org/jetbrains/kotlinx/kotlinx-coroutines-android/1.7.3/kotlinx-coroutines-android-1.7.3.jar \
           $central/com/google/code/gson/gson/2.10.1/gson-2.10.1.jar \
           $google/androidx/collection/collection/1.1.0/collection-1.1.0.jar \
           $google/androidx/core/core/1.12.0/core-1.12.0.aar; do
    file=$(fetch $url); n=$((n + 1))
    if [ ${file:e} = aar ]; then unzip -q -p $file classes.jar > $work/out/classes-dep$n.jar; else cp $file $work/out/classes-dep$n.jar; fi
done

# swift-java, for wrap-java.
swiftjava=${SWIFT_JAVA:-$work/swift-java}
[ -d $swiftjava ] || git clone --depth 1 https://github.com/swiftlang/swift-java $swiftjava
tool=$work/swift-java-build/release/swift-java
[ -x $tool ] || (cd $swiftjava && swift build -c release --product swift-java --scratch-path $work/swift-java-build)

# The package: Perry's sources, and the Swift for the SDK's classes.
package=$work/package
rm -rf $package; mkdir -p $package/Sources/AppleMusicSDK $package/Java
cp $root/Android/MusicKit/Package.swift $package/; cp -R $root/Android/MusicKit/Sources/PerryMusicKit $package/Sources/
cp -R $root/Android/MusicKit/Java/. $package/Java/; cp $root/Android/MusicKit/swift-java.config $package/Sources/AppleMusicSDK/
kit=${PERRY_ANDROID_KIT:-}
depends=()
if [ -n "$kit" ]; then for module in AndroidContent AndroidOS AndroidApp; do depends+=(--depends-on $module=$kit/Sources/$module/swift-java.config); done; fi
# Perry's Java for it, against the SDK's jars.
mkdir -p $work/java-classes
javac -nowarn -source 8 -target 8 -bootclasspath $android_jar -cp $work/out/classes-playback.jar:$work/out/classes-auth.jar \
    -d $work/java-classes $(find $package/Java -name '*.java') 2>&1 | grep -v '^Note\|warning' || true
(cd $work/java-classes && jar cf $work/out/classes-perry.jar .)

(cd $package/Sources/AppleMusicSDK && $tool wrap-java --swift-module AppleMusicSDK --config swift-java.config \
    --cp $work/out/classes-playback.jar --cp $work/out/classes-auth.jar --cp $work/out/classes-perry.jar --cp $android_jar $depends \
    --filter-exclude com.apple.android.music.playback.queue.CatalogPlaybackQueueItemProvider#i \
    --filter-exclude com.apple.android.music.playback.queue.CatalogPlaybackQueueItemProvider#s \
    --filter-exclude com.apple.android.music.playback.queue.CatalogPlaybackQueueItemProvider#a \
    --filter-exclude com.apple.android.music.playback.queue.CatalogPlaybackQueueItemProvider#z -o . >$work/wrap-java.log 2>&1) \
    || { tail -20 $work/wrap-java.log; exit 1; }
echo "wrapped $(ls $package/Sources/AppleMusicSDK/*.swift | wc -l | tr -d ' ') classes"

# libPerryMusicKit.so
(cd $package && PERRY_ANDROID_KIT=$kit swift build -c release --swift-sdk $swift_sdk --triple aarch64-unknown-linux-android28 \
    --product PerryMusicKit --scratch-path $work/swift-build)
products=$(print $work/swift-build/out/Products/Release-android-aarch64)
[ -d $products ] || products=$work/swift-build/aarch64-unknown-linux-android28/release
# SwiftPM builds the objects (a library of no explicit type is a static one, as swift-java's dynamic product is
# not for a library that others of its packages link statically); linking them as one library, with the
# runtime the app carries, is done here.
llvm=${ANDROID_NDK_HOME:?}/toolchains/llvm/prebuilt/darwin-x86_64
swiftlibs=$(print $HOME/Library/org.swift.swiftpm/swift-sdks/swift-*_android.artifactbundle/swift-android/swift-resources/usr/lib/swift-aarch64/android(On[1]))
flags=($(cat $products/*.autolink | sort -u))
$llvm/bin/aarch64-linux-android28-clang++ -shared -o $work/out/libPerryMusicKit.so $products/*.o $swiftlibs/aarch64/swiftrt.o -L$swiftlibs $flags \
    -Wl,-z,max-page-size=16384 -Wl,-soname,libPerryMusicKit.so -llog -ldl -landroid
echo "built $work/out/libPerryMusicKit.so"
