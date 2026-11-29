import CPerryGeometry
import Glibc
import PerryObjCInterop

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
        let state = body
        let center = c.point("_p0")
        switch c.integer("_shapeType") {
        case 1: state.shape = .circle(radius: c.number("_radius"), center: center)
        case 2: state.shape = .box(size: c.size("_size"), center: center)
        case 3: state.shape = .polygon(SKPhysicsBody.closed(SKPhysicsBody.path(c.array("_path"))))
        case 4: state.shape = .edges([(center, c.point("_p1"))])
        case 5: state.shape = .edges(SKPhysicsBody.segments(SKPhysicsBody.path(c.array("_path")), closing: false))
        case 6: state.shape = .edges(SKPhysicsBody.segments(SKPhysicsBody.closed(SKPhysicsBody.path(c.array("_path"))), closing: true))
        case 7: state.shape = SKPhysicsBody.compound(c)
        default: break
        }
        state.dynamic = c.bool("dynamic", true)
        state.affectedByGravity = c.bool("affectedByGravity", true)
        state.allowsRotation = c.bool("allowRotation", true)
        state.pinned = c.bool("pinned")
        // PhysicsKit's spelling.
        state.precise = c.bool("needsContinuousCollsionDetection")
        state.friction = c.number("friction", 0.2)
        state.restitution = c.number("restitution", 0.2)
        state.linearDamping = c.number("linearDamping", 0.1)
        state.angularDamping = c.number("angularDamping", 0.1)
        state.mass = max(c.number("density", 1) * state.area / 22500, 0.0001)
        state.angularVelocity = c.number("angularVelocity")
        let velocity = c.point("linearVelocity"), arm = state.centroid
        state.velocity = CGPoint(x: velocity.x - state.angularVelocity * arm.y, y: velocity.y + state.angularVelocity * arm.x)
        state.categoryBitMask = c.mask("categoryBitMask", 0xFFFF_FFFF)
        state.collisionBitMask = c.mask("collisionBitMask", 0xFFFF_FFFF)
        state.contactTestBitMask = c.mask("intersectionTestBitMask", 0)
        state.fieldBitMask = c.mask("fieldBitMask", 0xFFFF_FFFF)
        return self
    }

    /// A path's points, as PhysicsKit archives one: a dictionary for each element, of its type (a move 0, a
    /// line 1) and its points.
    static func path(_ elements: [NSObject]) -> [CGPoint] {
        elements.compactMap { element -> CGPoint? in
            guard let fields = element.as(NSDictionary.self), let point = fields.object(forKey: "points")?.as(NSArray.self)?.elements.first else {
                return nil
            }
            return SKCoder.numbers(of: point, count: 2, value: { CGPoint(x: $0[0], y: $0[1]) }, nsValue: { $0.skPointValue() })
        }
    }

    /// A closed path's points without the last, its first again.
    static func closed(_ points: [CGPoint]) -> [CGPoint] {
        points.count > 1 && points.first == points.last ? Array(points.dropLast()) : points
    }

    static func segments(_ points: [CGPoint], closing: Bool) -> [(CGPoint, CGPoint)] {
        guard points.count > 1 else { return [] }
        var segments = (1..<points.count).map { (points[$0 - 1], points[$0]) }
        if closing, let first = points.first, let last = points.last, first != last { segments.append((last, first)) }
        return segments
    }

    /// Several bodies' shapes, as "$0", "$1"… keys: each one's kind ("circle", "polygon"), then its radius and
    /// centre or its path (in metres). The body is the first of them, as one made of bodies is here.
    static func compound(_ c: SKCoder) -> SKPhysicsBodyState.Shape {
        var cursor = 0
        func next() -> NSObject? {
            defer { cursor += 1 }
            return c.object("$\(cursor)")
        }
        guard c.integer("_compoundBodyCount") > 0, let kind = next(), kind.responds(to: "UTF8String") else {
            return .circle(radius: 0, center: .zero)
        }
        switch kind.stringValue {
        case "circle":
            let radius = next().map { SKCoder.numbers(of: $0, count: 2, value: { CGPoint(x: $0[0], y: $0[1]) }, nsValue: { $0.skPointValue() }) }
            let center = next().map { SKCoder.numbers(of: $0, count: 2, value: { CGPoint(x: $0[0], y: $0[1]) }, nsValue: { $0.skPointValue() }) }
            return .circle(radius: radius?.x ?? 0, center: center ?? .zero)
        case "polygon":
            let points = closed(path(next()?.as(NSArray.self)?.elements ?? [])).map { CGPoint(x: $0.x * 150, y: $0.y * 150) }
            return .polygon(points)
        default:
            return .circle(radius: 0, center: .zero)
        }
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
