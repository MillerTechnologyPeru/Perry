#ifndef PERRY_PROVIDER_NAMES_H
#define PERRY_PROVIDER_NAMES_H

#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

#define LIBDISPATCH "/usr/lib/system/libdispatch.dylib"
#define CARBON_PROVIDER "libPerryCarbon.so"

// Maps an install name to the provider's short name, following the
// libPerry<Name>.so convention:
//   /usr/lib/libSystem.B.dylib                           -> System
//   /usr/lib/system/libsystem_c.dylib                    -> System
//   /usr/lib/libbsm.0.dylib                              -> System
//   /usr/lib/libc++.1.dylib, /usr/lib/libc++abi.dylib     -> CXX
//   /usr/lib/libstdc++.6.dylib                           -> StdCXX
//   /System/Library/Frameworks/UIKit.framework/UIKit     -> UIKit
//   …/CoreFoundation.framework/CoreFoundation             -> Foundation
//   /usr/lib/system/libdispatch.dylib                    -> dispatch
//   …/MobileCoreServices.framework/MobileCoreServices     -> UniformTypeIdentifiers
//   …/DiskArbitration.framework/DiskArbitration         -> UniformTypeIdentifiers
//   …/ForceFeedback.framework/ForceFeedback             -> IOKit
//   /System/Library/Frameworks/ImageIO.framework/ImageIO  -> CoreGraphics
//   …/QuartzCore.framework/QuartzCore                     -> QuartzCore
//   …/CoreImage.framework/CoreImage                       -> QuartzCore
//   …/QuickLookUI.framework/QuickLookUI                   -> Quartz
//   …/Metal.framework/Metal                               -> Metal, else QuartzCore
//   …/Network.framework/Network, /usr/lib/libnetwork.dylib -> Network
//   …/OpenGLES.framework/OpenGLES, …/GLKit.framework/GLKit -> UIKit
//   …/MetalKit.framework/MetalKit                       -> UIKit
//   …/SceneKit.framework, …/SpriteKit.framework, …/GameplayKit.framework -> SceneKit
//   /usr/lib/libAccessibility.dylib, …/Accessibility.framework/Accessibility -> UIKit
//   …/Social.framework, …/SafariServices.framework, …/CoreText.framework  -> UIKit
//   …/AVKit.framework                                    -> UIKit
//   …/AppTrackingTransparency.framework, …/AdSupport.framework -> UIKit
//   …/Carbon.framework, …/HIToolbox.framework             -> Carbon (32-bit), AppKit (64-bit)
//   libPerryCarbon.so, which CoreServices re-exports     -> Carbon
//   …/Cocoa.framework                                     -> AppKit (not on armv7)
//   …/WebKit.framework/Versions/A/WebKit (a Mac app's)     -> AppKit (not on armv7)
//   …/AVKit.framework/Versions/A/AVKit (a Mac app's)       -> AppKit (not on armv7)
//   …/MetalKit.framework/Versions/A/MetalKit (a Mac app's) -> AppKit, re-exporting UIKit's (not on armv7)
static bool provider_short_name(const char *install_name, char *out, size_t out_size) {
    if (strcmp(install_name, LIBDISPATCH) == 0 ||
        strstr(install_name, "/BaseBoard.framework/")) {
        snprintf(out, out_size, "dispatch");
        return true;
    }
    if (strcmp(install_name, CARBON_PROVIDER) == 0) {
        snprintf(out, out_size, "Carbon");
        return true;
    }
    if (strncmp(install_name, "/usr/lib/system/", 16) == 0) {
        snprintf(out, out_size, "System");
        return true;
    }
    if (strstr(install_name, "/UIKitMacHelper.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    if (strstr(install_name, "/CrashReporterSupport.framework/") ||
        strstr(install_name, "/SoftLinking.framework/") ||
        strcmp(install_name, "/usr/lib/libMobileGestalt.dylib") == 0) {
        snprintf(out, out_size, "System");
        return true;
    }
    // Darwin splits classes such as NSArray between CoreFoundation and
    // Foundation; one provider keeps a single copy of each.
    if (strstr(install_name, "/CoreFoundation.framework/") ||
        strstr(install_name, "/RunningBoardServices.framework/")) {
        snprintf(out, out_size, "Foundation");
        return true;
    }
    // CoreRoutine queries the same host location services as CoreLocation.
    if (strstr(install_name, "/CoreRoutine.framework/")) {
        snprintf(out, out_size, "CoreLocation");
        return true;
    }
    if (strstr(install_name, "/ApplePushService.framework/")) {
        snprintf(out, out_size, "PushKit");
        return true;
    }
    // The compiler's runtime, whose arithmetic helpers armv6 code calls, is
    // libSystem's provider's. So is the math library, which programs built
    // for Mac OS X 10.3 and earlier link as libmx, apart from libSystem.
    if (strncmp(install_name, "/usr/lib/libgcc_s.", 18) == 0 || strncmp(install_name, "/usr/lib/libmx.", 15) == 0 ||
        strncmp(install_name, "/usr/lib/libm.", 14) == 0) {
        snprintf(out, out_size, "System");
        return true;
    }
// A Mac app's ApplicationServices, on every Mac architecture.
#if defined(__i386__) || defined(__x86_64__) || defined(__powerpc__) || defined(__aarch64__)
    if (strstr(install_name, "/ApplicationServices.framework/")) {
        snprintf(out, out_size, "CoreGraphics");
        return true;
    }
#endif
    // CoreAudio has the types AudioToolbox's functions take.
    if (strstr(install_name, "/CoreAudio.framework/") || strstr(install_name, "/AudioUnit.framework/")) {
        snprintf(out, out_size, "AudioToolbox");
        return true;
    }
    // libbsm's audit token functions, which read the credentials XPC messages
    // carry, are with XPC in libSystem's provider.
    if (strcmp(install_name, "/usr/lib/libbsm.0.dylib") == 0) {
        snprintf(out, out_size, "System");
        return true;
    }
    // libauto, the garbage collector of Mac OS X 10.5 to 10.7, has no
    // collector here: libobjc's provider answers its functions.
    if (strcmp(install_name, "/usr/lib/libauto.dylib") == 0) {
        snprintf(out, out_size, "objc");
        return true;
    }
    // libc++ and libc++abi are one provider.
    if (strncmp(install_name, "/usr/lib/libc++", 15) == 0) {
        snprintf(out, out_size, "CXX");
        return true;
    }
    // GNU's libstdc++, which apps built before libc++ link.
    if (strncmp(install_name, "/usr/lib/libstdc++", 18) == 0) {
        snprintf(out, out_size, "StdCXX");
        return true;
    }
    // MobileCoreServices' (and macOS CoreServices') UTType functions live
    // with UTType.
    if (strstr(install_name, "/MobileCoreServices.framework/") || strstr(install_name, "/CoreServices.framework/")) {
        snprintf(out, out_size, "UniformTypeIdentifiers");
        return true;
    }
    // ForceFeedback's devices are IOKit's HID services, and none here has
    // force feedback: its functions are IOKit's provider's.
    if (strstr(install_name, "/ForceFeedback.framework/")) {
        snprintf(out, out_size, "IOKit");
        return true;
    }
    // ServiceManagement's launchd jobs run beside Launch Services' other
    // things in CoreServices' provider.
    if (strstr(install_name, "/ServiceManagement.framework/")) {
        snprintf(out, out_size, "UniformTypeIdentifiers");
        return true;
    }
    // PackageKit, the installer's private framework, which Mac apps read
    // packages and receipts with, is beside them.
    if (strstr(install_name, "/PackageKit.framework/")) {
        snprintf(out, out_size, "UniformTypeIdentifiers");
        return true;
    }
    // DiskArbitration's disks are the volumes CoreServices' File Manager
    // describes (FSGetVolumeInfo), so it is beside it.
    if (strstr(install_name, "/DiskArbitration.framework/")) {
        snprintf(out, out_size, "UniformTypeIdentifiers");
        return true;
    }
    // Accelerate also provides the standalone vecLib from older macOS.
    if (strstr(install_name, "/Accelerate.framework/") || strstr(install_name, "/vecLib.framework/")) {
        snprintf(out, out_size, "Accelerate");
        return true;
    }
#if !defined(__arm__)
    // A Mac app's WebKit (a versioned framework) is AppKit's: its web views
    // are NSViews. So is its Core Text, whose fonts are NSFonts, its
    // MetalKit, whose view is an NSView (AppKit's provider re-exports
    // UIKit's for the rest of MetalKit: reexport_for_install_name), and its
    // AVKit, whose route picker is an NSView. A Mac Catalyst image's are
    // iOS apps' frameworks. The armv7 loader runs only iOS apps and has no
    // AppKit.
    if (strstr(install_name, "/WebKit.framework/Versions/") || strstr(install_name, "/CoreText.framework/Versions/") ||
        strstr(install_name, "/MetalKit.framework/Versions/") || strstr(install_name, "/AVKit.framework/Versions/") ||
        strstr(install_name, "/PIP.framework/Versions/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    if (strstr(install_name, "/IconServices.framework/") || strstr(install_name, "/IconFoundation.framework/") ||
        strstr(install_name, "/IntlPreferences.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    // SecurityInterface's certificate panels are AppKit panels.
    if (strstr(install_name, "/SecurityInterface.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    // A Mac app's MapKit (a versioned framework) has map views that are
    // NSViews; its provider re-exports iOS apps' for the rest.
    if (strstr(install_name, "/MapKit.framework/Versions/")) {
        snprintf(out, out_size, "MapKitAppKit");
        return true;
    }
    // A Mac app's AuthenticationServices (a versioned framework) has its web
    // sign-in sessions in AppKit's windows; UIKit's classes would collide
    // with AppKit's (NSTextContainer).
    if (strstr(install_name, "/AuthenticationServices.framework/Versions/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
#endif
    // Quick Look's panel moved from Quartz to QuickLookUI, whose
    // classes are the same provider's.
    if (strstr(install_name, "/QuickLookUI.framework/") || strstr(install_name, "/PDFKit.framework/")) {
        snprintf(out, out_size, "Quartz");
        return true;
    }
    // The private vmutils' process list is Foundation's; OSAKit's and
    // AppleScriptKit's classes are AppKit's. Xcode 2.5 and its plug-ins
    // link all three.
    if (strstr(install_name, "/vmutils.framework/")) {
        snprintf(out, out_size, "Foundation");
        return true;
    }
    if (strstr(install_name, "/OSAKit.framework/") || strstr(install_name, "/AppleScriptKit.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
    // Core Image is QuartzCore's, for Mac and iOS apps alike: Mac OS X kept
    // its classes in QuartzCore until 10.11.
    if (strstr(install_name, "/CoreImage.framework/")) {
        snprintf(out, out_size, "QuartzCore");
        return true;
    }
    // SceneKit, SpriteKit and GameplayKit are one provider, an iOS app's
    // and a Mac app's alike: SceneKit draws SpriteKit's scenes, and
    // GameplayKit's components hold their nodes.
    if (strstr(install_name, "/SceneKit.framework/") || strstr(install_name, "/SpriteKit.framework/") ||
        strstr(install_name, "/GameplayKit.framework/")) {
        snprintf(out, out_size, "SceneKit");
        return true;
    }
    // UIKit keeps OpenGL ES's contexts and GLKit's views built on them,
    // MetalKit's views over QuartzCore's Metal layers,
    // answers libAccessibility's and Accessibility's questions about
    // accessibility settings, and stands in for Social's and Safari's view
    // controllers, AuthenticationServices' web sign-in sessions, CoreText's
    // text attributes, AVKit's player view controller and MessageUI's
    // compose view controllers.
    if (strstr(install_name, "/OpenGLES.framework/") || strstr(install_name, "/GLKit.framework/") ||
        strstr(install_name, "/MetalKit.framework/") || strstr(install_name, "/WebKit.framework/") || strcmp(install_name, "/usr/lib/libAccessibility.dylib") == 0 ||
        strstr(install_name, "/Accessibility.framework/") || strstr(install_name, "/Social.framework/") ||
        strstr(install_name, "/SafariServices.framework/") || strstr(install_name, "/AuthenticationServices.framework/") ||
        strstr(install_name, "/CoreText.framework/") ||
        strstr(install_name, "/AVKit.framework/") || strstr(install_name, "/AppTrackingTransparency.framework/") ||
        strstr(install_name, "/AdSupport.framework/") ||
        strstr(install_name, "/AppSupport.framework/") ||
        strstr(install_name, "/AppSupportUI.framework/") ||
        strstr(install_name, "/ToneLibrary.framework/") ||
        strstr(install_name, "/ToneKit.framework/") ||
        strstr(install_name, "/NetAppsUtilities.framework/") ||
        strstr(install_name, "/MobileTimerSupport.framework/") || strstr(install_name, "/GeoServices.framework/") ||
        strstr(install_name, "/MobileTimer.framework/") || strstr(install_name, "/MobileTimerUI.framework/") ||
        strstr(install_name, "/MessageUI.framework/")) {
        snprintf(out, out_size, "UIKit");
        return true;
    }
#if !defined(__arm__)
    // AGL's contexts are OpenGL's provider's, beside CGL's: both are
    // NSOpenGLContexts.
    if (strstr(install_name, "/AGL.framework/")) {
        snprintf(out, out_size, "OpenGL");
        return true;
    }
    // Carbon (HIToolbox, QuickDraw) is Carbon's provider, over AppKit's
    // windows and events; it re-exports AppKit's, whose text input sources
    // are the keyboard layouts AppKit's key events are typed with.
    // That provider is built for the 32-bit loaders, whose programs are
    // Carbon's own; a 64-bit program has only the little of Carbon that
    // outlived them, which AppKit's provider has.
    if (strstr(install_name, "/Carbon.framework/") || strstr(install_name, "/HIToolbox.framework/")) {
#if defined(__LP64__)
        snprintf(out, out_size, "AppKit");
#else
        snprintf(out, out_size, "Carbon");
#endif
        return true;
    }
    // Cocoa is an umbrella over AppKit and Foundation, with nothing of its
    // own.
    if (strstr(install_name, "/Cocoa.framework/")) {
        snprintf(out, out_size, "AppKit");
        return true;
    }
#endif
    // AVFAudio's classes are AVFoundation's, which re-exports them; and
    // AVFoundation's provider has the times of CoreMedia, the pixel buffers
    // of CoreVideo and the audio taps of MediaToolbox that its players and
    // video outputs hand out. The private AVFoundationCF entry points
    // share the same players and assets.
    if (strstr(install_name, "/AVFAudio.framework/") || strstr(install_name, "/CoreMedia.framework/") ||
        strstr(install_name, "/CoreVideo.framework/") || strstr(install_name, "/MediaToolbox.framework/") ||
        strstr(install_name, "/AVFoundationCF.framework/")) {
        snprintf(out, out_size, "AVFoundation");
        return true;
    }
    if (strstr(install_name, "/MediaRemote.framework/")) {
        snprintf(out, out_size, "MediaPlayer");
        return true;
    }
    // CoreMotion's attitude here is a gamepad's stick, which
    // GameController's provider reads.
    if (strstr(install_name, "/CoreMotion.framework/")) {
        snprintf(out, out_size, "GameController");
        return true;
    }
    // Network's C API is libnetwork's, which Network's Swift overlay binds
    // to directly: both are libPerryNetwork.
    if (strstr(install_name, "/Network.framework/") || strcmp(install_name, "/usr/lib/libnetwork.dylib") == 0) {
        snprintf(out, out_size, "Network");
        return true;
    }
    // OpenGL's sublibraries (libGL.dylib, libGLU.dylib, libGLImage.dylib) are
    // the framework's: a program that opens libGL.dylib to look its
    // functions up finds them there, not in the first library that has a
    // function of the same name (ANGLE's own glGetString).
    if (strstr(install_name, "/OpenGL.framework/")) {
        snprintf(out, out_size, "OpenGL");
        return true;
    }
    // ImageIO, ColorSync and CoreDisplay share the graphics provider.
    if (strstr(install_name, "/ImageIO.framework/") || strstr(install_name, "/ColorSync.framework/") ||
        strstr(install_name, "/CoreDisplay.framework/")) {
        snprintf(out, out_size, "CoreGraphics");
        return true;
    }
    const char *base = strrchr(install_name, '/');
    base = base ? base + 1 : install_name;
    size_t len = strlen(base);
    if (len > 6 && strcmp(base + len - 6, ".dylib") == 0) {
        if (strncmp(base, "lib", 3) == 0)
            base += 3;
        const char *dot = strchr(base, '.');
        len = (size_t)(dot - base);
    }
    if (len == 0 || len + 1 > out_size)
        return false;
    memcpy(out, base, len);
    out[len] = 0;
    return true;
}

#endif
