import CPerryGeometry
import Glibc
import PerryObjCInterop
import SpriteCore
import SpriteKitPrivate
import SpritePhysics

// SpriteKit's physics: bodies, contacts, joints and the world, as SpriteKit's
// API has them, simulated by swift-sprite (SpriteKitSimulation.swift). A body is
// a circle, a rectangle, a convex polygon, a run of edges or several of these.
// Lengths are points and speeds points a second; SpriteKit's metre is 150
// points, so a body's mass is its density times its area in square metres, and
// gravity and torques are in metres; forces and impulses are in points, as
// SpriteKit's are. What a body hits moves it
// when its collision mask takes the other's category. Two bodies that touch,
// with a contact test mask that takes the other's category, are a contact: the
// world's delegate hears it begin and end.
//
// Not done: fields.

final class SKPhysicsBodyState: ObjectState {
    /// The body in swift-sprite's world, whose owner this is.
    let simulated = PhysicsBody(circleOfRadius: 0)
    /// The body as it was made.
    var shape = PhysicsShape.circle(radius: 0) {
        didSet {
            fit()
            simulated.isDynamic = dynamic && simulated.area > 0
        }
    }
    /// Whether it is to move; one of edges, or of no area, doesn't, though it says it is.
    var dynamic = true { didSet { simulated.isDynamic = dynamic && simulated.area > 0 } }
    /// How much larger its node is in the scene than its own scale was when it got the body: the body grows with it,
    /// as does its mass, and keeps its density.
    var scale = CGPoint(x: 1, y: 1) { didSet { if scale != oldValue { fit() } } }
    /// Its node's own scale when it got the body.
    var fitted = CGPoint(x: 1, y: 1)
    var pinned = false
    /// The joint of a pinned body to its parent's, and whether it may turn on it.
    var parentPin: (joint: PhysicsJoint, turns: Bool)?
    /// Where its node was in the scene when last put there, or the body there.
    var placed: (position: CGPoint, rotation: CGFloat)?
    /// Forces and torque for its next frame.
    var forces: [(force: Vector2, point: Vector2?)] = []
    var torque: Float = 0
    /// The body's object; not retained.
    var object: UnsafeMutableRawPointer?
    /// The node the body is on; not retained.
    var node: UnsafeMutableRawPointer?
    /// The joints it is in, which its world retains; not retained.
    var joints: [UnsafeMutableRawPointer] = []

    required init() {
        simulated.owner = self
        simulated.density = PhysicsUnits.engineDensity(1)
    }

    private func fit() { simulated.shape = shape.scaled(by: SKSimulation.vector(scale)) }
}

@ObjCClass("SKPhysicsBody")
open class SKPhysicsBody: NSObject {
    static let states = StateTable<SKPhysicsBodyState>()
    var body: SKPhysicsBodyState {
        let state = SKPhysicsBody.states[objcObject]
        state.object = objcObject
        return state
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKPhysicsBody.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKPhysicsBody.objCClass.pointer)
    }

    private static func make(_ cls: ObjCClass, _ shape: PhysicsShape) -> SKPhysicsBody {
        let made = cls.object.allocated().unsafeCast(to: SKPhysicsBody.self)
        made.body.shape = shape
        return made
    }

    private static func edges(of path: UnsafeMutableRawPointer?, closing: Bool) -> PhysicsShape {
        .compound((path.map { SKRenderer.polygons(of: $0) } ?? []).filter { $0.points.count > 1 }.map { polygon in
            let points = polygon.points.map(SKSimulation.vector)
            return closing || polygon.closed ? .edgeLoop(points) : .edgeChain(points)
        })
    }

    /// The solid part of a texture's picture, by its alpha; its bounds without any, or a picture.
    private static func outline(of texture: SKTexture?, alphaThreshold: Float, size: CGSize) -> PhysicsShape {
        let size = Vector2(Float(size.width), Float(size.height))
        return texture?.state.pixels().flatMap { PhysicsShape(outlineOf: $0, alphaThreshold: alphaThreshold, size: size) } ?? .rectangle(size: size)
    }

    @ObjCClassMethod("bodyWithCircleOfRadius:")
    static func body(_ cls: ObjCClass, circleOfRadius radius: CGFloat) -> SKPhysicsBody { make(cls, .circle(radius: Float(radius))) }
    @ObjCClassMethod("bodyWithCircleOfRadius:center:")
    static func body(_ cls: ObjCClass, circleOfRadius radius: CGFloat, center: CGPoint) -> SKPhysicsBody {
        make(cls, .circle(radius: Float(radius), center: SKSimulation.vector(center)))
    }
    @ObjCClassMethod("bodyWithRectangleOfSize:")
    static func body(_ cls: ObjCClass, rectangleOfSize size: CGSize) -> SKPhysicsBody { body(cls, rectangleOfSize: size, center: .zero) }
    @ObjCClassMethod("bodyWithRectangleOfSize:center:")
    static func body(_ cls: ObjCClass, rectangleOfSize size: CGSize, center: CGPoint) -> SKPhysicsBody {
        make(cls, .rectangle(size: Vector2(Float(size.width), Float(size.height)), center: SKSimulation.vector(center)))
    }
    @ObjCClassMethod("bodyWithTexture:size:")
    static func body(_ cls: ObjCClass, texture: SKTexture?, size: CGSize) -> SKPhysicsBody { make(cls, outline(of: texture, alphaThreshold: 0, size: size)) }
    @ObjCClassMethod("bodyWithTexture:alphaThreshold:size:")
    static func body(_ cls: ObjCClass, texture: SKTexture?, alphaThreshold: Float, size: CGSize) -> SKPhysicsBody {
        make(cls, outline(of: texture, alphaThreshold: alphaThreshold, size: size))
    }
    /// A polygon's body: its first subpath's corners.
    @ObjCClassMethod("bodyWithPolygonFromPath:")
    static func body(_ cls: ObjCClass, polygonFromPath path: UnsafeMutableRawPointer?) -> SKPhysicsBody {
        let points = path.map { SKRenderer.polygons(of: $0) }?.first { $0.points.count > 2 }?.points ?? []
        return make(cls, .polygon(points.map(SKSimulation.vector)))
    }
    @ObjCClassMethod("bodyWithEdgeLoopFromRect:")
    static func body(_ cls: ObjCClass, edgeLoopFromRect rect: CGRect) -> SKPhysicsBody {
        make(cls, .edgeLoop(rect: Rect(x: Float(rect.minX), y: Float(rect.minY), width: Float(rect.width), height: Float(rect.height))))
    }
    @ObjCClassMethod("bodyWithEdgeFromPoint:toPoint:")
    static func body(_ cls: ObjCClass, edgeFrom a: CGPoint, to b: CGPoint) -> SKPhysicsBody {
        make(cls, .edge(from: SKSimulation.vector(a), to: SKSimulation.vector(b)))
    }
    @ObjCClassMethod("bodyWithEdgeChainFromPath:")
    static func body(_ cls: ObjCClass, edgeChainFromPath path: UnsafeMutableRawPointer?) -> SKPhysicsBody { make(cls, edges(of: path, closing: false)) }
    @ObjCClassMethod("bodyWithEdgeLoopFromPath:")
    static func body(_ cls: ObjCClass, edgeLoopFromPath path: UnsafeMutableRawPointer?) -> SKPhysicsBody { make(cls, edges(of: path, closing: true)) }
    /// Several bodies as one, of all their shapes and the first one's density; otherwise as a new body is.
    @ObjCClassMethod("bodyWithBodies:")
    static func body(_ cls: ObjCClass, bodies: NSArray?) -> SKPhysicsBody {
        let parts = (bodies?.elements ?? []).filter { $0.is(SKPhysicsBody.self) }.map { $0.unsafeCast(to: SKPhysicsBody.self).body }
        let made = make(cls, .compound(parts.map(\.shape)))
        if let first = parts.first { made.body.simulated.density = first.simulated.density }
        return made
    }

    @ObjCMethod("isDynamic") func isDynamic() -> Bool { body.dynamic }
    @ObjCMethod("setDynamic:") func setDynamic(_ dynamic: Bool) { body.dynamic = dynamic }
    @ObjCMethod("affectedByGravity") func affectedByGravity() -> Bool { body.simulated.affectedByGravity }
    @ObjCMethod("setAffectedByGravity:") func setAffectedByGravity(_ affected: Bool) { body.simulated.affectedByGravity = affected }
    @ObjCMethod("allowsRotation") func allowsRotation() -> Bool { body.simulated.allowsRotation }
    @ObjCMethod("setAllowsRotation:") func setAllowsRotation(_ allows: Bool) { body.simulated.allowsRotation = allows }
    @ObjCMethod("pinned") func pinned() -> Bool { body.pinned }
    @ObjCMethod("setPinned:") func setPinned(_ pinned: Bool) { body.pinned = pinned }
    @ObjCMethod("usesPreciseCollisionDetection") func usesPreciseCollisionDetection() -> Bool { body.simulated.usesContinuousCollisionDetection }
    @ObjCMethod("setUsesPreciseCollisionDetection:") func setUsesPreciseCollisionDetection(_ precise: Bool) { body.simulated.usesContinuousCollisionDetection = precise }
    @ObjCMethod("isResting") func isResting() -> Bool { body.simulated.isResting }
    @ObjCMethod("setResting:") func setResting(_ resting: Bool) { body.simulated.isResting = resting }
    @ObjCMethod("velocity") func velocity() -> CGPoint { SKSimulation.point(body.simulated.velocity) }
    @ObjCMethod("setVelocity:") func setVelocity(_ velocity: CGPoint) { body.simulated.velocity = SKSimulation.vector(velocity) }
    @ObjCMethod("angularVelocity") func angularVelocity() -> CGFloat { CGFloat(body.simulated.angularVelocity) }
    @ObjCMethod("setAngularVelocity:") func setAngularVelocity(_ velocity: CGFloat) { body.simulated.angularVelocity = Float(velocity) }
    @ObjCMethod("mass") func mass() -> CGFloat { CGFloat(body.simulated.mass) }
    @ObjCMethod("setMass:") func setMass(_ mass: CGFloat) { body.simulated.mass = Float(max(mass, 0.0001)) }
    @ObjCMethod("density") func density() -> CGFloat { CGFloat(PhysicsUnits.density(fromEngine: body.simulated.density)) }
    @ObjCMethod("setDensity:") func setDensity(_ density: CGFloat) { body.simulated.density = PhysicsUnits.engineDensity(Float(max(density, 0))) }
    @ObjCMethod("area") func area() -> CGFloat { CGFloat(PhysicsUnits.area(fromEngine: body.simulated.area)) }
    @ObjCMethod("friction") func friction() -> CGFloat { CGFloat(body.simulated.friction) }
    @ObjCMethod("setFriction:") func setFriction(_ friction: CGFloat) { body.simulated.friction = Float(friction) }
    @ObjCMethod("restitution") func restitution() -> CGFloat { CGFloat(body.simulated.restitution) }
    @ObjCMethod("setRestitution:") func setRestitution(_ restitution: CGFloat) { body.simulated.restitution = Float(restitution) }
    @ObjCMethod("linearDamping") func linearDamping() -> CGFloat { CGFloat(body.simulated.linearDamping) }
    @ObjCMethod("setLinearDamping:") func setLinearDamping(_ damping: CGFloat) { body.simulated.linearDamping = Float(damping) }
    @ObjCMethod("angularDamping") func angularDamping() -> CGFloat { CGFloat(body.simulated.angularDamping) }
    @ObjCMethod("setAngularDamping:") func setAngularDamping(_ damping: CGFloat) { body.simulated.angularDamping = Float(damping) }
    @ObjCMethod("categoryBitMask") func categoryBitMask() -> UInt32 { body.simulated.categoryBitMask.rawValue }
    @ObjCMethod("setCategoryBitMask:") func setCategoryBitMask(_ mask: UInt32) { body.simulated.categoryBitMask = PhysicsCategory(rawValue: mask) }
    @ObjCMethod("collisionBitMask") func collisionBitMask() -> UInt32 { body.simulated.collisionBitMask.rawValue }
    @ObjCMethod("setCollisionBitMask:") func setCollisionBitMask(_ mask: UInt32) { body.simulated.collisionBitMask = PhysicsCategory(rawValue: mask) }
    @ObjCMethod("contactTestBitMask") func contactTestBitMask() -> UInt32 { body.simulated.contactTestBitMask.rawValue }
    @ObjCMethod("setContactTestBitMask:") func setContactTestBitMask(_ mask: UInt32) { body.simulated.contactTestBitMask = PhysicsCategory(rawValue: mask) }
    @ObjCMethod("fieldBitMask") func fieldBitMask() -> UInt32 { body.simulated.fieldBitMask.rawValue }
    @ObjCMethod("setFieldBitMask:") func setFieldBitMask(_ mask: UInt32) { body.simulated.fieldBitMask = PhysicsCategory(rawValue: mask) }
    @ObjCMethod("node") func node() -> SKNode? { body.node.map { SKNode(objcObject: $0, ownership: .retain) } }
    @ObjCMethod("joints") func joints() -> NSObject { NSMutableArray.of(body.joints.map { NSObject($0) }) }
    @ObjCMethod("allContactedBodies") func allContactedBodies() -> NSObject {
        NSMutableArray.of(body.simulated.allContactedBodies().compactMap(SKSimulation.object))
    }

    /// The simulated body, where its node is when it isn't yet in a world, for what is done at a point of it.
    private func simulated() -> PhysicsBody {
        if body.simulated.world == nil, let node = node() { body.follow(node) }
        return body.simulated
    }

    /// The body's speed changes by the impulse over its mass, in points a second.
    @ObjCMethod("applyImpulse:")
    func applyImpulse(_ impulse: CGPoint) { body.simulated.applyImpulse(SKSimulation.vector(impulse)) }
    @ObjCMethod("applyImpulse:atPoint:")
    func applyImpulse(_ impulse: CGPoint, at point: CGPoint) {
        simulated().applyImpulse(SKSimulation.vector(impulse), at: SKSimulation.vector(point))
    }
    /// Through the next frame: its speed changes by the force over its mass, in points a second each second.
    @ObjCMethod("applyForce:") func applyForce(_ force: CGPoint) { apply(force, at: nil) }
    @ObjCMethod("applyForce:atPoint:") func applyForce(_ force: CGPoint, at point: CGPoint) { apply(force, at: SKSimulation.vector(point)) }
    private func apply(_ force: CGPoint, at point: Vector2?) {
        body.forces.append((SKSimulation.vector(force), point))
    }
    @ObjCMethod("applyAngularImpulse:")
    func applyAngularImpulse(_ impulse: CGFloat) { body.simulated.applyAngularImpulse(PhysicsUnits.engineAngular(Float(impulse))) }
    /// Newton-metres, through the next frame.
    @ObjCMethod("applyTorque:")
    func applyTorque(_ torque: CGFloat) {
        body.torque += PhysicsUnits.engineAngular(Float(torque))
    }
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
    /// The joint of their simulated bodies, and the world it is in (SpriteKitSimulation.swift).
    var made: PhysicsJoint?
    var world: PhysicsWorld?
}

/// Two bodies held together, once they are in a scene whose world has the joint.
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

    /// What the joint pulled its second body by, and turned it by, in its last step: none before it has stepped.
    /// SpriteKit gives them over a tick, of 1/120 second: a body at rest on a joint pulls 120th of its weight.
    @ObjCMethod("reactionForce") func reactionForce() -> CGPoint { joint.made.map { SKSimulation.point($0.reactionForce / (SKSimulation.meter * 120)) } ?? .zero }
    @ObjCMethod("reactionTorque") func reactionTorque() -> CGFloat {
        joint.made.map { CGFloat($0.reactionTorque / (SKSimulation.squareMeter * 120)) } ?? 0
    }
}

extension SKPhysicsJoint {
    static func make(_ cls: ObjCClass, _ kind: SKPhysicsJointState.Kind, _ a: SKPhysicsBody?, _ b: SKPhysicsBody?, _ anchor: CGPoint,
                     _ anchorB: CGPoint? = nil) -> SKPhysicsJoint {
        let made = cls.object.allocated().unsafeCast(to: SKPhysicsJoint.self)
        let state = made.joint
        (state.kind, state.a, state.b, state.anchor, state.anchorB) = (kind, a, b, anchor, anchorB ?? anchor)
        return made
    }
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
    /// swift-sprite's world (SpriteKitSimulation.swift).
    let simulated = PhysicsWorld()
    var gravity = CGPoint(x: 0, y: -9.8) { didSet { simulated.gravity = PhysicsUnits.engineGravity(SKSimulation.vector(gravity)) } }
    var speed: CGFloat = 1
    /// The time gone that is yet to be stepped.
    var owed = 0.0
    /// Not retained.
    var contactDelegate: UnsafeMutableRawPointer?
    var joints: [NSObject] = []
    /// What the last step's contacts tell the delegate: each one that began, or ended.
    var contacts: [(began: Bool, contact: SKPhysicsContact)] = []

    required init() {
        simulated.collisionRule = .oneSided
        // A tick is half of Box2D's usual step.
        simulated.subStepCount = 2
        simulated.restitutionThreshold = SKSimulation.meter
        simulated.gravity = PhysicsUnits.engineGravity(SKSimulation.vector(gravity))
        simulated.onContactBegin = { [unowned self] in keep($0, began: true) }
        simulated.onContactEnd = { [unowned self] in keep($0, began: false) }
    }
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
        state.leave()
        for body in [state.a, state.b].compactMap({ $0 }) { body.body.joints.removeAll { $0 == joint.objcObject } }
    }

    @ObjCMethod("removeAllJoints") func removeAllJoints() { for joint in world.joints { removeJoint(joint) } }
}

extension NSObject {
    @ObjCMethod("didBeginContact:") func skSendDidBeginContact(_ contact: SKPhysicsContact)
    @ObjCMethod("didEndContact:") func skSendDidEndContact(_ contact: SKPhysicsContact)
}
