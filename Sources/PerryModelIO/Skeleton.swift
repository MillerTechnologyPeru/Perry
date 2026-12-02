import CPerryModelIO
import PerryObjCInterop
import SceneCore
import SceneModel

// Skeletons and joint animation: MDLSkeleton, MDLPackedJointAnimation and
// MDLAnimationBindComponent, which a USD file's skeletons, skinned meshes and
// skeletal animations load as. Each peer holds SceneModel's object, and its
// matrix arrays and animated arrays read and write that object's values, so a
// change through them is the skeleton's or the animation's.

// MARK: - A joint animation's keys

/// The keys of one of a joint animation's arrays, read and written where the animation keeps them.
struct JointKeys<Element: OperationValue>: SharedKeyStore {
    let animation: ModelPackedJointAnimation
    let path: ReferenceWritableKeyPath<ModelPackedJointAnimation, AnimatedArray<Element>>
    let components: Int

    var value: AnimatedArray<Element> {
        get { animation[keyPath: path] }
        nonmutating set { animation[keyPath: path] = newValue }
    }

    var width: Int { value.elementCount * components }
    var times: [Double] { value.times }
    var interpolation: AnimatedValueInterpolation {
        get { value.interpolation }
        nonmutating set { value.interpolation = newValue }
    }
    var precision: DataPrecision {
        get { value.precision }
        nonmutating set { value.precision = newValue }
    }
    var allValues: [Double] { value.values.flatMap { $0.flatMap(\.doubles) } }
    func values(at time: Double) -> [Double] { value.value(at: time).flatMap(\.doubles) }

    func elements(_ values: [Double]) -> [Element] {
        stride(from: 0, to: values.count - components + 1, by: components).map { Element(doubles: values[$0..<($0 + components)]) }
    }

    func set(_ values: [Double], at time: Double) { value.set(elements(values), at: time) }
    func reset(_ values: [Double], times: [Double]) { value.reset(elements: elements(values), times: times) }
    func clear() { value.clear() }
}

// MARK: - Skeletons

@ObjCClass("MDLSkeleton")
open class MDLSkeleton: MDLObject {
    var skeleton = ModelSkeleton(name: "", jointPaths: [])
    private var bindArray: MDLMatrix4x4Array?
    private var restArray: MDLMatrix4x4Array?

    nonisolated(unsafe) static let registry = PeerRegistry<MDLSkeleton>()

    /// The one peer of an engine skeleton.
    static func peer(of skeleton: ModelSkeleton) -> MDLSkeleton {
        registry.peer(of: skeleton, holds: \.skeleton) {
            let peer = MDLSkeleton()
            peer.skeleton = skeleton
            peer.nameValue = skeleton.name
            return peer
        }
    }

    override func makeEngineObject() -> ModelObject { skeleton }

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithName:jointPaths:") public init(name: String?, jointPaths: NSObject?) {
        super.init()
        nameValue = name ?? ""
        skeleton = ModelSkeleton(name: nameValue, jointPaths: Strings.engine(jointPaths))
        Self.registry.register(self, for: skeleton)
    }

    @ObjCMethod("jointPaths") func jointPaths() -> NSObject { Strings.object(skeleton.jointPaths) }

    @ObjCMethod("jointBindTransforms") func jointBindTransforms() -> MDLMatrix4x4Array {
        if let bindArray { return bindArray }
        let skeleton = skeleton
        let array = MDLMatrix4x4Array(get: { skeleton.jointBindTransforms }, set: { skeleton.jointBindTransforms = $0 })
        bindArray = array
        return array
    }

    @ObjCMethod("jointRestTransforms") func jointRestTransforms() -> MDLMatrix4x4Array {
        if let restArray { return restArray }
        let skeleton = skeleton
        let array = MDLMatrix4x4Array(get: { skeleton.jointRestTransforms }, set: { skeleton.jointRestTransforms = $0 })
        restArray = array
        return array
    }

    /// The name and joints; as in Model I/O, the copy's transforms start unset.
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLSkeleton {
        MDLSkeleton(name: nameValue, jointPaths: jointPaths())
    }
}

// MARK: - Packed joint animation

@ObjCClass("MDLPackedJointAnimation")
open class MDLPackedJointAnimation: MDLObject {
    var animation = ModelPackedJointAnimation(name: "", jointPaths: []) {
        didSet { (translationsValue, rotationsValue, scalesValue) = (nil, nil, nil) }
    }
    private var translationsValue: MDLAnimatedVector3Array?
    private var rotationsValue: MDLAnimatedQuaternionArray?
    private var scalesValue: MDLAnimatedVector3Array?

    nonisolated(unsafe) static let registry = PeerRegistry<MDLPackedJointAnimation>()

    /// The one peer of an engine animation.
    static func peer(of animation: ModelPackedJointAnimation) -> MDLPackedJointAnimation {
        registry.peer(of: animation, holds: \.animation) {
            let peer = MDLPackedJointAnimation()
            peer.animation = animation
            peer.nameValue = animation.name
            return peer
        }
    }

    override func makeEngineObject() -> ModelObject { animation }

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithName:jointPaths:") public init(name: String?, jointPaths: NSObject?) {
        super.init()
        nameValue = name ?? ""
        animation = ModelPackedJointAnimation(name: nameValue, jointPaths: Strings.engine(jointPaths))
        Self.registry.register(self, for: animation)
    }

    @ObjCMethod("jointPaths") func jointPaths() -> NSObject { Strings.object(animation.jointPaths) }

    @ObjCMethod("translations") func translations() -> MDLAnimatedVector3Array {
        if let translationsValue { return translationsValue }
        let array = MDLAnimatedVector3Array(elementCount: UInt(animation.jointPaths.count))
        array.keys = JointKeys(animation: animation, path: \.translations, components: 3)
        translationsValue = array
        return array
    }

    @ObjCMethod("rotations") func rotations() -> MDLAnimatedQuaternionArray {
        if let rotationsValue { return rotationsValue }
        let array = MDLAnimatedQuaternionArray(elementCount: UInt(animation.jointPaths.count))
        array.keys = JointKeys(animation: animation, path: \.rotations, components: 4)
        rotationsValue = array
        return array
    }

    @ObjCMethod("scales") func scales() -> MDLAnimatedVector3Array {
        if let scalesValue { return scalesValue }
        let array = MDLAnimatedVector3Array(elementCount: UInt(animation.jointPaths.count))
        array.keys = JointKeys(animation: animation, path: \.scales, components: 3)
        scalesValue = array
        return array
    }

    /// The name, joints and keys, in arrays of the copy's own.
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLPackedJointAnimation {
        let copy = MDLPackedJointAnimation(name: nameValue, jointPaths: jointPaths())
        copy.animation.translations = animation.translations
        copy.animation.rotations = animation.rotations
        copy.animation.scales = animation.scales
        return copy
    }
}

// MARK: - Animation bind component

/// Binds an object to a skeleton and its animation. SceneModel's component holds the bind, in single precision; the
/// peer keeps the double-precision transform an app set, and an app's own joint animation object.
@ObjCClass("MDLAnimationBindComponent")
open class MDLAnimationBindComponent: NSObject {
    var engine = ModelAnimationBindComponent()
    private var bindDoubles: [Double]?
    /// The objects set, kept as Model I/O retains them; an app's own joint animation is only here.
    private var skeletonObject: MDLSkeleton?
    private var animationObject: NSObject?

    nonisolated(unsafe) static let registry = PeerRegistry<MDLAnimationBindComponent>()

    /// The one peer of an engine component.
    static func peer(of component: ModelAnimationBindComponent) -> MDLAnimationBindComponent {
        registry.peer(of: component, holds: \.engine) {
            let peer = MDLAnimationBindComponent()
            peer.engine = component
            return peer
        }
    }

    @ObjCMethod("init") public required override init() {
        super.init()
        Self.registry.register(self, for: engine)
    }

    @ObjCMethod("skeleton") func skeleton() -> MDLSkeleton? { engine.skeleton.map(MDLSkeleton.peer(of:)) }

    @ObjCMethod("setSkeleton:") func setSkeleton(_ v: NSObject?) {
        skeletonObject = v.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLSkeleton }
        engine.skeleton = skeletonObject?.skeleton
    }

    @ObjCMethod("jointAnimation") func jointAnimation() -> NSObject? {
        if let packed = engine.jointAnimation as? ModelPackedJointAnimation { return MDLPackedJointAnimation.peer(of: packed) }
        return animationObject.flatMap { ObjCPeers.peer(of: $0.objcObject) is MDLPackedJointAnimation ? nil : $0 }
    }

    @ObjCMethod("setJointAnimation:") func setJointAnimation(_ v: NSObject?) {
        let packed = v.flatMap { ObjCPeers.peer(of: $0.objcObject) as? MDLPackedJointAnimation }
        animationObject = v
        engine.jointAnimation = packed?.animation
    }

    @ObjCMethod("jointPaths") func jointPaths() -> NSObject? { engine.jointPaths.map(Strings.object) }
    @ObjCMethod("setJointPaths:") func setJointPaths(_ v: NSObject?) { engine.jointPaths = v.map(Strings.engine) }

    @ObjCMethod("geometryBindTransform") func geometryBindTransform() -> PerryMDLDouble4x4 {
        PerryMDLDouble4x4(bindDoubles ?? engine.geometryBindTransform.doubles)
    }

    @ObjCMethod("setGeometryBindTransform:") func setGeometryBindTransform(_ v: PerryMDLDouble4x4) {
        bindDoubles = v.values
        engine.geometryBindTransform = Matrix4x4(doubles: v.values[...])
    }

    /// The skeleton, animation and transform; as in Model I/O, not the joint paths.
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLAnimationBindComponent {
        let copy = MDLAnimationBindComponent()
        copy.engine.skeleton = engine.skeleton
        copy.engine.jointAnimation = engine.jointAnimation
        copy.engine.geometryBindTransform = engine.geometryBindTransform
        (copy.bindDoubles, copy.skeletonObject, copy.animationObject) = (bindDoubles, skeletonObject, animationObject)
        return copy
    }
}

/// Joint paths between NSArrays of strings and Swift's.
enum Strings {
    static func engine(_ object: NSObject?) -> [String] {
        object?.unsafeCast(to: NSArray.self).elements.map { String(objCArgument: $0.objcObject) } ?? []
    }

    static func object(_ strings: [String]) -> NSObject { NSArray.of(strings.map(NSObject.string)) }
}
