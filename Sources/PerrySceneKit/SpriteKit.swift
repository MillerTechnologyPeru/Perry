import CPerryGeometry
import Glibc
import PerryObjCInterop
import SpriteCore

// SpriteKit's scene graph. A scene's nodes are kept as nodes (position,
// rotation, scale, alpha, z position, and for sprites and shapes what they
// show); a view presenting a scene runs its frames — the scene's -update:,
// then the evaluate, simulate and finish steps — and then draws the scene
// itself with OpenGL ES (SpriteKitRenderer.swift), showing the frame in its
// own layer: nodes are not QuartzCore layers. There are no actions,
// physics, effects, text, video or particles.

// MARK: - Messages

extension NSObject {
    // Colours' and images'.
    @ObjCMethod("CGColor") func skCGColor() -> UnsafeMutableRawPointer?
    @ObjCMethod("CGImage") func skCGImage() -> UnsafeMutableRawPointer?
    @ObjCMethod("imageNamed:") func skImageNamed(_ name: String) -> NSObject?

    // The scene's and the view's, sent so overrides run.
    @ObjCMethod("update:") func skSendUpdate(_ time: Double)
    @ObjCMethod("didEvaluateActions") func skSendDidEvaluateActions()
    @ObjCMethod("didSimulatePhysics") func skSendDidSimulatePhysics()
    @ObjCMethod("didFinishUpdate") func skSendDidFinishUpdate()
    @ObjCMethod("didMoveToView:") func skSendDidMove(to view: SKView)
    @ObjCMethod("willMoveFromView:") func skSendWillMove(from view: SKView)
    @ObjCMethod("didChangeSize:") func skSendDidChangeSize(_ oldSize: CGSize)
    /// Sent so that a scene which watches its size hears the view change it.
    @ObjCMethod("setSize:") func skSendSetSize(_ size: CGSize)
    @ObjCMethod("anyObject") func skAnyObject() -> NSObject?
    /// An SKView delegate's: whether the view draws its scene this frame.
    @ObjCMethod("view:shouldRenderAtTime:") func skShouldRender(_ view: SKView, atTime time: Double) -> Bool
    @ObjCMethod("initWithTexture:color:size:") func skSendInit(texture: SKTexture?, color: NSObject?, size: CGSize) -> NSObject
}

// MARK: - Colors and the clock

enum SKSupport {
    nonisolated(unsafe) static var white: CGRef?
    nonisolated(unsafe) static var black: CGRef?

    /// The CGColor of a UIColor-like object, white without one.
    static func cgColor(_ color: UnsafeMutableRawPointer?) -> CGRef? {
        if let color { return NSObject(color).skCGColor() }
        if white == nil { white = CG.colorCreateSRGB(1, 1, 1, 1) }
        return white
    }

    static var blackColor: CGRef? {
        if black == nil { black = CG.colorCreateSRGB(0, 0, 0, 1) }
        return black
    }

    /// Takes a reference to `object` in `slot`, giving up the one it had.
    static func replace(_ slot: inout UnsafeMutableRawPointer?, with object: UnsafeMutableRawPointer?) {
        let kept = object.flatMap { ObjCRuntime.retain($0) }
        let old = slot
        slot = kept
        ObjCRuntime.release(old)
    }

    static func union(_ a: CGRect, _ b: CGRect) -> CGRect {
        let minX = min(a.minX, b.minX), minY = min(a.minY, b.minY)
        return CGRect(x: minX, y: minY, width: max(a.maxX, b.maxX) - minX, height: max(a.maxY, b.maxY) - minY)
    }

    static func now() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    /// The scene's coordinates for a node's, and back: from a node to its
    /// scene, without the scene's own anchor shift.
    static func rotationScale(_ node: SKNodeState) -> CGAffineTransform {
        let cosine = CGFloat(cos(Double(node.zRotation))), sine = CGFloat(sin(Double(node.zRotation)))
        return CGAffineTransform(a: cosine * node.xScale, b: sine * node.xScale, c: -sine * node.yScale, d: cosine * node.yScale,
                                 tx: node.position.x, ty: node.position.y)
    }
}

// MARK: - SKTexture

final class SKTextureState: ObjectState {
    /// The picture, retained, and the part of it this is: the unit rectangle
    /// by default, with its origin at the bottom left as SpriteKit's is.
    var image: CGRef?
    var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// An atlas's: the picture is turned a quarter clockwise in its page.
    var rotated = false
    var filtering = 1   // SKTextureFilteringMode: nearest 0, linear 1
    /// The picture's pixels to a point: an image's scale (a @3x picture's 3).
    var scale: CGFloat = 1
    deinit { if let image { CG.release(image) } }

    /// The size in points: a turned picture's across is its height in its page.
    var size: CGSize {
        guard let image else { return .zero }
        let width = CGFloat(CG.imageGetWidth(image)) * rect.width / scale, height = CGFloat(CG.imageGetHeight(image)) * rect.height / scale
        return rotated ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Its part of the picture, upright, the top row first; none without a picture.
    func pixels() -> PixelBuffer? {
        guard let image else { return nil }
        let width = CG.imageGetWidth(image), height = CG.imageGetHeight(image)
        guard width > 0, height > 0, let space = CG.colorSpaceCreateDeviceRGB(),
              let bitmap = CG.bitmapContextCreate(nil, width, height, 8, width * 4, space, 1 | 0x4000) else { return nil }
        defer { CG.release(bitmap); CG.release(space) }
        CG.drawImage(bitmap, CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)), image)
        guard let data = CG.bitmapContextGetData(bitmap) else { return nil }
        let left = min(max(Int((rect.minX * CGFloat(width)).rounded()), 0), width)
        let right = min(max(Int((rect.maxX * CGFloat(width)).rounded()), left), width)
        let top = min(max(Int(((1 - rect.maxY) * CGFloat(height)).rounded()), 0), height)
        let bottom = min(max(Int(((1 - rect.minY) * CGFloat(height)).rounded()), top), height)
        let across = rotated ? bottom - top : right - left, down = rotated ? right - left : bottom - top
        var bytes: [UInt8] = []
        bytes.reserveCapacity(across * down * 4)
        for y in 0..<down {
            for x in 0..<across {
                // A turned picture's left column is its page's top row.
                let column = rotated ? right - 1 - y : left + x, row = rotated ? top + x : top + y
                bytes.append(contentsOf: UnsafeRawBufferPointer(start: data + (row * width + column) * 4, count: 4))
            }
        }
        return PixelBuffer(width: across, height: down, pixels: bytes)
    }
}

@ObjCClass("SKTexture")
open class SKTexture: NSObject {
    static let states = StateTable<SKTextureState>()
    var state: SKTextureState { SKTexture.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKTexture.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKTexture.objCClass.pointer)
    }

    static func make(_ cls: ObjCClass, image: CGRef?) -> SKTexture {
        let texture = cls.object.allocated().unsafeCast(to: SKTexture.self)
        texture.state.image = image.flatMap { ObjCRuntime.retain($0) }
        return texture
    }

    @ObjCClassMethod("textureWithImage:")
    static func texture(_ cls: ObjCClass, image: NSObject?) -> SKTexture {
        let texture = make(cls, image: Platform.cgImage(image))
        if image != nil {
            let scale = Platform.scale(image)
            if scale > 0 { texture.state.scale = scale }
        }
        return texture
    }

    @ObjCClassMethod("textureWithCGImage:")
    static func texture(_ cls: ObjCClass, cgImage: UnsafeMutableRawPointer?) -> SKTexture { make(cls, image: cgImage) }

    @ObjCClassMethod("textureWithImageNamed:")
    static func texture(_ cls: ObjCClass, imageNamed name: String) -> SKTexture {
        let image = Platform.image(named: name)
        let texture = make(cls, image: Platform.cgImage(image))
        // A texture is as large as its image is in points.
        if let image, Platform.isImage(image) {
            let scale = Platform.scale(image)
            if scale > 0 { texture.state.scale = scale }
        }
        return texture
    }

    @ObjCClassMethod("textureWithRect:inTexture:")
    static func texture(_ cls: ObjCClass, rect: CGRect, in base: SKTexture) -> SKTexture {
        let texture = make(cls, image: base.state.image)
        // The rectangle is in the base's own unit square, which may itself be
        // a part of the picture.
        let outer = base.state.rect
        texture.state.rect = CGRect(x: outer.minX + rect.minX * outer.width, y: outer.minY + rect.minY * outer.height,
                                    width: rect.width * outer.width, height: rect.height * outer.height)
        texture.state.filtering = base.state.filtering
        texture.state.scale = base.state.scale
        return texture
    }

    @ObjCMethod("initWithImage:")
    func initialize(image: NSObject?) -> Self {
        state.image = Platform.cgImage(image).flatMap { ObjCRuntime.retain($0) }
        return self
    }

    @ObjCMethod("initWithCGImage:")
    func initialize(cgImage: UnsafeMutableRawPointer?) -> Self {
        state.image = cgImage.flatMap { ObjCRuntime.retain($0) }
        return self
    }

    @ObjCMethod("size") func size() -> CGSize { state.size }
    @ObjCMethod("textureRect") func textureRect() -> CGRect { state.rect }
    @ObjCMethod("CGImage") func cgImage() -> UnsafeMutableRawPointer? { state.image }
    @ObjCMethod("filteringMode") func filteringMode() -> Int { state.filtering }
    @ObjCMethod("setFilteringMode:") func setFilteringMode(_ mode: Int) { state.filtering = mode }
    @ObjCMethod("usesMipmaps") func usesMipmaps() -> Bool { false }
    @ObjCMethod("setUsesMipmaps:") func setUsesMipmaps(_ uses: Bool) {}
    @ObjCMethod("preloadWithCompletionHandler:") func preload(completionHandler: ObjCBlock?) {}
    @ObjCClassMethod("preloadTextures:withCompletionHandler:")
    static func preload(_ cls: ObjCClass, textures: NSObject?, completionHandler: ObjCBlock?) {}
}

// MARK: - SKNode

final class SKNodeState: ObjectState {
    var position = CGPoint.zero
    var zPosition: CGFloat = 0
    var zRotation: CGFloat = 0
    var xScale: CGFloat = 1
    var yScale: CGFloat = 1
    var alpha: CGFloat = 1
    var hidden = false
    var paused = false
    var speed: CGFloat = 1
    var userInteractionEnabled = false
    var name: String?
    /// An app's dictionary of its own, retained.
    var userData: NSObject?
    /// The parent, which retains this node; not retained.
    var parent: UnsafeMutableRawPointer?
    var children: [NSObject] = []

    // A sprite's.
    var texture: SKTexture?
    var size = CGSize.zero
    var anchor = CGPoint(x: 0.5, y: 0.5)
    var color: UnsafeMutableRawPointer?
    var colorBlendFactor: CGFloat = 0
    var blendMode = 0
    /// The part of its texture that stretches, in its unit square.
    var centerRect = CGRect(x: 0, y: 0, width: 1, height: 1)

    var running: [SKRunning] = []

    // A label's.
    var text: String?
    var fontName: String?
    var fontSize: CGFloat = 32
    var fontColor: UnsafeMutableRawPointer?
    var horizontalAlignment = 0   // SKLabelHorizontalAlignmentMode: center 0, left 1, right 2
    var verticalAlignment = 0     // SKLabelVerticalAlignmentMode: baseline 0, center 1, top 2, bottom 3

    var numberOfLines = 1, lineBreakMode = 4
    var preferredMaxLayoutWidth: CGFloat = 0

    // A shape's.
    var lineJoin = 0, lineCap = 0
    var miterLimit: CGFloat = 0.5
    var path: CGRef?
    var fillColor: UnsafeMutableRawPointer?
    var strokeColor: UnsafeMutableRawPointer?
    var lineWidth: CGFloat = 1
    var glowWidth: CGFloat = 0

    // A scene's.
    var sceneSize = CGSize.zero
    var scaleMode = 0   // SKSceneScaleMode: fill 0, aspectFill 1, aspectFit 2, resizeFill 3
    var sceneAnchor = CGPoint.zero
    var backgroundColor: UnsafeMutableRawPointer?
    var view: UnsafeMutableRawPointer?
    /// The engine a scene's sounds are played through, made when it is asked for.
    var audioEngine: NSObject?
    /// The node the scene is seen from, and the world its bodies move in.
    var camera: SKNode?
    var physicsWorld: SKPhysicsWorld?

    // Any node's: its body, a crop node's mask, and the shader it is drawn with (kept; nothing draws by it yet).
    var physicsBody: SKPhysicsBody?
    var maskNode: SKNode?
    var shader: NSObject?

    deinit {
        ObjCRuntime.release(color)
        ObjCRuntime.release(fillColor)
        ObjCRuntime.release(strokeColor)
        ObjCRuntime.release(fontColor)
        ObjCRuntime.release(backgroundColor)
        if let path { CG.release(path) }
    }
}

/// A UIResponder in an iOS app, an NSResponder in a Mac app.
@ObjCClass("SKNode")
open class SKNode: NSObject {
    open override class var objCSuperclassName: String? { Platform.responderClassName }

    static let nodeStates = StateTable<SKNodeState>()
    var node: SKNodeState { SKNode.nodeStates[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        for child in node.children { SKNode.nodeStates.existing(child.objcObject)?.parent = nil }
        SKNode.nodeStates.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKNode.objCClass.pointer)
    }

    @ObjCClassMethod("node") static func make(_ cls: ObjCClass) -> SKNode { cls.object.allocated().unsafeCast(to: SKNode.self) }

    @ObjCMethod("init") func initialize() -> Self { self }
    @ObjCMethod("initWithCoder:") func initialize(coder: NSObject) -> Self {
        decodeNode(coder)
        return self
    }

    @ObjCMethod("position") func position() -> CGPoint { node.position }
    @ObjCMethod("setPosition:") func setPosition(_ position: CGPoint) { node.position = position }
    @ObjCMethod("zPosition") func zPosition() -> CGFloat { node.zPosition }
    @ObjCMethod("setZPosition:") func setZPosition(_ z: CGFloat) { node.zPosition = z }
    @ObjCMethod("zRotation") func zRotation() -> CGFloat { node.zRotation }
    @ObjCMethod("setZRotation:") func setZRotation(_ rotation: CGFloat) { node.zRotation = rotation }
    @ObjCMethod("xScale") func xScale() -> CGFloat { node.xScale }
    @ObjCMethod("setXScale:") func setXScale(_ scale: CGFloat) { node.xScale = scale }
    @ObjCMethod("yScale") func yScale() -> CGFloat { node.yScale }
    @ObjCMethod("setYScale:") func setYScale(_ scale: CGFloat) { node.yScale = scale }
    @ObjCMethod("setScale:") func setScale(_ scale: CGFloat) { node.xScale = scale; node.yScale = scale }
    @ObjCMethod("alpha") func alpha() -> CGFloat { node.alpha }
    @ObjCMethod("setAlpha:") func setAlpha(_ alpha: CGFloat) { node.alpha = alpha }
    @ObjCMethod("isHidden") func isHidden() -> Bool { node.hidden }
    @ObjCMethod("setHidden:") func setHidden(_ hidden: Bool) { node.hidden = hidden }
    @ObjCMethod("isPaused") func isPaused() -> Bool { node.paused }
    @ObjCMethod("setPaused:") func setPaused(_ paused: Bool) { node.paused = paused }
    @ObjCMethod("speed") func speed() -> CGFloat { node.speed }
    @ObjCMethod("setSpeed:") func setSpeed(_ speed: CGFloat) { node.speed = speed }
    @ObjCMethod("isUserInteractionEnabled") func isUserInteractionEnabled() -> Bool { node.userInteractionEnabled }
    @ObjCMethod("setUserInteractionEnabled:") func setUserInteractionEnabled(_ enabled: Bool) { node.userInteractionEnabled = enabled }
    @ObjCMethod("name") func name() -> String? { node.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { node.name = name }
    @ObjCMethod("userData") func userData() -> NSObject? { node.userData }
    @ObjCMethod("setUserData:") func setUserData(_ data: NSObject?) { node.userData = data }
    /// A copy of the node, with copies of its children, of its own class; its actions and its body are not copied.
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> SKNode {
        // Of the object's own class, which may be an app's.
        let cls = ObjCRuntime.objectClass(objcObject).map { ObjCClass($0) } ?? SKNode.objCClass
        let made = cls.object.allocated().unsafeCast(to: SKNode.self)
        let (from, to) = (node, made.node)
        (to.position, to.zPosition, to.zRotation, to.xScale, to.yScale) = (from.position, from.zPosition, from.zRotation, from.xScale, from.yScale)
        (to.alpha, to.hidden, to.paused, to.speed, to.userInteractionEnabled, to.name) = (from.alpha, from.hidden, from.paused, from.speed, from.userInteractionEnabled, from.name)
        (to.texture, to.size, to.anchor, to.colorBlendFactor, to.blendMode) = (from.texture, from.size, from.anchor, from.colorBlendFactor, from.blendMode)
        (to.text, to.fontName, to.fontSize, to.horizontalAlignment, to.verticalAlignment) = (from.text, from.fontName, from.fontSize, from.horizontalAlignment, from.verticalAlignment)
        (to.lineWidth, to.glowWidth, to.sceneSize, to.scaleMode, to.sceneAnchor) = (from.lineWidth, from.glowWidth, from.sceneSize, from.scaleMode, from.sceneAnchor)
        SKSupport.replace(&to.color, with: from.color)
        SKSupport.replace(&to.fontColor, with: from.fontColor)
        SKSupport.replace(&to.fillColor, with: from.fillColor)
        SKSupport.replace(&to.strokeColor, with: from.strokeColor)
        SKSupport.replace(&to.backgroundColor, with: from.backgroundColor)
        if let path = from.path { to.path = ObjCRuntime.retain(path) }
        if let emitter = SKEmitterNode.emitterStates.existing(objcObject) { SKEmitterNode.emitterStates[made.objcObject].copy(from: emitter) }
        if let map = SKTileMapNode.mapStates.existing(objcObject) { SKTileMapNode.mapStates[made.objcObject].copy(from: map) }
        for child in from.children {
            let copied = child.unsafeCast(to: SKNode.self).copy(zone: zone)
            copied.node.parent = made.objcObject
            to.children.append(copied)
        }
        return made
    }

    // A node passes the touches it does nothing with to its parent, as a responder does.
    @ObjCMethod("touchesBegan:withEvent:") func touchesBegan(_ touches: NSObject, with event: NSObject?) { parent()?.sendTouchesBegan(touches, with: event) }
    @ObjCMethod("touchesMoved:withEvent:") func touchesMoved(_ touches: NSObject, with event: NSObject?) { parent()?.sendTouchesMoved(touches, with: event) }
    @ObjCMethod("touchesEnded:withEvent:") func touchesEnded(_ touches: NSObject, with event: NSObject?) { parent()?.sendTouchesEnded(touches, with: event) }
    @ObjCMethod("touchesCancelled:withEvent:") func touchesCancelled(_ touches: NSObject, with event: NSObject?) {
        parent()?.sendTouchesCancelled(touches, with: event)
    }
    @ObjCMethod("nextResponder") func nextResponder() -> NSObject? { parent() }

    @ObjCMethod("physicsBody") func physicsBody() -> SKPhysicsBody? { node.physicsBody }
    @ObjCMethod("setPhysicsBody:") func setPhysicsBody(_ body: SKPhysicsBody?) {
        node.physicsBody?.body.node = nil
        node.physicsBody = body
        guard let body = body?.body else { return }
        body.node = objcObject
        body.fitted = CGPoint(x: node.xScale, y: node.yScale)
    }
    @ObjCMethod("shader") func shader() -> NSObject? { node.shader }
    @ObjCMethod("setShader:") func setShader(_ shader: NSObject?) { node.shader = shader }

    @ObjCMethod("parent") func parent() -> SKNode? { node.parent.map { SKNode(objcObject: $0, ownership: .retain) } }
    @ObjCMethod("children") func children() -> NSObject { NSMutableArray.of(node.children) }

    @ObjCMethod("scene")
    func scene() -> SKScene? {
        var current = objcObject
        while let parent = SKNode.nodeStates.existing(current)?.parent { current = parent }
        let top = SKNode(objcObject: current, ownership: .retain)
        return top.as(SKScene.self)
    }

    @ObjCMethod("addChild:")
    func addChild(_ child: SKNode) {
        guard child.objcObject != objcObject, child.node.parent == nil else { return }
        child.node.parent = objcObject
        node.children.append(child)
    }

    @ObjCMethod("insertChild:atIndex:")
    func insertChild(_ child: SKNode, at index: Int) {
        guard child.objcObject != objcObject, child.node.parent == nil else { return }
        child.node.parent = objcObject
        node.children.insert(child, at: min(max(index, 0), node.children.count))
    }

    @ObjCMethod("removeFromParent")
    func removeFromParent() {
        guard let parent = node.parent, let state = SKNode.nodeStates.existing(parent) else { return }
        // The child may be released with the last reference; hold it while it goes.
        let held = SKNode(objcObject: objcObject, ownership: .retain)
        state.children.removeAll { $0.objcObject == held.objcObject }
        node.parent = nil
    }

    @ObjCMethod("removeAllChildren")
    func removeAllChildren() {
        let children = node.children
        node.children = []
        for child in children { SKNode.nodeStates.existing(child.objcObject)?.parent = nil }
    }

    @ObjCMethod("removeChildrenInArray:")
    func removeChildren(in array: NSArray?) {
        for child in array?.elements ?? [] where SKNode.nodeStates.existing(child.objcObject)?.parent == objcObject {
            child.unsafeCast(to: SKNode.self).removeFromParent()
        }
    }

    @ObjCMethod("childNodeWithName:")
    func childNode(withName name: String) -> SKNode? {
        if name.hasPrefix("/") || name == "*" { return nodes(matching: name).first }
        return node.children.first { SKNode.nodeStates.existing($0.objcObject)?.name == name }?.unsafeCast(to: SKNode.self)
    }

    @ObjCMethod("inParentHierarchy:")
    func inParentHierarchy(_ ancestor: SKNode) -> Bool {
        var current: UnsafeMutableRawPointer? = objcObject
        while let node = current {
            if node == ancestor.objcObject { return true }
            current = SKNode.nodeStates.existing(node)?.parent
        }
        return false
    }


    // MARK: Coordinates

    /// From this node's coordinates to its scene's (or its topmost
    /// ancestor's).
    func toScene() -> CGAffineTransform {
        var matrix = CGAffineTransform.identity
        var current: UnsafeMutableRawPointer? = objcObject
        while let object = current, let state = SKNode.nodeStates.existing(object) {
            if state.parent != nil || !(SKNode(objcObject: object, ownership: .retain).is(SKScene.self)) {
                matrix = matrix.concatenating(SKSupport.rotationScale(state))
            }
            current = state.parent
        }
        return matrix
    }

    @ObjCMethod("convertPoint:fromNode:")
    func convertPoint(_ point: CGPoint, from other: SKNode) -> CGPoint {
        toScene().inverted.apply(other.toScene().apply(point))
    }

    @ObjCMethod("convertPoint:toNode:")
    func convertPoint(_ point: CGPoint, to other: SKNode) -> CGPoint {
        other.toScene().inverted.apply(toScene().apply(point))
    }

    @ObjCMethod("containsPoint:")
    func contains(_ point: CGPoint) -> Bool { calculateAccumulatedFrame().contains(point) }

    /// The nodes below this one at a point of its coordinates, the one drawn last (on top) first: each node
    /// whose own picture, text or shape has the point, or whose children's frames together have it.
    func nodes(at point: CGPoint) -> [SKNode] {
        var found: [(node: SKNode, z: CGFloat, order: Int)] = []
        var order = 0
        func visit(_ parent: SKNode, _ local: CGPoint, _ z: CGFloat) {
            for child in parent.node.children.map({ $0.unsafeCast(to: SKNode.self) }) {
                let state = child.node
                order += 1
                let depth = z + state.zPosition
                if child.calculateAccumulatedFrame().contains(local) { found.append((child, depth, order)) }
                visit(child, SKSupport.rotationScale(state).inverted.apply(local), depth)
            }
        }
        visit(self, point, 0)
        return found.sorted { ($0.z, $0.order) > ($1.z, $1.order) }.map(\.node)
    }

    @ObjCMethod("nodesAtPoint:") func nodesAtPoint(_ point: CGPoint) -> NSObject { NSMutableArray.of(nodes(at: point)) }
    /// The node on top at the point, or this one when none is.
    @ObjCMethod("nodeAtPoint:") func nodeAtPoint(_ point: CGPoint) -> SKNode { nodes(at: point).first ?? self }

    /// Whether the two nodes' frames, with their children's, overlap, in the scene.
    @ObjCMethod("intersectsNode:")
    func intersects(_ other: SKNode) -> Bool {
        func placed(_ node: SKNode) -> CGRect {
            let frame = node.calculateAccumulatedFrame()
            guard let parent = node.parent() else { return frame }
            let matrix = parent.toScene()
            let corners = [CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.maxY),
                           CGPoint(x: frame.minX, y: frame.maxY)].map { matrix.apply($0) }
            let xs = corners.map(\.x), ys = corners.map(\.y)
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
        let (a, b) = (placed(self), placed(other))
        return a.maxX > b.minX && a.minX < b.maxX && a.maxY > b.minY && a.minY < b.maxY
    }

    /// The nodes a search names: a name among the children, `//name` anywhere below, `*` for any.
    func nodes(matching search: String) -> [SKNode] {
        let deep = search.hasPrefix("//")
        let name = deep ? String(search.dropFirst(2)) : search.hasPrefix("/") ? String(search.dropFirst()) : search
        var found: [SKNode] = []
        func visit(_ parent: SKNode) {
            for child in parent.node.children.map({ $0.unsafeCast(to: SKNode.self) }) {
                if name == "*" || child.node.name == name { found.append(child) }
                if deep { visit(child) }
            }
        }
        visit(self)
        return found
    }

    @ObjCMethod("enumerateChildNodesWithName:usingBlock:")
    func enumerateChildNodes(withName name: String, using block: ObjCBlock) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutablePointer<Bool>) -> Void
        let invoke = block.function(as: Invoke.self)
        var stop = false
        for found in nodes(matching: name) {
            invoke(block.object, found.objcObject, &stop)
            if stop { break }
        }
    }

    @ObjCMethod("objectForKeyedSubscript:") func nodes(named name: String) -> NSObject { NSMutableArray.of(nodes(matching: name)) }

    /// The frame of the node's own picture or path in its parent's
    /// coordinates, with its children's.
    @ObjCMethod("calculateAccumulatedFrame")
    func calculateAccumulatedFrame() -> CGRect {
        var frame = ownFrame()
        for child in node.children {
            let childFrame = child.unsafeCast(to: SKNode.self).calculateAccumulatedFrame()
            guard childFrame.width > 0 || childFrame.height > 0 else { continue }
            frame = frame.width > 0 || frame.height > 0 ? SKSupport.union(frame, childFrame) : childFrame
        }
        return frame
    }

    @ObjCMethod("frame") func frame() -> CGRect { ownFrame() }

    func ownFrame() -> CGRect {
        let state = node
        let local: CGRect
        if state.texture != nil || state.size != .zero {
            local = CGRect(x: -state.anchor.x * state.size.width, y: -state.anchor.y * state.size.height,
                           width: state.size.width, height: state.size.height)
        } else if let path = state.path {
            local = CG.pathGetBoundingBox(path)
        } else {
            return CGRect(origin: state.position, size: .zero)
        }
        return SKSupport.rotationScale(state).apply(local)
    }
}

// MARK: - SKSpriteNode

@ObjCClass("SKSpriteNode")
open class SKSpriteNode: SKNode {
    private func configure(texture: SKTexture?, size: CGSize, color: UnsafeMutableRawPointer? = nil) {
        node.texture = texture
        node.size = size
        if let color { SKSupport.replace(&node.color, with: color); node.colorBlendFactor = 0 }
    }

    // Every way of making a sprite goes through initWithTexture:color:size:, sent so that a subclass's own
    // (where a Swift subclass sets its properties up) runs, as SpriteKit's do.
    private static func make(_ cls: ObjCClass, texture: SKTexture?, size: CGSize?, color: NSObject? = nil) -> SKSpriteNode {
        cls.object.allocated().skSendInit(texture: texture, color: color ?? Platform.color(white: 1), size: size ?? texture?.state.size ?? .zero)
            .unsafeCast(to: SKSpriteNode.self)
    }

    @ObjCClassMethod("spriteNodeWithTexture:")
    static func sprite(_ cls: ObjCClass, texture: SKTexture?) -> SKSpriteNode { make(cls, texture: texture, size: nil) }
    @ObjCClassMethod("spriteNodeWithTexture:size:")
    static func sprite(_ cls: ObjCClass, texture: SKTexture?, size: CGSize) -> SKSpriteNode { make(cls, texture: texture, size: size) }
    @ObjCClassMethod("spriteNodeWithImageNamed:")
    static func sprite(_ cls: ObjCClass, imageNamed name: String) -> SKSpriteNode {
        make(cls, texture: SKTexture.texture(SKTexture.objCClass, imageNamed: name), size: nil)
    }
    @ObjCClassMethod("spriteNodeWithColor:size:")
    static func sprite(_ cls: ObjCClass, color: NSObject?, size: CGSize) -> SKSpriteNode { make(cls, texture: nil, size: size, color: color) }

    @ObjCMethod("init") override func initialize() -> Self {
        _ = skSendInit(texture: nil, color: Platform.color(white: 1), size: .zero)
        return self
    }
    @ObjCMethod("initWithTexture:") func initialize(texture: SKTexture?) -> Self {
        _ = skSendInit(texture: texture, color: Platform.color(white: 1), size: texture?.state.size ?? .zero)
        return self
    }
    @ObjCMethod("initWithTexture:size:") func initialize(texture: SKTexture?, size: CGSize) -> Self {
        _ = skSendInit(texture: texture, color: Platform.color(white: 1), size: size)
        return self
    }
    /// The designated initializer.
    @ObjCMethod("initWithTexture:color:size:") func initialize(texture: SKTexture?, color: NSObject?, size: CGSize) -> Self {
        configure(texture: texture, size: size, color: color?.objcObject)
        return self
    }
    @ObjCMethod("initWithImageNamed:") func initialize(imageNamed name: String) -> Self {
        let texture = SKTexture.texture(SKTexture.objCClass, imageNamed: name)
        _ = skSendInit(texture: texture, color: Platform.color(white: 1), size: texture.state.size)
        return self
    }
    @ObjCMethod("initWithColor:size:") func initialize(color: NSObject?, size: CGSize) -> Self {
        _ = skSendInit(texture: nil, color: color, size: size)
        return self
    }

    @ObjCMethod("texture") func texture() -> SKTexture? { node.texture }
    @ObjCMethod("setTexture:") func setTexture(_ texture: SKTexture?) { node.texture = texture }
    @ObjCMethod("size") func size() -> CGSize { node.size }
    @ObjCMethod("setSize:") func setSize(_ size: CGSize) { node.size = size }
    @ObjCMethod("anchorPoint") func anchorPoint() -> CGPoint { node.anchor }
    @ObjCMethod("setAnchorPoint:") func setAnchorPoint(_ point: CGPoint) { node.anchor = point }
    @ObjCMethod("color") func color() -> NSObject? { node.color.map { NSObject($0) } }
    @ObjCMethod("setColor:") func setColor(_ color: NSObject?) { SKSupport.replace(&node.color, with: color?.objcObject) }
    @ObjCMethod("colorBlendFactor") func colorBlendFactor() -> CGFloat { node.colorBlendFactor }
    @ObjCMethod("setColorBlendFactor:") func setColorBlendFactor(_ factor: CGFloat) { node.colorBlendFactor = factor }
    @ObjCMethod("blendMode") func blendMode() -> Int { node.blendMode }
    @ObjCMethod("setBlendMode:") func setBlendMode(_ mode: Int) { node.blendMode = mode }
    @ObjCMethod("centerRect") func centerRect() -> CGRect { node.centerRect }
    @ObjCMethod("setCenterRect:") func setCenterRect(_ rect: CGRect) { node.centerRect = rect }
}

// MARK: - SKLabelNode

/// A line of text, drawn once into a picture and then as a sprite is: the
/// picture is made again when the text, font or colour changes.
@ObjCClass("SKLabelNode")
open class SKLabelNode: SKNode {
    @ObjCClassMethod("labelNodeWithText:")
    static func label(_ cls: ObjCClass, text: String?) -> SKLabelNode {
        let made = cls.object.allocated().unsafeCast(to: SKLabelNode.self)
        made.node.text = text
        made.refresh()
        return made
    }
    @ObjCClassMethod("labelNodeWithFontNamed:")
    static func label(_ cls: ObjCClass, fontNamed name: String?) -> SKLabelNode {
        let made = cls.object.allocated().unsafeCast(to: SKLabelNode.self)
        made.node.fontName = name
        return made
    }

    @ObjCMethod("initWithFontNamed:") func initialize(fontNamed name: String?) -> Self { node.fontName = name; return self }
    @ObjCMethod("init") override func initialize() -> Self { self }

    /// Draws the text into the node's picture, sized as the text is, and
    /// puts the node's anchor where the alignment modes say.
    private func refresh() {
        let state = node
        guard let text = state.text, !text.isEmpty else {
            state.texture = nil
            state.size = .zero
            return
        }
        let font = Platform.font(named: state.fontName ?? "Helvetica", size: state.fontSize)
        let size = Platform.size(of: text, font: font)
        let scale = max(Platform.screenScale, 1)
        guard size.width > 0, size.height > 0, let context = CG.makeContext(size: size, scale: scale, opaque: false) else { return }
        defer { CG.release(context) }
        let color = state.fontColor.map { NSObject($0) } ?? Platform.color(white: 1)
        Platform.draw(text, font: font, color: color, in: context)
        guard let picture = CG.bitmapContextCreateImage(context) else { return }
        state.texture = SKTexture.make(SKTexture.objCClass, image: picture)
        CG.release(picture)
        state.size = size
        let horizontal: [CGFloat] = [0.5, 0, 1]
        let vertical: [CGFloat] = [0.2, 0.5, 1, 0]
        state.anchor = CGPoint(x: horizontal[min(max(state.horizontalAlignment, 0), 2)], y: vertical[min(max(state.verticalAlignment, 0), 3)])
    }

    @ObjCMethod("text") func text() -> String? { node.text }
    @ObjCMethod("setText:") func setText(_ text: String?) { node.text = text; refresh() }
    // Lines: kept; a label's text is drawn on one.
    @ObjCMethod("numberOfLines") func numberOfLines() -> Int { node.numberOfLines }
    @ObjCMethod("setNumberOfLines:") func setNumberOfLines(_ lines: Int) { node.numberOfLines = lines }
    @ObjCMethod("lineBreakMode") func lineBreakMode() -> Int { node.lineBreakMode }
    @ObjCMethod("setLineBreakMode:") func setLineBreakMode(_ mode: Int) { node.lineBreakMode = mode }
    @ObjCMethod("preferredMaxLayoutWidth") func preferredMaxLayoutWidth() -> CGFloat { node.preferredMaxLayoutWidth }
    @ObjCMethod("setPreferredMaxLayoutWidth:") func setPreferredMaxLayoutWidth(_ width: CGFloat) { node.preferredMaxLayoutWidth = width }
    @ObjCMethod("fontName") func fontName() -> String? { node.fontName }
    @ObjCMethod("setFontName:") func setFontName(_ name: String?) { node.fontName = name; refresh() }
    @ObjCMethod("fontSize") func fontSize() -> CGFloat { node.fontSize }
    @ObjCMethod("setFontSize:") func setFontSize(_ size: CGFloat) { node.fontSize = size; refresh() }
    @ObjCMethod("fontColor") func fontColor() -> NSObject? { node.fontColor.map { NSObject($0) } }
    @ObjCMethod("setFontColor:") func setFontColor(_ color: NSObject?) { SKSupport.replace(&node.fontColor, with: color?.objcObject); refresh() }
    @ObjCMethod("horizontalAlignmentMode") func horizontalAlignmentMode() -> Int { node.horizontalAlignment }
    @ObjCMethod("setHorizontalAlignmentMode:") func setHorizontalAlignmentMode(_ mode: Int) { node.horizontalAlignment = mode; refresh() }
    @ObjCMethod("verticalAlignmentMode") func verticalAlignmentMode() -> Int { node.verticalAlignment }
    @ObjCMethod("setVerticalAlignmentMode:") func setVerticalAlignmentMode(_ mode: Int) { node.verticalAlignment = mode; refresh() }
    @ObjCMethod("color") func labelColor() -> NSObject? { node.color.map { NSObject($0) } }
    @ObjCMethod("setColor:") func setLabelColor(_ color: NSObject?) { SKSupport.replace(&node.color, with: color?.objcObject) }
    @ObjCMethod("colorBlendFactor") func labelColorBlendFactor() -> CGFloat { node.colorBlendFactor }
    @ObjCMethod("setColorBlendFactor:") func setLabelColorBlendFactor(_ factor: CGFloat) { node.colorBlendFactor = factor }
}

// MARK: - SKShapeNode

@ObjCClass("SKShapeNode")
open class SKShapeNode: SKNode {
    private static func make(_ cls: ObjCClass, path: CGRef?) -> SKShapeNode {
        let shape = cls.object.allocated().unsafeCast(to: SKShapeNode.self)
        shape.setPath(path)
        return shape
    }

    private static func rectPath(_ rect: CGRect) -> CGRef? {
        let path = CG.pathCreateMutable()
        CG.pathAddRect(path, nil, rect)
        return path
    }

    private static func ellipsePath(_ rect: CGRect) -> CGRef? {
        let path = CG.pathCreateMutable()
        CG.pathAddEllipseInRect(path, nil, rect)
        return path
    }

    @ObjCClassMethod("shapeNodeWithPath:")
    static func shape(_ cls: ObjCClass, path: UnsafeMutableRawPointer?) -> SKShapeNode { make(cls, path: path) }
    @ObjCClassMethod("shapeNodeWithRect:")
    static func shape(_ cls: ObjCClass, rect: CGRect) -> SKShapeNode { make(cls, path: rectPath(rect)) }
    @ObjCClassMethod("shapeNodeWithRectOfSize:")
    static func shape(_ cls: ObjCClass, rectOfSize size: CGSize) -> SKShapeNode {
        make(cls, path: rectPath(CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)))
    }
    @ObjCClassMethod("shapeNodeWithCircleOfRadius:")
    static func shape(_ cls: ObjCClass, circleOfRadius radius: CGFloat) -> SKShapeNode {
        make(cls, path: ellipsePath(CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)))
    }
    @ObjCClassMethod("shapeNodeWithEllipseInRect:")
    static func shape(_ cls: ObjCClass, ellipseIn rect: CGRect) -> SKShapeNode { make(cls, path: ellipsePath(rect)) }
    @ObjCClassMethod("shapeNodeWithEllipseOfSize:")
    static func shape(_ cls: ObjCClass, ellipseOfSize size: CGSize) -> SKShapeNode {
        make(cls, path: ellipsePath(CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)))
    }

    @ObjCMethod("path") func path() -> UnsafeMutableRawPointer? { node.path }

    @ObjCMethod("setPath:")
    func setPath(_ path: UnsafeMutableRawPointer?) {
        let kept = path.flatMap { ObjCRuntime.retain($0) }
        if let old = node.path { CG.release(old) }
        node.path = kept
    }

    @ObjCMethod("fillColor") func fillColor() -> NSObject? { node.fillColor.map { NSObject($0) } }
    @ObjCMethod("setFillColor:") func setFillColor(_ color: NSObject?) { SKSupport.replace(&node.fillColor, with: color?.objcObject) }
    @ObjCMethod("strokeColor") func strokeColor() -> NSObject? { node.strokeColor.map { NSObject($0) } }
    @ObjCMethod("setStrokeColor:") func setStrokeColor(_ color: NSObject?) { SKSupport.replace(&node.strokeColor, with: color?.objcObject) }
    @ObjCMethod("lineWidth") func lineWidth() -> CGFloat { node.lineWidth }
    @ObjCMethod("setLineWidth:") func setLineWidth(_ width: CGFloat) { node.lineWidth = width }
    @ObjCMethod("glowWidth") func glowWidth() -> CGFloat { node.glowWidth }
    @ObjCMethod("setGlowWidth:") func setGlowWidth(_ width: CGFloat) { node.glowWidth = width }
    // How lines meet and end: kept; lines are drawn mitred and butted.
    @ObjCMethod("lineJoin") func lineJoin() -> Int { node.lineJoin }
    @ObjCMethod("setLineJoin:") func setLineJoin(_ join: Int) { node.lineJoin = join }
    @ObjCMethod("lineCap") func lineCap() -> Int { node.lineCap }
    @ObjCMethod("setLineCap:") func setLineCap(_ cap: Int) { node.lineCap = cap }
    @ObjCMethod("miterLimit") func miterLimit() -> CGFloat { node.miterLimit }
    @ObjCMethod("setMiterLimit:") func setMiterLimit(_ limit: CGFloat) { node.miterLimit = limit }
    @ObjCMethod("isAntialiased") func isAntialiased() -> Bool { true }
    @ObjCMethod("setAntialiased:") func setAntialiased(_ antialiased: Bool) {}
}

// MARK: - SKScene

@ObjCClass("SKScene")
open class SKScene: SKNode {
    @ObjCClassMethod("sceneWithSize:")
    static func scene(_ cls: ObjCClass, size: CGSize) -> SKScene {
        let scene = cls.object.allocated().unsafeCast(to: SKScene.self)
        scene.node.sceneSize = size
        return scene
    }

    @ObjCMethod("initWithSize:")
    func initialize(size: CGSize) -> Self {
        node.sceneSize = size
        return self
    }

    @ObjCMethod("size") func size() -> CGSize { node.sceneSize }

    @ObjCMethod("setSize:")
    func setSize(_ size: CGSize) {
        let old = node.sceneSize
        guard old != size else { return }
        node.sceneSize = size
        skSendDidChangeSize(old)
    }

    /// A scene's frame is what it shows: its size, from where its anchor puts its origin.
    @ObjCMethod("frame")
    override func frame() -> CGRect {
        let size = node.sceneSize, anchor = node.sceneAnchor
        return CGRect(x: -anchor.x * size.width, y: -anchor.y * size.height, width: size.width, height: size.height)
    }

    @ObjCMethod("scaleMode") func scaleMode() -> Int { node.scaleMode }
    @ObjCMethod("setScaleMode:") func setScaleMode(_ mode: Int) { node.scaleMode = mode }
    @ObjCMethod("anchorPoint") func anchorPoint() -> CGPoint { node.sceneAnchor }
    @ObjCMethod("setAnchorPoint:") func setAnchorPoint(_ point: CGPoint) { node.sceneAnchor = point }
    @ObjCMethod("backgroundColor") func backgroundColor() -> NSObject? { node.backgroundColor.map { NSObject($0) } }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ color: NSObject?) {
        SKSupport.replace(&node.backgroundColor, with: color?.objcObject)
    }
    @ObjCMethod("view") func view() -> SKView? {
        node.view.map { NSObject($0).unsafeCast(to: SKView.self) }
    }
    // The steps of a frame, empty for a scene to override.
    @ObjCMethod("update:") func update(_ time: Double) {}
    @ObjCMethod("didEvaluateActions") func didEvaluateActions() {}
    @ObjCMethod("didSimulatePhysics") func didSimulatePhysics() {}
    @ObjCMethod("didFinishUpdate") func didFinishUpdate() {}
    @ObjCMethod("didMoveToView:") func didMove(to view: SKView) {}
    @ObjCMethod("willMoveFromView:") func willMove(from view: SKView) {}
    @ObjCMethod("didChangeSize:") func didChangeSize(_ oldSize: CGSize) {}
    /// The scene's audio engine: AVFoundation's, where it is loaded.
    @ObjCMethod("audioEngine")
    func audioEngine() -> NSObject? {
        if let engine = node.audioEngine { return engine }
        typealias GetClass = @convention(c) (UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?
        guard let symbol = dlsym(nil, "objc_getClass") ?? dlsym(nil, "_objc_getClass"),
              let cls = unsafeBitCast(symbol, to: GetClass.self)("AVAudioEngine") else { return nil }
        let engine = ObjCClass(cls).object.newInstance()
        node.audioEngine = engine
        return engine
    }
    @ObjCMethod("listener") func listener() -> SKNode? { nil }
    @ObjCMethod("setListener:") func setListener(_ listener: SKNode?) {}

    @ObjCMethod("camera") func camera() -> SKNode? { node.camera }
    @ObjCMethod("setCamera:") func setCamera(_ camera: SKNode?) { node.camera = camera }
    @ObjCMethod("physicsWorld") func physicsWorld() -> SKPhysicsWorld {
        if let world = node.physicsWorld { return world }
        let world = SKPhysicsWorld.objCClass.object.allocated().unsafeCast(to: SKPhysicsWorld.self)
        node.physicsWorld = world
        return world
    }
    @ObjCMethod("delegate") func delegate() -> NSObject? { nil }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) {}

    /// From the scene's coordinates to the view's, under the scale mode.
    func sceneToView(bounds: CGSize, withCamera: Bool = true) -> CGAffineTransform {
        let size = node.sceneSize
        guard size.width > 0, size.height > 0 else { return .identity }
        var sx = bounds.width / size.width, sy = bounds.height / size.height
        switch node.scaleMode {
        case 1: sx = max(sx, sy); sy = sx
        case 2: sx = min(sx, sy); sy = sx
        case 3: sx = 1; sy = 1
        default: break
        }
        let ox = (bounds.width - size.width * sx) / 2, oy = (bounds.height - size.height * sy) / 2
        let anchor = node.sceneAnchor
        let plain = CGAffineTransform(a: sx, b: 0, c: 0, d: -sy, tx: ox + sx * anchor.x * size.width,
                                      ty: oy + sy * (size.height - anchor.y * size.height))
        // With a camera, where it is in the scene is the middle of the view, turned and scaled as it is.
        guard withCamera, let camera = node.camera else { return plain }
        let middle = CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: (0.5 - anchor.x) * size.width, ty: (0.5 - anchor.y) * size.height)
        return camera.toScene().inverted.concatenating(middle).concatenating(plain)
    }

    @ObjCMethod("convertPointFromView:")
    func convertPoint(fromView point: CGPoint) -> CGPoint {
        guard let view = node.view.map({ NSObject($0).unsafeCast(to: SKView.self) }) else { return point }
        return sceneToView(bounds: view.bounds().size).inverted.apply(point)
    }

    @ObjCMethod("convertPointToView:")
    func convertPoint(toView point: CGPoint) -> CGPoint {
        guard let view = node.view.map({ NSObject($0).unsafeCast(to: SKView.self) }) else { return point }
        return sceneToView(bounds: view.bounds().size).apply(point)
    }
}

// MARK: - SKView

final class SKViewState: ObjectState {
    var scene: SKScene?
    var ignoresSiblingOrder = false
    var paused = false
    var framesPerSecond = 60
    var running = false
    var lastFrame = 0.0
    var showsFPS = false, showsNodeCount = false, showsDrawCount = false, showsPhysics = false
    var allowsTransparency = false
    /// A scene shown over a SceneKit view: its background is not drawn.
    var isOverlay = false
    /// The view's drawing, made at its first frame.
    var renderer: SKRenderer?
    /// The node the touch under way began on.
    var touchTarget: SKNode?
    /// The view's delegate, held weakly as on Darwin.
    let delegate = WeakObject()
}

/// A UIView in an iOS app, an NSView in a Mac app.
@ObjCClass("SKView")
open class SKView: PlatformView {
    open override class var objCSuperclassName: String? { Platform.viewClassName }

    static let skStates = StateTable<SKViewState>()
    var sk: SKViewState { SKView.skStates[objcObject] }

    @ObjCMethod("initWithFrame:")
    func initialize(frame: CGRect) -> Self {
        Super.initialize(objcObject, frame: frame, definedOn: SKView.objCClass)
        configureForScene()
        return self
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        Super.initialize(objcObject, coder: coder, definedOn: SKView.objCClass)
        configureForScene()
        return self
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Frames.remove(sk)
        SKView.skStates.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKView.objCClass.pointer)
    }

    @ObjCMethod("scene") func scene() -> SKScene? { sk.scene }
    @ObjCMethod("delegate") func delegate() -> NSObject? { sk.delegate.object.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { sk.delegate.object = delegate?.objcObject }
    @ObjCMethod("ignoresSiblingOrder") func ignoresSiblingOrder() -> Bool { sk.ignoresSiblingOrder }
    @ObjCMethod("setIgnoresSiblingOrder:") func setIgnoresSiblingOrder(_ ignores: Bool) { sk.ignoresSiblingOrder = ignores }
    @ObjCMethod("showsFPS") func showsFPS() -> Bool { sk.showsFPS }
    @ObjCMethod("setShowsFPS:") func setShowsFPS(_ shows: Bool) { sk.showsFPS = shows }
    @ObjCMethod("showsNodeCount") func showsNodeCount() -> Bool { sk.showsNodeCount }
    @ObjCMethod("setShowsNodeCount:") func setShowsNodeCount(_ shows: Bool) { sk.showsNodeCount = shows }
    @ObjCMethod("showsDrawCount") func showsDrawCount() -> Bool { sk.showsDrawCount }
    @ObjCMethod("setShowsDrawCount:") func setShowsDrawCount(_ shows: Bool) { sk.showsDrawCount = shows }
    @ObjCMethod("showsPhysics") func showsPhysics() -> Bool { sk.showsPhysics }
    @ObjCMethod("setShowsPhysics:") func setShowsPhysics(_ shows: Bool) { sk.showsPhysics = shows }
    @ObjCMethod("showsFields") func showsFields() -> Bool { false }
    @ObjCMethod("setShowsFields:") func setShowsFields(_ shows: Bool) {}
    @ObjCMethod("allowsTransparency") func allowsTransparency() -> Bool { sk.allowsTransparency }
    @ObjCMethod("setAllowsTransparency:") func setAllowsTransparency(_ allows: Bool) { sk.allowsTransparency = allows }
    @ObjCMethod("shouldCullNonVisibleNodes") func shouldCullNonVisibleNodes() -> Bool { true }
    @ObjCMethod("setShouldCullNonVisibleNodes:") func setShouldCullNonVisibleNodes(_ cull: Bool) {}
    @ObjCMethod("isAsynchronous") func isAsynchronous() -> Bool { true }
    @ObjCMethod("setAsynchronous:") func setAsynchronous(_ asynchronous: Bool) {}
    @ObjCMethod("disableDepthStencilBuffer") func disableDepthStencilBuffer() -> Bool { true }
    @ObjCMethod("setDisableDepthStencilBuffer:") func setDisableDepthStencilBuffer(_ disable: Bool) {}
    @ObjCMethod("isPaused") func isPaused() -> Bool { sk.paused }
    @ObjCMethod("setPaused:") func setPaused(_ paused: Bool) { sk.paused = paused }
    @ObjCMethod("frameInterval") func frameInterval() -> Int { max(60 / sk.framesPerSecond, 1) }
    @ObjCMethod("setFrameInterval:") func setFrameInterval(_ interval: Int) { sk.framesPerSecond = 60 / max(interval, 1); restartFrames() }
    @ObjCMethod("preferredFramesPerSecond") func preferredFramesPerSecond() -> Int { sk.framesPerSecond }
    @ObjCMethod("setPreferredFramesPerSecond:") func setPreferredFramesPerSecond(_ rate: Int) {
        sk.framesPerSecond = min(max(rate, 1), 60)
        restartFrames()
    }

    @ObjCMethod("presentScene:")
    func presentScene(_ scene: SKScene?) {
        SKActions.trace("\(describedByObject()) presents \(scene?.describedByObject() ?? "no scene") of \(scene?.node.sceneSize ?? .zero)")
        if let old = sk.scene {
            old.skSendWillMove(from: self)
            old.node.view = nil
        }
        sk.scene = scene
        guard let scene else {
            stopFrames()
            return
        }
        scene.node.view = objcObject
        let size = bounds().size
        if scene.node.scaleMode == 3, scene.node.sceneSize != size { scene.skSendSetSize(size) }
        scene.skSendDidMove(to: self)
        restartFrames()
    }

    @ObjCMethod("presentScene:transition:")
    func presentScene(_ scene: SKScene?, transition: NSObject?) { presentScene(scene) }

    @ObjCMethod("convertPoint:toScene:")
    func convertPoint(_ point: CGPoint, to scene: SKScene) -> CGPoint { scene.convertPoint(fromView: point) }

    @ObjCMethod("convertPoint:fromScene:")
    func convertPoint(_ point: CGPoint, from scene: SKScene) -> CGPoint { scene.convertPoint(toView: point) }

    @ObjCMethod("textureFromNode:") func texture(from node: SKNode) -> SKTexture? { nil }

    // MARK: Touches

    /// The node a touch is for: the one on top under it that takes touches and is shown, else the scene.
    private func touchTarget(_ touches: NSObject) -> SKNode? {
        guard let scene = sk.scene else { return nil }
        guard let touch = touches.skAnyObject(), touch.responds(to: "locationInView:") else { return scene }
        return target(at: touch.platformLocation(in: self))
    }

    /// The node a touch or a click at `viewPoint` is for: the one on top
    /// there that takes them and is shown, else the scene.
    func target(at viewPoint: CGPoint) -> SKNode? {
        guard let scene = sk.scene else { return nil }
        let point = scene.convertPoint(fromView: viewPoint)
        func shown(_ node: SKNode) -> Bool {
            var current: SKNode? = node
            while let checked = current {
                if checked.node.hidden { return false }
                current = checked.parent()
            }
            return true
        }
        return scene.nodes(at: point).first { $0.node.userInteractionEnabled && shown($0) } ?? scene
    }

    // A touch goes to the node it began on until it ends.
    @ObjCMethod("touchesBegan:withEvent:")
    func touchesBeganInScene(_ touches: NSObject, with event: NSObject?) {
        sk.touchTarget = touchTarget(touches)
        if getenv("PERRY_UIKIT_TOUCH_TRACE") != nil, let target = sk.touchTarget {
            let line = "perry: UIKit: touch: SpriteKit: began on \(target.describedByObject()) named \(target.node.name ?? "-")\n"
            line.withCString { _ = write(2, $0, strlen($0)) }
        }
        sk.touchTarget?.sendTouchesBegan(touches, with: event)
    }
    @ObjCMethod("touchesMoved:withEvent:")
    func touchesMovedInScene(_ touches: NSObject, with event: NSObject?) { (sk.touchTarget ?? sk.scene)?.sendTouchesMoved(touches, with: event) }
    @ObjCMethod("touchesEnded:withEvent:")
    func touchesEndedInScene(_ touches: NSObject, with event: NSObject?) {
        let target = sk.touchTarget ?? sk.scene
        sk.touchTarget = nil
        target?.sendTouchesEnded(touches, with: event)
    }
    @ObjCMethod("touchesCancelled:withEvent:")
    func touchesCancelledInScene(_ touches: NSObject, with event: NSObject?) {
        let target = sk.touchTarget ?? sk.scene
        sk.touchTarget = nil
        target?.sendTouchesCancelled(touches, with: event)
    }

    // MARK: Frames

    private func restartFrames() {
        stopFrames()
        guard sk.scene != nil else { return }
        sk.running = true
        let object = objcObject
        Frames.add(sk, framesPerSecond: sk.framesPerSecond) { _ in
            NSObject(object).unsafeCast(to: SKView.self).runFrame()
        }
    }

    private func stopFrames() {
        guard sk.running else { return }
        sk.running = false
        Frames.remove(sk)
    }

    /// One frame: the scene's steps, then its drawing.
    func runFrame() {
        guard let scene = sk.scene, !sk.paused, !scene.node.paused else { return }
        let size = bounds().size
        if scene.node.scaleMode == 3, scene.node.sceneSize != size { scene.skSendSetSize(size) }
        let now = SKSupport.now()
        let elapsed = sk.lastFrame == 0 ? 0 : min(max(now - sk.lastFrame, 0), 0.1)
        sk.lastFrame = now
        scene.skSendUpdate(now)
        SKActions.advance(scene, elapsed)
        scene.skSendDidEvaluateActions()
        SKSimulation.step(scene, elapsed)
        SKParticles.advance(scene, elapsed)
        scene.skSendDidSimulatePhysics()
        scene.skSendDidFinishUpdate()
        // The delegate may skip drawing this frame; the scene's steps still run.
        if let object = sk.delegate.object {
            let delegate = NSObject(object)
            if delegate.responds(to: "view:shouldRenderAtTime:"), !delegate.skShouldRender(self, atTime: now) { return }
        }
        if sk.renderer == nil { sk.renderer = SKRenderer() }
        guard let layer = sceneLayer else { return }
        sk.renderer?.draw(scene, in: self, scale: sceneScale, layer: layer, opaque: !sk.allowsTransparency, background: !sk.isOverlay)
    }
}

// MARK: - A Mac app's SKView

/// What a Mac app's SKView does that an NSView doesn't: it is flipped, as
/// the scene's conversions put the view's top first; it takes the keyboard;
/// a click goes to the node on top under it that takes them, as a touch
/// does, until the button is let go; and keys, the mouse's moves and the
/// scroll wheel go to the scene. Added to the class in a Mac app.
@ObjCCategory("SKViewAppKit", addedAtStartup: false)
extension SKView {
    @ObjCMethod("isFlipped") func appKitIsFlipped() -> Bool { true }
    @ObjCMethod("acceptsFirstResponder") func appKitAcceptsFirstResponder() -> Bool { true }

    private func clickBegan(_ selector: String, _ event: NSObject?) {
        let point = event.map { platformConvert($0.platformLocationInWindow(), from: nil) } ?? .zero
        sk.touchTarget = target(at: point)
        forward(selector, event, to: sk.touchTarget)
    }

    private func clickEnded(_ selector: String, _ event: NSObject?) {
        let target = sk.touchTarget ?? sk.scene
        sk.touchTarget = nil
        forward(selector, event, to: target)
    }

    /// Sends the event's message to `node`, or passes it up the responder
    /// chain without a scene.
    private func forward(_ selector: String, _ event: NSObject?, to node: SKNode?) {
        guard let node else {
            Super.send(objcObject, selector, event, definedOn: SKView.objCClass)
            return
        }
        node.sendEvent(selector, event)
    }

    @ObjCMethod("mouseDown:") func appKitMouseDown(_ event: NSObject?) { clickBegan("mouseDown:", event) }
    @ObjCMethod("mouseDragged:") func appKitMouseDragged(_ event: NSObject?) { forward("mouseDragged:", event, to: sk.touchTarget ?? sk.scene) }
    @ObjCMethod("mouseUp:") func appKitMouseUp(_ event: NSObject?) { clickEnded("mouseUp:", event) }
    @ObjCMethod("rightMouseDown:") func appKitRightMouseDown(_ event: NSObject?) { clickBegan("rightMouseDown:", event) }
    @ObjCMethod("rightMouseDragged:") func appKitRightMouseDragged(_ event: NSObject?) {
        forward("rightMouseDragged:", event, to: sk.touchTarget ?? sk.scene)
    }
    @ObjCMethod("rightMouseUp:") func appKitRightMouseUp(_ event: NSObject?) { clickEnded("rightMouseUp:", event) }
    @ObjCMethod("otherMouseDown:") func appKitOtherMouseDown(_ event: NSObject?) { clickBegan("otherMouseDown:", event) }
    @ObjCMethod("otherMouseDragged:") func appKitOtherMouseDragged(_ event: NSObject?) {
        forward("otherMouseDragged:", event, to: sk.touchTarget ?? sk.scene)
    }
    @ObjCMethod("otherMouseUp:") func appKitOtherMouseUp(_ event: NSObject?) { clickEnded("otherMouseUp:", event) }
    @ObjCMethod("mouseMoved:") func appKitMouseMoved(_ event: NSObject?) { forward("mouseMoved:", event, to: sk.scene) }
    @ObjCMethod("scrollWheel:") func appKitScrollWheel(_ event: NSObject?) { forward("scrollWheel:", event, to: sk.scene) }
    @ObjCMethod("keyDown:") func appKitKeyDown(_ event: NSObject?) { forward("keyDown:", event, to: sk.scene) }
    @ObjCMethod("keyUp:") func appKitKeyUp(_ event: NSObject?) { forward("keyUp:", event, to: sk.scene) }
    @ObjCMethod("flagsChanged:") func appKitFlagsChanged(_ event: NSObject?) { forward("flagsChanged:", event, to: sk.scene) }
}

extension NSObject {
    /// Sends an NSResponder event message, such as -mouseDown:, so overrides
    /// run.
    func sendEvent(_ selector: String, _ event: NSObject?) {
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(objcObject, ObjCRuntime.selector(selector), event?.objcObject)
    }
}

// MARK: - Touches and clicks in nodes

/// A node's point for a point of its scene's view.
private func nodeLocation(_ inView: CGPoint, in node: SKNode) -> CGPoint {
    guard let scene = node.scene() else { return inView }
    let inScene = scene.convertPoint(fromView: inView)
    return node.objcObject == scene.objcObject ? inScene : node.convertPoint(inScene, from: scene)
}

/// UITouch's, in an iOS app.
@ObjCCategory("SKNodeTouchLocation", addedAtStartup: false)
extension NSObject {
    @ObjCMethod("locationInNode:")
    func touchLocation(in node: SKNode) -> CGPoint {
        guard let view = node.scene()?.view() else { return platformLocation(in: nil) }
        return nodeLocation(platformLocation(in: view), in: node)
    }

    @ObjCMethod("previousLocationInNode:")
    func previousTouchLocation(in node: SKNode) -> CGPoint {
        guard let view = node.scene()?.view() else { return platformPreviousLocation(in: nil) }
        return nodeLocation(platformPreviousLocation(in: view), in: node)
    }
}

/// NSEvent's, in a Mac app.
@ObjCCategory("SKNodeEventLocation", addedAtStartup: false)
extension NSObject {
    @ObjCMethod("locationInNode:")
    func eventLocation(in node: SKNode) -> CGPoint {
        let window = platformLocationInWindow()
        guard let view = node.scene()?.view() else { return window }
        return nodeLocation(view.platformConvert(window, from: nil), in: node)
    }
}
