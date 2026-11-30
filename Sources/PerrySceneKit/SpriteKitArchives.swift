import CPerryGeometry
import Glibc
import PerryObjCInterop

// SpriteKit's archives: .sks files, which Xcode's scene, particle and action editors save as keyed archives of
// SpriteKit's own objects. A file is read with Foundation's NSKeyedUnarchiver, as SpriteKit reads one, so each
// archived object is made by its class's -initWithCoder: (an app's own subclass's too, which calls SpriteKit's):
// nodes, scenes, sprites, labels, emitters, tile maps and reference nodes here; textures, keyframe sequences,
// tile sets, physics bodies, the physics world, its joints and the actions nodes run beside their classes. As
// SpriteKit does, the reader takes PhysicsKit's names (PKPhysicsBody, PKPhysicsWorld) for SpriteKit's classes, a
// Mac's NSColor for UIColor in an iOS app, and a file's root class for the class it is read as, when that is a
// subclass of it (GameScene(fileNamed:) of a file of an SKScene).
//
// What the archives hold, and where, follows swift-sprite's readers of them (github.com/PureSwift/swift-sprite,
// MIT); the Diorama fixture's output (Tests/Fixtures/Darwin/Diorama) is Apple's SpriteKit's reading of its files.

// MARK: - Messages

extension NSObject {
    // NSCoder's.
    @ObjCMethod("containsValueForKey:") func skContainsValue(forKey key: String) -> Bool
    @ObjCMethod("decodeObjectForKey:") func skDecodeObject(forKey key: String) -> NSObject?
    @ObjCMethod("decodeDoubleForKey:") func skDecodeDouble(forKey key: String) -> Double
    @ObjCMethod("decodeBoolForKey:") func skDecodeBool(forKey key: String) -> Bool
    @ObjCMethod("decodeInt64ForKey:") func skDecodeInt64(forKey key: String) -> Int64

    // NSValue's, and NSNumber's.
    @ObjCMethod("pointValue") func skPointValue() -> CGPoint
    @ObjCMethod("sizeValue") func skSizeValue() -> CGSize
    @ObjCMethod("rectValue") func skRectValue() -> CGRect
    @ObjCMethod("doubleValue") func skDoubleValue() -> Double

    // NSData's.
    @ObjCMethod("length") func skLength() -> UInt
    @ObjCMethod("bytes") func skBytes() -> UnsafeRawPointer?

    // NSKeyedUnarchiver's.
    @ObjCMethod("initForReadingWithData:") func skInitForReading(data: NSObject) -> NSObject?
    @ObjCMethod("setRequiresSecureCoding:") func skSetRequiresSecureCoding(_ requires: Bool)
    @ObjCMethod("setClass:forClassName:") func skSetClass(_ cls: UnsafeMutableRawPointer?, forClassName name: String)
    @ObjCMethod("finishDecoding") func skFinishDecoding()

    // A class's.
    @ObjCMethod("isSubclassOfClass:") func skIsSubclass(of cls: UnsafeMutableRawPointer?) -> Bool

    /// An NSData's bytes.
    var skByteArray: [UInt8] {
        let count = Int(skLength())
        guard count > 0, let bytes = skBytes() else { return [] }
        return Array(UnsafeRawBufferPointer(start: bytes, count: count))
    }
}

/// What a node's or another object's -initWithCoder: reads, as SpriteKit's archives keep it: points, sizes and
/// rectangles as NSValues or their string forms, colours as their components under four keys, masks as signed
/// 32-bit numbers.
struct SKCoder {
    let coder: NSObject

    init(_ coder: NSObject) { self.coder = coder }

    func has(_ key: String) -> Bool { coder.skContainsValue(forKey: key) }
    func object(_ key: String) -> NSObject? { has(key) ? coder.skDecodeObject(forKey: key) : nil }
    func string(_ key: String) -> String? {
        guard let object = object(key), object.responds(to: "UTF8String") else { return nil }
        return object.stringValue
    }
    func number(_ key: String, _ fallback: CGFloat = 0) -> CGFloat { has(key) ? CGFloat(coder.skDecodeDouble(forKey: key)) : fallback }
    func double(_ key: String, _ fallback: Double = 0) -> Double { has(key) ? coder.skDecodeDouble(forKey: key) : fallback }
    func bool(_ key: String, _ fallback: Bool = false) -> Bool { has(key) ? coder.skDecodeBool(forKey: key) : fallback }
    func integer(_ key: String, _ fallback: Int = 0) -> Int { has(key) ? Int(coder.skDecodeDouble(forKey: key).rounded()) : fallback }
    /// A mask, archived as a signed 32-bit number.
    func mask(_ key: String, _ fallback: UInt32) -> UInt32 {
        has(key) ? UInt32(truncatingIfNeeded: coder.skDecodeInt64(forKey: key)) : fallback
    }
    func array(_ key: String) -> [NSObject] { object(key)?.as(NSArray.self)?.elements ?? [] }

    func point(_ key: String, _ fallback: CGPoint = .zero) -> CGPoint {
        object(key).map { SKCoder.numbers(of: $0, count: 2, value: { CGPoint(x: $0[0], y: $0[1]) }, nsValue: { $0.skPointValue() }) } ?? fallback
    }
    func size(_ key: String, _ fallback: CGSize = .zero) -> CGSize {
        object(key).map { SKCoder.numbers(of: $0, count: 2, value: { CGSize(width: $0[0], height: $0[1]) }, nsValue: { $0.skSizeValue() }) } ?? fallback
    }
    func rect(_ key: String, _ fallback: CGRect = .zero) -> CGRect {
        object(key).map {
            SKCoder.numbers(of: $0, count: 4, value: { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }, nsValue: { $0.skRectValue() })
        } ?? fallback
    }

    /// A colour of the app's platform from its components, `prefix` R, G, B and A; nil without them.
    func color(_ prefix: String) -> NSObject? {
        guard has(prefix + "R") || has(prefix + "A") else { return nil }
        return Platform.color(red: number(prefix + "R", 1), green: number(prefix + "G", 1), blue: number(prefix + "B", 1),
                              alpha: number(prefix + "A", 1))
    }

    /// The numbers of a value: an NSValue's, or those of its string form ("{x, y}", "{{x, y}, {w, h}}").
    static func numbers<T>(of object: NSObject, count: Int, value: ([CGFloat]) -> T, nsValue: (NSObject) -> T) -> T {
        if object.responds(to: "UTF8String") {
            let text = object.stringValue
            var numbers: [CGFloat] = [], current = ""
            for character in text + "," {
                if character.isNumber || "+-.eE".contains(character) {
                    current.append(character)
                } else if !current.isEmpty {
                    numbers.append(CGFloat(strtod(current, nil)))
                    current = ""
                }
            }
            return value(numbers + Array(repeating: 0, count: max(count - numbers.count, 0)))
        }
        return nsValue(object)
    }
}

// MARK: - Reading files

enum SKArchives {
    /// A file in the main bundle by its name, with or without its extension, or by its whole path.
    static func path(named name: String, type: String = "sks") -> String? {
        if name.hasPrefix("/") { return access(name, R_OK) == 0 ? name : nil }
        guard let base = NSBundle.main().resourcePath() else { return nil }
        let candidates = name.hasSuffix("." + type) ? ["\(base)/\(name)"] : ["\(base)/\(name).\(type)", "\(base)/\(name)"]
        return candidates.first { access($0, R_OK) == 0 }
    }

    /// The class name of a keyed archive's root object, read from its property list.
    static func rootClassName(_ bytes: [UInt8]) -> String? {
        guard case .dictionary(let archive)? = KeyedNib.parse(bytes), case .dictionary(let top)? = archive["$top"],
              case .array(let objects)? = archive["$objects"], case .uid(let root)? = top["root"], objects.indices.contains(root),
              case .dictionary(let fields) = objects[root], case .uid(let classID)? = fields["$class"], objects.indices.contains(classID),
              case .dictionary(let descriptor) = objects[classID], case .string(let name)? = descriptor["$classname"] else { return nil }
        return name
    }

    /// The root object of the archive at `path`, its classes as SpriteKit reads them. `receiver`, the class a
    /// node was asked of, stands for the root's class when it is a subclass of that (or the root's class is not
    /// the program's).
    static func unarchive(_ path: String, as receiver: ObjCClass? = nil) -> NSObject? {
        guard let data = NSData.contents(ofFile: path) else { return nil }
        let bytes = data.skByteArray
        guard let made = ObjCClass(named: "NSKeyedUnarchiver").object.allocated().skInitForReading(data: data) else { return nil }
        made.skSetRequiresSecureCoding(false)
        for (archived, cls) in [("PKPhysicsBody", SKPhysicsBody.objCClass), ("PKPhysicsWorld", SKPhysicsWorld.objCClass)] {
            made.skSetClass(cls.pointer, forClassName: archived)
        }
        if !Platform.isMac, let color = ObjCRuntime.registeredClassPair("UIColor") { made.skSetClass(color.cls, forClassName: "NSColor") }
        if let receiver, let root = rootClassName(bytes) {
            let archived = ObjCRuntime.registeredClassPair(root)?.cls
            if archived == nil || (archived != receiver.pointer && receiver.object.skIsSubclass(of: archived)) {
                made.skSetClass(receiver.pointer, forClassName: root)
            }
        }
        let root = made.skDecodeObject(forKey: "root")
        made.skFinishDecoding()
        return root
    }

    /// The node of the .sks file `name`, as `receiver` (+nodeWithFileNamed:'s receiver); nil without the file.
    static func node(named name: String, as receiver: ObjCClass) -> SKNode? {
        guard let path = path(named: name) else {
            SKActions.trace("no file \(name).sks")
            return nil
        }
        guard let root = unarchive(path, as: receiver), root.is(SKNode.self) else { return nil }
        return root.unsafeCast(to: SKNode.self)
    }

    // MARK: Action libraries

    /// The action libraries in the main bundle: .sks files of a dictionary of actions by name, read once.
    nonisolated(unsafe) private static var libraries: [String: NSObject]?

    static func action(named name: String) -> SKAction? {
        if libraries == nil {
            var found: [String: NSObject] = [:]
            for path in bundleFiles(ofType: "sks") {
                guard let data = NSData.contents(ofFile: path), let root = rootClassName(data.skByteArray),
                      root == "NSDictionary" || root == "NSMutableDictionary",
                      let library = unarchive(path)?.as(NSDictionary.self)?.object(forKey: "actions")?.as(NSDictionary.self) else { continue }
                for key in library.keys() { if found[key] == nil, let action = library.object(forKey: key) { found[key] = action } }
            }
            libraries = found
        }
        guard let action = libraries?[name], action.is(SKAction.self) else { return nil }
        return action.unsafeCast(to: SKAction.self).copied().unsafeCast(to: SKAction.self)
    }

    /// The paths of the main bundle's resources of a type, in name order.
    static func bundleFiles(ofType type: String) -> [String] {
        guard let base = NSBundle.main().resourcePath(), let directory = opendir(base) else { return [] }
        defer { closedir(directory) }
        var names: [String] = []
        while let entry = readdir(directory) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if name.hasSuffix("." + type) { names.append(name) }
        }
        return names.sorted().map { "\(base)/\($0)" }
    }
}

extension NSDictionary {
    @ObjCMethod("allKeys") func allKeys() -> NSArray
    /// The dictionary's keys, as strings.
    func keys() -> [String] { allKeys().elements.filter { $0.responds(to: "UTF8String") }.map(\.stringValue) }
}

// MARK: - Nodes

@ObjCCategory("SKNodeFiles")
extension SKNode {
    /// The node an .sks file in the main bundle holds, as the receiver's class; nil without one.
    @ObjCClassMethod("nodeWithFileNamed:")
    static func node(_ cls: ObjCClass, fileNamed name: String) -> SKNode? { SKArchives.node(named: name, as: cls) }

    @ObjCClassMethod("nodeWithFileNamed:securelyWithClasses:andError:")
    static func node(_ cls: ObjCClass, fileNamed name: String, securelyWithClasses classes: NSObject?,
                     andError error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> SKNode? {
        error?.pointee = nil
        return SKArchives.node(named: name, as: cls)
    }

    /// What every node's -initWithCoder: reads: its name, transform, alpha, whether it is hidden or paused, its
    /// children, body and user data, and the actions it was running, with their keys. A node's speed is not
    /// archived.
    func decodeNode(_ coder: NSObject) {
        let c = SKCoder(coder)
        let state = node
        state.name = c.string("_name")
        state.position = c.point("_position")
        state.zRotation = c.number("_zRotation")
        state.xScale = c.number("_xScale", 1)
        state.yScale = c.number("_yScale", 1)
        state.alpha = c.number("_opacity", 1)
        state.zPosition = c.number("_zPosition")
        state.hidden = c.bool("_hidden")
        state.paused = c.bool("_paused")
        for child in c.array("_children") where child.is(SKNode.self) { addChild(child.unsafeCast(to: SKNode.self)) }
        if let body = c.object("_PKPhysicsBody"), body.is(SKPhysicsBody.self) { setPhysicsBody(body.unsafeCast(to: SKPhysicsBody.self)) }
        if let data = c.object("_userData") { setUserData(data) }
        let keyed = c.object("_keyedActions")?.as(NSDictionary.self)
        let keys = keyed.map { dictionary in dictionary.keys().compactMap { key in dictionary.object(forKey: key).map { (key, $0.objcObject) } } } ?? []
        for action in c.array("_actions") where action.is(SKAction.self) {
            runAction(action.unsafeCast(to: SKAction.self), withKey: keys.first { $0.1 == action.objcObject }?.0)
        }
    }
}

@ObjCCategory("SKSpriteNodeCoding")
extension SKSpriteNode {
    @ObjCMethod("initWithCoder:")
    func initializeSprite(coder: NSObject) -> Self {
        decodeNode(coder)
        decodeSprite(coder)
        return self
    }

    /// A sprite's size (its bounds'), anchor, colour and how it is blended, centre rectangle and texture.
    func decodeSprite(_ coder: NSObject) {
        let c = SKCoder(coder)
        let state = node
        state.size = c.rect("_bounds").size
        state.anchor = c.point("_anchorPoint", CGPoint(x: 0.5, y: 0.5))
        if let color = c.color("_baseColor") { setColor(color) }
        state.colorBlendFactor = c.number("_colorMix")
        state.blendMode = c.integer("_blendMode")
        state.centerRect = c.rect("_centerRect", CGRect(x: 0, y: 0, width: 1, height: 1))
        if let texture = c.object("_texture"), texture.is(SKTexture.self) { state.texture = texture.unsafeCast(to: SKTexture.self) }
    }
}

@ObjCCategory("SKLabelNodeCoding")
extension SKLabelNode {
    @ObjCMethod("initWithCoder:")
    func initializeLabel(coder: NSObject) -> Self {
        decodeNode(coder)
        let c = SKCoder(coder)
        let state = node
        state.text = c.string("_text")
        state.fontName = c.string("_fontName")
        state.fontSize = c.number("_fontSize", 32)
        if let color = c.color("_fontColor") { SKSupport.replace(&state.fontColor, with: color.objcObject) }
        if let color = c.color("_color") { SKSupport.replace(&state.color, with: color.objcObject) }
        state.colorBlendFactor = c.number("_labelColorBlend")
        state.blendMode = c.integer("_labelBlendMode")
        state.horizontalAlignment = c.integer("_horizontalAlignmentMode")
        state.verticalAlignment = c.integer("_verticalAlignmentMode")
        state.numberOfLines = c.integer("_numberOfLines", 1)
        state.preferredMaxLayoutWidth = c.number("_preferredMaxLayoutWidth")
        // Drawn now, as setting its text draws it.
        setText(state.text)
        return self
    }
}

@ObjCCategory("SKSceneCoding")
extension SKScene {
    @ObjCMethod("initWithCoder:")
    func initializeScene(coder: NSObject) -> Self {
        decodeNode(coder)
        let c = SKCoder(coder)
        let state = node
        state.sceneSize = c.rect("Scene_bounds").size
        state.sceneAnchor = c.point("_anchorPoint")
        if let color = c.color("_backgroundColor") { setBackgroundColor(color) }
        state.scaleMode = c.integer("_scaleMode")
        if let camera = c.object("_camera"), camera.is(SKNode.self) { state.camera = camera.unsafeCast(to: SKNode.self) }
        if let world = c.object("_physicsWorld"), world.is(SKPhysicsWorld.self) { state.physicsWorld = world.unsafeCast(to: SKPhysicsWorld.self) }
        return self
    }
}

@ObjCCategory("SKCameraNodeCoding")
extension SKCameraNode {
    @ObjCMethod("initWithCoder:")
    func initializeCamera(coder: NSObject) -> Self {
        decodeNode(coder)
        return self
    }
}

// MARK: - Textures

@ObjCCategory("SKTextureCoding")
extension SKTexture {
    /// A texture by the name of its picture in the main bundle (or its path), the part of it it is, and how it
    /// is filtered.
    @ObjCMethod("initWithCoder:")
    func initializeTexture(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        if let name = c.string("_imgName") {
            let image = c.bool("_isPath") ? Platform.image(contentsOfFile: name) : Platform.image(named: name)
            state.image = Platform.cgImage(image).flatMap { ObjCRuntime.retain($0) }
            if image != nil { state.scale = max(Platform.scale(image), 1) }
            if image == nil { SKActions.trace("texture \(name): no picture") }
        }
        state.rect = c.rect("_textRect", CGRect(x: 0, y: 0, width: 1, height: 1))
        state.filtering = c.integer("_filteringMode", 1)
        return self
    }
}

// MARK: - Reference nodes

final class SKReferenceState: ObjectState {
    var fileName: String?
    var url: NSObject?
    var resolved = false
}

/// A node that is the contents of another .sks file, under a node of its own, as a scene editor places one.
@ObjCClass("SKReferenceNode")
open class SKReferenceNode: SKNode {
    static let referenceStates = StateTable<SKReferenceState>()
    var reference: SKReferenceState { SKReferenceNode.referenceStates[objcObject] }

    @ObjCMethod("dealloc")
    override func dealloc() {
        SKReferenceNode.referenceStates.remove(objcObject)
        super.dealloc()
    }

    @ObjCClassMethod("referenceNodeWithFileNamed:")
    static func make(_ cls: ObjCClass, fileNamed name: String) -> SKReferenceNode {
        cls.object.allocated().unsafeCast(to: SKReferenceNode.self).initialize(fileNamed: name)
    }

    @ObjCClassMethod("referenceNodeWithURL:")
    static func make(_ cls: ObjCClass, url: NSObject?) -> SKReferenceNode {
        cls.object.allocated().unsafeCast(to: SKReferenceNode.self).initialize(url: url)
    }

    @ObjCMethod("initWithFileNamed:")
    func initialize(fileNamed name: String) -> Self {
        reference.fileName = name
        resolveReferenceNode()
        return self
    }

    @ObjCMethod("initWithURL:")
    func initialize(url: NSObject?) -> Self {
        reference.url = url
        resolveReferenceNode()
        return self
    }

    @ObjCMethod("initWithCoder:")
    func initializeReference(coder: NSObject) -> Self {
        decodeNode(coder)
        let c = SKCoder(coder)
        reference.fileName = c.string("_referenceFileName")
        reference.url = c.object("_referenceURL")
        resolveReferenceNode()
        return self
    }

    /// Reads the file, and puts its root's children under a node of their own, this node's child.
    @ObjCMethod("resolveReferenceNode")
    func resolveReferenceNode() {
        guard !reference.resolved else { return }
        reference.resolved = true
        let path = reference.fileName.flatMap { SKArchives.path(named: $0) } ?? reference.url.flatMap { url -> String? in
            url.responds(to: "path") ? url.scnSendPath() : nil
        }
        guard let path, let root = SKArchives.unarchive(path), root.is(SKNode.self) else { return }
        let loaded = root.unsafeCast(to: SKNode.self)
        let holder = SKNode.objCClass.object.allocated().unsafeCast(to: SKNode.self)
        for child in loaded.node.children {
            child.unsafeCast(to: SKNode.self).node.parent = nil
            holder.addChild(child.unsafeCast(to: SKNode.self))
        }
        loaded.node.children = []
        addChild(holder)
        skSendDidLoadReferenceNode(holder)
    }

    @ObjCMethod("didLoadReferenceNode:") func didLoadReferenceNode(_ node: SKNode?) {}
}

extension NSObject {
    @ObjCMethod("didLoadReferenceNode:") func skSendDidLoadReferenceNode(_ node: SKNode?)
}

// MARK: - Actions by name

@ObjCCategory("SKActionLibraries")
extension SKAction {
    /// An action of an action library (an .sks file of named actions) in the main bundle; nil without one.
    @ObjCClassMethod("actionNamed:")
    static func action(_ cls: ObjCClass, named name: String) -> SKAction? { SKArchives.action(named: name) }

    /// The same, taking `duration`.
    @ObjCClassMethod("actionNamed:duration:")
    static func action(_ cls: ObjCClass, named name: String, duration: Double) -> SKAction? {
        guard let action = SKArchives.action(named: name) else { return nil }
        action.setDuration(duration)
        return action
    }

    @ObjCClassMethod("actionNamed:fromURL:")
    static func action(_ cls: ObjCClass, named name: String, fromURL url: NSObject?) -> SKAction? { SKArchives.action(named: name) }

    @ObjCClassMethod("actionNamed:fromURL:duration:")
    static func action(_ cls: ObjCClass, named name: String, fromURL url: NSObject?, duration: Double) -> SKAction? {
        action(cls, named: name, duration: duration)
    }
}
