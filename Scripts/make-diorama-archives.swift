// Writes the SpriteKit archives of the Diorama fixture (Tests/Fixtures/Darwin/Diorama) with Apple's SpriteKit, as
// Xcode's scene editor saves them, and the pictures and sound they name. Run it on a Mac:
//
//     swift Scripts/make-diorama-archives.swift
//
// The archives are committed, so this only needs running again to change them; the fixture's reference output comes
// from Apple's SpriteKit reading them back (Scripts/build-darwin-fixtures.sh). What they cover follows swift-sprite's
// scene archive fixtures (github.com/PureSwift/swift-sprite, MIT).
import AppKit
import Foundation
import SpriteKit

let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../Tests/Fixtures/Darwin/Diorama").standardizedFileURL
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
// SKReferenceNode(fileNamed:) finds the scene it refers to here.
FileManager.default.changeCurrentDirectoryPath(directory.path)

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

// MARK: Pictures and a sound

/// A PNG of `width` by `height` pixels, each pixel's colour from its position, so a texture's part can be told apart.
func writePicture(_ name: String, width: Int, height: Int, tint: (UInt8, UInt8, UInt8)) throws {
    var pixels = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let at = (y * width + x) * 4
            pixels[at] = UInt8((Int(tint.0) + x * 7) & 255)
            pixels[at + 1] = UInt8((Int(tint.1) + y * 11) & 255)
            pixels[at + 2] = tint.2
        }
    }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let image = context.makeImage()!
    let url = directory.appendingPathComponent(name + ".png")
    let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("cannot write \(name).png") }
}

try writePicture("wide", width: 64, height: 32, tint: (200, 40, 40))
try writePicture("spark", width: 8, height: 8, tint: (250, 220, 90))
try writePicture("grass", width: 16, height: 16, tint: (40, 180, 60))
try writePicture("water", width: 16, height: 16, tint: (30, 80, 220))
try writePicture("water2", width: 16, height: 16, tint: (60, 120, 240))

/// A tenth of a second of silence, 8-bit mono at 8 kHz.
func writeSound(_ name: String) throws {
    let samples = 800
    var data = Data("RIFF".utf8)
    func word(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    func half(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    word(UInt32(36 + samples))
    data.append(contentsOf: Data("WAVEfmt ".utf8))
    word(16); half(1); half(1); word(8000); word(8000); half(1); half(8)
    data.append(contentsOf: Data("data".utf8))
    word(UInt32(samples))
    data.append(contentsOf: [UInt8](repeating: 128, count: samples))
    try data.write(to: directory.appendingPathComponent(name))
}

try writeSound("beep.wav")

/// A texture atlas of the pictures, compiled by Xcode's TextureAtlas tool as Xcode compiles a .atlas folder.
func writeAtlas(_ name: String, pictures: [String]) throws {
    let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).atlas")
    try? FileManager.default.removeItem(at: source)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    for picture in pictures {
        try FileManager.default.copyItem(at: directory.appendingPathComponent(picture + ".png"), to: source.appendingPathComponent(picture + ".png"))
    }
    let compiled = directory.appendingPathComponent("\(name).atlasc")
    try? FileManager.default.removeItem(at: compiled)
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    tool.arguments = ["TextureAtlas", source.path, directory.path]
    try tool.run()
    tool.waitUntilExit()
    guard tool.terminationStatus == 0 else { fatalError("TextureAtlas failed") }
}

try writeAtlas("Sprites", pictures: ["wide", "spark", "grass", "water"])

// MARK: Archives

/// A custom scene and sprite, which the fixture defines under these names.
final class GameScene: SKScene {}
final class GameSprite: SKSpriteNode {}

/// A picture or sound in the fixture's directory, by its path, so that SpriteKit reads it (and archives its size);
/// `save` keeps only its file name, as a scene saved by Xcode names its resources.
func resource(_ name: String) -> String { directory.appendingPathComponent(name).path }

func texture(_ name: String) -> SKTexture { SKTexture(imageNamed: resource(name + ".png")) }

func save(_ object: Any, as name: String) throws {
    let archiver = NSKeyedArchiver(requiringSecureCoding: false)
    archiver.setClassName("DioramaScene", for: GameScene.self)
    archiver.setClassName("DioramaSprite", for: GameSprite.self)
    archiver.encode(object, forKey: NSKeyedArchiveRootObjectKey)
    archiver.finishEncoding()
    guard var plist = try PropertyListSerialization.propertyList(from: archiver.encodedData, options: [], format: nil) as? [String: Any],
          var objects = plist["$objects"] as? [Any] else { fatalError("SpriteKit did not write a keyed archive") }
    let prefix = directory.path + "/"
    for index in objects.indices {
        if let string = objects[index] as? String, string.hasPrefix(prefix) { objects[index] = String(string.dropFirst(prefix.count)) }
    }
    // A texture made from a path is marked as one; named, it is an image in the bundle.
    for index in objects.indices {
        guard var fields = objects[index] as? [String: Any], fields["_isPath"] as? Bool == true else { continue }
        fields["_isPath"] = false
        objects[index] = fields
    }
    plist["$objects"] = objects
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    try data.write(to: directory.appendingPathComponent(name + ".sks"))
}

let wide = texture("wide")
let spark = texture("spark")

// A scene: nodes and their transforms, sprites, a label, a camera, and the physics world.
do {
    let scene = SKScene(size: CGSize(width: 640, height: 480))
    scene.name = "Stage"
    scene.anchorPoint = CGPoint(x: 0.5, y: 0.25)
    scene.backgroundColor = color(0.1, 0.2, 0.3, 0.8)
    scene.scaleMode = .aspectFit
    scene.physicsWorld.gravity = CGVector(dx: 1.5, dy: -4)
    scene.physicsWorld.speed = 0.5

    let group = SKNode()
    group.name = "group"
    group.position = CGPoint(x: 12, y: -8)
    group.zRotation = 0.25
    group.xScale = 2
    group.yScale = 0.5
    group.alpha = 0.75
    group.zPosition = 4
    group.speed = 1.5
    group.isPaused = true
    scene.addChild(group)

    let plain = SKSpriteNode(color: color(0.2, 0.4, 0.6, 0.8), size: CGSize(width: 40, height: 24))
    plain.name = "plain"
    plain.anchorPoint = CGPoint(x: 0.2, y: 0.8)
    plain.position = CGPoint(x: 5, y: 7)
    plain.colorBlendFactor = 0.3
    plain.blendMode = .add
    plain.centerRect = CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.5)
    group.addChild(plain)

    let hero = SKSpriteNode(texture: wide)
    hero.name = "hero"
    hero.position = CGPoint(x: 100, y: 80)
    hero.isHidden = true
    scene.addChild(hero)

    let part = SKSpriteNode(texture: SKTexture(rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), in: wide), size: CGSize(width: 10, height: 20))
    part.name = "part"
    part.texture?.filteringMode = .nearest
    part.blendMode = .multiply
    scene.addChild(part)

    let label = SKLabelNode(fontNamed: "Menlo")
    label.name = "title"
    label.text = "Diorama"
    label.fontSize = 18
    label.fontColor = color(0.9, 0.7, 0.5, 0.6)
    label.horizontalAlignmentMode = .left
    label.verticalAlignmentMode = .top
    label.numberOfLines = 2
    label.preferredMaxLayoutWidth = 100
    label.position = CGPoint(x: -300, y: 200)
    scene.addChild(label)

    let camera = SKCameraNode()
    camera.name = "camera"
    camera.position = CGPoint(x: 160, y: 120)
    camera.setScale(1.5)
    scene.addChild(camera)
    scene.camera = camera
    try save(scene, as: "Stage")
}

// Actions of every kind a scene editor saves, run with keys and without.
do {
    let scene = SKScene(size: CGSize(width: 320, height: 240))
    scene.name = "Actions"
    func node(_ name: String, sprite: Bool = false) -> SKNode {
        let made = sprite ? SKSpriteNode(color: color(1, 1, 1), size: CGSize(width: 10, height: 10)) : SKNode()
        made.name = name
        scene.addChild(made)
        return made
    }
    let mover = node("mover")
    mover.run(.move(by: CGVector(dx: 10, dy: -5), duration: 1))
    mover.run(.move(to: CGPoint(x: 30, y: 40), duration: 0.5), withKey: "moveTo")
    mover.run(.moveTo(x: 7, duration: 0.25))
    mover.run(.moveTo(y: -7, duration: 0.25))
    let turner = node("turner")
    turner.run(.rotate(byAngle: 1.5, duration: 2))
    turner.run(.rotate(toAngle: -0.5, duration: 1, shortestUnitArc: true))
    let scaler = node("scaler", sprite: true)
    scaler.run(.scale(by: 2, duration: 1))
    scaler.run(.scale(to: 0.5, duration: 1))
    scaler.run(.scaleX(to: 3, duration: 1))
    scaler.run(.scaleX(by: 1.5, y: 0.25, duration: 1))
    scaler.run(.scale(to: CGSize(width: 30, height: 40), duration: 0.5))
    let fader = node("fader")
    fader.run(.fadeOut(withDuration: 0.5))
    fader.run(.fadeAlpha(by: -0.25, duration: 0.5))
    fader.run(.fadeAlpha(to: 0.4, duration: 0.5))
    let sizer = node("sizer", sprite: true)
    sizer.run(.resize(toWidth: 50, height: 60, duration: 1))
    sizer.run(.resize(toWidth: 20, duration: 1))
    sizer.run(.resize(byWidth: 5, height: -5, duration: 1))
    let painter = node("painter", sprite: true)
    painter.run(.colorize(with: color(1, 0, 0.5, 1), colorBlendFactor: 0.75, duration: 1))
    painter.run(.colorize(withColorBlendFactor: 0.2, duration: 0.5))
    let pacer = node("pacer")
    pacer.run(.speed(to: 2, duration: 1))
    pacer.run(.speed(by: 0.5, duration: 1))
    let blinker = node("blinker")
    blinker.run(.sequence([.hide(), .wait(forDuration: 0.5), .unhide(), .wait(forDuration: 0.25, withRange: 0.1)]), withKey: "blink")
    let leaver = node("leaver")
    leaver.run(.sequence([.wait(forDuration: 3), .removeFromParent()]))
    let looper = node("looper")
    looper.run(.repeat(.group([.moveBy(x: 1, y: 2, duration: 0.5), .fadeIn(withDuration: 0.25)]), count: 3))
    looper.run(.repeatForever(.sequence([.scale(by: 1.1, duration: 0.2), .scale(by: 1 / 1.1, duration: 0.2)])), withKey: "pulse")
    let animator = node("animator", sprite: true)
    animator.run(.animate(with: [wide, spark, texture("grass")], timePerFrame: 0.1, resize: true, restore: false))
    animator.run(.setTexture(spark, resize: true))
    let singer = node("singer")
    singer.run(.playSoundFileNamed(resource("beep.wav"), waitForCompletion: true))
    singer.run(.playSoundFileNamed(resource("beep.wav"), waitForCompletion: false))
    let easer = node("easer")
    let eased = SKAction.move(by: CGVector(dx: 0, dy: 100), duration: 1)
    eased.timingMode = .easeInEaseOut
    eased.speed = 2
    easer.run(eased)
    let easeIn = SKAction.fadeOut(withDuration: 1)
    easeIn.timingMode = .easeIn
    easer.run(easeIn, withKey: "fade")
    let reverser = node("reverser", sprite: true)
    reverser.run(SKAction.move(by: CGVector(dx: 8, dy: 4), duration: 1).reversed())
    reverser.run(SKAction.rotate(byAngle: 0.5, duration: 1).reversed())
    reverser.run(SKAction.scale(by: 4, duration: 1).reversed())
    reverser.run(SKAction.resize(byWidth: 6, height: 2, duration: 1).reversed())
    try save(scene, as: "Actions")
}

// Physics bodies of every shape, their properties, and a joint.
do {
    let scene = SKScene(size: CGSize(width: 640, height: 480))
    scene.name = "Physics"
    scene.physicsWorld.gravity = CGVector(dx: 0, dy: -2)
    let triangle = CGMutablePath()
    triangle.move(to: CGPoint(x: -10, y: -10))
    triangle.addLine(to: CGPoint(x: 20, y: -10))
    triangle.addLine(to: CGPoint(x: 0, y: 20))
    triangle.closeSubpath()
    let chain = CGMutablePath()
    chain.move(to: CGPoint(x: 0, y: 0))
    chain.addLine(to: CGPoint(x: 50, y: 10))
    chain.addLine(to: CGPoint(x: 100, y: 0))
    let bodies: [(String, SKPhysicsBody)] = [
        ("circle", SKPhysicsBody(circleOfRadius: 12, center: CGPoint(x: 2, y: 3))),
        ("box", SKPhysicsBody(rectangleOf: CGSize(width: 30, height: 20), center: CGPoint(x: 4, y: 5))),
        ("square", SKPhysicsBody(rectangleOf: CGSize(width: 10, height: 10))),
        ("triangle", SKPhysicsBody(polygonFrom: triangle)),
        ("edge", SKPhysicsBody(edgeFrom: CGPoint(x: -50, y: 0), to: CGPoint(x: 50, y: 0))),
        ("chain", SKPhysicsBody(edgeChainFrom: chain)),
        ("loop", SKPhysicsBody(edgeLoopFrom: CGRect(x: -320, y: -240, width: 640, height: 480))),
        // No compound body (SKPhysicsBody(bodies:)): Apple's SpriteKit crashes reading one back, in PhysicsKit's
        // b2Fixture::Create.
    ]
    var nodes: [String: SKNode] = [:]
    for (index, (name, body)) in bodies.enumerated() {
        let node = SKNode()
        node.name = name
        node.position = CGPoint(x: CGFloat(index) * 40 - 140, y: 100)
        node.physicsBody = body
        scene.addChild(node)
        nodes[name] = node
    }
    let circle = nodes["circle"]!.physicsBody!
    circle.density = 2.5
    circle.friction = 0.6
    circle.restitution = 0.9
    circle.linearDamping = 0.3
    circle.angularDamping = 0.4
    circle.velocity = CGVector(dx: 10, dy: 20)
    circle.angularVelocity = 1.25
    circle.categoryBitMask = 0x2
    circle.collisionBitMask = 0x4
    circle.contactTestBitMask = 0x8
    circle.usesPreciseCollisionDetection = true
    let box = nodes["box"]!.physicsBody!
    box.isDynamic = false
    box.affectedByGravity = false
    box.allowsRotation = false
    box.mass = 3
    let square = nodes["square"]!.physicsBody!
    square.pinned = true
    square.categoryBitMask = 0xFFFF_FFF0
    let pin = SKPhysicsJointPin.joint(withBodyA: nodes["triangle"]!.physicsBody!, bodyB: square, anchor: CGPoint(x: -40, y: 100))
    pin.shouldEnableLimits = true
    pin.lowerAngleLimit = -0.5
    pin.upperAngleLimit = 0.75
    pin.frictionTorque = 0.2
    scene.physicsWorld.add(pin)
    try save(scene, as: "Physics")
}

// Emitters: a scene's, and one alone as an emitter file is.
do {
    func emitter(_ name: String) -> SKEmitterNode {
        let made = SKEmitterNode()
        made.name = name
        made.particleTexture = spark
        made.particleBirthRate = 120
        made.numParticlesToEmit = 300
        made.particleLifetime = 2
        made.particleLifetimeRange = 0.5
        made.particlePosition = CGPoint(x: 1, y: 2)
        made.particlePositionRange = CGVector(dx: 20, dy: 4)
        made.emissionAngle = 1.57
        made.emissionAngleRange = 0.4
        made.particleSpeed = 80
        made.particleSpeedRange = 20
        made.xAcceleration = 3
        made.yAcceleration = -40
        made.particleRotation = 0.1
        made.particleRotationRange = 0.2
        made.particleRotationSpeed = 0.3
        made.particleScale = 0.5
        made.particleScaleRange = 0.1
        made.particleScaleSpeed = -0.2
        made.particleAlpha = 0.9
        made.particleAlphaRange = 0.05
        made.particleAlphaSpeed = -0.4
        made.particleColor = color(1, 0.5, 0.25, 1)
        made.particleColorBlendFactor = 1
        made.particleBlendMode = .add
        made.particleZPosition = 2
        made.particleSize = CGSize(width: 6, height: 6)
        made.particleColorSequence = SKKeyframeSequence(keyframeValues: [color(1, 1, 0), color(1, 0, 0), color(0.2, 0.2, 0.2, 0)],
                                                        times: [0, 0.5, 1])
        made.particleAlphaSequence = SKKeyframeSequence(keyframeValues: [1, 0.5, 0], times: [0, 0.4, 1])
        made.particleScaleSequence = SKKeyframeSequence(keyframeValues: [0.25, 1], times: [0, 1])
        return made
    }
    try save(emitter("Sparks"), as: "Sparks")
    let scene = SKScene(size: CGSize(width: 320, height: 240))
    scene.name = "Fireworks"
    let target = SKNode()
    target.name = "trail"
    scene.addChild(target)
    let fountain = emitter("fountain")
    fountain.particleBirthRate = 30
    fountain.targetNode = target
    fountain.particleColorSequence = nil
    scene.addChild(fountain)
    try save(scene, as: "Fireworks")
}

// A tile map with its tile set: plain and animated tiles, in groups with rules.
do {
    let grass = SKTileDefinition(texture: texture("grass"), size: CGSize(width: 16, height: 16))
    grass.name = "grass"
    grass.placementWeight = 3
    let water = SKTileDefinition(textures: [texture("water"), texture("water2")],
                                 size: CGSize(width: 16, height: 16), timePerFrame: 0.5)
    water.name = "water"
    let grassGroup = SKTileGroup(tileDefinition: grass)
    grassGroup.name = "Grass"
    let waterGroup = SKTileGroup(tileDefinition: water)
    waterGroup.name = "Water"
    let set = SKTileSet(tileGroups: [grassGroup, waterGroup])
    set.name = "Terrain"
    set.defaultTileSize = CGSize(width: 16, height: 16)
    let map = SKTileMapNode(tileSet: set, columns: 4, rows: 3, tileSize: CGSize(width: 16, height: 16))
    map.name = "map"
    map.anchorPoint = CGPoint(x: 0, y: 0)
    map.color = color(0.9, 0.9, 1)
    map.colorBlendFactor = 0.5
    for column in 0..<4 {
        for row in 0..<3 where (column + row) % 3 != 2 {
            map.setTileGroup(column == row ? waterGroup : grassGroup, forColumn: column, row: row)
        }
    }
    try save(map, as: "Island")
}

// Reference nodes, and the scene they refer to.
do {
    let prop = SKScene(size: CGSize(width: 64, height: 64))
    prop.name = "Prop"
    let crate = SKSpriteNode(color: color(0.6, 0.4, 0.2), size: CGSize(width: 16, height: 16))
    crate.name = "crate"
    crate.position = CGPoint(x: 3, y: 4)
    prop.addChild(crate)
    try save(prop, as: "Prop")
    let scene = SKScene(size: CGSize(width: 320, height: 240))
    scene.name = "Yard"
    for (index, name) in ["left", "right"].enumerated() {
        guard let reference = SKReferenceNode(fileNamed: "Prop") else { fatalError("SpriteKit cannot find Prop.sks") }
        reference.name = name
        reference.position = CGPoint(x: CGFloat(index) * 100 - 50, y: 0)
        scene.addChild(reference)
    }
    try save(scene, as: "Yard")
}

// An action library, as Xcode's action editor saves one.
do {
    let library: [String: Any] = ["actions": [
        "Pulse": SKAction.sequence([.scale(to: 1.2, duration: 0.25), .scale(to: 1, duration: 0.25)]),
        "Chime": SKAction.repeat(.playSoundFileNamed(resource("beep.wav"), waitForCompletion: true), count: 2),
    ] as NSDictionary]
    try save(library as NSDictionary, as: "Library")
}

// A custom scene and sprite, which the fixture's own classes decode.
do {
    let scene = GameScene(size: CGSize(width: 200, height: 100))
    scene.name = "Custom"
    let sprite = GameSprite(color: color(0, 1, 0), size: CGSize(width: 8, height: 8))
    sprite.name = "player"
    sprite.physicsBody = SKPhysicsBody(circleOfRadius: 4)
    scene.addChild(sprite)
    try save(scene, as: "Custom")
}

print("wrote", directory.path)
