import CPerryGeometry
import Glibc
import PerryObjCInterop
import SpriteCore
import SpriteKitPrivate
import SpritePhysics

// Physics in SpriteKit's archives (SpriteKitArchives.swift), which keeps PhysicsKit's: a node's body (a
// PKPhysicsBody, which this reads as an SKPhysicsBody), the scene's world (PKPhysicsWorld) and its joints
// (PKPhysicsJointRevolute for a pin joint, which is not an SKPhysicsJointPin read back). Lengths are points, as
// SpriteKit's are, and density per square metre of 150 points. A body that was turning, its shape off its
// node's origin, is read back moving as its node's origin moves, as SpriteKit reads it: its velocity and its
// spin about its centre.

@ObjCCategory("SKPhysicsBodyCoding")
extension SKPhysicsBody {
    /// A body's shape (PhysicsKit's _shapeType: a circle 1, a rectangle 2, a polygon 3, an edge 4, an edge chain 5,
    /// an edge loop 6, several bodies 7) and its properties.
    @ObjCMethod("initWithCoder:")
    func initializeBody(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        let state = body, simulated = state.simulated
        let center = SKSimulation.vector(c.point("_p0"))
        switch c.integer("_shapeType") {
        case 1: state.shape = .circle(radius: Float(c.number("_radius")), center: center)
        case 2:
            let size = c.size("_size")
            state.shape = .rectangle(size: Vector2(Float(size.width), Float(size.height)), center: center)
        case 3: state.shape = .polygon(SKPhysicsBody.path(c.array("_path")))
        case 4: state.shape = .edge(from: center, to: SKSimulation.vector(c.point("_p1")))
        case 5: state.shape = .edgeChain(SKPhysicsBody.path(c.array("_path")))
        case 6: state.shape = .edgeLoop(SKPhysicsBody.path(c.array("_path")))
        case 7: state.shape = SKPhysicsBody.compound(c)
        default: break
        }
        state.dynamic = c.bool("dynamic", true)
        simulated.affectedByGravity = c.bool("affectedByGravity", true)
        simulated.allowsRotation = c.bool("allowRotation", true)
        state.pinned = c.bool("pinned")
        // PhysicsKit's spelling.
        simulated.usesContinuousCollisionDetection = c.bool("needsContinuousCollsionDetection")
        simulated.friction = Float(c.number("friction", 0.2))
        simulated.restitution = Float(c.number("restitution", 0.2))
        simulated.linearDamping = Float(c.number("linearDamping", 0.1))
        simulated.angularDamping = Float(c.number("angularDamping", 0.1))
        simulated.density = PhysicsUnits.engineDensity(Float(c.number("density", 1)))
        let spin = Float(c.number("angularVelocity")), arm = simulated.localCenter
        simulated.angularVelocity = spin
        simulated.velocity = SKSimulation.vector(c.point("linearVelocity")) + Vector2(-spin * arm.y, spin * arm.x)
        simulated.categoryBitMask = PhysicsCategory(rawValue: c.mask("categoryBitMask", 0xFFFF_FFFF))
        simulated.collisionBitMask = PhysicsCategory(rawValue: c.mask("collisionBitMask", 0xFFFF_FFFF))
        simulated.contactTestBitMask = PhysicsCategory(rawValue: c.mask("intersectionTestBitMask", 0))
        simulated.fieldBitMask = PhysicsCategory(rawValue: c.mask("fieldBitMask", 0xFFFF_FFFF))
        return self
    }

    /// A path's points, as PhysicsKit archives one: a dictionary for each element, of its type (a move 0, a
    /// line 1) and its points.
    static func path(_ elements: [NSObject]) -> [Vector2] {
        elements.compactMap { element in
            element.as(NSDictionary.self)?.object(forKey: "points")?.as(NSArray.self)?.elements.first.map(point)
        }
    }

    private static func point(_ object: NSObject) -> Vector2 {
        SKSimulation.vector(SKCoder.numbers(of: object, count: 2, value: { CGPoint(x: $0[0], y: $0[1]) }, nsValue: { $0.skPointValue() }))
    }

    /// Several bodies' shapes, as "$0", "$1"… keys: each one's kind ("circle", "polygon"), then its radius and
    /// centre or its path (in metres).
    static func compound(_ c: SKCoder) -> PhysicsShape {
        var cursor = 0, shapes: [PhysicsShape] = []
        func next() -> NSObject? {
            defer { cursor += 1 }
            return c.object("$\(cursor)")
        }
        for _ in 0..<max(c.integer("_compoundBodyCount"), 0) {
            guard let kind = next(), kind.responds(to: "UTF8String") else { break }
            switch kind.stringValue {
            case "circle":
                let radius = next().map(point), center = next().map(point)
                shapes.append(.circle(radius: radius?.x ?? 0, center: center ?? .zero))
            case "polygon":
                shapes.append(.polygon(path(next()?.as(NSArray.self)?.elements ?? []).map { $0 * SKSimulation.meter }))
            default:
                // What follows a kind it doesn't know can't be told apart.
                return .compound(shapes)
            }
        }
        return .compound(shapes)
    }
}

@ObjCCategory("SKPhysicsWorldCoding")
extension SKPhysicsWorld {
    /// The world's gravity, its speed, and its joints, which join their bodies.
    @ObjCMethod("initWithCoder:")
    func initializeWorld(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        world.gravity = c.point("gravity", CGPoint(x: 0, y: -9.8))
        world.speed = c.number("speedMultiplier", 1)
        for joint in c.array("_joints") { addJoint(joint) }
        return self
    }
}

/// A pin joint as PhysicsKit archives one, which reads back as a joint of its own class.
@ObjCClass("PKPhysicsJointRevolute")
open class PKPhysicsJointRevolute: SKPhysicsJoint {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        let state = joint
        state.a = c.object("_bodyA")?.as(SKPhysicsBody.self)
        state.b = c.object("_bodyB")?.as(SKPhysicsBody.self)
        state.anchor = c.point("_anchor")
        state.limits = c.bool("enableLimits")
        state.lowerAngle = c.number("lowerAngleLimit")
        state.upperAngle = c.number("upperAngleLimit")
        state.frictionTorque = c.number("frictionTorque")
        return self
    }
}
