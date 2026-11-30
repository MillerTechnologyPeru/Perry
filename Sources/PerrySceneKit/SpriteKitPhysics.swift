import CPerryGeometry
import Glibc
import PerryObjCInterop

// SpriteKit's physics: bodies, contacts, joints and the world, as SpriteKit's
// API has them, simulated by Box2D (SpriteKitBox2D.swift). A body is a circle,
// a rectangle, a convex polygon or a run of edges. Lengths are points and
// speeds points a second; SpriteKit's metre is 150 points, so a body's mass is
// its density times its area in square metres, forces are newtons and
// impulses newton-seconds. Two bodies that touch, with a contact test mask
// that takes the other's category, are a contact: the world's delegate hears
// it begin and end.
//
// Not done: fields.

final class SKPhysicsBodyState: ObjectState {
    enum Shape {
        case circle(radius: CGFloat, center: CGPoint)
        case box(size: CGSize, center: CGPoint)
        /// A convex polygon's corners, which collides as its bounds.
        case polygon([CGPoint])
        case edges([(CGPoint, CGPoint)])
    }
    var shape = Shape.circle(radius: 0, center: CGPoint(x: 0, y: 0))
    var dynamic = true, affectedByGravity = true, allowsRotation = true, pinned = false, precise = false
    var velocity = CGPoint(x: 0, y: 0), force = CGPoint(x: 0, y: 0)
    var angularVelocity: CGFloat = 0, torque: CGFloat = 0
    var mass: CGFloat = 1, friction: CGFloat = 0.2, restitution: CGFloat = 0.2, linearDamping: CGFloat = 0.1, angularDamping: CGFloat = 0.1
    var categoryBitMask: UInt32 = 0xFFFF_FFFF, collisionBitMask: UInt32 = 0xFFFF_FFFF, contactTestBitMask: UInt32 = 0, fieldBitMask: UInt32 = 0xFFFF_FFFF
    /// Whether it has come to rest, or been told it has.
    var resting = false
    /// The node the body is on; not retained.
    var node: UnsafeMutableRawPointer?
    /// The joints it is in, which its world retains; not retained.
    var joints: [UnsafeMutableRawPointer] = []

    var isEdges: Bool {
        if case .edges = shape { return true }
        return false
    }

    var area: CGFloat {
        switch shape {
        case .circle(let radius, _): return CGFloat.pi * radius * radius
        case .box(let size, _): return size.width * size.height
        case .polygon(let points): return abs(Self.signedArea(points))
        case .edges: return 0
        }
    }

    /// The centre of its mass, from its node's origin.
    var centroid: CGPoint {
        switch shape {
        case .circle(_, let center), .box(_, let center): return center
        case .polygon(let points):
            let twice = Self.signedArea(points) * 2
            guard abs(twice) > 0, !points.isEmpty else { return .zero }
            var x: CGFloat = 0, y: CGFloat = 0
            for (i, a) in points.enumerated() {
                let b = points[(i + 1) % points.count], cross = a.x * b.y - b.x * a.y
                x += (a.x + b.x) * cross
                y += (a.y + b.y) * cross
            }
            return CGPoint(x: x / (3 * twice), y: y / (3 * twice))
        case .edges: return .zero
        }
    }

    /// The shoelace's area, positive counterclockwise.
    static func signedArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count > 2 else { return 0 }
        var sum: CGFloat = 0
        for (i, a) in points.enumerated() {
            let b = points[(i + 1) % points.count]
            sum += a.x * b.y - b.x * a.y
        }
        return sum / 2
    }
}

@ObjCClass("SKPhysicsBody")
open class SKPhysicsBody: NSObject {
    static let states = StateTable<SKPhysicsBodyState>()
    var body: SKPhysicsBodyState { SKPhysicsBody.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKPhysicsBody.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKPhysicsBody.objCClass.pointer)
    }

    private static func make(_ cls: ObjCClass, _ shape: SKPhysicsBodyState.Shape) -> SKPhysicsBody {
        let made = cls.object.allocated().unsafeCast(to: SKPhysicsBody.self)
        let state = made.body
        state.shape = shape
        if state.isEdges { state.dynamic = false }
        state.mass = max(state.area / 22500, 0.0001)
        return made
    }

    private static func edges(of path: UnsafeMutableRawPointer?, closing: Bool) -> SKPhysicsBodyState.Shape {
        var segments: [(CGPoint, CGPoint)] = []
        for polygon in path.map({ SKRenderer.polygons(of: $0) }) ?? [] where polygon.points.count > 1 {
            for index in 1..<polygon.points.count { segments.append((polygon.points[index - 1], polygon.points[index])) }
            if closing || polygon.closed, let first = polygon.points.first, let last = polygon.points.last, first != last { segments.append((last, first)) }
        }
        return .edges(segments)
    }

    @ObjCClassMethod("bodyWithCircleOfRadius:")
    static func body(_ cls: ObjCClass, circleOfRadius radius: CGFloat) -> SKPhysicsBody { make(cls, .circle(radius: radius, center: CGPoint(x: 0, y: 0))) }
    @ObjCClassMethod("bodyWithCircleOfRadius:center:")
    static func body(_ cls: ObjCClass, circleOfRadius radius: CGFloat, center: CGPoint) -> SKPhysicsBody { make(cls, .circle(radius: radius, center: center)) }
    @ObjCClassMethod("bodyWithRectangleOfSize:")
    static func body(_ cls: ObjCClass, rectangleOfSize size: CGSize) -> SKPhysicsBody { make(cls, .box(size: size, center: CGPoint(x: 0, y: 0))) }
    @ObjCClassMethod("bodyWithRectangleOfSize:center:")
    static func body(_ cls: ObjCClass, rectangleOfSize size: CGSize, center: CGPoint) -> SKPhysicsBody { make(cls, .box(size: size, center: center)) }
    /// A texture's body is its bounds.
    @ObjCClassMethod("bodyWithTexture:size:")
    static func body(_ cls: ObjCClass, texture: SKTexture?, size: CGSize) -> SKPhysicsBody { make(cls, .box(size: size, center: CGPoint(x: 0, y: 0))) }
    @ObjCClassMethod("bodyWithTexture:alphaThreshold:size:")
    static func body(_ cls: ObjCClass, texture: SKTexture?, alphaThreshold: Float, size: CGSize) -> SKPhysicsBody {
        make(cls, .box(size: size, center: CGPoint(x: 0, y: 0)))
    }
    /// A polygon's body: its first subpath's corners.
    @ObjCClassMethod("bodyWithPolygonFromPath:")
    static func body(_ cls: ObjCClass, polygonFromPath path: UnsafeMutableRawPointer?) -> SKPhysicsBody {
        var points = path.map { SKRenderer.polygons(of: $0) }?.first { $0.points.count > 2 }?.points ?? []
        if points.count > 1, points.first == points.last { points.removeLast() }
        return make(cls, .polygon(points))
    }
    @ObjCClassMethod("bodyWithEdgeLoopFromRect:")
    static func body(_ cls: ObjCClass, edgeLoopFromRect rect: CGRect) -> SKPhysicsBody {
        let a = CGPoint(x: rect.minX, y: rect.minY), b = CGPoint(x: rect.maxX, y: rect.minY)
        let c = CGPoint(x: rect.maxX, y: rect.maxY), d = CGPoint(x: rect.minX, y: rect.maxY)
        return make(cls, .edges([(a, b), (b, c), (c, d), (d, a)]))
    }
    @ObjCClassMethod("bodyWithEdgeFromPoint:toPoint:")
    static func body(_ cls: ObjCClass, edgeFrom a: CGPoint, to b: CGPoint) -> SKPhysicsBody { make(cls, .edges([(a, b)])) }
    @ObjCClassMethod("bodyWithEdgeChainFromPath:")
    static func body(_ cls: ObjCClass, edgeChainFromPath path: UnsafeMutableRawPointer?) -> SKPhysicsBody { make(cls, edges(of: path, closing: false)) }
    @ObjCClassMethod("bodyWithEdgeLoopFromPath:")
    static func body(_ cls: ObjCClass, edgeLoopFromPath path: UnsafeMutableRawPointer?) -> SKPhysicsBody { make(cls, edges(of: path, closing: true)) }
    /// Several bodies as one: the first of them.
    @ObjCClassMethod("bodyWithBodies:")
    static func body(_ cls: ObjCClass, bodies: NSArray?) -> SKPhysicsBody {
        guard let first = bodies?.elements.first, first.is(SKPhysicsBody.self) else { return make(cls, .circle(radius: 0, center: CGPoint(x: 0, y: 0))) }
        return make(cls, first.unsafeCast(to: SKPhysicsBody.self).body.shape)
    }

    @ObjCMethod("isDynamic") func isDynamic() -> Bool { body.dynamic }
    @ObjCMethod("setDynamic:") func setDynamic(_ dynamic: Bool) { body.dynamic = dynamic && !body.isEdges }
    @ObjCMethod("affectedByGravity") func affectedByGravity() -> Bool { body.affectedByGravity }
    @ObjCMethod("setAffectedByGravity:") func setAffectedByGravity(_ affected: Bool) { body.affectedByGravity = affected }
    @ObjCMethod("allowsRotation") func allowsRotation() -> Bool { body.allowsRotation }
    @ObjCMethod("setAllowsRotation:") func setAllowsRotation(_ allows: Bool) { body.allowsRotation = allows }
    @ObjCMethod("pinned") func pinned() -> Bool { body.pinned }
    @ObjCMethod("setPinned:") func setPinned(_ pinned: Bool) { body.pinned = pinned }
    @ObjCMethod("usesPreciseCollisionDetection") func usesPreciseCollisionDetection() -> Bool { body.precise }
    @ObjCMethod("setUsesPreciseCollisionDetection:") func setUsesPreciseCollisionDetection(_ precise: Bool) { body.precise = precise }
    @ObjCMethod("isResting") func isResting() -> Bool { body.resting }
    @ObjCMethod("setResting:")
    func setResting(_ resting: Bool) {
        body.resting = resting
        if resting { body.velocity = CGPoint(x: 0, y: 0); body.angularVelocity = 0 }
    }
    @ObjCMethod("velocity") func velocity() -> CGPoint { body.velocity }
    @ObjCMethod("setVelocity:") func setVelocity(_ velocity: CGPoint) { body.velocity = velocity }
    @ObjCMethod("angularVelocity") func angularVelocity() -> CGFloat { body.angularVelocity }
    @ObjCMethod("setAngularVelocity:") func setAngularVelocity(_ velocity: CGFloat) { body.angularVelocity = velocity }
    @ObjCMethod("mass") func mass() -> CGFloat { body.mass }
    @ObjCMethod("setMass:") func setMass(_ mass: CGFloat) { body.mass = max(mass, 0.0001) }
    @ObjCMethod("density") func density() -> CGFloat { body.area > 0 ? body.mass / (body.area / 22500) : 1 }
    @ObjCMethod("setDensity:") func setDensity(_ density: CGFloat) { body.mass = max(density * body.area / 22500, 0.0001) }
    @ObjCMethod("area") func area() -> CGFloat { body.area / 22500 }
    @ObjCMethod("friction") func friction() -> CGFloat { body.friction }
    @ObjCMethod("setFriction:") func setFriction(_ friction: CGFloat) { body.friction = friction }
    @ObjCMethod("restitution") func restitution() -> CGFloat { body.restitution }
    @ObjCMethod("setRestitution:") func setRestitution(_ restitution: CGFloat) { body.restitution = restitution }
    @ObjCMethod("linearDamping") func linearDamping() -> CGFloat { body.linearDamping }
    @ObjCMethod("setLinearDamping:") func setLinearDamping(_ damping: CGFloat) { body.linearDamping = damping }
    @ObjCMethod("angularDamping") func angularDamping() -> CGFloat { body.angularDamping }
    @ObjCMethod("setAngularDamping:") func setAngularDamping(_ damping: CGFloat) { body.angularDamping = damping }
    @ObjCMethod("categoryBitMask") func categoryBitMask() -> UInt32 { body.categoryBitMask }
    @ObjCMethod("setCategoryBitMask:") func setCategoryBitMask(_ mask: UInt32) { body.categoryBitMask = mask }
    @ObjCMethod("collisionBitMask") func collisionBitMask() -> UInt32 { body.collisionBitMask }
    @ObjCMethod("setCollisionBitMask:") func setCollisionBitMask(_ mask: UInt32) { body.collisionBitMask = mask }
    @ObjCMethod("contactTestBitMask") func contactTestBitMask() -> UInt32 { body.contactTestBitMask }
    @ObjCMethod("setContactTestBitMask:") func setContactTestBitMask(_ mask: UInt32) { body.contactTestBitMask = mask }
    @ObjCMethod("fieldBitMask") func fieldBitMask() -> UInt32 { body.fieldBitMask }
    @ObjCMethod("setFieldBitMask:") func setFieldBitMask(_ mask: UInt32) { body.fieldBitMask = mask }
    @ObjCMethod("node") func node() -> SKNode? { body.node.map { SKNode(objcObject: $0, ownership: .retain) } }
    @ObjCMethod("joints") func joints() -> NSObject { NSMutableArray.of(body.joints.map { NSObject($0) }) }
    @ObjCMethod("allContactedBodies") func allContactedBodies() -> NSObject {
        guard let world = node()?.scene()?.node.physicsWorld else { return NSMutableArray.of([]) }
        return NSMutableArray.of(world.world.touching.values.compactMap { pair in
            pair.a.objcObject == objcObject ? pair.b : pair.b.objcObject == objcObject ? pair.a : nil
        })
    }

    /// Newton-seconds: the body's speed changes by the impulse over its mass, in metres of 150 points.
    @ObjCMethod("applyImpulse:")
    func applyImpulse(_ impulse: CGPoint) {
        if SKBox2D.apply(self, impulse: impulse, at: nil) { return }
        body.velocity = CGPoint(x: body.velocity.x + impulse.x / body.mass * 150, y: body.velocity.y + impulse.y / body.mass * 150)
    }
    @ObjCMethod("applyImpulse:atPoint:") func applyImpulse(_ impulse: CGPoint, at point: CGPoint) {
        if SKBox2D.apply(self, impulse: impulse, at: point) { return }
        applyImpulse(impulse)
    }
    /// Newtons, through the next step.
    @ObjCMethod("applyForce:") func applyForce(_ force: CGPoint) { body.force = CGPoint(x: body.force.x + force.x, y: body.force.y + force.y) }
    @ObjCMethod("applyForce:atPoint:") func applyForce(_ force: CGPoint, at point: CGPoint) {
        if SKBox2D.apply(self, force: force, at: point) { return }
        applyForce(force)
    }
    @ObjCMethod("applyAngularImpulse:")
    func applyAngularImpulse(_ impulse: CGFloat) {
        if SKBox2D.apply(self, angularImpulse: impulse) { return }
        // A disc's moment of inertia, of the body's mass and area, before Box2D has the body.
        let moment = max(body.mass * body.area / 22500 / (2 * .pi), 0.000001)
        body.angularVelocity += impulse / moment
    }
    /// Newton-metres, through the next step.
    @ObjCMethod("applyTorque:") func applyTorque(_ torque: CGFloat) { body.torque += torque }
}

// MARK: - Contacts and joints

final class SKPhysicsContactState: ObjectState {
    var a: SKPhysicsBody?, b: SKPhysicsBody?
    var point = CGPoint(x: 0, y: 0), normal = CGPoint(x: 0, y: 0)
    var impulse: CGFloat = 0
}

@ObjCClass("SKPhysicsContact")
open class SKPhysicsContact: NSObject {
    static let states = StateTable<SKPhysicsContactState>()
    var contact: SKPhysicsContactState { SKPhysicsContact.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKPhysicsContact.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKPhysicsContact.objCClass.pointer)
    }

    @ObjCMethod("bodyA") func bodyA() -> SKPhysicsBody? { contact.a }
    @ObjCMethod("bodyB") func bodyB() -> SKPhysicsBody? { contact.b }
    @ObjCMethod("contactPoint") func contactPoint() -> CGPoint { contact.point }
    @ObjCMethod("contactNormal") func contactNormal() -> CGPoint { contact.normal }
    @ObjCMethod("collisionImpulse") func collisionImpulse() -> CGFloat { contact.impulse }
}

final class SKPhysicsJointState: ObjectState {
    enum Kind { case pin, fixed, sliding, spring, limit }
    var kind = Kind.pin
    var a: SKPhysicsBody?, b: SKPhysicsBody?
    /// Where it joins them, in the scene: a spring's and a limit's at each end.
    var anchor = CGPoint(x: 0, y: 0), anchorB = CGPoint(x: 0, y: 0)
    /// A pin's: whether its angle is limited, and to what, the torque that resists its turning and the speed it
    /// turns at.
    var limits = false
    var lowerAngle: CGFloat = 0, upperAngle: CGFloat = 0, frictionTorque: CGFloat = 0, rotationSpeed: CGFloat = 0
    /// A sliding joint's: the way it slides, and how far either way when limited.
    var axis = CGPoint(x: 1, y: 0)
    var lowerDistance: CGFloat = 0, upperDistance: CGFloat = 0
    /// A spring's: its damping and frequency.
    var damping: CGFloat = 0, frequency: CGFloat = 0
    /// A limit's: how far apart its ends may be.
    var maxLength: CGFloat = 0
}

/// Joints are kept, and hold nothing.
@ObjCClass("SKPhysicsJoint")
open class SKPhysicsJoint: NSObject {
    static let states = StateTable<SKPhysicsJointState>()
    var joint: SKPhysicsJointState { SKPhysicsJoint.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKPhysicsJoint.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKPhysicsJoint.objCClass.pointer)
    }

    @ObjCMethod("bodyA") func bodyA() -> SKPhysicsBody? { joint.a }
    @ObjCMethod("setBodyA:") func setBodyA(_ body: SKPhysicsBody?) { joint.a = body }
    @ObjCMethod("bodyB") func bodyB() -> SKPhysicsBody? { joint.b }
    @ObjCMethod("setBodyB:") func setBodyB(_ body: SKPhysicsBody?) { joint.b = body }
}

extension SKPhysicsJoint {
    static func make(_ cls: ObjCClass, _ kind: SKPhysicsJointState.Kind, _ a: SKPhysicsBody?, _ b: SKPhysicsBody?, _ anchor: CGPoint,
                     _ anchorB: CGPoint? = nil) -> SKPhysicsJoint {
        let made = cls.object.allocated().unsafeCast(to: SKPhysicsJoint.self)
        let state = made.joint
        (state.kind, state.a, state.b, state.anchor, state.anchorB) = (kind, a, b, anchor, anchorB ?? anchor)
        return made
    }

    /// What the joint pulls its second body by, and turns it by, in its last step.
    @ObjCMethod("reactionForce") func reactionForce() -> CGPoint { SKBox2D.reaction(of: self).force }
    @ObjCMethod("reactionTorque") func reactionTorque() -> CGFloat { SKBox2D.reaction(of: self).torque }
}

/// Two bodies turning about a point of both.
@ObjCClass("SKPhysicsJointPin")
open class SKPhysicsJointPin: SKPhysicsJoint {
    @ObjCClassMethod("jointWithBodyA:bodyB:anchor:")
    static func joint(_ cls: ObjCClass, bodyA: SKPhysicsBody?, bodyB: SKPhysicsBody?, anchor: CGPoint) -> SKPhysicsJoint {
        make(cls, .pin, bodyA, bodyB, anchor)
    }

    @ObjCMethod("shouldEnableLimits") func shouldEnableLimits() -> Bool { joint.limits }
    @ObjCMethod("setShouldEnableLimits:") func setShouldEnableLimits(_ enable: Bool) { joint.limits = enable }
    @ObjCMethod("lowerAngleLimit") func lowerAngleLimit() -> CGFloat { joint.lowerAngle }
    @ObjCMethod("setLowerAngleLimit:") func setLowerAngleLimit(_ angle: CGFloat) { joint.lowerAngle = angle }
    @ObjCMethod("upperAngleLimit") func upperAngleLimit() -> CGFloat { joint.upperAngle }
    @ObjCMethod("setUpperAngleLimit:") func setUpperAngleLimit(_ angle: CGFloat) { joint.upperAngle = angle }
    @ObjCMethod("frictionTorque") func frictionTorque() -> CGFloat { joint.frictionTorque }
    @ObjCMethod("setFrictionTorque:") func setFrictionTorque(_ torque: CGFloat) { joint.frictionTorque = torque }
    @ObjCMethod("rotationSpeed") func rotationSpeed() -> CGFloat { joint.rotationSpeed }
    @ObjCMethod("setRotationSpeed:") func setRotationSpeed(_ speed: CGFloat) { joint.rotationSpeed = speed }
}

/// Two bodies held as they are.
@ObjCClass("SKPhysicsJointFixed")
open class SKPhysicsJointFixed: SKPhysicsJoint {
    @ObjCClassMethod("jointWithBodyA:bodyB:anchor:")
    static func joint(_ cls: ObjCClass, bodyA: SKPhysicsBody?, bodyB: SKPhysicsBody?, anchor: CGPoint) -> SKPhysicsJoint {
        make(cls, .fixed, bodyA, bodyB, anchor)
    }
}

/// Two bodies that slide along a line, and do not turn.
@ObjCClass("SKPhysicsJointSliding")
open class SKPhysicsJointSliding: SKPhysicsJoint {
    @ObjCClassMethod("jointWithBodyA:bodyB:anchor:axis:")
    static func joint(_ cls: ObjCClass, bodyA: SKPhysicsBody?, bodyB: SKPhysicsBody?, anchor: CGPoint, axis: CGPoint) -> SKPhysicsJoint {
        let made = make(cls, .sliding, bodyA, bodyB, anchor)
        made.joint.axis = axis
        return made
    }

    @ObjCMethod("shouldEnableLimits") func shouldEnableLimits() -> Bool { joint.limits }
    @ObjCMethod("setShouldEnableLimits:") func setShouldEnableLimits(_ enable: Bool) { joint.limits = enable }
    @ObjCMethod("lowerDistanceLimit") func lowerDistanceLimit() -> CGFloat { joint.lowerDistance }
    @ObjCMethod("setLowerDistanceLimit:") func setLowerDistanceLimit(_ distance: CGFloat) { joint.lowerDistance = distance }
    @ObjCMethod("upperDistanceLimit") func upperDistanceLimit() -> CGFloat { joint.upperDistance }
    @ObjCMethod("setUpperDistanceLimit:") func setUpperDistanceLimit(_ distance: CGFloat) { joint.upperDistance = distance }
}

/// Two bodies a spring holds apart at the distance their anchors were.
@ObjCClass("SKPhysicsJointSpring")
open class SKPhysicsJointSpring: SKPhysicsJoint {
    @ObjCClassMethod("jointWithBodyA:bodyB:anchorA:anchorB:")
    static func joint(_ cls: ObjCClass, bodyA: SKPhysicsBody?, bodyB: SKPhysicsBody?, anchorA: CGPoint, anchorB: CGPoint) -> SKPhysicsJoint {
        make(cls, .spring, bodyA, bodyB, anchorA, anchorB)
    }

    @ObjCMethod("damping") func damping() -> CGFloat { joint.damping }
    @ObjCMethod("setDamping:") func setDamping(_ damping: CGFloat) { joint.damping = damping }
    @ObjCMethod("frequency") func frequency() -> CGFloat { joint.frequency }
    @ObjCMethod("setFrequency:") func setFrequency(_ frequency: CGFloat) { joint.frequency = frequency }
}

/// Two bodies no further apart than a rope between their anchors lets them be.
@ObjCClass("SKPhysicsJointLimit")
open class SKPhysicsJointLimit: SKPhysicsJoint {
    @ObjCClassMethod("jointWithBodyA:bodyB:anchorA:anchorB:")
    static func joint(_ cls: ObjCClass, bodyA: SKPhysicsBody?, bodyB: SKPhysicsBody?, anchorA: CGPoint, anchorB: CGPoint) -> SKPhysicsJoint {
        let made = make(cls, .limit, bodyA, bodyB, anchorA, anchorB)
        made.joint.maxLength = ((anchorB.x - anchorA.x) * (anchorB.x - anchorA.x) + (anchorB.y - anchorA.y) * (anchorB.y - anchorA.y)).squareRoot()
        return made
    }

    @ObjCMethod("maxLength") func maxLength() -> CGFloat { joint.maxLength }
    @ObjCMethod("setMaxLength:") func setMaxLength(_ length: CGFloat) { joint.maxLength = length }
}

// MARK: - The world

final class SKPhysicsWorldState: ObjectState {
    var gravity = CGPoint(x: 0, y: -9.8)
    var speed: CGFloat = 1
    /// Not retained.
    var contactDelegate: UnsafeMutableRawPointer?
    var joints: [NSObject] = []
    /// The pairs of bodies touching, by the two bodies' addresses.
    var touching: [String: (a: SKPhysicsBody, b: SKPhysicsBody)] = [:]
    /// Box2D's world, made at the first step (SpriteKitBox2D.swift).
    var box2D: SKBox2DWorld?
}

@ObjCClass("SKPhysicsWorld")
open class SKPhysicsWorld: NSObject {
    static let states = StateTable<SKPhysicsWorldState>()
    var world: SKPhysicsWorldState { SKPhysicsWorld.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKPhysicsWorld.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKPhysicsWorld.objCClass.pointer)
    }

    @ObjCMethod("gravity") func gravity() -> CGPoint { world.gravity }
    @ObjCMethod("setGravity:") func setGravity(_ gravity: CGPoint) { world.gravity = gravity }
    @ObjCMethod("speed") func speed() -> CGFloat { world.speed }
    @ObjCMethod("setSpeed:") func setSpeed(_ speed: CGFloat) { world.speed = speed }
    @ObjCMethod("contactDelegate") func contactDelegate() -> NSObject? { world.contactDelegate.map { NSObject($0) } }
    @ObjCMethod("setContactDelegate:") func setContactDelegate(_ delegate: NSObject?) { world.contactDelegate = delegate?.objcObject }
    /// A joint joins its bodies here, which list it among theirs.
    @ObjCMethod("addJoint:")
    func addJoint(_ joint: NSObject) {
        guard !world.joints.contains(where: { $0.objcObject == joint.objcObject }) else { return }
        world.joints.append(joint)
        guard joint.is(SKPhysicsJoint.self) else { return }
        let state = joint.unsafeCast(to: SKPhysicsJoint.self).joint
        for body in [state.a, state.b].compactMap({ $0 }) where !body.body.joints.contains(joint.objcObject) {
            body.body.joints.append(joint.objcObject)
        }
    }

    @ObjCMethod("removeJoint:")
    func removeJoint(_ joint: NSObject) {
        world.joints.removeAll { $0.objcObject == joint.objcObject }
        guard joint.is(SKPhysicsJoint.self) else { return }
        let state = joint.unsafeCast(to: SKPhysicsJoint.self).joint
        for body in [state.a, state.b].compactMap({ $0 }) { body.body.joints.removeAll { $0 == joint.objcObject } }
    }

    @ObjCMethod("removeAllJoints") func removeAllJoints() { for joint in world.joints { removeJoint(joint) } }
}

extension NSObject {
    @ObjCMethod("didBeginContact:") func skSendDidBeginContact(_ contact: SKPhysicsContact)
    @ObjCMethod("didEndContact:") func skSendDidEndContact(_ contact: SKPhysicsContact)
}
