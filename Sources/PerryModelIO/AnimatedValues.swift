import CPerryModelIO
import Glibc
import PerryObjCInterop
import SceneCore
import SceneModel

// Animated values: samples of a scalar, vector, quaternion or matrix (or an
// array of them) at times, and MDLMatrix4x4Array. SceneModel's AnimatedValue
// and AnimatedArray keep the keys and interpolate; the peers' methods read
// and write C arrays of floats or doubles laid out as simd lays them out: a
// vector_float3 takes 16 bytes, a vector_double3 32.

/// How a kind of value lies in memory: its components and the bytes from
/// one to the next, as floats and as doubles.
struct ValueShape {
    let components: Int
    let floatStride: Int
    let doubleStride: Int

    static let scalar = ValueShape(components: 1, floatStride: 4, doubleStride: 8)
    static let vector2 = ValueShape(components: 2, floatStride: 8, doubleStride: 16)
    static let vector3 = ValueShape(components: 3, floatStride: 16, doubleStride: 32)
    static let vector4 = ValueShape(components: 4, floatStride: 16, doubleStride: 32)
    static let matrix = ValueShape(components: 16, floatStride: 64, doubleStride: 128)

    /// `count` values from memory, as doubles.
    func read(_ pointer: UnsafeRawPointer?, count: Int, double: Bool) -> [Double] {
        guard let pointer, count > 0 else { return [] }
        var result: [Double] = []
        result.reserveCapacity(count * components)
        let stride = double ? doubleStride : floatStride
        // A matrix is four columns of four.
        let componentStride = double ? 8 : 4
        for i in 0..<count {
            for c in 0..<components {
                let at = i * stride + c * componentStride
                result.append(double ? pointer.loadUnaligned(fromByteOffset: at, as: Double.self)
                                     : Double(pointer.loadUnaligned(fromByteOffset: at, as: Float.self)))
            }
        }
        return result
    }

    /// Writes values to memory, at most `maxCount`; returns how many.
    @discardableResult
    func write(_ values: [Double], to pointer: UnsafeMutableRawPointer?, maxCount: Int, double: Bool) -> Int {
        guard let pointer else { return 0 }
        let count = min(values.count / components, maxCount)
        let stride = double ? doubleStride : floatStride, componentStride = double ? 8 : 4
        for i in 0..<count {
            for c in 0..<components {
                let value = values[i * components + c], at = i * stride + c * componentStride
                if double { pointer.storeBytes(of: value, toByteOffset: at, as: Double.self) } else {
                    pointer.storeBytes(of: Float(value), toByteOffset: at, as: Float.self)
                }
            }
        }
        return count
    }
}

// MARK: - Keys

/// An engine value as the doubles its components are.
protocol FlatValue: AnimatableValue {
    init(doubles: ArraySlice<Double>)
    var doubles: [Double] { get }
}

extension Double: FlatValue {
    init(doubles: ArraySlice<Double>) { self = doubles.first ?? 0 }
    var doubles: [Double] { [self] }
}

extension SIMD2: FlatValue where Scalar == Double {
    init(doubles: ArraySlice<Double>) { self.init(Array(doubles.prefix(2))) }
    var doubles: [Double] { [x, y] }
}

extension SIMD3: FlatValue where Scalar == Double {
    init(doubles: ArraySlice<Double>) { self.init(Array(doubles.prefix(3))) }
    var doubles: [Double] { [x, y, z] }
}

extension SIMD4: FlatValue where Scalar == Double {
    init(doubles: ArraySlice<Double>) { self.init(Array(doubles.prefix(4))) }
    var doubles: [Double] { [x, y, z, w] }
}

extension Quaternion: FlatValue {
    init(doubles: ArraySlice<Double>) { self.init(vector: SIMD4(doubles.prefix(4).map(Float.init))) }
    var doubles: [Double] { [Double(vector.x), Double(vector.y), Double(vector.z), Double(vector.w)] }
}

extension Matrix4x4: FlatValue {
    init(doubles: ArraySlice<Double>) {
        let m = Array(doubles.prefix(16)).map(Float.init)
        self.init(SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]), SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15]))
    }
    var doubles: [Double] {
        [columns.0, columns.1, columns.2, columns.3].flatMap { [Double($0.x), Double($0.y), Double($0.z), Double($0.w)] }
    }
}

/// The engine's keys of an animated value, read and written as doubles, one sample's worth at a time.
protocol KeyStore {
    var times: [Double] { get }
    var interpolation: AnimatedValueInterpolation { get set }
    var precision: DataPrecision { get set }
    /// The doubles one sample has.
    var width: Int { get }
    var allValues: [Double] { get }
    func values(at time: Double) -> [Double]
    mutating func set(_ values: [Double], at time: Double)
    mutating func reset(_ values: [Double], times: [Double])
    mutating func clear()
}

/// Keys that another engine object keeps (a transform operation's, a joint animation's), which a copy can't share.
protocol SharedKeyStore: KeyStore {}

struct Keys<Value: FlatValue>: KeyStore {
    var value = AnimatedValue<Value>()
    let width: Int

    var times: [Double] { value.times }
    var interpolation: AnimatedValueInterpolation { get { value.interpolation } set { value.interpolation = newValue } }
    var precision: DataPrecision { get { value.precision } set { value.precision = newValue } }
    var allValues: [Double] { value.values.flatMap(\.doubles) }
    func values(at time: Double) -> [Double] { value.value(at: time).doubles }
    mutating func set(_ values: [Double], at time: Double) { value.set(Value(doubles: values[...]), at: time) }

    mutating func reset(_ values: [Double], times: [Double]) {
        let samples = stride(from: 0, to: values.count - width + 1, by: width).map { Value(doubles: values[$0..<($0 + width)]) }
        value.reset(values: samples, times: times)
    }

    mutating func clear() { value.clear() }
}

struct ArrayKeys<Element: FlatValue>: KeyStore {
    var value: AnimatedArray<Element>
    let components: Int

    init(elementCount: Int, components: Int) {
        value = AnimatedArray(elementCount: elementCount)
        self.components = components
    }

    var width: Int { value.elementCount * components }
    var times: [Double] { value.times }
    var interpolation: AnimatedValueInterpolation { get { value.interpolation } set { value.interpolation = newValue } }
    var precision: DataPrecision { get { value.precision } set { value.precision = newValue } }
    var allValues: [Double] { value.values.flatMap { $0.flatMap(\.doubles) } }
    func values(at time: Double) -> [Double] { value.value(at: time).flatMap(\.doubles) }

    func elements(_ values: ArraySlice<Double>) -> [Element] {
        stride(from: values.startIndex, to: values.endIndex - components + 1, by: components)
            .map { Element(doubles: values[$0..<($0 + components)]) }
    }

    mutating func set(_ values: [Double], at time: Double) { value.set(elements(values[...]), at: time) }
    mutating func reset(_ values: [Double], times: [Double]) { value.reset(elements: elements(values[...]), times: times) }
    mutating func clear() { value.clear() }
}

// MARK: - Animated values

@ObjCClass("MDLAnimatedValue")
open class MDLAnimatedValue: NSObject {
    lazy var keys: any KeyStore = makeKeys()

    /// The keys of the peer's kind of value.
    func makeKeys() -> any KeyStore { Keys<Double>(width: 1) }

    var width: Int { keys.width }

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("isAnimated") func isAnimated() -> Bool { keys.times.count > 1 }
    @ObjCMethod("precision") func precision() -> UInt { keys.precision.rawValue }
    @ObjCMethod("timeSampleCount") func timeSampleCount() -> UInt { UInt(keys.times.count) }
    @ObjCMethod("minimumTime") func minimumTime() -> Double { keys.times.first ?? 0 }
    @ObjCMethod("maximumTime") func maximumTime() -> Double { keys.times.last ?? 0 }
    @ObjCMethod("interpolation") func interpolation() -> UInt { keys.interpolation.rawValue }
    @ObjCMethod("setInterpolation:") func setInterpolation(_ v: UInt) { keys.interpolation = AnimatedValueInterpolation(rawValue: v) ?? .linear }
    @ObjCMethod("keyTimes") func keyTimes() -> NSObject { NSArray.of(keys.times.map { NSNumber.make(double: $0) }) }
    @ObjCMethod("clear") func clear() { keys.clear() }

    @ObjCMethod("getTimes:maxCount:") func getTimes(_ times: UnsafeMutablePointer<Double>?, maxCount: UInt) -> UInt {
        guard let times else { return 0 }
        let all = keys.times
        let count = min(all.count, Int(maxCount))
        for i in 0..<count { times[i] = all[i] }
        return UInt(count)
    }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLAnimatedValue {
        let copy = type(of: self).init()
        (copy as? AnimatedArrayValue)?.elements = (self as? AnimatedArrayValue)?.elements ?? 0
        if keys is SharedKeyStore {
            // Keys another engine object keeps become the copy's own.
            var own = copy.makeKeys()
            own.reset(keys.allValues, times: keys.times)
            (own.interpolation, own.precision) = (keys.interpolation, keys.precision)
            copy.keys = own
        } else {
            copy.keys = keys
        }
        return copy
    }

    /// The engine sets the precision with the first key; this says which setter it was.
    func notePrecision(double: Bool) {
        if keys.precision == .undefined { keys.precision = double ? .double : .float }
    }

    func set(_ values: [Double], at time: Double, double: Bool) {
        notePrecision(double: double)
        keys.set(values, at: time)
    }

    func reset(_ values: [Double], times: [Double], double: Bool) {
        notePrecision(double: double)
        keys.reset(values, times: times)
    }

    func values(at time: Double) -> [Double] { keys.values(at: time) }

    var allValues: [Double] { keys.allValues }
}

/// An animated value of one kind, its values read and written as `shape`.
open class AnimatedSingle: MDLAnimatedValue {
    class var shape: ValueShape { .scalar }

    func setValue(_ pointer: UnsafeRawPointer, at time: Double, double: Bool) {
        set(Self.shape.read(pointer, count: 1, double: double), at: time, double: double)
    }

    func getValue(_ pointer: UnsafeMutableRawPointer, at time: Double, double: Bool) {
        Self.shape.write(values(at: time), to: pointer, maxCount: 1, double: double)
    }

    func resetValues(_ values: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt, double: Bool) {
        let count = Int(count)
        reset(Self.shape.read(values, count: count, double: double),
              times: times.map { Array(UnsafeBufferPointer(start: $0, count: count)) } ?? [], double: double)
    }

    func getValues(_ pointer: UnsafeMutableRawPointer?, maxCount: UInt, double: Bool) -> UInt {
        UInt(Self.shape.write(allValues, to: pointer, maxCount: Int(maxCount), double: double))
    }
}

@ObjCClass("MDLAnimatedScalar")
open class MDLAnimatedScalar: AnimatedSingle {
    @ObjCMethod("setFloat:atTime:") func setFloat(_ v: Float, atTime time: Double) { set([Double(v)], at: time, double: false) }
    @ObjCMethod("setDouble:atTime:") func setDouble(_ v: Double, atTime time: Double) { set([v], at: time, double: true) }
    @ObjCMethod("floatAtTime:") func float(atTime time: Double) -> Float { Float(values(at: time)[0]) }
    @ObjCMethod("doubleAtTime:") func double(atTime time: Double) -> Double { values(at: time)[0] }
    @ObjCMethod("resetWithFloatArray:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(floats, times: times, count: count, double: false) }
    @ObjCMethod("resetWithDoubleArray:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(doubles, times: times, count: count, double: true) }
    @ObjCMethod("getFloatArray:maxCount:") func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDoubleArray:maxCount:") func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: true) }
}

@ObjCClass("MDLAnimatedVector2")
open class MDLAnimatedVector2: AnimatedSingle {
    override class var shape: ValueShape { .vector2 }
    override func makeKeys() -> any KeyStore { Keys<SIMD2<Double>>(width: 2) }

    @ObjCMethod("setFloat2:atTime:") func setFloat2(_ v: PerryMDLFloat2, atTime time: Double) { set([Double(v.v.x), Double(v.v.y)], at: time, double: false) }
    @ObjCMethod("setDouble2:atTime:") func setDouble2(_ v: PerryMDLDouble2, atTime time: Double) { set([v.v.x, v.v.y], at: time, double: true) }
    @ObjCMethod("float2AtTime:") func float2(atTime time: Double) -> PerryMDLFloat2 {
        let v = values(at: time)
        return PerryMDLFloat2(v: SIMD2(Float(v[0]), Float(v[1])))
    }
    @ObjCMethod("double2AtTime:") func double2(atTime time: Double) -> PerryMDLDouble2 {
        let v = values(at: time)
        return PerryMDLDouble2(v: SIMD2(v[0], v[1]))
    }
    @ObjCMethod("resetWithFloat2Array:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(floats, times: times, count: count, double: false) }
    @ObjCMethod("resetWithDouble2Array:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(doubles, times: times, count: count, double: true) }
    @ObjCMethod("getFloat2Array:maxCount:") func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDouble2Array:maxCount:") func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: true) }
}

/// Installs the x86_64 implementations of the vector_double3 and
/// vector_double4 getters, which return their lanes as Darwin does.
enum DoubleVectors {
    static func install(_ cls: ObjCClass, selector: String, lanes: Int) {
        #if arch(x86_64)
        perry_mdl_set_vector_getter { object, _, out, time in
            guard let object, let out, let value = ObjCPeers.peer(of: object) as? MDLAnimatedValue else { return }
            let values = value.values(at: time)
            for i in 0..<4 { out[i] = i < values.count ? values[i] : 0 }
        }
        let implementation: @convention(c) () -> Void = lanes == 3 ? perry_mdl_double3_return : perry_mdl_double4_return
        cls.addMethod(selector, types: "<\(lanes)d16@0:8d16", implementation: unsafeBitCast(implementation, to: UnsafeRawPointer.self),
                      isClassMethod: false)
        #endif
    }
}

@ObjCClass("MDLAnimatedVector3")
open class MDLAnimatedVector3: AnimatedSingle {
    override class var shape: ValueShape { .vector3 }
    override func makeKeys() -> any KeyStore { Keys<SIMD3<Double>>(width: 3) }

    open override class func didDefineObjCClass(_ cls: ObjCClass) { DoubleVectors.install(cls, selector: "double3AtTime:", lanes: 3) }

    @ObjCMethod("setFloat3:atTime:") func setFloat3(_ v: PerryMDLFloat3, atTime time: Double) {
        set([Double(v.v.x), Double(v.v.y), Double(v.v.z)], at: time, double: false)
    }
    @ObjCMethod("setDouble3:atTime:") func setDouble3(_ v: PerryMDLDouble3, atTime time: Double) { set(Array(v.values.prefix(3)), at: time, double: true) }
    @ObjCMethod("float3AtTime:") func float3(atTime time: Double) -> PerryMDLFloat3 {
        let v = values(at: time)
        return PerryMDLFloat3(v: SIMD3(Float(v[0]), Float(v[1]), Float(v[2])))
    }
    @ObjCMethod("double3AtTime:") func double3(atTime time: Double) -> PerryMDLDouble3 {
        let v = values(at: time)
        return PerryMDLDouble3([v[0], v[1], v[2], 0])
    }
    @ObjCMethod("resetWithFloat3Array:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(floats, times: times, count: count, double: false) }
    @ObjCMethod("resetWithDouble3Array:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(doubles, times: times, count: count, double: true) }
    @ObjCMethod("getFloat3Array:maxCount:") func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDouble3Array:maxCount:") func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: true) }
}

@ObjCClass("MDLAnimatedVector4")
open class MDLAnimatedVector4: AnimatedSingle {
    override class var shape: ValueShape { .vector4 }
    override func makeKeys() -> any KeyStore { Keys<SIMD4<Double>>(width: 4) }

    open override class func didDefineObjCClass(_ cls: ObjCClass) { DoubleVectors.install(cls, selector: "double4AtTime:", lanes: 4) }

    @ObjCMethod("setFloat4:atTime:") func setFloat4(_ v: PerryMDLFloat4, atTime time: Double) {
        set([Double(v.v.x), Double(v.v.y), Double(v.v.z), Double(v.v.w)], at: time, double: false)
    }
    @ObjCMethod("setDouble4:atTime:") func setDouble4(_ v: PerryMDLDouble4, atTime time: Double) { set(v.values, at: time, double: true) }
    @ObjCMethod("float4AtTime:") func float4(atTime time: Double) -> PerryMDLFloat4 {
        let v = values(at: time)
        return PerryMDLFloat4(v: SIMD4(Float(v[0]), Float(v[1]), Float(v[2]), Float(v[3])))
    }
    @ObjCMethod("double4AtTime:") func double4(atTime time: Double) -> PerryMDLDouble4 {
        let v = values(at: time)
        return PerryMDLDouble4(v)
    }
    @ObjCMethod("resetWithFloat4Array:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(floats, times: times, count: count, double: false) }
    @ObjCMethod("resetWithDouble4Array:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(doubles, times: times, count: count, double: true) }
    @ObjCMethod("getFloat4Array:maxCount:") func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDouble4Array:maxCount:") func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: true) }
}

@ObjCClass("MDLAnimatedQuaternion")
open class MDLAnimatedQuaternion: AnimatedSingle {
    override class var shape: ValueShape { .vector4 }
    override func makeKeys() -> any KeyStore { Keys<Quaternion>(width: 4) }

    @ObjCMethod("setFloatQuaternion:atTime:") func setFloatQuaternion(_ v: PerryMDLFloat4, atTime time: Double) {
        set([Double(v.v.x), Double(v.v.y), Double(v.v.z), Double(v.v.w)], at: time, double: false)
    }
    @ObjCMethod("setDoubleQuaternion:atTime:") func setDoubleQuaternion(_ v: PerryMDLDouble4, atTime time: Double) {
        set(v.values, at: time, double: true)
    }
    @ObjCMethod("floatQuaternionAtTime:") func floatQuaternion(atTime time: Double) -> PerryMDLFloat4 {
        let v = values(at: time)
        return PerryMDLFloat4(v: SIMD4(Float(v[0]), Float(v[1]), Float(v[2]), Float(v[3])))
    }
    @ObjCMethod("doubleQuaternionAtTime:") func doubleQuaternion(atTime time: Double) -> PerryMDLDouble4 {
        let v = values(at: time)
        return PerryMDLDouble4(v)
    }
    @ObjCMethod("resetWithFloatQuaternionArray:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(floats, times: times, count: count, double: false) }
    @ObjCMethod("resetWithDoubleQuaternionArray:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(doubles, times: times, count: count, double: true) }
    @ObjCMethod("getFloatQuaternionArray:maxCount:")
    func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDoubleQuaternionArray:maxCount:")
    func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: true) }
}

@ObjCClass("MDLAnimatedMatrix4x4")
open class MDLAnimatedMatrix4x4: AnimatedSingle {
    override class var shape: ValueShape { .matrix }
    override func makeKeys() -> any KeyStore { Keys<Matrix4x4>(width: 16) }

    @ObjCMethod("setFloat4x4:atTime:") func setFloat4x4(_ v: PerryMDLFloat4x4, atTime time: Double) {
        set(v.engine.doubles, at: time, double: false)
    }
    @ObjCMethod("setDouble4x4:atTime:") func setDouble4x4(_ v: PerryMDLDouble4x4, atTime time: Double) {
        set(v.values, at: time, double: true)
    }
    @ObjCMethod("float4x4AtTime:") func float4x4(atTime time: Double) -> PerryMDLFloat4x4 {
        PerryMDLFloat4x4(Matrix4x4(doubles: values(at: time)[...]))
    }
    @ObjCMethod("double4x4AtTime:") func double4x4(atTime time: Double) -> PerryMDLDouble4x4 { PerryMDLDouble4x4(values(at: time)) }
    @ObjCMethod("resetWithFloat4x4Array:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(floats, times: times, count: count, double: false) }
    @ObjCMethod("resetWithDouble4x4Array:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, times: UnsafePointer<Double>?, count: UInt) { resetValues(doubles, times: times, count: count, double: true) }
    @ObjCMethod("getFloat4x4Array:maxCount:") func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDouble4x4Array:maxCount:") func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getValues(p, maxCount: maxCount, double: true) }
}

// MARK: - Arrays

/// An animated array of `elementCount` values of one kind.
open class AnimatedArrayValue: MDLAnimatedValue {
    class var shape: ValueShape { .scalar }
    var elements = 0

    /// The engine's array keys for `elements` values.
    func makeArrayKeys() -> any KeyStore { ArrayKeys<Double>(elementCount: elements, components: 1) }
    override func makeKeys() -> any KeyStore { makeArrayKeys() }

    func setUp(elementCount: UInt) {
        elements = Int(elementCount)
        keys = makeArrayKeys()
    }

    /// An array of fewer values is filled out with zeros; the engine ignores one of another length.
    func setArray(_ pointer: UnsafeRawPointer?, count: UInt, at time: Double, double: Bool) {
        var values = Self.shape.read(pointer, count: min(Int(count), elements), double: double)
        values += [Double](repeating: 0, count: max(width - values.count, 0))
        set(values, at: time, double: double)
    }

    /// None before a key is set, as in Model I/O.
    func getArray(_ pointer: UnsafeMutableRawPointer?, maxCount: UInt, at time: Double, double: Bool) -> UInt {
        guard !keys.times.isEmpty else { return 0 }
        return UInt(Self.shape.write(values(at: time), to: pointer, maxCount: Int(maxCount), double: double))
    }

    func resetArrays(_ values: UnsafeRawPointer?, count: UInt, times: UnsafePointer<Double>?, timesCount: UInt, double: Bool) {
        let all = Self.shape.read(values, count: Int(count), double: double)
        reset(all, times: times.map { Array(UnsafeBufferPointer(start: $0, count: Int(timesCount))) } ?? [], double: double)
    }

    func getAll(_ pointer: UnsafeMutableRawPointer?, maxCount: UInt, double: Bool) -> UInt {
        UInt(Self.shape.write(allValues, to: pointer, maxCount: Int(maxCount), double: double))
    }
}

@ObjCClass("MDLAnimatedScalarArray")
open class MDLAnimatedScalarArray: AnimatedArrayValue {
    @ObjCMethod("initWithElementCount:") public init(elementCount: UInt) {
        super.init()
        setUp(elementCount: elementCount)
    }

    public required init() { super.init() }

    @ObjCMethod("elementCount") func elementCount() -> UInt { UInt(elements) }

    @ObjCMethod("setFloatArray:count:atTime:") func setFloats(_ p: UnsafeRawPointer?, count: UInt, atTime time: Double) {
        setArray(p, count: count, at: time, double: false)
    }
    @ObjCMethod("setDoubleArray:count:atTime:") func setDoubles(_ p: UnsafeRawPointer?, count: UInt, atTime time: Double) {
        setArray(p, count: count, at: time, double: true)
    }
    @ObjCMethod("getFloatArray:maxCount:atTime:") func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt, atTime time: Double) -> UInt {
        getArray(p, maxCount: maxCount, at: time, double: false)
    }
    @ObjCMethod("getDoubleArray:maxCount:atTime:") func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt, atTime time: Double) -> UInt {
        getArray(p, maxCount: maxCount, at: time, double: true)
    }
    @ObjCMethod("resetWithFloatArray:count:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, count: UInt, times: UnsafePointer<Double>?, timesCount: UInt) {
        resetArrays(floats, count: count, times: times, timesCount: timesCount, double: false)
    }
    @ObjCMethod("resetWithDoubleArray:count:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, count: UInt, times: UnsafePointer<Double>?, timesCount: UInt) {
        resetArrays(doubles, count: count, times: times, timesCount: timesCount, double: true)
    }
    @ObjCMethod("getFloatArray:maxCount:") func getAllFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getAll(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDoubleArray:maxCount:") func getAllDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getAll(p, maxCount: maxCount, double: true) }
}

@ObjCClass("MDLAnimatedVector3Array")
open class MDLAnimatedVector3Array: AnimatedArrayValue {
    @ObjCMethod("initWithElementCount:") public init(elementCount: UInt) {
        super.init()
        setUp(elementCount: elementCount)
    }

    public required init() { super.init() }

    @ObjCMethod("elementCount") func elementCount() -> UInt { UInt(elements) }

    override class var shape: ValueShape { .vector3 }
    override func makeArrayKeys() -> any KeyStore { ArrayKeys<SIMD3<Double>>(elementCount: elements, components: 3) }

    @ObjCMethod("setFloat3Array:count:atTime:") func setFloats(_ p: UnsafeRawPointer?, count: UInt, atTime time: Double) {
        setArray(p, count: count, at: time, double: false)
    }
    @ObjCMethod("setDouble3Array:count:atTime:") func setDoubles(_ p: UnsafeRawPointer?, count: UInt, atTime time: Double) {
        setArray(p, count: count, at: time, double: true)
    }
    @ObjCMethod("getFloat3Array:maxCount:atTime:") func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt, atTime time: Double) -> UInt {
        getArray(p, maxCount: maxCount, at: time, double: false)
    }
    @ObjCMethod("getDouble3Array:maxCount:atTime:") func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt, atTime time: Double) -> UInt {
        getArray(p, maxCount: maxCount, at: time, double: true)
    }
    @ObjCMethod("resetWithFloat3Array:count:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, count: UInt, times: UnsafePointer<Double>?, timesCount: UInt) {
        resetArrays(floats, count: count, times: times, timesCount: timesCount, double: false)
    }
    @ObjCMethod("resetWithDouble3Array:count:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, count: UInt, times: UnsafePointer<Double>?, timesCount: UInt) {
        resetArrays(doubles, count: count, times: times, timesCount: timesCount, double: true)
    }
    @ObjCMethod("getFloat3Array:maxCount:") func getAllFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getAll(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDouble3Array:maxCount:") func getAllDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getAll(p, maxCount: maxCount, double: true) }
}

@ObjCClass("MDLAnimatedQuaternionArray")
open class MDLAnimatedQuaternionArray: AnimatedArrayValue {
    @ObjCMethod("initWithElementCount:") public init(elementCount: UInt) {
        super.init()
        setUp(elementCount: elementCount)
    }

    public required init() { super.init() }

    @ObjCMethod("elementCount") func elementCount() -> UInt { UInt(elements) }

    override class var shape: ValueShape { .vector4 }
    override func makeArrayKeys() -> any KeyStore { ArrayKeys<Quaternion>(elementCount: elements, components: 4) }

    @ObjCMethod("setFloatQuaternionArray:count:atTime:") func setFloats(_ p: UnsafeRawPointer?, count: UInt, atTime time: Double) {
        setArray(p, count: count, at: time, double: false)
    }
    @ObjCMethod("setDoubleQuaternionArray:count:atTime:") func setDoubles(_ p: UnsafeRawPointer?, count: UInt, atTime time: Double) {
        setArray(p, count: count, at: time, double: true)
    }
    @ObjCMethod("getFloatQuaternionArray:maxCount:atTime:")
    func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt, atTime time: Double) -> UInt { getArray(p, maxCount: maxCount, at: time, double: false) }
    @ObjCMethod("getDoubleQuaternionArray:maxCount:atTime:")
    func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt, atTime time: Double) -> UInt { getArray(p, maxCount: maxCount, at: time, double: true) }
    @ObjCMethod("resetWithFloatQuaternionArray:count:atTimes:count:")
    func reset(floats: UnsafeRawPointer?, count: UInt, times: UnsafePointer<Double>?, timesCount: UInt) {
        resetArrays(floats, count: count, times: times, timesCount: timesCount, double: false)
    }
    @ObjCMethod("resetWithDoubleQuaternionArray:count:atTimes:count:")
    func reset(doubles: UnsafeRawPointer?, count: UInt, times: UnsafePointer<Double>?, timesCount: UInt) {
        resetArrays(doubles, count: count, times: times, timesCount: timesCount, double: true)
    }
    @ObjCMethod("getFloatQuaternionArray:maxCount:") func getAllFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getAll(p, maxCount: maxCount, double: false) }
    @ObjCMethod("getDoubleQuaternionArray:maxCount:") func getAllDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt { getAll(p, maxCount: maxCount, double: true) }
}

/// Matrices of SceneModel's `Matrix4x4Array`: the array's own, or a skeleton's, read and written where the skeleton
/// keeps them. As in Model I/O, an array of another length than the element count is ignored, and an array with no
/// values set reads back none.
@ObjCClass("MDLMatrix4x4Array")
open class MDLMatrix4x4Array: NSObject {
    private var own = Matrix4x4Array(elementCount: 0)
    private var shared: (get: () -> Matrix4x4Array, set: (Matrix4x4Array) -> Void)?

    var array: Matrix4x4Array {
        get { shared?.get() ?? own }
        set { if let shared { shared.set(newValue) } else { own = newValue } }
    }

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithElementCount:") public init(elementCount: UInt) {
        own = Matrix4x4Array(elementCount: Int(elementCount))
        super.init()
    }

    /// An array over matrices another engine object keeps.
    init(get: @escaping () -> Matrix4x4Array, set: @escaping (Matrix4x4Array) -> Void) {
        shared = (get, set)
        super.init()
    }

    @ObjCMethod("elementCount") func elementCount() -> UInt { UInt(array.elementCount) }
    @ObjCMethod("precision") func precision() -> UInt { array.precision.rawValue }
    @ObjCMethod("clear") func clear() { array.clear() }

    /// The matrices in `count` sets of 16 numbers.
    private func read(_ p: UnsafeRawPointer?, count: UInt, double: Bool) -> [[Double]]? {
        guard Int(count) == array.elementCount else { return nil }
        let values = ValueShape.matrix.read(p, count: Int(count), double: double)
        return stride(from: 0, to: values.count - 15, by: 16).map { Array(values[$0..<($0 + 16)]) }
    }

    @ObjCMethod("setFloat4x4Array:count:") func setFloats(_ p: UnsafeRawPointer?, count: UInt) {
        guard let matrices = read(p, count: count, double: false) else { return }
        array.float4x4Array = matrices.map { Matrix4x4(doubles: $0[...]) }
    }

    @ObjCMethod("setDouble4x4Array:count:") func setDoubles(_ p: UnsafeRawPointer?, count: UInt) {
        guard let matrices = read(p, count: count, double: true) else { return }
        array.double4x4Array = matrices
    }

    private func write(_ p: UnsafeMutableRawPointer?, maxCount: UInt, double: Bool) -> UInt {
        let array = array
        guard array.precision != .undefined else { return 0 }
        return UInt(ValueShape.matrix.write(array.elements, to: p, maxCount: Int(maxCount), double: double))
    }

    @ObjCMethod("getFloat4x4Array:maxCount:") func getFloats(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt {
        write(p, maxCount: maxCount, double: false)
    }

    @ObjCMethod("getDouble4x4Array:maxCount:") func getDoubles(_ p: UnsafeMutableRawPointer?, maxCount: UInt) -> UInt {
        write(p, maxCount: maxCount, double: true)
    }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MDLMatrix4x4Array {
        let copy = MDLMatrix4x4Array()
        copy.own = array
        return copy
    }
}
