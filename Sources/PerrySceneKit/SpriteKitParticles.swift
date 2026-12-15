import CPerryGeometry
import Glibc
import PerryObjCInterop
import SpriteCore

// An emitter's particles, which swift-sprite makes and moves as SpriteKit does (its ParticleSystem): this gives it
// the emitter's values. A particle lives where its emitter is, or in its target node's coordinates when it has one,
// left behind as the emitter moves. The view moves them after the scene's actions, as it does its physics; the
// renderer draws them (SpriteKitRenderer.swift).

extension SKEmitterState {
    func number(_ key: String, _ fallback: CGFloat = 0) -> CGFloat { numbers[key] ?? fallback }

    /// What the emitter's particles are like.
    var settings: ParticleSettings {
        func value(_ key: String, _ fallback: Float = 0) -> Float { numbers[key].map { Float($0) } ?? fallback }
        func color(_ suffix: String) -> Color {
            Color(red: value("colorRed" + suffix), green: value("colorGreen" + suffix), blue: value("colorBlue" + suffix),
                  alpha: value("colorAlpha" + suffix))
        }
        var settings = ParticleSettings()
        settings.birthRate = value("birthRate")
        settings.emissionLimit = Int(value("count"))
        settings.lifetime = value("lifetime", 1)
        settings.lifetimeRange = value("lifetimeRange")
        settings.position = Vector2(value("positionX"), value("positionY"))
        settings.positionRange = Vector2(value("rangeX"), value("rangeY"))
        settings.emissionAngle = value("emissionAngle")
        settings.emissionAngleRange = value("emissionAngleRange")
        settings.speed = value("speed")
        settings.speedRange = value("speedRange")
        settings.rotation = value("rotation")
        settings.rotationRange = value("rotationRange")
        settings.rotationSpeed = value("rotationSpeed")
        settings.scale = value("scale", 1)
        settings.scaleRange = value("scaleRange")
        settings.scaleSpeed = value("scaleSpeed")
        settings.scaleSequence = sequences["scale"]?.sequence.numbers
        settings.alpha = value("alpha", 1)
        settings.alphaRange = value("alphaRange")
        settings.alphaSpeed = value("alphaSpeed")
        settings.alphaSequence = sequences["alpha"]?.sequence.numbers
        settings.color = self.color.flatMap { Color(object: $0) } ?? .white
        settings.colorRange = color("Range")
        settings.colorSpeed = color("Speed")
        settings.colorSequence = sequences["color"]?.sequence.colors
        settings.colorBlendFactor = value("colorBlendFactor")
        settings.colorBlendFactorRange = value("colorBlendFactorRange")
        settings.colorBlendFactorSpeed = value("colorBlendFactorSpeed")
        settings.colorBlendFactorSequence = sequences["colorBlendFactor"]?.sequence.numbers
        return settings
    }
}

extension Color {
    /// A UIColor's or NSColor's, by its components.
    init?(object: UnsafeMutableRawPointer) {
        guard let c = SKRenderer.components(object) else { return nil }
        self.init(red: Float(c.0), green: Float(c.1), blue: Float(c.2), alpha: Float(c.3))
    }
}

enum SKParticles {
    /// Moves every emitter in the tree on by `dt` seconds, at each node's speed, as actions are.
    static func advance(_ node: SKNode, _ dt: Double) {
        let state = node.node
        guard !state.paused else { return }
        if node.is(SKEmitterNode.self) { node.unsafeCast(to: SKEmitterNode.self).step(dt * Double(state.speed)) }
        for child in state.children { advance(child.unsafeCast(to: SKNode.self), dt * Double(state.speed)) }
    }
}

extension SKEmitterNode {
    /// Births and moves the particles over `dt` seconds.
    func step(_ dt: Double) {
        let state = emitter
        let acceleration = Vector2(Float(state.number("accelerationX")), Float(state.number("accelerationY")))
        state.system.advance(by: Float(dt), settings: state.settings, space: {
            guard let target = state.target else { return .identity }
            let m = toScene().concatenating(target.toScene().inverted)
            let x = SIMD3<Float>(Float(m.a), Float(m.b), 0), y = SIMD3<Float>(Float(m.c), Float(m.d), 0)
            return Matrix3x3(x, y, SIMD3<Float>(Float(m.tx), Float(m.ty), 1))
        }, acceleration: { _, _ in acceleration })
    }

    /// The particles' size, before their scale: the emitter's, else its texture's.
    var particleDrawSize: CGSize {
        let size = particleSize()
        if size.width > 0, size.height > 0 { return size }
        return emitter.texture?.state.size ?? CGSize(width: 1, height: 1)
    }
}
