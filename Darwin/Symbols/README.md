# Symbols

Perry's `Symbols.framework`: the Swift API of SF Symbols' effects (the
`SymbolEffect` protocol, each effect and its variants, `SymbolEffectOptions`
and the marker protocols that say where an effect may be used), which apps
pass to SwiftUI's `symbolEffect` modifiers and content transitions.
Perry draws symbols without animating them, so an effect is a value that
records its kind and the variants chosen.
`Scripts/build-framework.sh Symbols` builds it on a Mac into the Swift
runtime directory (`PERRY_SWIFT_RUNTIME`), where the loader finds it.

Declarations follow the iOS SDK's Symbols interface, so apps built against
Apple's bind to them by the same symbols. The Objective-C part of Apple's
framework (`NSSymbolEffect` and its subclasses) isn't here.
