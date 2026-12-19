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
#   PERRY_ANDROID_BUNDLE    the .app to build the app for, and to copy into it once installed: the app's
#                           id is the bundle's, then ".perry." and its platform (macos or ios), as in
#                           com.macromates.TextMate.perry.macos. Without one it is dev.perry.app.
#   PERRY_ANDROID_DARWIN    a folder of Darwin libraries (libc++.1.dylib) to copy in beside the bundle
#   PERRY_ANDROID_JARS      where Jetpack's JavaScript engine (androidx.javascriptengine, which JavaScriptCore runs on) and
#                           its libraries are kept once downloaded, default .build/android-jars
#   PERRY_ANDROID_LIBRARY   a folder to merge into the app's Library once installed, for what the app keeps there
#                           and the bundle lacks: TextMate's themes are in "Application Support/TextMate/Managed/
#                           Bundles/Themes.tmbundle", without which its editor stays white in dark mode.
#   PERRY_ANDROID_MUSICKIT  Apple's MusicKit for Android SDK (the folder, or the .zip, downloaded from
#                           https://developer.apple.com/musickit/ with an Apple ID), for the app's MusicKit: it is
#                           built into the app (Scripts/build-android-musickit.sh). Without it the app has no
#                           MusicKit, as on Linux. The developer token, a JWT signed with a MusicKit key, is
#                           PERRY_MUSICKIT_DEVELOPER_TOKEN, or the first line of files/musickit-developer-token.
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
# The app's id and name, from the bundle's Info.plist.
package=dev.perry.app; label=Perry
if [ -n "${PERRY_ANDROID_BUNDLE:-}" ]; then
    bundle=${PERRY_ANDROID_BUNDLE:A}
    if [ -f $bundle/Contents/Info.plist ]; then plist=$bundle/Contents/Info.plist; family=macos
    elif [ -f $bundle/Info.plist ]; then plist=$bundle/Info.plist; family=ios
    else echo "no Info.plist in $bundle"; exit 1; fi
    bundle_id=$(plutil -extract CFBundleIdentifier raw -o - $plist)
    label=$(plutil -extract CFBundleDisplayName raw -o - $plist 2>/dev/null || plutil -extract CFBundleName raw -o - $plist 2>/dev/null || echo ${bundle:t:r})
    # Android's package segments are letters, digits and underscores, and start with a letter.
    package=$(python3 -c 'import re,sys; print(".".join(("x" + s if not re.match("[A-Za-z]", s) else s) for s in re.sub("[^A-Za-z0-9_.]", "_", sys.argv[1] + ".perry." + sys.argv[2]).split(".")))' $bundle_id $family)
fi
echo "app id $package"

# MusicKit, with Apple's SDK: its libraries, jars, manifest additions and resources.
musickit=
if [ -n "${PERRY_ANDROID_MUSICKIT:-}" ]; then
    musickit=${PERRY_ANDROID_MUSICKIT_WORK:-$root/.build/android-musickit}
    $root/Scripts/build-android-musickit.sh ${PERRY_ANDROID_MUSICKIT:A} $musickit
    musickit=$musickit/out
fi

# The launcher icon, from the bundle's: a macOS app's CFBundleIconFile (an .icns), or an iOS app's largest
# CFBundleIcons PNG, made into a PNG for each density. Without one the app has Android's own.
icon=
if [ -n "${PERRY_ANDROID_BUNDLE:-}" ]; then
    if [ $family = macos ]; then
        name=$(plutil -extract CFBundleIconFile raw -o - $plist 2>/dev/null || true)
        [ -n "$name" ] && icon=$bundle/Contents/Resources/${name%.icns}.icns
    else
        files=$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconFiles json -o - $plist 2>/dev/null | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)))' 2>/dev/null || true)
        best=0
        for name in ${=files}; do
            for candidate in $bundle/$name $bundle/$name.png $bundle/$name*.png(N); do
                [ -f $candidate ] || continue
                width=$(sips -g pixelWidth $candidate 2>/dev/null | awk '/pixelWidth/ {print $2}')
                [ "${width:-0}" -gt $best ] && { best=$width; icon=$candidate; }
            done
        done
    fi
    [ -f "$icon" ] || icon=
fi

rm -rf $work; mkdir -p $work/java/org/libsdl/app $work/java/dev/perry/app $work/classes $work/dex $work/lib/arm64-v8a

# Jetpack's JavaScript engine and what it needs, from Google's Maven repository and Maven Central: AARs give their classes.jar.
jars=${PERRY_ANDROID_JARS:-$root/.build/android-jars}
mkdir -p $jars
for artifact in https://dl.google.com/dl/android/maven2/androidx/javascriptengine/javascriptengine/1.1.1/javascriptengine-1.1.1.aar \
                https://dl.google.com/dl/android/maven2/androidx/core/core/1.1.0/core-1.1.0.aar \
                https://dl.google.com/dl/android/maven2/androidx/concurrent/concurrent-futures/1.0.0/concurrent-futures-1.0.0.jar \
                https://dl.google.com/dl/android/maven2/androidx/annotation/annotation-jvm/1.8.1/annotation-jvm-1.8.1.jar \
                https://repo1.maven.org/maven2/com/google/guava/guava/32.0.1-android/guava-32.0.1-android.jar \
                https://repo1.maven.org/maven2/com/google/guava/failureaccess/1.0.1/failureaccess-1.0.1.jar \
                https://repo1.maven.org/maven2/org/jspecify/jspecify/1.0.0/jspecify-1.0.0.jar; do
    file=$jars/${artifact:t}
    [ -f $file ] || curl -sfL -o $file $artifact || { echo "cannot download $artifact"; exit 1; }
    if [ ${file:e} = aar ] && [ ! -f ${file:r}.jar ]; then unzip -p $file classes.jar > ${file:r}.jar; fi
done
libraries=($jars/*.jar)

# Java: SDL's activity classes and Perry's.
cp $sdl/android-project/app/src/main/java/org/libsdl/app/*.java $work/java/org/libsdl/app/
cp $root/Android/App/*.java $work/java/dev/perry/app/
sdkjars=(); javacp=(-cp "${(j.:.)libraries}")
if [ -n "$musickit" ]; then
    sdkjars=($musickit/classes-playback.jar $musickit/classes-auth.jar $musickit/classes-perry.jar $musickit/deps/classes-*.jar)
    javacp=(-cp "${(j.:.)sdkjars[1,2]}:${(j.:.)libraries}")
fi
javac -nowarn -source 8 -target 8 -bootclasspath $platform $javacp -d $work/classes $(find $work/java -name '*.java') 2>&1 | grep -v '^Note\|warning' || true
[ -f $work/classes/dev/perry/app/PerryActivity.class ] || { echo "javac made no PerryActivity"; exit 1; }

# Native: the shim, Perry, the providers and what they use. Some libraries
# share a name with one of Android's own, which would be loaded in their
# place: a same-length name takes theirs, in the library and in what needs it.
$llvm/bin/aarch64-linux-android28-clang -shared -fPIC -O1 -o $work/lib/arm64-v8a/libmain.so $root/Android/App/main.c $root/Android/App/webview.c -llog -ldl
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
if [ -n "$musickit" ]; then cp $musickit/libPerryMusicKit.so $musickit/lib/arm64-v8a/*.so $work/lib/arm64-v8a/; fi
cp $swiftlibs/*.so $work/lib/arm64-v8a/
rm -f $work/lib/arm64-v8a/lib{Testing,XCTest,_TestingInterop}*.so
cp $llvm/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so $work/lib/arm64-v8a/
for library in $work/lib/arm64-v8a/*.so; do $llvm/bin/llvm-strip --strip-unneeded $library 2>/dev/null || true; done

# The package: aligned for 16 KB pages, signed with a debug key.
keystore=${PERRY_ANDROID_KEYSTORE:-$HOME/.android/perry-debug.jks}
mkdir -p ${keystore:h}
[ -f $keystore ] || keytool -genkeypair -keystore $keystore -storepass android -keypass android -alias debug -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Perry Debug" >/dev/null 2>&1
python3 -c 'import sys; print(open(sys.argv[1]).read().replace("@PACKAGE@", sys.argv[2]).replace("@LABEL@", sys.argv[3].replace("&", "&amp;").replace("<", "&lt;").replace("\"", "&quot;")).replace("@ICON@", "android:icon=\"@mipmap/ic_launcher\"" if sys.argv[4] else ""), end="")' $root/Android/App/AndroidManifest.xml $package $label "$icon" > $work/AndroidManifest.xml
resources=(); linkflags=()
if [ -n "$musickit" ]; then
    # The SDK's manifest additions and resources, with its dependencies', which get this app's ids: their classes
    # read them through R classes made here, as Gradle makes them, not the ones the jars hold.
    python3 -I - $work/AndroidManifest.xml $package $musickit <<'PY2'
import re, sys
path, package, kit = sys.argv[1:4]
def read(name): return open(f"{kit}/manifest-{name}.xml").read()
playback, auth = read("playback"), read("auth")
top = "".join(re.findall(r"<uses-permission[^>]*/>", playback)) + "<queries><package android:name=\"com.apple.android.music\"/></queries>"
app = "".join(re.search(r"<application[^>]*>(.*)</application>", text, re.S).group(1) for text in (playback, auth))
app = app.replace("${applicationId}", package)
manifest = open(path).read()
manifest = manifest.replace("<application", top + "<application", 1).replace("</application>", app + "</application>")
open(path, "w").write(manifest)
PY2
    packages=(com.apple.android.sdk.authentication com.apple.android.music.playback $(python3 -I -c 'import json,sys; print(" ".join(e["package"] for e in json.load(open(sys.argv[1] + "/deps/index.json")) if e.get("package")))' $musickit))
    for dir in $musickit/res-auth $musickit/res-playback $musickit/deps/res-*(N); do
        [ -d $dir ] || continue
        $tools/aapt2 compile --dir $dir -o $work/res-musickit-${dir:t}.zip && resources+=($work/res-musickit-${dir:t}.zip)
    done
    linkflags=(--java $work/gen --extra-packages ${(j.:.)packages} --auto-add-overlay -A $musickit/assets)
    mkdir -p $work/gen
fi
if [ -n "$icon" ]; then
    echo "icon ${icon#$bundle/}"
    sips -s format png $icon --out $work/icon.png >/dev/null
    for density in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
        mkdir -p $work/res/mipmap-${density%:*}
        sips -z ${density#*:} ${density#*:} $work/icon.png --out $work/res/mipmap-${density%:*}/ic_launcher.png >/dev/null
    done
    $tools/aapt2 compile --dir $work/res -o $work/res.zip
    resources+=($work/res.zip)
fi
$tools/aapt2 link -o $work/base.apk -I $platform --manifest $work/AndroidManifest.xml --min-sdk-version 28 --target-sdk-version 35 $linkflags $resources
# Java for the app and the SDK, in dex.
dexinputs=($(find $work/classes -name '*.class') $libraries)
if [ -n "$musickit" ]; then
    mkdir -p $work/sdk-classes; for jar in $sdkjars; do (cd $work/sdk-classes && unzip -q -o $jar; chmod -R u+rwX .); done
    rm -f $work/sdk-classes/com/apple/android/sdk/authentication/R.class $work/sdk-classes/com/apple/android/sdk/authentication/R\$*.class(N)
    rm -f $work/sdk-classes/com/apple/android/music/playback/R.class $work/sdk-classes/com/apple/android/music/playback/R\$*.class(N)
    javac -nowarn -source 8 -target 8 -bootclasspath $platform -d $work/sdk-classes $(find $work/gen -name 'R.java')
    dexinputs+=($(find $work/sdk-classes -name '*.class' -not -path '*/META-INF/*'))
fi
$tools/d8 --min-api 28 --lib $platform --output $work/dex $dexinputs
cp $work/dex/*.dex $work/
cp $work/base.apk $work/app.apk
(cd $work && zip -q -0 -r app.apk lib classes*.dex)
$tools/zipalign -f -P 16 4 $work/app.apk $work/aligned.apk
$tools/apksigner sign --ks $keystore --ks-pass pass:android --key-pass pass:android --out $work/Perry.apk $work/aligned.apk 2>&1 | grep -v WARNING || true
echo "built $work/Perry.apk"
${ADB:-adb} install -r -t $work/Perry.apk

# The bundle goes into the app's files directory, as the user the device is running.
if [ -n "${PERRY_ANDROID_BUNDLE:-}" ]; then
    user=$(${ADB:-adb} shell am get-current-user | tr -d '\r')
    stage=/data/local/tmp/perry-stage
    ${ADB:-adb} shell "rm -rf $stage; mkdir -p $stage"
    ${ADB:-adb} push $bundle $stage/ >/dev/null
    [ -n "${PERRY_ANDROID_DARWIN:-}" ] && ${ADB:-adb} push ${PERRY_ANDROID_DARWIN:A} $stage/darwin >/dev/null
    [ -n "${PERRY_ANDROID_LIBRARY:-}" ] && ${ADB:-adb} push ${PERRY_ANDROID_LIBRARY:A} $stage/library >/dev/null
    # Runs a command as the app, in its files directory: adb joins the words, so the command is one quoted string.
    as_app() { ${ADB:-adb} shell "run-as $package --user $user sh -c '$1'"; }
    as_app "mkdir -p files && rm -rf files/${bundle:t} && cp -r $stage/${bundle:t} files/"
    [ -n "${PERRY_ANDROID_DARWIN:-}" ] && as_app "rm -rf files/darwin && cp -r $stage/darwin files/"
    if [ -n "${PERRY_ANDROID_LIBRARY:-}" ]; then
        library=files/home/.perry/Containers/$bundle_id/Library
        as_app "mkdir -p \"$library\" && cp -r $stage/library/. \"$library/\""
    fi
    ${ADB:-adb} shell "rm -rf $stage"
    echo "launch: adb shell am start --user $user -n $package/dev.perry.app.PerryActivity"
fi
