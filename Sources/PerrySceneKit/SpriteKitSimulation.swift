import CPerryGeometry
import Glibc
import PerryObjCInterop
import SpriteCore
import SpriteKitPrivate
import SpritePhysics

// SpriteKit's physics on swift-sprite's: each SKPhysicsBody has a PhysicsBody, each joint a PhysicsJoint once both
// its bodies are in a scene, and each SKPhysicsWorld a PhysicsWorld, which simulates them with Box2D v3 in Swift.
// Its lengths are points, as SpriteKit's are, so only what SpriteKit has in metres (of 150 points) is converted:
// gravity, torques, masses' areas, and what joints pull by.
//
// Each step, after the scene's actions, the bodies of the scene's nodes are put where their nodes are, when those
// have been moved; the world steps by the time gone at its speed, in ticks of 1/120 second, as SpriteKit's does;
// and the dynamic bodies' nodes are moved and turned where it has them. A pinned body turns about its node's place on its parent's body, or the scene; one
// that also may not turn is held there. A body of edges, or of no area, does not move.

enum SKSimulation {
    /// SpriteKit's metre, in points.
    static let meter = PhysicsUnits.pointsPerMeter
    static let squareMeter = PhysicsUnits.pointsSquaredPerSquareMeter
    /// How long a tick of the world is. What is left of a frame after its ticks is the next one's.
    static let tick = 1.0 / 120

    static func vector(_ point: CGPoint) -> Vector2 { Vector2(Float(point.x), Float(point.y)) }
    static func point(_ vector: Vector2) -> CGPoint { CGPoint(x: CGFloat(vector.x), y: CGFloat(vector.y)) }

    /// The object of a simulated body; none once it is gone.
    static func object(of body: PhysicsBody) -> SKPhysicsBody? {
        (body.owner as? SKPhysicsBodyState)?.object.map { SKPhysicsBody(objcObject: $0, ownership: .retain) }
    }

    // MARK: Nodes in the scene

    /// A node's place and turn in its scene, and how much it is scaled.
    static func placement(_ node: SKNode) -> (position: CGPoint, rotation: CGFloat, scale: CGPoint) {
        let m = node.toScene()
        return (CGPoint(x: m.tx, y: m.ty), CGFloat(atan2(Double(m.b), Double(m.a))),
                CGPoint(x: (m.a * m.a + m.b * m.b).squareRoot(), y: (m.c * m.c + m.d * m.d).squareRoot()))
    }

    /// Puts a node at a place and turn in its scene, through its parent's.
    static func place(_ node: SKNode, at position: CGPoint, rotation: CGFloat) {
        let state = node.node
        guard let parent = node.parent(), !parent.is(SKScene.self) else {
            (state.position, state.zRotation) = (position, rotation)
            return
        }
        let m = parent.toScene()
        state.position = m.inverted.apply(position)
        state.zRotation = rotation - CGFloat(atan2(Double(m.b), Double(m.a)))
    }

    // MARK: Stepping

    private static func collect(_ node: SKNode, into list: inout [(SKPhysicsBodyState, SKNode)]) {
        if let body = node.node.physicsBody { list.append((body.body, node)) }
        for child in node.node.children { collect(child.unsafeCast(to: SKNode.self), into: &list) }
    }

    static func step(_ scene: SKScene, _ elapsed: Double) {
        guard elapsed > 0 else { return }
        let settings = scene.physicsWorld().world, world = settings.simulated
        var list: [(SKPhysicsBodyState, SKNode)] = []
        collect(scene, into: &list)
        for (state, node) in list { state.follow(node) }
        world.bodies = list.map(\.0.simulated)
        for (state, node) in list {
            state.pin(to: node.parent()?.node.physicsBody?.body, in: world)
        }
        for joint in settings.joints where joint.is(SKPhysicsJoint.self) {
            joint.unsafeCast(to: SKPhysicsJoint.self).joint.join(in: world)
        }

        settings.owed += elapsed * Double(max(settings.speed, 0))
        if settings.owed >= tick * 0.999 {
            // A hair's breadth of a tick is one: sixtieths of a second don't add up to it exactly.
            while settings.owed >= tick * 0.999 {
                settings.owed = max(settings.owed - tick, 0)
                for (state, _) in list { state.push() }
                world.step(tick)
            }
            for (state, _) in list { (state.forces, state.torque) = ([], 0) }
        }

        for (state, node) in list where state.simulated.isDynamic {
            place(node, at: point(state.simulated.position), rotation: CGFloat(state.simulated.rotation))
            let placed = placement(node)
            state.placed = (placed.position, placed.rotation)
        }
        settings.report()
    }
}

extension SKPhysicsBodyState {
    /// Puts the body where its node is, if that has moved, and gives it the node's size.
    func follow(_ node: SKNode) {
        let placed = SKSimulation.placement(node)
        // To a ten-thousandth: a turning node's scale is a hair off. A node of no size leaves the body its last.
        func ratio(_ value: CGFloat, _ fitted: CGFloat) -> CGFloat { (value / abs(fitted == 0 ? 1 : fitted) * 10000).rounded() / 10000 }
        let grown = CGPoint(x: ratio(placed.scale.x, fitted.x), y: ratio(placed.scale.y, fitted.y))
        if grown.x > 0, grown.y > 0 { scale = grown }
        if let old = self.placed, old.position == placed.position, old.rotation == placed.rotation { return }
        simulated.position = SKSimulation.vector(placed.position)
        simulated.rotation = Float(placed.rotation)
        self.placed = (placed.position, placed.rotation)
    }

    /// A pinned body's pin: to its parent's body, when it has one, or where it is in the scene.
    func pin(to parent: SKPhysicsBodyState?, in world: PhysicsWorld) {
        let parent = pinned && simulated.isDynamic ? parent?.simulated : nil
        simulated.isPinned = pinned && parent == nil
        if let pin = parentPin {
            if pin.joint.bodyA === parent, pin.turns == simulated.allowsRotation { return }
            world.remove(pin.joint)
            parentPin = nil
        }
        guard let parent, parent.world === world else { return }
        let joint = simulated.allowsRotation ? PinJoint(bodyA: parent, bodyB: simulated, anchor: simulated.position)
            : FixedJoint(bodyA: parent, bodyB: simulated, anchor: simulated.position)
        parentPin = (joint, simulated.allowsRotation)
        world.add(joint)
    }

    /// Applies the forces and torque given since the last frame for a tick.
    func push() {
        for (force, point) in forces { simulated.applyForce(force, at: point) }
        if torque != 0 { simulated.applyTorque(torque) }
    }
}

extension SKPhysicsJointState {
    /// Joins its bodies once they are both in the world, and gives the joint what has changed.
    func join(in world: PhysicsWorld) {
        guard let a = a?.body.simulated, let b = b?.body.simulated, a !== b, a.world === world, b.world === world else { return leave() }
        if let made, made.bodyA !== a || made.bodyB !== b { leave() }
        let joint = made ?? make(a, b)
        if made == nil {
            SKActions.trace("joint \(kind) made between bodies at \(anchor) and \(anchorB)")
            (made, self.world) = (joint, world)
        }
        configure(joint)
        world.add(joint)
    }

    /// Takes the joint from its bodies.
    func leave() {
        if let made { world?.remove(made) }
        (made, world) = (nil, nil)
    }

    private func make(_ a: PhysicsBody, _ b: PhysicsBody) -> PhysicsJoint {
        let anchor = SKSimulation.vector(anchor), anchorB = SKSimulation.vector(anchorB)
        switch kind {
        case .pin: return PinJoint(bodyA: a, bodyB: b, anchor: anchor)
        case .fixed: return FixedJoint(bodyA: a, bodyB: b, anchor: anchor)
        case .sliding: return SlidingJoint(bodyA: a, bodyB: b, anchor: anchor, axis: SKSimulation.vector(axis))
        case .spring: return SpringJoint(bodyA: a, bodyB: b, anchorA: anchor, anchorB: anchorB, collideConnected: true)
        case .limit:
            return DistanceJoint.rope(bodyA: a, bodyB: b, anchorA: anchor, anchorB: anchorB, maxLength: Float(maxLength), collideConnected: true)
        }
    }

    private func configure(_ joint: PhysicsJoint) {
        /// Sets only what differs, as a joint starts its work again when set.
        func set<Joint: AnyObject, Value: Equatable>(_ joint: Joint, _ path: ReferenceWritableKeyPath<Joint, Value>, _ value: Value) {
            if joint[keyPath: path] != value { joint[keyPath: path] = value }
        }
        switch joint {
        case let joint as PinJoint:
            set(joint, \.shouldEnableLimits, limits)
            set(joint, \.lowerAngleLimit, Float(lowerAngle))
            set(joint, \.upperAngleLimit, Float(upperAngle))
            set(joint, \.frictionTorque, PhysicsUnits.engineAngular(Float(frictionTorque)))
            set(joint, \.rotationSpeed, Float(rotationSpeed))
        case let joint as SlidingJoint:
            set(joint, \.shouldEnableLimits, limits)
            set(joint, \.lowerDistanceLimit, Float(lowerDistance))
            set(joint, \.upperDistanceLimit, Float(upperDistance))
        case let joint as SpringJoint:
            set(joint, \.frequency, Float(frequency))
            set(joint, \.damping, Float(damping))
        case let joint as DistanceJoint:
            set(joint, \.maxLength, Float(maxLength))
        default: break
        }
    }
}

extension SKPhysicsWorldState {
    /// Tells the world's delegate of the contacts that began and ended, once the bodies' nodes are where they are: it
    /// may take nodes away.
    func report() {
        let told = contacts
        contacts = []
        guard let delegate = contactDelegate.map({ NSObject($0) }) else { return }
        let hearsBegin = delegate.responds(to: "didBeginContact:"), hearsEnd = delegate.responds(to: "didEndContact:")
        for (began, contact) in told {
            if began, hearsBegin { delegate.skSendDidBeginContact(contact) }
            if !began, hearsEnd { delegate.skSendDidEndContact(contact) }
        }
    }

    /// Keeps a contact for the delegate, with its bodies.
    func keep(_ contact: PhysicsContact, began: Bool) {
        guard contactDelegate != nil, let a = SKSimulation.object(of: contact.bodyA), let b = SKSimulation.object(of: contact.bodyB) else { return }
        let made = SKPhysicsContact.objCClass.object.allocated().unsafeCast(to: SKPhysicsContact.self)
        let state = made.contact
        (state.a, state.b) = (a, b)
        state.point = SKSimulation.point(contact.contactPoint)
        state.normal = SKSimulation.point(contact.contactNormal)
        state.impulse = CGFloat(contact.collisionImpulse)
        contacts.append((began, made))
    }
}

// MARK: - Finding bodies

@ObjCCategory("SKPhysicsWorldQueries")
extension SKPhysicsWorld {
    private func bodies(at point: CGPoint) -> [SKPhysicsBody] {
        world.simulated.bodies(at: SKSimulation.vector(point)).compactMap(SKSimulation.object)
    }

    private func bodies(in rect: CGRect) -> [SKPhysicsBody] {
        let area = Rect(x: Float(rect.minX), y: Float(rect.minY), width: Float(rect.width), height: Float(rect.height))
        return world.simulated.bodies(in: area).compactMap(SKSimulation.object)
    }

    /// The bodies a ray from `start` to `end` passes through, nearest first, with where it met each, and its normal
    /// there, which SpriteKit has 150 long.
    private func hits(from start: CGPoint, to end: CGPoint) -> [(body: SKPhysicsBody, point: CGPoint, normal: CGPoint)] {
        world.simulated.rayCastAll(from: SKSimulation.vector(start), to: SKSimulation.vector(end)).compactMap { hit in
            SKSimulation.object(of: hit.body).map { ($0, SKSimulation.point(hit.point), SKSimulation.point(hit.normal * SKSimulation.meter)) }
        }
    }

    @ObjCMethod("bodyAtPoint:")
    func body(at point: CGPoint) -> SKPhysicsBody? { bodies(at: point).first }

    @ObjCMethod("bodyInRect:")
    func body(in rect: CGRect) -> SKPhysicsBody? { bodies(in: rect).first }

    @ObjCMethod("bodyAlongRayStart:end:")
    func body(alongRayStart start: CGPoint, end: CGPoint) -> SKPhysicsBody? { hits(from: start, to: end).first?.body }

    /// The block is given each body and a flag it sets to stop.
    @ObjCMethod("enumerateBodiesAtPoint:usingBlock:")
    func enumerateBodies(at point: CGPoint, usingBlock block: ObjCBlock) { each(bodies(at: point), block) }

    @ObjCMethod("enumerateBodiesInRect:usingBlock:")
    func enumerateBodies(in rect: CGRect, usingBlock block: ObjCBlock) { each(bodies(in: rect), block) }

    /// The block is given each body, where the ray met it and the surface's normal there, and a flag to stop.
    @ObjCMethod("enumerateBodiesAlongRayStart:end:usingBlock:")
    func enumerateBodies(alongRayStart start: CGPoint, end: CGPoint, usingBlock block: ObjCBlock) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, CGPoint, CGPoint, UnsafeMutablePointer<Bool>) -> Void
        var stop = false
        for hit in hits(from: start, to: end) {
            block.function(as: Invoke.self)(block.object, hit.body.objcObject, hit.point, hit.normal, &stop)
            if stop { break }
        }
    }

    private func each(_ bodies: [SKPhysicsBody], _ block: ObjCBlock) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutablePointer<Bool>) -> Void
        var stop = false
        for body in bodies {
            block.function(as: Invoke.self)(block.object, body.objcObject, &stop)
            if stop { break }
        }
    }
}
