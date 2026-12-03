import CPerryGeometry
import Glibc
import PerryObjCInterop

// An emitter's particles, as SpriteKit makes and moves them: born at its birth rate (until it has emitted as many
// as it is to, when it is to stop), each with its lifetime, place, direction, speed, rotation, scale, alpha and
// colour blend taken within its ranges of the emitter's, then moved each frame by their velocities and the
// emitter's acceleration, and their rotation, scale, alpha and blend changed by their speeds, until their lives
// are over. Over its life a particle takes the colour, alpha, scale and colour blend of the emitter's keyframe
// sequences that it has, in place of its own. A particle lives where its emitter is, or in its target node's
// coordinates when it has one, left behind as the emitter moves. The view moves them after the scene's actions,
// as it does its physics; the renderer draws them (SpriteKitRenderer.swift).

struct SKParticle {
    var position = CGPoint.zero
    var velocity = CGPoint.zero
    var rotation: CGFloat = 0, rotationSpeed: CGFloat = 0
    var scale: CGFloat = 1, scaleSpeed: CGFloat = 0
    var alpha: CGFloat = 1, alphaSpeed: CGFloat = 0
    var blend: CGFloat = 0, blendSpeed: CGFloat = 0
    /// Red, green, blue and alpha added to the emitter's colour at birth, from its colour ranges.
    var tint: (Double, Double, Double, Double) = (0, 0, 0, 0)
    var z: CGFloat = 0
    var age = 0.0, life = 1.0
}

/// An emitter's particles and its emission.
final class SKParticleSystem {
    var particles: [SKParticle] = []
    /// Particles owed by the time gone, not yet born.
    var owed = 0.0
    /// How many it has made since it was reset.
    var emitted = 0
}

extension SKEmitterState {
    func number(_ key: String, _ fallback: CGFloat = 0) -> CGFloat { numbers[key] ?? fallback }
}

enum SKParticles {
    /// A value within `range` of `value`, as SpriteKit's ranges are wide: half either side.
    static func vary(_ value: CGFloat, _ range: CGFloat) -> CGFloat {
        range > 0 ? value + CGFloat.random(in: -range / 2...range / 2) : value
    }

    /// Moves every emitter in the tree on by `dt` seconds, at each node's speed, as actions are.
    static func advance(_ node: SKNode, _ dt: Double) {
        let state = node.node
        guard !state.paused else { return }
        if node.is(SKEmitterNode.self) { node.unsafeCast(to: SKEmitterNode.self).step(dt * Double(state.speed)) }
        for child in state.children { advance(child.unsafeCast(to: SKNode.self), dt * Double(state.speed)) }
    }
}

extension SKEmitterNode {
    var particleSystem: SKParticleSystem {
        if let system = emitter.system { return system }
        let made = SKParticleSystem()
        emitter.system = made
        return made
    }

    /// Births and moves the particles over `dt` seconds.
    func step(_ dt: Double) {
        guard dt > 0 else { return }
        let state = emitter, system = particleSystem
        let lifetime = state.number("lifetime", 1)
        // The particles already alive age and move first.
        let acceleration = CGPoint(x: state.number("accelerationX"), y: state.number("accelerationY"))
        system.particles = system.particles.compactMap { particle in
            var p = particle
            p.age += dt
            guard p.age < p.life else { return nil }
            let t = CGFloat(dt)
            p.velocity.x += acceleration.x * t
            p.velocity.y += acceleration.y * t
            p.position.x += p.velocity.x * t
            p.position.y += p.velocity.y * t
            p.rotation += p.rotationSpeed * t
            p.scale = max(p.scale + p.scaleSpeed * t, 0)
            p.alpha = min(max(p.alpha + p.alphaSpeed * t, 0), 1)
            p.blend = min(max(p.blend + p.blendSpeed * t, 0), 1)
            return p
        }
        // Then those the time owes are born, and moved for what is left of it once they are.
        let limit = Int(state.number("count"))
        let rate = Double(state.number("birthRate"))
        guard rate > 0, limit == 0 || system.emitted < limit else { return }
        system.owed += rate * dt
        let toParent = emitter.target.map { target -> CGAffineTransform in toScene().concatenating(target.toScene().inverted) }
        while system.owed >= 1, limit == 0 || system.emitted < limit {
            system.owed -= 1
            system.emitted += 1
            var p = SKParticle()
            p.life = max(Double(SKParticles.vary(lifetime, state.number("lifetimeRange"))), 0)
            let angle = SKParticles.vary(state.number("emissionAngle"), state.number("emissionAngleRange"))
            let speed = SKParticles.vary(state.number("speed"), state.number("speedRange"))
            var position = CGPoint(x: SKParticles.vary(state.number("positionX"), state.number("rangeX")),
                                   y: SKParticles.vary(state.number("positionY"), state.number("rangeY")))
            var velocity = CGPoint(x: CGFloat(cos(Double(angle))) * speed, y: CGFloat(sin(Double(angle))) * speed)
            if let toParent {
                position = toParent.apply(position)
                velocity = CGPoint(x: toParent.a * velocity.x + toParent.c * velocity.y, y: toParent.b * velocity.x + toParent.d * velocity.y)
            }
            (p.position, p.velocity) = (position, velocity)
            p.rotation = SKParticles.vary(state.number("rotation"), state.number("rotationRange"))
            p.rotationSpeed = state.number("rotationSpeed")
            p.scale = max(SKParticles.vary(state.number("scale", 1), state.number("scaleRange")), 0)
            p.scaleSpeed = state.number("scaleSpeed")
            p.alpha = min(max(SKParticles.vary(state.number("alpha", 1), state.number("alphaRange")), 0), 1)
            p.alphaSpeed = state.number("alphaSpeed")
            p.blend = min(max(SKParticles.vary(state.number("colorBlendFactor"), state.number("colorBlendFactorRange")), 0), 1)
            p.blendSpeed = state.number("colorBlendFactorSpeed")
            func offset(_ key: String) -> Double { Double(SKParticles.vary(0, state.number(key))) }
            p.tint = (offset("colorRedRange"), offset("colorGreenRange"), offset("colorBlueRange"), offset("colorAlphaRange"))
            p.z = state.number("zPosition")
            guard p.life > 0 else { continue }
            system.particles.append(p)
        }
    }

    /// A particle's colour, alpha, scale and blend now, its keyframe sequences' over its life where it has them.
    func appearance(of p: SKParticle) -> (color: (Double, Double, Double, Double), alpha: CGFloat, scale: CGFloat, blend: CGFloat) {
        let state = emitter
        let life = CGFloat(p.life > 0 ? p.age / p.life : 0)
        var base = SKRenderer.components(state.color) ?? (1, 1, 1, 1)
        // The colour's ranges set each particle apart at birth, and its speeds change them over its life.
        func channel(_ value: Double, _ tint: Double, _ speed: String) -> Double {
            min(max(value + tint + Double(state.number(speed)) * p.age, 0), 1)
        }
        base = (channel(base.0, p.tint.0, "colorRedSpeed"), channel(base.1, p.tint.1, "colorGreenSpeed"),
                channel(base.2, p.tint.2, "colorBlueSpeed"), channel(base.3, p.tint.3, "colorAlphaSpeed"))
        let color = state.sequences["color"]?.sequence.color(at: life) ?? base
        let alpha = state.sequences["alpha"]?.sequence.number(at: life) ?? p.alpha
        let scale = state.sequences["scale"]?.sequence.number(at: life) ?? p.scale
        let blend = state.sequences["colorBlendFactor"]?.sequence.number(at: life) ?? p.blend
        return (color, alpha, scale, blend)
    }

    /// The particles' size, before their scale: the emitter's, else its texture's.
    var particleDrawSize: CGSize {
        let size = particleSize()
        if size.width > 0, size.height > 0 { return size }
        return emitter.texture?.state.size ?? CGSize(width: 1, height: 1)
    }
}
