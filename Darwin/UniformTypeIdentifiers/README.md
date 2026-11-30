# UniformTypeIdentifiers

The Swift overlay of UniformTypeIdentifiers (`libswiftUniformTypeIdentifiers.dylib`):
the `UTType` and `UTTagClass` values over the Objective-C `UTType` class,
which Perry's provider has. The Swift 5.0 overlays Xcode ships as files
have none, the framework being newer, so a runtime directory made from
them, as an x86_64 Mac app's is, needs this one; one made from a Simulator
runtime has Apple's.

`URLResourceValues.contentType` reads the content type key's value, which
Perry's Foundation gives as the Objective-C `UTType` of the file's type
identifier. `NSItemProvider`'s methods that take a `UTType` are not here.

    PERRY_OVERLAY_PLATFORM=macosx PERRY_OVERLAY_TARGET=x86_64-apple-macos15.0 Scripts/build-overlay.sh UniformTypeIdentifiers <runtime directory>
