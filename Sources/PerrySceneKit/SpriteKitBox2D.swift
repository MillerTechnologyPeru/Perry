import box2d
import CPerryGeometry
import Glibc
import PerryObjCInterop

// SpriteKit's physics on Box2D (v3): a scene's world is a Box2D world, each body in it a Box2D body made from its
// shape where its node is, and each joint a Box2D joint. Box2D works in metres, SpriteKit's of 150 points, and
// radians; gravity is metres a second squared, as SpriteKit's is.
//
// Each step, after the scene's actions: what the app (or an action) changed is given to Box2D (a node moved, a
// body's speed set, a force or a torque applied), Box2D steps the world by the time gone at the world's speed,
// and the dynamic bodies' nodes are moved and turned where Box2D has them, their speeds read back. A body that
// came or went, or whose shape or properties changed, is made again, as is a joint.
//
// A body collides with another when its collision mask takes the other's category, or the other's takes its:
// both then give way, as Box2D's collisions are both bodies'. Two bodies are in contact when one's contact test
// mask takes the other's category, whether they collide or (through a sensor of the same shape) only overlap.
// A pinned body turns about its node's place on its parent's body, or the scene; one that also may not turn is
// held there. A body of edges, or of no area, does not move, as SpriteKit's do not.

/// A scene's Box2D world and what of SpriteKit's is in it.
final class SKBox2DWorld {
    let id: b2WorldId
    /// A static body the world's pinned bodies turn about when their parents have none.
    let ground: b2BodyId
    var bodies: [UnsafeMutableRawPointer: SKBox2DBody] = [:]
    var joints: [UnsafeMutableRawPointer: (id: b2JointId, a: b2BodyId, b: b2BodyId, signature: String)] = [:]
    /// The pairs of bodies in contact, by their addresses: where and how hard they touched last.
    var touching: [String: SKBox2DTouch] = [:]

    init() {
        var definition = b2DefaultWorldDef()
        definition.gravity = b2Vec2(x: 0, y: -9.8)
        id = b2CreateWorld(&definition)
        var groundDefinition = b2DefaultBodyDef()
        groundDefinition.type = b2_staticBody
        ground = b2CreateBody(id, &groundDefinition)
        b2World_SetCustomFilterCallback(id, { a, b, _ in SKBox2D.collides(a, b) }, nil)
    }

    deinit { b2DestroyWorld(id) }
}

/// A body's Box2D body, and what it was made from and last given to Box2D.
final class SKBox2DBody {
    let id: b2BodyId
    let signature: String
    var shapes: [b2ShapeId] = []
    var pin: b2JointId?
    /// Where the node was in the scene, and how the body moved, when they were last given to (or read from) Box2D.
    var position = CGPoint.zero, rotation: CGFloat = 0
    var velocity = CGPoint.zero, angularVelocity: CGFloat = 0

    init(id: b2BodyId, signature: String) { (self.id, self.signature) = (id, signature) }
}

struct SKBox2DTouch {
    let a: SKPhysicsBody, b: SKPhysicsBody
    var point = CGPoint.zero, normal = CGPoint.zero, impulse: CGFloat = 0
}

enum SKBox2D {
    /// SpriteKit's metre.
    static let scale: CGFloat = 150

    static func meters(_ point: CGPoint) -> b2Vec2 { b2Vec2(x: Float(point.x / scale), y: Float(point.y / scale)) }
    static func points(_ vector: b2Vec2) -> CGPoint { CGPoint(x: CGFloat(vector.x) * scale, y: CGFloat(vector.y) * scale) }

    /// The body a Box2D body is (its user data), unretained.
    static func object(of body: b2BodyId) -> UnsafeMutableRawPointer? { b2Body_GetUserData(body) }

    // MARK: Filtering

    /// Whether two shapes collide: a sensor overlaps whatever it may (its own events say which), and otherwise one's
    /// collision mask takes the other's category.
    static func collides(_ a: b2ShapeId, _ b: b2ShapeId) -> Bool {
        guard let first = object(of: b2Shape_GetBody(a)).flatMap({ SKPhysicsBody.states.existing($0) }),
              let second = object(of: b2Shape_GetBody(b)).flatMap({ SKPhysicsBody.states.existing($0) }) else { return true }
        return (first.collisionBitMask & second.categoryBitMask) != 0 || (second.collisionBitMask & first.categoryBitMask) != 0
    }

    /// Whether two bodies' contacts are told: one's contact test mask takes the other's category.
    static func tests(_ a: SKPhysicsBodyState, _ b: SKPhysicsBodyState) -> Bool {
        (a.contactTestBitMask & b.categoryBitMask) != 0 || (b.contactTestBitMask & a.categoryBitMask) != 0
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

    // MARK: Making bodies

    /// What a body is made of: whatever, changed, makes it again.
    static func signature(_ state: SKPhysicsBodyState, scale: CGPoint) -> String {
        // The scale to a ten-thousandth: a turning node's is a hair off.
        func rounded(_ value: CGFloat) -> CGFloat { (value * 10000).rounded() / 10000 }
        return "\(state.shape) \(rounded(scale.x)) \(rounded(scale.y)) \(moves(state)) \(state.mass) \(state.friction) \(state.restitution) "
            + "\(state.categoryBitMask) \(state.collisionBitMask) \(state.contactTestBitMask) \(state.pinned) \(state.allowsRotation) \(state.precise)"
    }

    /// Whether Box2D moves the body: a dynamic one with area.
    static func moves(_ state: SKPhysicsBodyState) -> Bool { state.dynamic && state.area > 0 }

    static func make(_ object: SKPhysicsBody, on node: SKNode, in world: SKBox2DWorld) -> SKBox2DBody {
        let state = object.body
        let (position, rotation, scale) = placement(node)
        var definition = b2DefaultBodyDef()
        definition.type = moves(state) ? b2_dynamicBody : b2_staticBody
        definition.position = meters(position)
        definition.rotation = b2MakeRot(Float(rotation))
        definition.linearVelocity = meters(state.velocity)
        definition.angularVelocity = Float(state.angularVelocity)
        definition.linearDamping = Float(state.linearDamping)
        definition.angularDamping = Float(state.angularDamping)
        definition.gravityScale = state.affectedByGravity ? 1 : 0
        definition.isBullet = state.precise
        definition.motionLocks.angularZ = !state.allowsRotation
        definition.userData = object.objcObject
        let id = b2CreateBody(world.id, &definition)
        let made = SKBox2DBody(id: id, signature: signature(state, scale: scale))
        (made.position, made.rotation, made.velocity, made.angularVelocity) = (position, rotation, state.velocity, state.angularVelocity)

        var shape = b2DefaultShapeDef()
        // The body's mass over its area, in kilograms a square metre.
        shape.density = state.area > 0 ? Float(state.mass / (state.area / (scale.x * scale.y * 22500))) : 1
        shape.material.friction = Float(state.friction)
        shape.material.restitution = Float(state.restitution)
        shape.filter.categoryBits = UInt64(state.categoryBitMask)
        shape.filter.maskBits = UInt64.max
        shape.enableCustomFiltering = true
        shape.enableContactEvents = true
        shape.enableSensorEvents = true
        func point(_ p: CGPoint) -> b2Vec2 { meters(CGPoint(x: p.x * scale.x, y: p.y * scale.y)) }
        func add(_ shape: inout b2ShapeDef) -> [b2ShapeId] {
            switch state.shape {
            case .circle(let radius, let center):
                var circle = b2Circle(center: point(center), radius: Float(radius * max(scale.x, scale.y) / SKBox2D.scale))
                return [b2CreateCircleShape(id, &shape, &circle)]
            case .box(let size, let center):
                var box = b2MakeOffsetBox(Float(size.width * scale.x / 2 / SKBox2D.scale), Float(size.height * scale.y / 2 / SKBox2D.scale),
                                          point(center), b2Rot_identity)
                return [b2CreatePolygonShape(id, &shape, &box)]
            case .polygon(let corners):
                var vertices = corners.prefix(Int(B2_MAX_POLYGON_VERTICES)).map(point)
                var hull = b2ComputeHull(&vertices, Int32(vertices.count))
                guard hull.count > 2 else { return [] }
                var polygon = b2MakePolygon(&hull, 0)
                return [b2CreatePolygonShape(id, &shape, &polygon)]
            case .edges(let segments):
                return segments.map { segment in
                    var edge = b2Segment(point1: point(segment.0), point2: point(segment.1))
                    return b2CreateSegmentShape(id, &shape, &edge)
                }
            }
        }
        made.shapes = add(&shape)
        // A sensor of the same shape, which tells of what it overlaps without colliding.
        if state.contactTestBitMask != 0 {
            var sensor = shape
            sensor.isSensor = true
            sensor.density = 0
            sensor.enableContactEvents = false
            made.shapes += add(&sensor)
        }
        return made
    }

    /// A pinned body's pin: about its node's place on its parent's body, or the world's ground.
    static func pin(_ made: SKBox2DBody, _ object: SKPhysicsBody, on node: SKNode, in world: SKBox2DWorld) {
        let state = object.body
        guard state.pinned, moves(state) else { return }
        var parentBody = world.ground
        if let parent = node.parent(), let body = parent.node.physicsBody, let box = world.bodies[body.objcObject] { parentBody = box.id }
        let anchor = meters(made.position)
        if state.allowsRotation {
            var definition = b2DefaultRevoluteJointDef()
            definition.base.bodyIdA = parentBody
            definition.base.bodyIdB = made.id
            definition.base.localFrameA.p = b2Body_GetLocalPoint(parentBody, anchor)
            definition.base.localFrameB.p = b2Body_GetLocalPoint(made.id, anchor)
            made.pin = b2CreateRevoluteJoint(world.id, &definition)
        } else {
            var definition = b2DefaultWeldJointDef()
            definition.base.bodyIdA = parentBody
            definition.base.bodyIdB = made.id
            definition.base.localFrameA.p = b2Body_GetLocalPoint(parentBody, anchor)
            definition.base.localFrameB.p = b2Body_GetLocalPoint(made.id, anchor)
            made.pin = b2CreateWeldJoint(world.id, &definition)
        }
    }

    // MARK: Joints

    static func jointSignature(_ state: SKPhysicsJointState) -> String {
        "\(state.kind) \(state.anchor) \(state.anchorB) \(state.limits) \(state.lowerAngle) \(state.upperAngle) \(state.frictionTorque) "
            + "\(state.rotationSpeed) \(state.axis) \(state.lowerDistance) \(state.upperDistance) \(state.damping) \(state.frequency) \(state.maxLength)"
    }

    static func makeJoint(_ state: SKPhysicsJointState, _ a: b2BodyId, _ b: b2BodyId, in world: SKBox2DWorld) -> b2JointId {
        let anchor = meters(state.anchor), anchorB = meters(state.anchorB)
        func frame(_ base: inout b2JointDef, _ first: b2Vec2, _ second: b2Vec2) {
            base.bodyIdA = a
            base.bodyIdB = b
            base.localFrameA.p = b2Body_GetLocalPoint(a, first)
            base.localFrameB.p = b2Body_GetLocalPoint(b, second)
        }
        switch state.kind {
        case .pin:
            var definition = b2DefaultRevoluteJointDef()
            frame(&definition.base, anchor, anchor)
            definition.enableLimit = state.limits
            definition.lowerAngle = Float(state.lowerAngle)
            definition.upperAngle = Float(state.upperAngle)
            definition.enableMotor = state.frictionTorque > 0 || state.rotationSpeed != 0
            definition.motorSpeed = Float(state.rotationSpeed)
            definition.maxMotorTorque = Float(state.rotationSpeed != 0 ? max(state.frictionTorque, 1_000_000) : state.frictionTorque)
            return b2CreateRevoluteJoint(world.id, &definition)
        case .fixed:
            var definition = b2DefaultWeldJointDef()
            frame(&definition.base, anchor, anchor)
            return b2CreateWeldJoint(world.id, &definition)
        case .sliding:
            var definition = b2DefaultPrismaticJointDef()
            frame(&definition.base, anchor, anchor)
            // The axis is along each frame's x, turned to the way it slides.
            let turn = b2MakeRot(Float(atan2(Double(state.axis.y), Double(state.axis.x))))
            definition.base.localFrameA.q = b2InvMulRot(b2Body_GetRotation(a), turn)
            definition.base.localFrameB.q = b2InvMulRot(b2Body_GetRotation(b), turn)
            definition.enableLimit = state.limits
            definition.lowerTranslation = Float(state.lowerDistance / scale)
            definition.upperTranslation = Float(state.upperDistance / scale)
            return b2CreatePrismaticJoint(world.id, &definition)
        case .spring, .limit:
            var definition = b2DefaultDistanceJointDef()
            frame(&definition.base, anchor, anchorB)
            let dx = state.anchorB.x - state.anchor.x, dy = state.anchorB.y - state.anchor.y
            definition.length = Float((dx * dx + dy * dy).squareRoot() / scale)
            definition.base.collideConnected = true
            if state.kind == .spring {
                definition.enableSpring = true
                definition.hertz = Float(state.frequency)
                definition.dampingRatio = Float(state.damping)
            } else {
                // A rope: no spring, only no further than its length.
                definition.length = Float(state.maxLength / scale)
                definition.enableSpring = true
                definition.hertz = 0
                definition.enableLimit = true
                definition.minLength = 0
                definition.maxLength = Float(state.maxLength / scale)
            }
            return b2CreateDistanceJoint(world.id, &definition)
        }
    }

    /// A joint's force and torque on its second body in its last step: none before it has stepped.
    static func reaction(of joint: SKPhysicsJoint) -> (force: CGPoint, torque: CGFloat) {
        for world in worlds.values {
            guard let made = world.joints[joint.objcObject], b2Joint_IsValid(made.id) else { continue }
            let force = b2Joint_GetConstraintForce(made.id)
            return (CGPoint(x: CGFloat(force.x), y: CGFloat(force.y)), CGFloat(b2Joint_GetConstraintTorque(made.id)))
        }
        return (.zero, 0)
    }

    // MARK: Impulses

    /// The worlds by scene, so that a body's impulse goes to its Box2D body at once; unretained.
    nonisolated(unsafe) static var worlds: [UnsafeMutableRawPointer: SKBox2DWorld] = [:]

    private static func box(_ object: SKPhysicsBody) -> b2BodyId? {
        for world in worlds.values { if let made = world.bodies[object.objcObject], b2Body_IsValid(made.id) { return made.id } }
        return nil
    }

    static func apply(_ object: SKPhysicsBody, impulse: CGPoint, at point: CGPoint?) -> Bool {
        guard let id = box(object) else { return false }
        let value = b2Vec2(x: Float(impulse.x), y: Float(impulse.y))
        if let point { b2Body_ApplyLinearImpulse(id, value, meters(point), true) } else { b2Body_ApplyLinearImpulseToCenter(id, value, true) }
        return true
    }

    static func apply(_ object: SKPhysicsBody, force: CGPoint, at point: CGPoint) -> Bool {
        guard let id = box(object) else { return false }
        b2Body_ApplyForce(id, b2Vec2(x: Float(force.x), y: Float(force.y)), meters(point), true)
        return true
    }

    static func apply(_ object: SKPhysicsBody, angularImpulse: CGFloat) -> Bool {
        guard let id = box(object) else { return false }
        b2Body_ApplyAngularImpulse(id, Float(angularImpulse), true)
        return true
    }

    // MARK: Stepping

    private static func collect(_ node: SKNode, into list: inout [(SKPhysicsBody, SKNode)]) {
        if let body = node.node.physicsBody { list.append((body, node)) }
        for child in node.node.children { collect(child.unsafeCast(to: SKNode.self), into: &list) }
    }

    /// Whether two ids are of the same body.
    static func same(_ a: b2BodyId, _ b: b2BodyId) -> Bool { a.index1 == b.index1 && a.world0 == b.world0 && a.generation == b.generation }

    static func key(_ a: SKPhysicsBody, _ b: SKPhysicsBody) -> String {
        let (x, y) = (UInt(bitPattern: a.objcObject), UInt(bitPattern: b.objcObject))
        return x < y ? "\(x):\(y)" : "\(y):\(x)"
    }

    static func step(_ scene: SKScene, _ elapsed: Double) {
        guard elapsed > 0 else { return }
        let physics = scene.physicsWorld(), settings = physics.world
        let world = settings.box2D ?? SKBox2DWorld()
        if settings.box2D == nil {
            settings.box2D = world
            worlds[scene.objcObject] = world
        }
        b2World_SetGravity(world.id, b2Vec2(x: Float(settings.gravity.x), y: Float(settings.gravity.y)))

        // Bodies: made, made again or given what changed; those gone, taken away.
        var list: [(SKPhysicsBody, SKNode)] = []
        collect(scene, into: &list)
        var present = Set<UnsafeMutableRawPointer>()
        for (object, node) in list {
            present.insert(object.objcObject)
            let state = object.body
            let placed = placement(node)
            if let made = world.bodies[object.objcObject], made.signature != signature(state, scale: placed.scale) {
                SKActions.trace("physics body of \(node.describedByObject()) made again, as it changed")
                if let pin = made.pin { b2DestroyJoint(pin) }
                b2DestroyBody(made.id)
                world.bodies[object.objcObject] = nil
            }
            guard let made = world.bodies[object.objcObject] else {
                let made = make(object, on: node, in: world)
                world.bodies[object.objcObject] = made
                continue
            }
            if placed.position != made.position || placed.rotation != made.rotation {
                b2Body_SetTransform(made.id, meters(placed.position), b2MakeRot(Float(placed.rotation)))
                (made.position, made.rotation) = (placed.position, placed.rotation)
            }
            if state.velocity != made.velocity { b2Body_SetLinearVelocity(made.id, meters(state.velocity)) }
            if state.angularVelocity != made.angularVelocity { b2Body_SetAngularVelocity(made.id, Float(state.angularVelocity)) }
            b2Body_SetLinearDamping(made.id, Float(state.linearDamping))
            b2Body_SetAngularDamping(made.id, Float(state.angularDamping))
            b2Body_SetGravityScale(made.id, state.affectedByGravity ? 1 : 0)
            if state.resting, b2Body_IsAwake(made.id) { b2Body_SetAwake(made.id, false) }
        }
        for (address, made) in world.bodies where !present.contains(address) {
            if let pin = made.pin { b2DestroyJoint(pin) }
            b2DestroyBody(made.id)
            world.bodies[address] = nil
        }
        // Pins once every body is made, as a pin may be to another's.
        for (object, node) in list {
            guard let made = world.bodies[object.objcObject] else { continue }
            if made.pin == nil { pin(made, object, on: node, in: world) }
            // Forces and torques for this step.
            let state = object.body
            if state.force != .zero { b2Body_ApplyForceToCenter(made.id, b2Vec2(x: Float(state.force.x), y: Float(state.force.y)), true) }
            if state.torque != 0 { b2Body_ApplyTorque(made.id, Float(state.torque), true) }
            state.force = .zero
            state.torque = 0
        }

        // Joints: those of bodies in the world, made again when they or their bodies change.
        var joined = Set<UnsafeMutableRawPointer>()
        for object in settings.joints where object.is(SKPhysicsJoint.self) {
            let state = object.unsafeCast(to: SKPhysicsJoint.self).joint
            guard let a = state.a.flatMap({ world.bodies[$0.objcObject] }), let b = state.b.flatMap({ world.bodies[$0.objcObject] }) else { continue }
            joined.insert(object.objcObject)
            let signature = jointSignature(state)
            if let made = world.joints[object.objcObject], same(made.a, a.id), same(made.b, b.id), made.signature == signature, b2Joint_IsValid(made.id) { continue }
            if let made = world.joints[object.objcObject], b2Joint_IsValid(made.id) { b2DestroyJoint(made.id) }
            world.joints[object.objcObject] = (makeJoint(state, a.id, b.id, in: world), a.id, b.id, signature)
            SKActions.trace("joint \(state.kind) made between bodies at \(state.anchor) and \(state.anchorB)")
        }
        for (address, made) in world.joints where !joined.contains(address) {
            if b2Joint_IsValid(made.id) { b2DestroyJoint(made.id) }
            world.joints[address] = nil
        }

        b2World_Step(world.id, Float(elapsed * Double(settings.speed)), 4)

        // Where Box2D has the bodies now.
        for (object, node) in list {
            guard let made = world.bodies[object.objcObject] else { continue }
            let state = object.body
            if moves(state) {
                let position = b2Body_GetPosition(made.id), rotation = b2Rot_GetAngle(b2Body_GetRotation(made.id))
                let scenePosition = CGPoint(x: CGFloat(position.x) * scale, y: CGFloat(position.y) * scale)
                place(node, at: scenePosition, rotation: CGFloat(rotation))
                (made.position, made.rotation) = (scenePosition, CGFloat(rotation))
                state.velocity = points(b2Body_GetLinearVelocity(made.id))
                state.angularVelocity = CGFloat(b2Body_GetAngularVelocity(made.id))
            }
            (made.velocity, made.angularVelocity) = (state.velocity, state.angularVelocity)
            state.resting = !b2Body_IsAwake(made.id)
        }

        report(world, settings)
    }

    /// The contacts that began and ended, told to the world's delegate once the bodies are where they are: it may
    /// take nodes away.
    private static func report(_ world: SKBox2DWorld, _ settings: SKPhysicsWorldState) {
        func bodies(_ a: b2ShapeId, _ b: b2ShapeId) -> (SKPhysicsBody, SKPhysicsBody)? {
            guard b2Shape_IsValid(a), b2Shape_IsValid(b), let x = object(of: b2Shape_GetBody(a)), let y = object(of: b2Shape_GetBody(b)),
                  x != y else { return nil }
            let first = SKPhysicsBody(objcObject: x, ownership: .retain), second = SKPhysicsBody(objcObject: y, ownership: .retain)
            return tests(first.body, second.body) ? (first, second) : nil
        }
        var began: [SKBox2DTouch] = [], ended: [SKBox2DTouch] = []
        let contacts = b2World_GetContactEvents(world.id)
        for index in 0..<Int(contacts.beginCount) {
            let event = contacts.beginEvents[index]
            guard let (a, b) = bodies(event.shapeIdA, event.shapeIdB) else { continue }
            var touch = SKBox2DTouch(a: a, b: b)
            let manifold = b2Contact_GetData(event.contactId).manifold
            touch.normal = CGPoint(x: CGFloat(manifold.normal.x), y: CGFloat(manifold.normal.y))
            if manifold.pointCount > 0 {
                let p = manifold.points.0
                touch.point = points(b2Vec2(x: Float(b2Body_GetPosition(b2Shape_GetBody(event.shapeIdA)).x) + p.anchorA.x,
                                            y: Float(b2Body_GetPosition(b2Shape_GetBody(event.shapeIdA)).y) + p.anchorA.y))
                touch.impulse = CGFloat(p.totalNormalImpulse)
            }
            let key = key(a, b)
            if world.touching[key] == nil { began.append(touch) }
            world.touching[key] = touch
        }
        for index in 0..<Int(contacts.endCount) {
            let event = contacts.endEvents[index]
            guard let (a, b) = bodies(event.shapeIdA, event.shapeIdB), let touch = world.touching.removeValue(forKey: key(a, b)) else { continue }
            ended.append(touch)
        }
        let sensors = b2World_GetSensorEvents(world.id)
        for index in 0..<Int(sensors.beginCount) {
            let event = sensors.beginEvents[index]
            guard let (a, b) = bodies(event.sensorShapeId, event.visitorShapeId) else { continue }
            let key = key(a, b)
            guard world.touching[key] == nil else { continue }
            let touch = SKBox2DTouch(a: a, b: b)
            world.touching[key] = touch
            began.append(touch)
        }
        for index in 0..<Int(sensors.endCount) {
            let event = sensors.endEvents[index]
            guard let (a, b) = bodies(event.sensorShapeId, event.visitorShapeId), let touch = world.touching.removeValue(forKey: key(a, b)) else { continue }
            ended.append(touch)
        }
        settings.touching = world.touching.mapValues { ($0.a, $0.b) }
        guard let delegate = settings.contactDelegate.map({ NSObject($0) }) else { return }
        func contact(_ touch: SKBox2DTouch) -> SKPhysicsContact {
            let made = SKPhysicsContact.objCClass.object.allocated().unsafeCast(to: SKPhysicsContact.self)
            let state = made.contact
            (state.a, state.b, state.point, state.normal, state.impulse) = (touch.a, touch.b, touch.point, touch.normal, touch.impulse)
            return made
        }
        if delegate.responds(to: "didBeginContact:") { for touch in began { delegate.skSendDidBeginContact(contact(touch)) } }
        if delegate.responds(to: "didEndContact:") { for touch in ended { delegate.skSendDidEndContact(contact(touch)) } }
    }
}

/// The view's step: Box2D's.
enum SKPhysics {
    static func step(_ scene: SKScene, _ elapsed: Double) { SKBox2D.step(scene, elapsed) }
}

// MARK: - Finding bodies

/// What a query finds, gathered through Box2D's callbacks: the bodies of shapes that are not sensors, each once,
/// in the order they are found, and where a ray met each.
private final class SKBodyQuery {
    var point: b2Vec2?
    var bodies: [UnsafeMutableRawPointer] = []
    var hits: [(body: UnsafeMutableRawPointer, point: CGPoint, normal: CGPoint, fraction: Float)] = []
}

@ObjCCategory("SKPhysicsWorldQueries")
extension SKPhysicsWorld {
    /// The bodies whose shapes take in `rect` (overlapping it) or, with `point`, that point; none before the world's
    /// first step.
    private func bodies(in rect: CGRect, at point: CGPoint? = nil) -> [SKPhysicsBody] {
        guard let box = world.box2D else { return [] }
        let query = SKBodyQuery()
        query.point = point.map(SKBox2D.meters)
        let lower = SKBox2D.meters(CGPoint(x: rect.minX, y: rect.minY)), upper = SKBox2D.meters(CGPoint(x: rect.maxX, y: rect.maxY))
        let context = Unmanaged.passUnretained(query).toOpaque()
        _ = b2World_OverlapAABB(box.id, b2Vec2(x: 0, y: 0), b2AABB(lowerBound: lower, upperBound: upper), b2DefaultQueryFilter(), { shape, context in
            let query = Unmanaged<SKBodyQuery>.fromOpaque(context!).takeUnretainedValue()
            guard !b2Shape_IsSensor(shape), let body = SKBox2D.object(of: b2Shape_GetBody(shape)) else { return true }
            if let point = query.point, !b2Shape_TestPoint(shape, point) { return true }
            if !query.bodies.contains(body) { query.bodies.append(body) }
            return true
        }, context)
        return query.bodies.map { SKPhysicsBody(objcObject: $0, ownership: .retain) }
    }

    /// The bodies a ray from `start` to `end` passes through, nearest first, with where it met each.
    private func hits(from start: CGPoint, to end: CGPoint) -> [(body: SKPhysicsBody, point: CGPoint, normal: CGPoint)] {
        guard let box = world.box2D else { return [] }
        let query = SKBodyQuery()
        let context = Unmanaged.passUnretained(query).toOpaque()
        let translation = SKBox2D.meters(CGPoint(x: end.x - start.x, y: end.y - start.y))
        _ = b2World_CastRay(box.id, SKBox2D.meters(start), translation, b2DefaultQueryFilter(), { shape, point, normal, fraction, context in
            let query = Unmanaged<SKBodyQuery>.fromOpaque(context!).takeUnretainedValue()
            guard !b2Shape_IsSensor(shape), let body = SKBox2D.object(of: b2Shape_GetBody(shape)) else { return -1 }
            query.hits.append((body, SKBox2D.points(point), CGPoint(x: CGFloat(normal.x), y: CGFloat(normal.y)), fraction))
            // Every shape along it.
            return 1
        }, context)
        var seen = Set<UnsafeMutableRawPointer>()
        return query.hits.sorted { $0.fraction < $1.fraction }.filter { seen.insert($0.body).inserted }
            .map { (SKPhysicsBody(objcObject: $0.body, ownership: .retain), $0.point, $0.normal) }
    }

    @ObjCMethod("bodyAtPoint:")
    func body(at point: CGPoint) -> SKPhysicsBody? { bodies(in: CGRect(x: point.x - 0.5, y: point.y - 0.5, width: 1, height: 1), at: point).first }

    @ObjCMethod("bodyInRect:")
    func body(in rect: CGRect) -> SKPhysicsBody? { bodies(in: rect).first }

    @ObjCMethod("bodyAlongRayStart:end:")
    func body(alongRayStart start: CGPoint, end: CGPoint) -> SKPhysicsBody? { hits(from: start, to: end).first?.body }

    /// The block is given each body and a flag it sets to stop.
    @ObjCMethod("enumerateBodiesAtPoint:usingBlock:")
    func enumerateBodies(at point: CGPoint, usingBlock block: ObjCBlock) {
        each(bodies(in: CGRect(x: point.x - 0.5, y: point.y - 0.5, width: 1, height: 1), at: point), block)
    }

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
