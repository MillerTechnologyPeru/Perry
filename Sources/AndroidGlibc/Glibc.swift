// Android's C library is the Android module. Perry's Swift imports it as Glibc, as it does on Linux, so
// building for Android names this module Glibc and re-exports Android through it.
@_exported import Android

// Swift does not import the C macro, which Glibc's overlay defines the same way.
public var MAP_FAILED: UnsafeMutableRawPointer! { UnsafeMutableRawPointer(bitPattern: -1) }
