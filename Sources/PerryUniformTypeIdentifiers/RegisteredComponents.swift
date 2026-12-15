import Synchronization

#if !arch(arm)
private typealias ComponentRoutine = @convention(c) (UnsafeRawPointer, UnsafeMutableRawPointer?) -> Int

struct RegisteredComponent: @unchecked Sendable {
    let description: [UInt32]
    let routine: UnsafeRawPointer
    let metadata: [UnsafeMutableRawPointer?]

    func send(_ selector: Int16, instance: UnsafeMutableRawPointer? = nil,
              storage: UnsafeMutableRawPointer? = nil) -> Int {
        // ComponentParameters contains a four-byte header followed by
        // pointer-sized parameters, aligned to eight bytes in the 64-bit ABI.
        var words = (UInt(0), UInt(bitPattern: instance))
        return withUnsafeMutableBytes(of: &words) { bytes in
            bytes[1] = instance == nil ? 0 : UInt8(MemoryLayout<UInt>.size)
            bytes.storeBytes(of: selector, toByteOffset: 2, as: Int16.self)
            return unsafeBitCast(routine, to: ComponentRoutine.self)(UnsafeRawPointer(bytes.baseAddress!), storage)
        }
    }

    func matches(_ query: UnsafeRawPointer) -> Bool {
        let fields = query.assumingMemoryBound(to: UInt32.self)
        for index in 0..<3 where fields[index] != 0 && fields[index] != description[index] {
            return false
        }
        return ((fields[3] ^ description[3]) & fields[4]) == 0
    }

    func disposeMetadata() {
        for handle in metadata { if let handle { DisposeHandle(handle) } }
    }
}

enum RegisteredComponents {
    struct Instance: @unchecked Sendable {
        let component: UnsafeMutableRawPointer
        var storage: UnsafeMutableRawPointer?
        var closing = false
    }

    struct State: @unchecked Sendable {
        var order: [UnsafeMutableRawPointer] = []
        var components: [UnsafeMutableRawPointer: RegisteredComponent] = [:]
        var instances: [UnsafeMutableRawPointer: Instance] = [:]
    }

    static let state = Mutex(State())

    static func next(after previous: UnsafeMutableRawPointer?, query: UnsafeRawPointer) -> UnsafeMutableRawPointer? {
        let address = state.withLock { state -> UInt in
            let start: Int
            if let previous {
                guard let index = state.order.firstIndex(of: previous) else { return 0 }
                start = index + 1
            } else {
                start = 0
            }
            let match = state.order[start...].first { state.components[$0]?.matches(query) == true }
            return UInt(bitPattern: match)
        }
        return UnsafeMutableRawPointer(bitPattern: address)
    }

    static func describe(_ identifier: UnsafeMutableRawPointer, into description: UnsafeMutableRawPointer?,
                         metadata: [UnsafeMutableRawPointer?]) -> Int16? {
        state.withLock { state in
            let owner = state.instances[identifier]?.component ?? identifier
            guard let component = state.components[owner] else { return nil }
            component.description.withUnsafeBytes { bytes in
                description?.copyMemory(from: bytes.baseAddress!, byteCount: bytes.count)
            }
            for (source, destination) in zip(component.metadata, metadata) {
                guard let destination else { continue }
                let bytes = source?.assumingMemoryBound(to: UnsafeRawPointer?.self).pointee
                let size = source.map(GetHandleSize) ?? 0
                let status = PtrToXHand(bytes, destination, size)
                if status != 0 { return status }
            }
            return 0
        }
    }

    static func open(_ component: UnsafeMutableRawPointer, into result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32? {
        let instance = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
        guard let registration = state.withLock({ state -> RegisteredComponent? in
            guard let registration = state.components[component] else { return nil }
            state.instances[instance] = Instance(component: component)
            return registration
        }) else {
            instance.deallocate()
            return nil
        }
        let status = registration.send(-1, instance: instance)
        if status == 0 { result?.pointee = instance }
        else {
            state.withLock { _ = $0.instances.removeValue(forKey: instance) }
            instance.deallocate()
        }
        return Int32(truncatingIfNeeded: status)
    }

    static func close(_ instance: UnsafeMutableRawPointer) -> Int32? {
        let data = state.withLock { state -> (RegisteredComponent, Instance)? in
            guard let entry = state.instances[instance], !entry.closing,
                  let component = state.components[entry.component] else { return nil }
            state.instances[instance]?.closing = true
            return (component, entry)
        }
        guard let (component, entry) = data else { return nil }
        let result = component.send(-2, instance: instance, storage: entry.storage)
        state.withLock { _ = $0.instances.removeValue(forKey: instance) }
        instance.deallocate()
        return Int32(truncatingIfNeeded: result)
    }
}

@c(_RegisterComponent)
public func RegisterComponent(_ description: UnsafeRawPointer?, _ routine: UnsafeRawPointer?, _ flags: Int16,
                              _ name: UnsafeMutableRawPointer?, _ information: UnsafeMutableRawPointer?,
                              _ icon: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let description, let routine, flags & ~7 == 0 else { return nil }
    let fields = Array(UnsafeBufferPointer(start: description.assumingMemoryBound(to: UInt32.self), count: 5))
    var metadata: [UnsafeMutableRawPointer?] = []
    for source in [name, information, icon] {
        var copy = source
        if source != nil && HandToHand(&copy) != 0 {
            for existing in metadata { if let existing { DisposeHandle(existing) } }
            return nil
        }
        metadata.append(copy)
    }
    let component = RegisteredComponent(description: fields, routine: routine, metadata: metadata)
    if fields[3] & 0x8000_0000 != 0 && component.send(-5) != 0 {
        component.disposeMetadata()
        return nil
    }
    let identifier = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
    let inserted = RegisteredComponents.state.withLock { state in
        if flags & 2 != 0 && state.components.values.contains(where: { $0.description == fields }) {
            return false
        }
        state.components[identifier] = component
        state.order.insert(identifier, at: flags & 4 == 0 ? 0 : state.order.count)
        return true
    }
    if inserted { return identifier }
    component.disposeMetadata()
    identifier.deallocate()
    return nil
}

@c(_UnregisterComponent)
public func UnregisterComponent(_ identifier: UnsafeMutableRawPointer?) -> Int16 {
    guard let identifier else { return -3000 }
    let component = RegisteredComponents.state.withLock { state -> RegisteredComponent? in
        guard !state.instances.values.contains(where: { $0.component == identifier }),
              let component = state.components.removeValue(forKey: identifier) else { return nil }
        state.order.removeAll { $0 == identifier }
        return component
    }
    guard let component else { return -3000 }
    if component.description[3] & 0x8000_0000 != 0 { _ = component.send(-7) }
    component.disposeMetadata()
    identifier.deallocate()
    return 0
}

@c(_SetComponentInstanceStorage)
public func SetComponentInstanceStorage(_ instance: UnsafeMutableRawPointer?, _ storage: UnsafeMutableRawPointer?) {
    guard let instance else { return }
    RegisteredComponents.state.withLock { $0.instances[instance]?.storage = storage }
}

@c(_GetComponentInstanceStorage)
public func GetComponentInstanceStorage(_ instance: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let instance else { return nil }
    let entry = RegisteredComponents.state.withLock { $0.instances[instance] }
    return entry?.storage
}

/// The Component Manager prepends instance storage to a selector's arguments.
/// The lifecycle selectors take either no parameter or one instance pointer.
@c(_CallComponentFunctionWithStorageProcInfo)
public func CallComponentFunctionWithStorageProcInfo(_ storage: UnsafeMutableRawPointer?, _ parameters: UnsafeRawPointer?,
                                                      _ function: UnsafeRawPointer?, _ procInfo: UInt32) -> Int32 {
    guard let parameters, let function else { return -50 }
    let size = Int(parameters.load(fromByteOffset: 1, as: UInt8.self))
    switch size {
    case 0:
        typealias F = @convention(c) (UnsafeMutableRawPointer?) -> Int32
        return unsafeBitCast(function, to: F.self)(storage)
    case MemoryLayout<UInt>.size:
        typealias F = @convention(c) (UnsafeMutableRawPointer?, UInt) -> Int32
        let value = parameters.loadUnaligned(fromByteOffset: MemoryLayout<UInt>.size, as: UInt.self)
        return unsafeBitCast(function, to: F.self)(storage, value)
    default:
        return -3001 // invalidComponentSelector
    }
}
#endif
