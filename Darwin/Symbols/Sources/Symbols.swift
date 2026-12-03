// Symbols: SF Symbols' effects, as values. Perry draws symbols without
// animating them, so an effect is what it describes: its kind and the
// variants chosen, which views compare to tell one effect from another.
// Apple's framework also has an Objective-C part (NSSymbolEffect and its
// subclasses), which is not here.

/// A description of an animation a symbol image can play.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public protocol SymbolEffect: Hashable, Sendable {
    var configuration: SymbolEffectConfiguration { get }
}

/// The kind of an effect and the variants chosen of it.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct SymbolEffectConfiguration: Hashable, Sendable {
    var kind: String
    var variants: [String]

    init(kind: String, variants: [String]) {
        self.kind = kind
        self.variants = variants
    }

    /// The configuration with a variant chosen, in place of any of its group
    /// chosen before: `group` lists the variants that exclude each other.
    func choosing(_ variant: String, from group: [String]) -> SymbolEffectConfiguration {
        var copy = self
        copy.variants.removeAll { group.contains($0) }
        copy.variants.append(variant)
        return copy
    }
}
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension SymbolEffect where Self == PulseSymbolEffect {
    @_alwaysEmitIntoClient public static var pulse: PulseSymbolEffect { PulseSymbolEffect() }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct PulseSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "pulse", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var byLayer: PulseSymbolEffect { PulseSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: PulseSymbolEffect { PulseSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension PulseSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension PulseSymbolEffect: DiscreteSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension SymbolEffect where Self == BounceSymbolEffect {
    @_alwaysEmitIntoClient public static var bounce: BounceSymbolEffect { BounceSymbolEffect() }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct BounceSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "bounce", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var up: BounceSymbolEffect { BounceSymbolEffect(configuration.choosing("up", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var down: BounceSymbolEffect { BounceSymbolEffect(configuration.choosing("down", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var byLayer: BounceSymbolEffect { BounceSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: BounceSymbolEffect { BounceSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension BounceSymbolEffect: DiscreteSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension SymbolEffect where Self == VariableColorSymbolEffect {
    @_alwaysEmitIntoClient public static var variableColor: VariableColorSymbolEffect { VariableColorSymbolEffect() }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct VariableColorSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "variableColor", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var reversing: VariableColorSymbolEffect { VariableColorSymbolEffect(configuration.choosing("reversing", from: ["reversing", "nonReversing"])) }
    public var nonReversing: VariableColorSymbolEffect { VariableColorSymbolEffect(configuration.choosing("nonReversing", from: ["reversing", "nonReversing"])) }
    public var cumulative: VariableColorSymbolEffect { VariableColorSymbolEffect(configuration.choosing("cumulative", from: ["cumulative", "iterative"])) }
    public var iterative: VariableColorSymbolEffect { VariableColorSymbolEffect(configuration.choosing("iterative", from: ["cumulative", "iterative"])) }
    public var hideInactiveLayers: VariableColorSymbolEffect { VariableColorSymbolEffect(configuration.choosing("hideInactiveLayers", from: ["hideInactiveLayers", "dimInactiveLayers"])) }
    public var dimInactiveLayers: VariableColorSymbolEffect { VariableColorSymbolEffect(configuration.choosing("dimInactiveLayers", from: ["hideInactiveLayers", "dimInactiveLayers"])) }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension VariableColorSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension VariableColorSymbolEffect: DiscreteSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension SymbolEffect where Self == ScaleSymbolEffect {
    @_alwaysEmitIntoClient public static var scale: ScaleSymbolEffect { ScaleSymbolEffect() }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct ScaleSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "scale", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var up: ScaleSymbolEffect { ScaleSymbolEffect(configuration.choosing("up", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var down: ScaleSymbolEffect { ScaleSymbolEffect(configuration.choosing("down", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var byLayer: ScaleSymbolEffect { ScaleSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: ScaleSymbolEffect { ScaleSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension ScaleSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension SymbolEffect where Self == AppearSymbolEffect {
    @_alwaysEmitIntoClient public static var appear: AppearSymbolEffect { AppearSymbolEffect() }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct AppearSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "appear", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var up: AppearSymbolEffect { AppearSymbolEffect(configuration.choosing("up", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var down: AppearSymbolEffect { AppearSymbolEffect(configuration.choosing("down", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var byLayer: AppearSymbolEffect { AppearSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: AppearSymbolEffect { AppearSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension AppearSymbolEffect: TransitionSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension AppearSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension SymbolEffect where Self == DisappearSymbolEffect {
    @_alwaysEmitIntoClient public static var disappear: DisappearSymbolEffect { DisappearSymbolEffect() }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct DisappearSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "disappear", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var up: DisappearSymbolEffect { DisappearSymbolEffect(configuration.choosing("up", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var down: DisappearSymbolEffect { DisappearSymbolEffect(configuration.choosing("down", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var byLayer: DisappearSymbolEffect { DisappearSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: DisappearSymbolEffect { DisappearSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension DisappearSymbolEffect: TransitionSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension DisappearSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension SymbolEffect where Self == ReplaceSymbolEffect {
    @_alwaysEmitIntoClient public static var replace: ReplaceSymbolEffect { ReplaceSymbolEffect() }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct ReplaceSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "replace", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var downUp: ReplaceSymbolEffect { ReplaceSymbolEffect(configuration.choosing("downUp", from: ["downUp", "upUp", "offUp"])) }
    public var upUp: ReplaceSymbolEffect { ReplaceSymbolEffect(configuration.choosing("upUp", from: ["downUp", "upUp", "offUp"])) }
    public var offUp: ReplaceSymbolEffect { ReplaceSymbolEffect(configuration.choosing("offUp", from: ["downUp", "upUp", "offUp"])) }
    public var byLayer: ReplaceSymbolEffect { ReplaceSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: ReplaceSymbolEffect { ReplaceSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension ReplaceSymbolEffect: ContentTransitionSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension SymbolEffect where Self == AutomaticSymbolEffect {
    @_alwaysEmitIntoClient public static var automatic: AutomaticSymbolEffect { AutomaticSymbolEffect() }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct AutomaticSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "automatic", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension AutomaticSymbolEffect: TransitionSymbolEffect {}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension AutomaticSymbolEffect: ContentTransitionSymbolEffect {}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension SymbolEffect where Self == WiggleSymbolEffect {
    @_alwaysEmitIntoClient public static var wiggle: WiggleSymbolEffect { WiggleSymbolEffect() }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
public struct WiggleSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "wiggle", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var clockwise: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("clockwise", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var counterClockwise: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("counterClockwise", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var left: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("left", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var right: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("right", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var up: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("up", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var down: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("down", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var forward: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("forward", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var backward: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("backward", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var byLayer: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: WiggleSymbolEffect { WiggleSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
    public func custom(angle: Double) -> WiggleSymbolEffect {
        WiggleSymbolEffect(configuration.choosing("angle \(angle)", from: configuration.variants.filter { $0.hasPrefix("angle ") }
            + ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"]))
    }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension WiggleSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension WiggleSymbolEffect: DiscreteSymbolEffect {}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension SymbolEffect where Self == RotateSymbolEffect {
    @_alwaysEmitIntoClient public static var rotate: RotateSymbolEffect { RotateSymbolEffect() }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
public struct RotateSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "rotate", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var clockwise: RotateSymbolEffect { RotateSymbolEffect(configuration.choosing("clockwise", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var counterClockwise: RotateSymbolEffect { RotateSymbolEffect(configuration.choosing("counterClockwise", from: ["up", "down", "left", "right", "forward", "backward", "clockwise", "counterClockwise"])) }
    public var byLayer: RotateSymbolEffect { RotateSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: RotateSymbolEffect { RotateSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension RotateSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension RotateSymbolEffect: DiscreteSymbolEffect {}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension SymbolEffect where Self == BreatheSymbolEffect {
    @_alwaysEmitIntoClient public static var breathe: BreatheSymbolEffect { BreatheSymbolEffect() }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
public struct BreatheSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "breathe", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var pulse: BreatheSymbolEffect { BreatheSymbolEffect(configuration.choosing("pulse", from: ["pulse", "plain"])) }
    public var plain: BreatheSymbolEffect { BreatheSymbolEffect(configuration.choosing("plain", from: ["pulse", "plain"])) }
    public var byLayer: BreatheSymbolEffect { BreatheSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: BreatheSymbolEffect { BreatheSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension BreatheSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension BreatheSymbolEffect: DiscreteSymbolEffect {}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SymbolEffect where Self == DrawOnSymbolEffect {
    @_alwaysEmitIntoClient public static var drawOn: DrawOnSymbolEffect { DrawOnSymbolEffect() }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
public struct DrawOnSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "drawOn", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var byLayer: DrawOnSymbolEffect { DrawOnSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: DrawOnSymbolEffect { DrawOnSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var individually: DrawOnSymbolEffect { DrawOnSymbolEffect(configuration.choosing("individually", from: ["byLayer", "wholeSymbol", "individually"])) }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension DrawOnSymbolEffect: TransitionSymbolEffect {}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension DrawOnSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SymbolEffect where Self == DrawOffSymbolEffect {
    @_alwaysEmitIntoClient public static var drawOff: DrawOffSymbolEffect { DrawOffSymbolEffect() }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
public struct DrawOffSymbolEffect: SymbolEffect {
    public let configuration: SymbolEffectConfiguration

    @usableFromInline
    internal init() { configuration = SymbolEffectConfiguration(kind: "drawOff", variants: []) }

    init(_ configuration: SymbolEffectConfiguration) { self.configuration = configuration }
    public var byLayer: DrawOffSymbolEffect { DrawOffSymbolEffect(configuration.choosing("byLayer", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var wholeSymbol: DrawOffSymbolEffect { DrawOffSymbolEffect(configuration.choosing("wholeSymbol", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var individually: DrawOffSymbolEffect { DrawOffSymbolEffect(configuration.choosing("individually", from: ["byLayer", "wholeSymbol", "individually"])) }
    public var reversed: DrawOffSymbolEffect { DrawOffSymbolEffect(configuration.choosing("reversed", from: ["reversed", "nonReversed"])) }
    public var nonReversed: DrawOffSymbolEffect { DrawOffSymbolEffect(configuration.choosing("nonReversed", from: ["reversed", "nonReversed"])) }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension DrawOffSymbolEffect: TransitionSymbolEffect {}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension DrawOffSymbolEffect: IndefiniteSymbolEffect {}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension BounceSymbolEffect: IndefiniteSymbolEffect {}

extension ReplaceSymbolEffect {
    /// A replacement that changes only what differs between the symbols,
    /// falling back to another replacement where they have nothing in common.
    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    public struct MagicReplace: SymbolEffect {
        public let configuration: SymbolEffectConfiguration
    }

    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    public func magic(fallback: ReplaceSymbolEffect) -> ReplaceSymbolEffect.MagicReplace {
        MagicReplace(configuration: SymbolEffectConfiguration(kind: "magicReplace", variants: fallback.configuration.variants))
    }

    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    public static var downUp: ReplaceSymbolEffect { ReplaceSymbolEffect().downUp }
    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    public static var upUp: ReplaceSymbolEffect { ReplaceSymbolEffect().upUp }
    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    public static var offUp: ReplaceSymbolEffect { ReplaceSymbolEffect().offUp }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension ReplaceSymbolEffect.MagicReplace: ContentTransitionSymbolEffect {}

// MARK: - Options

/// How an effect plays: its speed and how often it repeats.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public struct SymbolEffectOptions: Hashable, Sendable {
    var speed: Double = 1
    /// nil: the effect's own; 0 with `continuous`: without end.
    var repeatCount: Int?
    var repeatDelay: Double?
    var repeats: Bool?
    var continuous = false

    public static var `default`: SymbolEffectOptions { SymbolEffectOptions() }

    public static func speed(_ speed: Double) -> SymbolEffectOptions { SymbolEffectOptions().speed(speed) }
    public func speed(_ speed: Double) -> SymbolEffectOptions {
        var copy = self
        copy.speed = speed
        return copy
    }

    public static func `repeat`(_ count: Int?) -> SymbolEffectOptions { SymbolEffectOptions().repeat(count) }
    public func `repeat`(_ count: Int?) -> SymbolEffectOptions {
        var copy = self
        (copy.repeats, copy.repeatCount, copy.continuous) = (true, count, false)
        return copy
    }

    public static var repeating: SymbolEffectOptions { SymbolEffectOptions().repeating }
    public var repeating: SymbolEffectOptions { self.repeat(nil) }

    public static var nonRepeating: SymbolEffectOptions { SymbolEffectOptions().nonRepeating }
    public var nonRepeating: SymbolEffectOptions {
        var copy = self
        (copy.repeats, copy.repeatCount, copy.continuous) = (false, nil, false)
        return copy
    }
}

extension SymbolEffectOptions {
    /// Whether an effect plays again after a pause, or without one.
    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    public struct RepeatBehavior {
        var count: Int?
        var delay: Double?
        var continuous: Bool

        public static var periodic: RepeatBehavior { periodic() }
        public static func periodic(_ count: Int? = nil, delay: Double? = nil) -> RepeatBehavior {
            RepeatBehavior(count: count, delay: delay, continuous: false)
        }
        public static var continuous: RepeatBehavior { RepeatBehavior(count: nil, delay: nil, continuous: true) }
    }

    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    public func `repeat`(_ behavior: RepeatBehavior) -> SymbolEffectOptions {
        var copy = self
        (copy.repeats, copy.repeatCount, copy.repeatDelay, copy.continuous) = (true, behavior.count, behavior.delay, behavior.continuous)
        return copy
    }

    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    public static func `repeat`(_ behavior: RepeatBehavior) -> SymbolEffectOptions { SymbolEffectOptions().repeat(behavior) }
}

// MARK: - Kinds of effect

/// An effect that shows or hides a symbol.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
@_marker public protocol TransitionSymbolEffect {}

/// An effect that replaces one symbol with another.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
@_marker public protocol ContentTransitionSymbolEffect {}

/// An effect that plays until it is removed.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
@_marker public protocol IndefiniteSymbolEffect {}

/// An effect that plays once when a value changes.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
@_marker public protocol DiscreteSymbolEffect {}
