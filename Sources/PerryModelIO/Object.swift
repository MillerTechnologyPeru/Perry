import CPerryModelIO
import Glibc
import PerryObjCInterop
import SceneCore
import SceneModel

// MDLObject, the node of an asset's hierarchy, with its components (a
// transform, a container of children), MDLObjectContainer, MDLTransform,
// and the cameras and lights an asset may hold. The peers keep the graph an
// app builds; SceneModel answers paths, lookups and bounds over an engine
// copy of it (EngineScene), and its transforms, cameras and lights hold the
// values.

@ObjCClass("MDLObject")
open class MDLObject: NSObject {
    var nameValue = ""
    /// Components, by the name of the protocol they were set for, in order.
    var componentList: [(protocolName: String, component: NSObject)] = []
    weak var parentObject: MDLObject?
    var instanceObject: NSObject?
    var childContainer: NSObject?
    var isHidden = false

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("setName:") func setName(_ name: String?) { nameValue = name ?? "" }

    @ObjCMethod("components") func components() -> NSObject { NSArray.of(componentList.map(\.component)) }

    func component(named protocolName: String) -> NSObject? { componentList.first { $0.protocolName == protocolName }?.component }

    func setComponent(_ component: NSObject?, named protocolName: String) {
        componentList.removeAll { $0.protocolName == protocolName }
        if let component { componentList.append((protocolName, component)) }
    }

    @ObjCMethod("setComponent:forProtocol:") func setComponent(_ component: NSObject?, forProtocol proto: UnsafeMutableRawPointer?) {
        guard let name = Runtime.name(ofProtocol: proto) else { return }
        if name == "MDLObjectContainerComponent" { childContainer = component }
        setComponent(component, named: name)
    }

    @ObjCMethod("componentConformingToProtocol:") func component(conformingTo proto: UnsafeMutableRawPointer?) -> NSObject? {
        guard let name = Runtime.name(ofProtocol: proto) else { return nil }
        return name == "MDLObjectContainerComponent" ? children() : component(named: name)
    }

    @ObjCMethod("objectForKeyedSubscript:") func objectForKeyedSubscript(_ proto: UnsafeMutableRawPointer?) -> NSObject? {
        component(conformingTo: proto)
    }

    @ObjCMethod("setObject:forKeyedSubscript:") func setObject(_ component: NSObject?, forKeyedSubscript proto: UnsafeMutableRawPointer?) {
        setComponent(component, forProtocol: proto)
    }

    @ObjCMethod("parent") func parent() -> MDLObject? { parentObject }
    @ObjCMethod("setParent:") func setParent(_ parent: MDLObject?) { parentObject = parent }
    @ObjCMethod("instance") func instance() -> NSObject? { instanceObject }
    @ObjCMethod("setInstance:") func setInstance(_ instance: NSObject?) { instanceObject = instance }
    @ObjCMethod("hidden") func hidden() -> Bool { isHidden }
    @ObjCMethod("setHidden:") func setHidden(_ hidden: Bool) { isHidden = hidden }

    /// The topmost object above this one.
    var root: MDLObject {
        var node = self
        while let parent = node.parentObject { node = parent }
        return node
    }

    /// The engine's path, from the top of the hierarchy, its names' spaces and slashes made underscores.
    @ObjCMethod("path") func path() -> String {
        let scene = EngineScene()
        _ = scene.object(for: root)
        return scene.object(for: self).path
    }

    /// The engine's lookup: a path relative to this object, names separated by slashes.
    @ObjCMethod("objectAtPath:") func object(atPath path: String?) -> MDLObject? {
        guard let path else { return nil }
        let scene = EngineScene()
        return scene.object(for: self).object(atPath: path).flatMap { scene.peer(of: $0) }
    }

    @ObjCMethod("transform") func transform() -> NSObject? { component(named: "MDLTransformComponent") }
    @ObjCMethod("setTransform:") func setTransform(_ transform: NSObject?) { setComponent(transform, named: "MDLTransformComponent") }

    @ObjCMethod("children") func children() -> NSObject {
        if let childContainer { return childContainer }
        let container = MDLObjectContainer()
        childContainer = container
        return container
    }

    @ObjCMethod("setChildren:") func setChildren(_ children: NSObject?) { childContainer = children }

    /// The children, whatever container holds them.
    var childObjects: [NSObject] {
        guard let childContainer else { return [] }
        if let container = ObjCPeers.peer(of: childContainer.objcObject) as? MDLObjectContainer { return container.list.elements }
        return childContainer.containerObjects().map { $0.unsafeCast(to: NSArray.self).elements } ?? []
    }

    @ObjCMethod("addChild:") func addChild(_ child: NSObject?) {
        guard let child else { return }
        children().containerAdd(child)
        (ObjCPeers.peer(of: child.objcObject) as? MDLObject)?.parentObject = self
    }

    /// The engine's bounds of this object and its children, min 0 and max -1 when there is no geometry.
    @ObjCMethod("boundingBoxAtTime:") func boundingBox(atTime time: Double) -> PerryMDLBoundingBox {
        PerryMDLBoundingBox(EngineScene().object(for: self).boundingBox(at: time))
    }

    /// The engine object standing for this one in a scene, before its name, transform and children are set:
    /// subclasses give their own.
    func makeEngineObject() -> ModelObject { ModelObject() }

    @ObjCMethod("enumerateChildObjectsOfClass:root:usingBlock:stopPointer:")
    func enumerateChildObjects(of cls: ObjCClass?, root: NSObject?, block: ObjCBlock?, stop: UnsafeMutablePointer<Int8>?) {
        guard let block else { return }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutablePointer<Int8>?) -> Void
        let invoke = block.function(as: Invoke.self)
        func visit(_ object: MDLObject) -> Bool {
            for child in object.childObjects {
                if stop?.pointee ?? 0 != 0 { return false }
                if cls.map({ child.sendIsKind(of: $0) }) ?? true { invoke(block.object, child.objcObject, stop) }
                if stop?.pointee ?? 0 != 0 { return false }
                if let peer = ObjCPeers.peer(of: child.objcObject) as? MDLObject, !visit(peer) { return false }
            }
            return true
        }
        _ = visit(self)
    }

    @ObjCMethod("description") func describe() -> String { "<\(String(describing: type(of: self))): \(nameValue)>" }
}

extension NSObject {
    @ObjCMethod("objects") func containerObjects() -> NSObject?
    @ObjCMethod("addObject:") func containerAdd(_ object: NSObject)
}

@ObjCClass("MDLObjectContainer")
open class MDLObjectContainer: NSObject {
    var list: NSMutableArray = NSMutableArray.empty()

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("addObject:") func add(_ object: NSObject?) { if let object { list.add(object) } }
    @ObjCMethod("removeObject:") func remove(_ object: NSObject?) { if let object { list.removeIdentical(object) } }
    @ObjCMethod("objects") func objects() -> NSObject { NSArray.of(list.elements) }
    @ObjCMethod("count") func count() -> UInt { list.count() }

    @ObjCMethod("objectAtIndexedSubscript:") func object(atIndexedSubscript index: UInt) -> NSObject? {
        index < list.count() ? list.object(at: index) : nil
    }

    @ObjCMethod("countByEnumeratingWithState:objects:count:")
    func countByEnumerating(state: UnsafeMutableRawPointer?, objects: UnsafeMutableRawPointer?, count: UInt) -> UInt {
        list.sendCountByEnumerating(state: state, objects: objects, count: count)
    }
}

// MARK: - Transforms

/// SceneModel's ModelTransform, which keys, interpolates, composes and decomposes.
@ObjCClass("MDLTransform")
open class MDLTransform: NSObject {
    var engine = ModelTransform()

    @ObjCMethod("init") public required override init() { super.init() }

    init(_ engine: ModelTransform) {
        self.engine = engine
        super.init()
    }

    @ObjCMethod("initWithMatrix:") public init(matrix: PerryMDLFloat4x4) {
        engine = ModelTransform(matrix: matrix.engine)
        super.init()
    }

    @ObjCMethod("initWithMatrix:resetsTransform:") public init(matrix: PerryMDLFloat4x4, resetsTransform: Bool) {
        engine = ModelTransform(matrix: matrix.engine, resetsTransform: resetsTransform)
        super.init()
    }

    @ObjCMethod("initWithTransformComponent:") public init(transformComponent: NSObject?) {
        if let transformComponent { engine = ModelTransform(matrix: transformComponent.sendMatrix().engine) }
        super.init()
    }

    @ObjCMethod("initWithTransformComponent:resetsTransform:") public init(transformComponent: NSObject?, resetsTransform: Bool) {
        engine = ModelTransform(matrix: transformComponent?.sendMatrix().engine ?? .identity, resetsTransform: resetsTransform)
        super.init()
    }

    @ObjCMethod("setIdentity") func setIdentity() { engine.setIdentity() }

    @ObjCMethod("matrix") func matrix() -> PerryMDLFloat4x4 { PerryMDLFloat4x4(engine.matrix) }
    @ObjCMethod("setMatrix:") func setMatrix(_ matrix: PerryMDLFloat4x4) { engine.matrix = matrix.engine }
    @ObjCMethod("resetsTransform") func resetsTransform() -> Bool { engine.resetsTransform }
    @ObjCMethod("setResetsTransform:") func setResetsTransform(_ value: Bool) { engine.resetsTransform = value }
    @ObjCMethod("minimumTime") func minimumTime() -> Double { engine.minimumTime }
    @ObjCMethod("maximumTime") func maximumTime() -> Double { engine.maximumTime }
    @ObjCMethod("keyTimes") func keyTimes() -> NSObject { NSArray.of(engine.keyTimes.map { NSNumber.make(double: $0) }) }

    @ObjCMethod("setLocalTransform:forTime:") func setLocalTransform(_ matrix: PerryMDLFloat4x4, forTime time: Double) {
        engine.setLocalTransform(matrix.engine, at: time)
    }

    @ObjCMethod("setLocalTransform:") func setLocalTransform(_ matrix: PerryMDLFloat4x4) { engine.setLocalTransform(matrix.engine) }

    @ObjCMethod("localTransformAtTime:") func localTransform(atTime time: Double) -> PerryMDLFloat4x4 {
        PerryMDLFloat4x4(engine.localTransform(at: time))
    }

    @ObjCClassMethod("globalTransformWithObject:atTime:")
    static func globalTransform(object: NSObject?, atTime time: Double) -> PerryMDLFloat4x4 {
        guard let node = object.flatMap({ ObjCPeers.peer(of: $0.objcObject) as? MDLObject }) else { return PerryMDLFloat4x4(.identity) }
        let scene = EngineScene()
        _ = scene.object(for: node.root)
        return PerryMDLFloat4x4(ModelTransform.globalTransform(of: scene.object(for: node), at: time))
    }

    @ObjCMethod("translationAtTime:") func translation(atTime time: Double) -> PerryMDLFloat3 { PerryMDLFloat3(engine.translation(at: time)) }
    @ObjCMethod("rotationAtTime:") func rotation(atTime time: Double) -> PerryMDLFloat3 { PerryMDLFloat3(engine.rotation(at: time)) }
    @ObjCMethod("shearAtTime:") func shear(atTime time: Double) -> PerryMDLFloat3 { PerryMDLFloat3(engine.shear(at: time)) }
    @ObjCMethod("scaleAtTime:") func scale(atTime time: Double) -> PerryMDLFloat3 { PerryMDLFloat3(engine.scale(at: time)) }
    @ObjCMethod("rotationMatrixAtTime:") func rotationMatrix(atTime time: Double) -> PerryMDLFloat4x4 {
        PerryMDLFloat4x4(engine.rotationMatrix(at: time))
    }

    @ObjCMethod("setTranslation:forTime:") func setTranslation(_ v: PerryMDLFloat3, forTime time: Double) { engine.setTranslation(v.v, at: time) }
    @ObjCMethod("setRotation:forTime:") func setRotation(_ v: PerryMDLFloat3, forTime time: Double) { engine.setRotation(v.v, at: time) }
    @ObjCMethod("setShear:forTime:") func setShear(_ v: PerryMDLFloat3, forTime time: Double) { engine.setShear(v.v, at: time) }
    @ObjCMethod("setScale:forTime:") func setScale(_ v: PerryMDLFloat3, forTime time: Double) { engine.setScale(v.v, at: time) }

    @ObjCMethod("translation") func translation() -> PerryMDLFloat3 { PerryMDLFloat3(engine.translation) }
    @ObjCMethod("setTranslation:") func setTranslation(_ v: PerryMDLFloat3) { engine.translation = v.v }
    @ObjCMethod("rotation") func rotation() -> PerryMDLFloat3 { PerryMDLFloat3(engine.rotation) }
    @ObjCMethod("setRotation:") func setRotation(_ v: PerryMDLFloat3) { engine.rotation = v.v }
    @ObjCMethod("shear") func shear() -> PerryMDLFloat3 { PerryMDLFloat3(engine.shear) }
    @ObjCMethod("setShear:") func setShear(_ v: PerryMDLFloat3) { engine.shear = v.v }
    @ObjCMethod("scale") func scale() -> PerryMDLFloat3 { PerryMDLFloat3(engine.scale) }
    @ObjCMethod("setScale:") func setScale(_ v: PerryMDLFloat3) { engine.scale = v.v }

    /// A transform with the same keys.
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLTransform {
        let copy = ModelTransform()
        func keys(_ channel: AnimatedValue<SIMD3<Float>>, _ set: (SIMD3<Float>, Double) -> Void) {
            for (time, value) in zip(channel.times, channel.values) { set(value, time) }
        }
        keys(engine.translationValues, copy.setTranslation)
        keys(engine.rotationValues, copy.setRotation)
        keys(engine.shearValues, copy.setShear)
        keys(engine.scaleValues, copy.setScale)
        copy.resetsTransform = engine.resetsTransform
        return MDLTransform(copy)
    }
}

/// An app's own transform component, as the engine's: its matrix, through messages.
final class PeerTransform: ModelTransformComponent {
    let object: NSObject

    init(_ object: NSObject) { self.object = object }

    var matrix: Matrix4x4 {
        get { object.sendMatrix().engine }
        set { object.sendSetMatrix(PerryMDLFloat4x4(newValue)) }
    }

    var resetsTransform: Bool {
        get { object.sendResetsTransform() }
        set {}
    }

    var minimumTime: Double { 0 }
    var maximumTime: Double { 0 }
    var keyTimes: [Double] { [] }
    func localTransform(at time: Double) -> Matrix4x4 { matrix }
    func setLocalTransform(_ transform: Matrix4x4, at time: Double) { matrix = transform }
    func setLocalTransform(_ transform: Matrix4x4) { matrix = transform }
}

extension NSObject {
    @ObjCMethod("setMatrix:") func sendSetMatrix(_ matrix: PerryMDLFloat4x4)
}

// MARK: - Scenes

/// A transient engine tree of peers, for the work SceneModel does over a hierarchy: paths, lookups, bounds, global
/// transforms, baking and export. Meshes read their buffers in place; cameras and lights are the engine objects their
/// peers hold.
final class EngineScene {
    private var engines: [ObjectIdentifier: ModelObject] = [:]
    private var peers: [ObjectIdentifier: MDLObject] = [:]

    /// The engine object of `peer` and its subtree, made once per scene.
    func object(for peer: MDLObject) -> ModelObject {
        if let made = engines[ObjectIdentifier(peer)] { return made }
        let object = peer.makeEngineObject()
        engines[ObjectIdentifier(peer)] = object
        peers[ObjectIdentifier(object)] = peer
        object.name = peer.nameValue
        object.isHidden = peer.isHidden
        object.transform = peer.transform().map(engineTransform(of:))
        object.animationBind = peer.component(named: "MDLComponent")
            .flatMap { (ObjCPeers.peer(of: $0.objcObject) as? MDLAnimationBindComponent)?.engine }
        object.children = ModelObjectContainer()
        for child in peer.childObjects {
            guard let node = ObjCPeers.peer(of: child.objcObject) as? MDLObject else { continue }
            object.addChild(self.object(for: node))
        }
        return object
    }

    func peer(of object: ModelObject) -> MDLObject? { peers[ObjectIdentifier(object)] }
}

// MARK: - Cameras and lights

/// A camera: SceneModel's ModelCamera holds its values and projects.
@ObjCClass("MDLCamera")
open class MDLCamera: MDLObject {
    var camera = ModelCamera()

    override func makeEngineObject() -> ModelObject { camera }

    @ObjCMethod("projection") func projection() -> UInt { camera.projection.rawValue }
    @ObjCMethod("setProjection:") func setProjection(_ v: UInt) { camera.projection = CameraProjection(rawValue: v) ?? .perspective }
    @ObjCMethod("nearVisibilityDistance") func nearVisibilityDistance() -> Float { camera.nearVisibilityDistance }
    @ObjCMethod("setNearVisibilityDistance:") func setNearVisibilityDistance(_ v: Float) { camera.nearVisibilityDistance = v }
    @ObjCMethod("farVisibilityDistance") func farVisibilityDistance() -> Float { camera.farVisibilityDistance }
    @ObjCMethod("setFarVisibilityDistance:") func setFarVisibilityDistance(_ v: Float) { camera.farVisibilityDistance = v }
    @ObjCMethod("worldToMetersConversionScale") func worldToMetersConversionScale() -> Float { camera.worldToMetersConversionScale }
    @ObjCMethod("setWorldToMetersConversionScale:") func setWorldToMetersConversionScale(_ v: Float) { camera.worldToMetersConversionScale = v }
    @ObjCMethod("barrelDistortion") func barrelDistortion() -> Float { camera.barrelDistortion }
    @ObjCMethod("setBarrelDistortion:") func setBarrelDistortion(_ v: Float) { camera.barrelDistortion = v }
    @ObjCMethod("fisheyeDistortion") func fisheyeDistortion() -> Float { camera.fisheyeDistortion }
    @ObjCMethod("setFisheyeDistortion:") func setFisheyeDistortion(_ v: Float) { camera.fisheyeDistortion = v }
    @ObjCMethod("opticalVignetting") func opticalVignetting() -> Float { camera.opticalVignetting }
    @ObjCMethod("setOpticalVignetting:") func setOpticalVignetting(_ v: Float) { camera.opticalVignetting = v }
    @ObjCMethod("chromaticAberration") func chromaticAberration() -> Float { camera.chromaticAberration }
    @ObjCMethod("setChromaticAberration:") func setChromaticAberration(_ v: Float) { camera.chromaticAberration = v }
    @ObjCMethod("focalLength") func focalLength() -> Float { camera.focalLength }
    @ObjCMethod("setFocalLength:") func setFocalLength(_ v: Float) { camera.focalLength = v }
    @ObjCMethod("focusDistance") func focusDistance() -> Float { camera.focusDistance }
    @ObjCMethod("setFocusDistance:") func setFocusDistance(_ v: Float) { camera.focusDistance = v }
    @ObjCMethod("fieldOfView") func fieldOfViewValue() -> Float { camera.fieldOfView }
    @ObjCMethod("setFieldOfView:") func setFieldOfView(_ v: Float) { camera.fieldOfView = v }
    @ObjCMethod("fStop") func fStop() -> Float { camera.fStop }
    @ObjCMethod("setFStop:") func setFStop(_ v: Float) { camera.fStop = v }
    @ObjCMethod("apertureBladeCount") func apertureBladeCount() -> UInt { UInt(camera.apertureBladeCount) }
    @ObjCMethod("setApertureBladeCount:") func setApertureBladeCount(_ v: UInt) { camera.apertureBladeCount = Int(v) }
    @ObjCMethod("maximumCircleOfConfusion") func maximumCircleOfConfusion() -> Float { camera.maximumCircleOfConfusion }
    @ObjCMethod("setMaximumCircleOfConfusion:") func setMaximumCircleOfConfusion(_ v: Float) { camera.maximumCircleOfConfusion = v }
    @ObjCMethod("shutterOpenInterval") func shutterOpenInterval() -> Double { camera.shutterOpenInterval }
    @ObjCMethod("setShutterOpenInterval:") func setShutterOpenInterval(_ v: Double) { camera.shutterOpenInterval = v }
    @ObjCMethod("sensorVerticalAperture") func sensorVerticalAperture() -> Float { camera.sensorVerticalAperture }
    @ObjCMethod("setSensorVerticalAperture:") func setSensorVerticalAperture(_ v: Float) { camera.sensorVerticalAperture = v }
    @ObjCMethod("sensorAspect") func sensorAspect() -> Float { camera.sensorAspect }
    @ObjCMethod("setSensorAspect:") func setSensorAspect(_ v: Float) { camera.sensorAspect = v }
    @ObjCMethod("sensorEnlargement") func sensorEnlargement() -> PerryMDLFloat2 { PerryMDLFloat2(v: camera.sensorEnlargement) }
    @ObjCMethod("setSensorEnlargement:") func setSensorEnlargement(_ v: PerryMDLFloat2) { camera.sensorEnlargement = v.v }
    @ObjCMethod("sensorShift") func sensorShift() -> PerryMDLFloat2 { PerryMDLFloat2(v: camera.sensorShift) }
    @ObjCMethod("setSensorShift:") func setSensorShift(_ v: PerryMDLFloat2) { camera.sensorShift = v.v }
    @ObjCMethod("flash") func flash() -> PerryMDLFloat3 { PerryMDLFloat3(camera.flash) }
    @ObjCMethod("setFlash:") func setFlash(_ v: PerryMDLFloat3) { camera.flash = v.v }
    @ObjCMethod("exposureCompression") func exposureCompression() -> PerryMDLFloat2 { PerryMDLFloat2(v: camera.exposureCompression) }
    @ObjCMethod("setExposureCompression:") func setExposureCompression(_ v: PerryMDLFloat2) { camera.exposureCompression = v.v }
    @ObjCMethod("exposure") func exposure() -> PerryMDLFloat3 { PerryMDLFloat3(camera.exposure) }
    @ObjCMethod("setExposure:") func setExposure(_ v: PerryMDLFloat3) { camera.exposure = v.v }

    @ObjCMethod("projectionMatrix") func projectionMatrix() -> PerryMDLFloat4x4 { PerryMDLFloat4x4(camera.projectionMatrix) }

    @ObjCMethod("rayTo:forViewPort:") func ray(to pixel: PerryMDLInt2, forViewPort viewport: PerryMDLInt2) -> PerryMDLFloat3 {
        PerryMDLFloat3(camera.ray(to: pixel.v, viewport: viewport.v))
    }

    /// Runs an engine move of the camera on its current transform, and keeps the transform the engine leaves.
    func move(_ body: (ModelCamera) -> Void) {
        let current = transform()
        camera.transform = current.map(engineTransform(of:))
        body(camera)
        if current == nil, let made = camera.transform as? ModelTransform { setTransform(MDLTransform(made)) }
    }

    @ObjCMethod("lookAt:") func look(at target: PerryMDLFloat3) { move { $0.look(at: target.v) } }
    @ObjCMethod("lookAt:from:") func look(at target: PerryMDLFloat3, from position: PerryMDLFloat3) {
        move { $0.look(at: target.v, from: position.v) }
    }

    @ObjCMethod("frameBoundingBox:setNearAndFar:") func frame(_ box: PerryMDLBoundingBox, setNearAndFar: Bool) {
        move { $0.frameBoundingBox(box.engine, setNearAndFar: setNearAndFar) }
    }
}

/// A light: SceneModel's light of the peer's class holds its values.
@ObjCClass("MDLLight")
open class MDLLight: MDLObject {
    lazy var light: ModelLight = makeLight()

    func makeLight() -> ModelLight { ModelLight() }
    override func makeEngineObject() -> ModelObject { light }

    @ObjCMethod("lightType") func lightType() -> UInt { light.lightType.rawValue }
    @ObjCMethod("setLightType:") func setLightType(_ v: UInt) { light.lightType = LightType(rawValue: v) ?? .unknown }
    @ObjCMethod("colorSpace") func colorSpace() -> String { light.colorSpace }
    @ObjCMethod("setColorSpace:") func setColorSpace(_ v: String?) { light.colorSpace = v ?? "" }

    /// CGColors handed out, +1 until the light goes, one for each color.
    private var colors: [SIMD4<Float>: UnsafeMutableRawPointer] = [:]

    deinit { colors.values.forEach { Colors.releaseFunction?($0) } }

    /// The light arriving at the point, as an sRGB CGColor the light keeps.
    @ObjCMethod("irradianceAtPoint:") func irradiance(at point: PerryMDLFloat3) -> UnsafeMutableRawPointer? {
        let value = light.irradiance(at: point.v)
        if let color = colors[value] { return color }
        let color = Colors.make(value)
        colors[value] = color
        return color
    }

    /// The same; Model I/O gives the color space's components, which Perry gives in sRGB.
    @ObjCMethod("irradianceAtPoint:colorSpace:") func irradiance(at point: PerryMDLFloat3, colorSpace: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        irradiance(at: point)
    }
}

@ObjCClass("MDLPhysicallyPlausibleLight")
open class MDLPhysicallyPlausibleLight: MDLLight {
    override func makeLight() -> ModelLight { PhysicallyPlausibleLight() }
    var plausible: PhysicallyPlausibleLight { light as! PhysicallyPlausibleLight }

    /// The color as a CGColor, made when first asked for and kept, +1, until the color changes or the light goes.
    private var colorObject: UnsafeMutableRawPointer?

    deinit { if let colorObject { Colors.releaseFunction?(colorObject) } }

    @ObjCMethod("color") func color() -> UnsafeMutableRawPointer? {
        if colorObject == nil { colorObject = Colors.make(plausible.color) }
        return colorObject
    }

    @ObjCMethod("setColor:") func setColor(_ v: UnsafeMutableRawPointer?) {
        guard let v, let rgba = Colors.components(v) else { return }
        forgetColor()
        plausible.color = rgba
    }

    private func forgetColor() {
        if let colorObject { Colors.releaseFunction?(colorObject) }
        colorObject = nil
    }

    @ObjCMethod("setColorByTemperature:") func setColor(byTemperature kelvin: Float) {
        forgetColor()
        plausible.setColor(temperature: kelvin)
    }
    @ObjCMethod("lumens") func lumens() -> Float { plausible.lumens }
    @ObjCMethod("setLumens:") func setLumens(_ v: Float) { plausible.lumens = v }
    @ObjCMethod("innerConeAngle") func innerConeAngle() -> Float { plausible.innerConeAngle }
    @ObjCMethod("setInnerConeAngle:") func setInnerConeAngle(_ v: Float) { plausible.innerConeAngle = v }
    @ObjCMethod("outerConeAngle") func outerConeAngle() -> Float { plausible.outerConeAngle }
    @ObjCMethod("setOuterConeAngle:") func setOuterConeAngle(_ v: Float) { plausible.outerConeAngle = v }
    @ObjCMethod("attenuationStartDistance") func attenuationStartDistance() -> Float { plausible.attenuationStartDistance }
    @ObjCMethod("setAttenuationStartDistance:") func setAttenuationStartDistance(_ v: Float) { plausible.attenuationStartDistance = v }
    @ObjCMethod("attenuationEndDistance") func attenuationEndDistance() -> Float { plausible.attenuationEndDistance }
    @ObjCMethod("setAttenuationEndDistance:") func setAttenuationEndDistance(_ v: Float) { plausible.attenuationEndDistance = v }
}

@ObjCClass("MDLAreaLight")
open class MDLAreaLight: MDLPhysicallyPlausibleLight {
    override func makeLight() -> ModelLight { AreaLight() }
    var area: AreaLight { light as! AreaLight }

    @ObjCMethod("areaRadius") func areaRadius() -> Float { area.areaRadius }
    @ObjCMethod("setAreaRadius:") func setAreaRadius(_ v: Float) { area.areaRadius = v }
    @ObjCMethod("superEllipticPower") func superEllipticPower() -> PerryMDLFloat2 { PerryMDLFloat2(v: area.superEllipticPower) }
    @ObjCMethod("setSuperEllipticPower:") func setSuperEllipticPower(_ v: PerryMDLFloat2) { area.superEllipticPower = v.v }
    @ObjCMethod("aspect") func aspect() -> Float { area.aspect }
    @ObjCMethod("setAspect:") func setAspect(_ v: Float) { area.aspect = v }
}
