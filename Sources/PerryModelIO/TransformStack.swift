import CPerryModelIO
import PerryObjCInterop
import SceneCore
import SceneModel

// MDLTransformStack and its operations: a transform as an ordered list of
// operations, each animated on its own, which Model I/O makes for every
// transformable USD prim. SceneModel's ModelTransformStack and
// ModelTransformOp keep the operations and make the matrices; each operation's
// animated value is one of the animated value classes, its keys read and
// written in the engine operation, so a change through it is the stack's.

// MARK: - An operation's keys

/// An operation's value type, as the doubles its components are.
protocol OperationValue: AnimatableValue {
    init(doubles: ArraySlice<Double>)
    var doubles: [Double] { get }
}

extension Float: OperationValue {
    init(doubles: ArraySlice<Double>) { self = Float(doubles.first ?? 0) }
    var doubles: [Double] { [Double(self)] }
}

extension SIMD3: OperationValue where Scalar == Float {
    init(doubles: ArraySlice<Double>) { self.init(doubles.prefix(3).map(Float.init)) }
    var doubles: [Double] { [Double(x), Double(y), Double(z)] }
}

extension Quaternion: OperationValue {}
extension Matrix4x4: OperationValue {}

/// The keys of an engine operation, read and written where the operation keeps them.
struct OperationKeys<Value: OperationValue>: SharedKeyStore {
    let operation: ModelTransformOp
    let width: Int
    let extract: (ModelTransformOp.Values) -> AnimatedValue<Value>?
    let wrap: (AnimatedValue<Value>) -> ModelTransformOp.Values

    var value: AnimatedValue<Value> {
        get { extract(operation.values) ?? AnimatedValue() }
        nonmutating set { operation.values = wrap(newValue) }
    }

    var times: [Double] { value.times }
    var interpolation: AnimatedValueInterpolation {
        get { value.interpolation }
        nonmutating set { value.interpolation = newValue }
    }
    var precision: DataPrecision {
        get { value.precision }
        nonmutating set { value.precision = newValue }
    }
    var allValues: [Double] { value.values.flatMap(\.doubles) }
    func values(at time: Double) -> [Double] { value.value(at: time).doubles }
    func set(_ values: [Double], at time: Double) { value.set(Value(doubles: values[...]), at: time) }

    func reset(_ values: [Double], times: [Double]) {
        let samples = stride(from: 0, to: values.count - width + 1, by: width).map { Value(doubles: values[$0..<($0 + width)]) }
        value.reset(values: samples, times: times)
    }

    func clear() { value.clear() }
}

extension ModelTransformOp {
    /// A new animated value of the class Model I/O gives the operation's values, over its keys.
    func makeAnimatedValue() -> MDLAnimatedValue {
        switch values {
        case .vector:
            let peer = MDLAnimatedVector3()
            peer.keys = OperationKeys<SIMD3<Float>>(operation: self, width: 3,
                                                    extract: { switch $0 { case .vector(let v): v; default: nil } },
                                                    wrap: { .vector($0) })
            return peer
        case .scalar:
            let peer = MDLAnimatedScalar()
            peer.keys = OperationKeys<Float>(operation: self, width: 1,
                                             extract: { switch $0 { case .scalar(let v): v; default: nil } },
                                             wrap: { .scalar($0) })
            return peer
        case .quaternion:
            let peer = MDLAnimatedQuaternion()
            peer.keys = OperationKeys<Quaternion>(operation: self, width: 4,
                                                  extract: { switch $0 { case .quaternion(let v): v; default: nil } },
                                                  wrap: { .quaternion($0) })
            return peer
        case .matrix:
            let peer = MDLAnimatedMatrix4x4()
            peer.keys = OperationKeys<Matrix4x4>(operation: self, width: 16,
                                                 extract: { switch $0 { case .matrix(let v): v; default: nil } },
                                                 wrap: { .matrix($0) })
            return peer
        }
    }

    /// A copy with its own keys.
    func copy() -> ModelTransformOp {
        ModelTransformOp(name: name, kind: kind, isInverse: isInverse, values: values)
    }
}

// MARK: - Operations

/// What every operation class does (the MDLTransformOp protocol), for the classes to answer.
open class TransformOperation: NSObject {
    /// The engine's operation; an operation class's -init makes one of its kind.
    var operation = ModelTransformOp(name: "", kind: .translate) {
        didSet { madeValue = nil }
    }

    private var madeValue: MDLAnimatedValue?

    /// The peer of `operation`, of its kind's class.
    static func peer(of operation: ModelTransformOp) -> TransformOperation {
        let peer: TransformOperation
        switch operation.kind {
        case .translate: peer = MDLTransformTranslateOp()
        case .scale: peer = MDLTransformScaleOp()
        case .matrix: peer = MDLTransformMatrixOp()
        case .orient: peer = MDLTransformOrientOp()
        case .rotateX: peer = MDLTransformRotateXOp()
        case .rotateY: peer = MDLTransformRotateYOp()
        case .rotateZ: peer = MDLTransformRotateZOp()
        case .rotate: peer = MDLTransformRotateOp()
        }
        peer.operation = operation
        return peer
    }

    /// The operation's animated value, the same object each time.
    var animatedValuePeer: MDLAnimatedValue {
        if let madeValue { return madeValue }
        let made = operation.makeAnimatedValue()
        madeValue = made
        return made
    }

    var nameValue: String { operation.name }
    var isInverse: Bool { operation.isInverse }
    func float4x4Value(at time: Double) -> PerryMDLFloat4x4 { PerryMDLFloat4x4(operation.matrix(at: time)) }
    func double4x4Value(at time: Double) -> PerryMDLDouble4x4 { PerryMDLDouble4x4(operation.matrix(at: time).doubles) }
}

@ObjCClass("MDLTransformTranslateOp")
open class MDLTransformTranslateOp: TransformOperation {
    @ObjCMethod("init") public required override init() {
        super.init()
        operation = ModelTransformOp(name: "", kind: .translate)
    }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("animatedValue") func animatedValue() -> MDLAnimatedValue { animatedValuePeer }
    @ObjCMethod("IsInverseOp") func isInverseOp() -> Bool { isInverse }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 { float4x4Value(at: time) }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { double4x4Value(at: time) }
}

@ObjCClass("MDLTransformRotateXOp")
open class MDLTransformRotateXOp: TransformOperation {
    @ObjCMethod("init") public required override init() {
        super.init()
        operation = ModelTransformOp(name: "", kind: .rotateX)
    }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("animatedValue") func animatedValue() -> MDLAnimatedValue { animatedValuePeer }
    @ObjCMethod("IsInverseOp") func isInverseOp() -> Bool { isInverse }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 { float4x4Value(at: time) }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { double4x4Value(at: time) }
}

@ObjCClass("MDLTransformRotateYOp")
open class MDLTransformRotateYOp: TransformOperation {
    @ObjCMethod("init") public required override init() {
        super.init()
        operation = ModelTransformOp(name: "", kind: .rotateY)
    }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("animatedValue") func animatedValue() -> MDLAnimatedValue { animatedValuePeer }
    @ObjCMethod("IsInverseOp") func isInverseOp() -> Bool { isInverse }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 { float4x4Value(at: time) }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { double4x4Value(at: time) }
}

@ObjCClass("MDLTransformRotateZOp")
open class MDLTransformRotateZOp: TransformOperation {
    @ObjCMethod("init") public required override init() {
        super.init()
        operation = ModelTransformOp(name: "", kind: .rotateZ)
    }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("animatedValue") func animatedValue() -> MDLAnimatedValue { animatedValuePeer }
    @ObjCMethod("IsInverseOp") func isInverseOp() -> Bool { isInverse }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 { float4x4Value(at: time) }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { double4x4Value(at: time) }
}

@ObjCClass("MDLTransformRotateOp")
open class MDLTransformRotateOp: TransformOperation {
    @ObjCMethod("init") public required override init() {
        super.init()
        operation = ModelTransformOp(name: "", kind: .rotate(order: .xyz))
    }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("animatedValue") func animatedValue() -> MDLAnimatedValue { animatedValuePeer }
    @ObjCMethod("IsInverseOp") func isInverseOp() -> Bool { isInverse }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 { float4x4Value(at: time) }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { double4x4Value(at: time) }
}

@ObjCClass("MDLTransformScaleOp")
open class MDLTransformScaleOp: TransformOperation {
    @ObjCMethod("init") public required override init() {
        super.init()
        operation = ModelTransformOp(name: "", kind: .scale)
    }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("animatedValue") func animatedValue() -> MDLAnimatedValue { animatedValuePeer }
    @ObjCMethod("IsInverseOp") func isInverseOp() -> Bool { isInverse }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 { float4x4Value(at: time) }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { double4x4Value(at: time) }
}

@ObjCClass("MDLTransformMatrixOp")
open class MDLTransformMatrixOp: TransformOperation {
    @ObjCMethod("init") public required override init() {
        super.init()
        operation = ModelTransformOp(name: "", kind: .matrix)
    }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("animatedValue") func animatedValue() -> MDLAnimatedValue { animatedValuePeer }
    @ObjCMethod("IsInverseOp") func isInverseOp() -> Bool { isInverse }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 { float4x4Value(at: time) }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { double4x4Value(at: time) }
}

@ObjCClass("MDLTransformOrientOp")
open class MDLTransformOrientOp: TransformOperation {
    @ObjCMethod("init") public required override init() {
        super.init()
        operation = ModelTransformOp(name: "", kind: .orient)
    }
    @ObjCMethod("name") func name() -> String { nameValue }
    @ObjCMethod("animatedValue") func animatedValue() -> MDLAnimatedValue { animatedValuePeer }
    @ObjCMethod("IsInverseOp") func isInverseOp() -> Bool { isInverse }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 { float4x4Value(at: time) }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { double4x4Value(at: time) }
}

// MARK: - The stack

@ObjCClass("MDLTransformStack")
open class MDLTransformStack: NSObject {
    var engine = ModelTransformStack()

    /// The peers of the engine's operations, so an app gets the same object for an operation each time.
    private var operationPeers: [ObjectIdentifier: TransformOperation] = [:]

    @ObjCMethod("init") public required override init() { super.init() }

    init(_ engine: ModelTransformStack) {
        self.engine = engine
        super.init()
    }

    func peer(of operation: ModelTransformOp) -> TransformOperation {
        if let peer = operationPeers[ObjectIdentifier(operation)], peer.operation === operation { return peer }
        if operationPeers.count > 2 * engine.count + 8 {
            let live = Set(engine.operations.map(ObjectIdentifier.init))
            operationPeers = operationPeers.filter { live.contains($0.key) }
        }
        let peer = TransformOperation.peer(of: operation)
        operationPeers[ObjectIdentifier(operation)] = peer
        return peer
    }

    // MARK: Adding operations

    @ObjCMethod("addTranslateOp:inverse:") func addTranslateOp(_ name: String?, inverse: Bool) -> MDLTransformTranslateOp? {
        peer(of: engine.addTranslateOp(named: name ?? "", inverse: inverse)) as? MDLTransformTranslateOp
    }

    @ObjCMethod("addRotateXOp:inverse:") func addRotateXOp(_ name: String?, inverse: Bool) -> MDLTransformRotateXOp? {
        peer(of: engine.addRotateXOp(named: name ?? "", inverse: inverse)) as? MDLTransformRotateXOp
    }

    @ObjCMethod("addRotateYOp:inverse:") func addRotateYOp(_ name: String?, inverse: Bool) -> MDLTransformRotateYOp? {
        peer(of: engine.addRotateYOp(named: name ?? "", inverse: inverse)) as? MDLTransformRotateYOp
    }

    @ObjCMethod("addRotateZOp:inverse:") func addRotateZOp(_ name: String?, inverse: Bool) -> MDLTransformRotateZOp? {
        peer(of: engine.addRotateZOp(named: name ?? "", inverse: inverse)) as? MDLTransformRotateZOp
    }

    @ObjCMethod("addRotateOp:order:inverse:")
    func addRotateOp(_ name: String?, order: UInt, inverse: Bool) -> MDLTransformRotateOp? {
        let order = TransformRotationOrder(rawValue: order) ?? .xyz
        return peer(of: engine.addRotateOp(named: name ?? "", order: order, inverse: inverse)) as? MDLTransformRotateOp
    }

    @ObjCMethod("addScaleOp:inverse:") func addScaleOp(_ name: String?, inverse: Bool) -> MDLTransformScaleOp? {
        peer(of: engine.addScaleOp(named: name ?? "", inverse: inverse)) as? MDLTransformScaleOp
    }

    @ObjCMethod("addMatrixOp:inverse:") func addMatrixOp(_ name: String?, inverse: Bool) -> MDLTransformMatrixOp? {
        peer(of: engine.addMatrixOp(named: name ?? "", inverse: inverse)) as? MDLTransformMatrixOp
    }

    @ObjCMethod("addOrientOp:inverse:") func addOrientOp(_ name: String?, inverse: Bool) -> MDLTransformOrientOp? {
        peer(of: engine.addOrientOp(named: name ?? "", inverse: inverse)) as? MDLTransformOrientOp
    }

    // MARK: Reading

    @ObjCMethod("animatedValueWithName:") func animatedValue(named name: String?) -> MDLAnimatedValue? {
        engine.operation(named: name ?? "").map { peer(of: $0).animatedValuePeer }
    }

    @ObjCMethod("transformOps") func transformOps() -> NSObject { NSArray.of(engine.operations.map(peer(of:))) }
    @ObjCMethod("count") func count() -> UInt { UInt(engine.count) }

    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 {
        PerryMDLFloat4x4(engine.localTransform(at: time))
    }

    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 {
        PerryMDLDouble4x4(engine.localTransform(at: time).doubles)
    }

    // MARK: MDLTransformComponent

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
        MDLTransform.globalTransform(object: object, atTime: time)
    }

    /// A stack with copies of the operations, each with its own keys.
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLTransformStack {
        let copy = ModelTransformStack()
        for operation in engine.operations { copy.add(operation.copy()) }
        copy.resetsTransform = engine.resetsTransform
        return MDLTransformStack(copy)
    }
}

// MARK: - Components

/// The engine's view of any transform component object: a transform's or a stack's own engine object, else the
/// object's matrix through messages.
func engineTransform(of object: NSObject) -> any ModelTransformComponent {
    switch ObjCPeers.peer(of: object.objcObject) {
    case let transform as MDLTransform: transform.engine
    case let stack as MDLTransformStack: stack.engine
    default: PeerTransform(object)
    }
}
