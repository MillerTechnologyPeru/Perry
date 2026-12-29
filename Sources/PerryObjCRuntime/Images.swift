import CPerryObjC
import Glibc

/// A mapped Mach-O image's Objective-C sections.
struct MachOImage {
    let header: UnsafeRawPointer
    let slide: Int

    // LC_SEGMENT_64 and LC_SEGMENT, and the sizes of the structures that follow
    // the pointer width: mach_header, segment_command, section.
    private static let segmentCommand: UInt32 = Layout.is64 ? 0x19 : 0x1
    private static let headerSize = Layout.is64 ? 32 : 28
    private static let segmentSectionCount = Layout.is64 ? 64 : 48
    private static let firstSection = Layout.is64 ? 72 : 56
    private static let sectionSize = Layout.is64 ? 80 : 68
    private static let sectionAddress = 32
    private static let sectionBytes = Layout.is64 ? 40 : 36

    /// The Mach-O header's file type, MH_EXECUTE.
    var isExecutable: Bool { header.load(fromByteOffset: 12, as: UInt32.self) == 0x2 }

    /// A section's bytes, in the segment named exactly.
    func section(segment: String, name: String) -> UnsafeMutableRawBufferPointer? {
        let count = Int(header.load(fromByteOffset: 16, as: UInt32.self))
        var command = header + Self.headerSize
        for _ in 0..<count {
            let size = Int(command.load(fromByteOffset: 4, as: UInt32.self))
            if command.load(as: UInt32.self) == Self.segmentCommand,
               segment.withCString({ strncmp(command.assumingMemoryBound(to: CChar.self) + 8, $0, 16) == 0 }) {
                for index in 0..<Int(command.load(fromByteOffset: Self.segmentSectionCount, as: UInt32.self)) {
                    let section = command + Self.firstSection + index * Self.sectionSize
                    if name.withCString({ strncmp(section.assumingMemoryBound(to: CChar.self), $0, 16) == 0 }) {
                        return UnsafeMutableRawBufferPointer(
                            start: UnsafeMutableRawPointer(bitPattern: Int(truncatingIfNeeded: section.loadWord(at: Self.sectionAddress)) &+ slide),
                            count: Int(section.loadWord(at: Self.sectionBytes)))
                    }
                }
            }
            command += size
        }
        return nil
    }

    /// A section in a __DATA* segment, as an array of pointer-sized slots.
    func pointers(_ name: String) -> UnsafeMutableBufferPointer<UnsafeMutableRawPointer?>? {
        let count = Int(header.load(fromByteOffset: 16, as: UInt32.self))
        var command = header + Self.headerSize
        for _ in 0..<count {
            let cmd = command.load(as: UInt32.self)
            let size = Int(command.load(fromByteOffset: 4, as: UInt32.self))
            if cmd == Self.segmentCommand, strncmp(command.assumingMemoryBound(to: CChar.self) + 8, "__DATA", 6) == 0 {
                let sections = Int(command.load(fromByteOffset: Self.segmentSectionCount, as: UInt32.self))
                for index in 0..<sections {
                    let section = command + Self.firstSection + index * Self.sectionSize
                    let matches = name.withCString { strncmp(section.assumingMemoryBound(to: CChar.self), $0, 16) == 0 }
                    if matches {
                        let address = Int(truncatingIfNeeded: section.loadWord(at: Self.sectionAddress)) &+ slide
                        let bytes = Int(section.loadWord(at: Self.sectionBytes))
                        return UnsafeMutableBufferPointer(
                            start: UnsafeMutablePointer(bitPattern: address), count: bytes / Layout.word)
                    }
                }
            }
            command += size
        }
        return nil
    }
}

private extension UnsafeRawPointer {
    /// A section header's address or size: 64 bits for arm64, 32 for armv7.
    func loadWord(at offset: Int) -> UInt64 {
        Layout.is64 ? load(fromByteOffset: offset, as: UInt64.self) : UInt64(load(fromByteOffset: offset, as: UInt32.self))
    }
}

extension Runtime {
    nonisolated(unsafe) static var protocolsByName: [CStringKey: UnsafeMutablePointer<perry_protocol>] = [:]

    /// Called with each image's header as its metadata is registered, and
    /// a handle for dyld's section lookup, which is nil here.
    public typealias LoadImageFunction = @convention(c) (UnsafeRawPointer, UnsafeMutableRawPointer?) -> Void

    nonisolated(unsafe) static var mappedImages: [UnsafeRawPointer] = []
    /// Each image's path, and the names of the classes it defines.
    nonisolated(unsafe) static var imageClassNames: [(path: UnsafePointer<CChar>, classes: [UnsafePointer<CChar>])] = []

    /// objc_copyImageNames: the images mapped, by path.
    public static func imageNames() -> [UnsafePointer<CChar>] {
        lock.withLock { imageClassNames.map(\.path) }
    }

    /// objc_copyClassNamesForImage: the classes an image defines.
    public static func classNames(forImage path: UnsafePointer<CChar>) -> [UnsafePointer<CChar>] {
        lock.withLock { imageClassNames.first { strcmp($0.path, path) == 0 }?.classes ?? [] }
    }
    /// class_getImageName: the path of the image that defines a class, by
    /// its name; nil for classes made at run time or by providers.
    public static func imageName(forClassNamed name: UnsafePointer<CChar>) -> UnsafePointer<CChar>? {
        lock.withLock { imageClassNames.first { $0.classes.contains { strcmp($0, name) == 0 } }?.path }
    }

    nonisolated(unsafe) static var loadImageFunctions: [LoadImageFunction] = []

    /// objc_addLoadImageFunc: calls `function` for every image mapped so
    /// far, then for each one mapped later, before its +load methods. The
    /// Swift runtime registers its types and conformances this way.
    public static func addLoadImageFunction(_ function: LoadImageFunction) {
        let images = lock.withLock { () -> [UnsafeRawPointer] in
            loadImageFunctions.append(function)
            return mappedImages
        }
        for header in images {
            function(header, nil)
        }
    }

    /// The +load methods of images registered but not yet initialized, by
    /// header address.
    nonisolated(unsafe) static var pendingLoads: [UInt: (classes: [ClassInfo], categories: [UnsafeMutablePointer<perry_category>])] = [:]
    /// The images whose metadata is registered, by header address.
    nonisolated(unsafe) static var registeredImages: Set<UInt> = []

    /// Registers an image's Objective-C metadata and calls its +load
    /// methods, as Apple's runtime does when dyld maps and initializes an
    /// image. Dependencies are mapped first, so superclasses and the classes
    /// categories extend are already known.
    public static func mapImage(header: UnsafeRawPointer, slide: Int, path: UnsafePointer<CChar>? = nil) {
        registerImage(header: header, slide: slide, path: path)
        initializeImage(header: header)
    }

    /// An image's metadata: its selectors, protocols and classes, and its
    /// categories attached, as Apple's runtime does for every image dyld
    /// maps at once before any +load runs. A library's +load then sees the
    /// categories later images (the app's) add to its classes. Its +load
    /// methods wait for initializeImage(header:).
    public static func registerImage(header: UnsafeRawPointer, slide: Int, path: UnsafePointer<CChar>? = nil) {
        let key = UInt(bitPattern: header)
        let fresh = lock.withLock { registeredImages.insert(key).inserted }
        guard fresh else { return }
        let image = MachOImage(header: header, slide: slide)
        var classNames: [UnsafePointer<CChar>] = []
        var loadClasses: [ClassInfo] = []
        var loadCategories: [UnsafeMutablePointer<perry_category>] = []

        // The executable can opt in to GC. A framework's optional GC
        // support alone leaves the app's reference counting in use.
        if let info = image.section(segment: "__DATA", name: "__objc_imageinfo") ?? image.section(segment: "__OBJC", name: "__image_info"),
           info.count >= 8 {
            let flags = info.load(fromByteOffset: 4, as: UInt32.self)
            if flags & 0x4 != 0 {
                GarbageCollector.required = true
                RetainCounts.keepsObjects = true
            } else if image.isExecutable && flags & 0x2 != 0 {
                RetainCounts.keepsObjects = true
            }
        }

        lock.withLock {
            // Selector references point at each image's own strings; make
            // them all the unique selector for their name.
            if let refs = image.pointers("__objc_selrefs") {
                for index in refs.indices {
                    if let name = refs[index] {
                        refs[index] = UnsafeMutableRawPointer(mutating: Selectors.register(
                            name.assumingMemoryBound(to: CChar.self), copying: false))
                    }
                }
            }

            // Mac OS X 10.6's message references, { IMP, SEL }, which sends
            // go through: their selectors too.
            if let refs = image.pointers("__objc_msgrefs") {
                for index in stride(from: 1, to: refs.count, by: 2) {
                    if let name = refs[index] {
                        refs[index] = UnsafeMutableRawPointer(mutating: Selectors.register(
                            name.assumingMemoryBound(to: CChar.self), copying: false))
                    }
                }
            }

            // Protocols: one canonical protocol_t per name.
            for slot in image.pointers("__objc_protolist") ?? .init(start: nil, count: 0) {
                guard let proto = slot?.assumingMemoryBound(to: perry_protocol.self), let name = proto.pointee.name else {
                    continue
                }
                if proto.pointee.isa == nil {
                    proto.pointee.isa = UnsafeMutableRawPointer(perry_objc_protocol_class())
                }
                let key = CStringKey(pointer: name)
                if protocolsByName[key] == nil {
                    protocolsByName[key] = proto
                }
            }
            if let refs = image.pointers("__objc_protorefs") {
                for index in refs.indices {
                    if let name = refs[index]?.assumingMemoryBound(to: perry_protocol.self).pointee.name,
                       let canonical = protocolsByName[CStringKey(pointer: name)] {
                        refs[index] = UnsafeMutableRawPointer(canonical)
                    }
                }
            }

            #if arch(i386) || arch(powerpc)
            mapLegacyMetadata(image, classNames: &classNames, loadClasses: &loadClasses, loadCategories: &loadCategories)
            #endif

            let classes = image.pointers("__objc_classlist") ?? .init(start: nil, count: 0)
            // The Swift runtime's own classes carry the bit it checks when
            // reading class metadata. Inspect them before realizing any.
            if let path, String(cString: path).hasSuffix("/libswiftCore.dylib") {
                usesLegacySwiftBit = classes.contains { slot in
                    guard let cls = slot?.assumingMemoryBound(to: perry_objc_class.self) else { return false }
                    return cls.pointee.bits & 3 == 1
                }
            }
            for slot in classes {
                if let cls = slot?.assumingMemoryBound(to: perry_objc_class.self), let info = Runtime.info(cls) {
                    classNames.append(info.name)
                }
            }
            if let path {
                imageClassNames.append((permanentCString(String(cString: path)), classNames))
            }

            for slot in image.pointers("__objc_catlist") ?? .init(start: nil, count: 0) {
                if let category = slot?.assumingMemoryBound(to: perry_category.self) {
                    attach(category)
                }
            }

            for slot in image.pointers("__objc_nlclslist") ?? .init(start: nil, count: 0) {
                if let cls = slot?.assumingMemoryBound(to: perry_objc_class.self), let info = Runtime.info(cls) {
                    loadClasses.append(info)
                }
            }
            for slot in image.pointers("__objc_nlcatlist") ?? .init(start: nil, count: 0) {
                if let category = slot?.assumingMemoryBound(to: perry_category.self) {
                    loadCategories.append(category)
                }
            }
        }

        lock.withLock { pendingLoads[key] = (loadClasses, loadCategories) }
    }

    /// The image's load-image functions and +load methods, which run as
    /// dyld initializes it, after its dependencies'. An image not registered
    /// yet is registered first.
    public static func initializeImage(header: UnsafeRawPointer) {
        let key = UInt(bitPattern: header)
        let pending = lock.withLock { pendingLoads.removeValue(forKey: key) }
        guard let pending else { return }
        let loadClasses = pending.classes, loadCategories = pending.categories

        let functions = lock.withLock { () -> [LoadImageFunction] in
            mappedImages.append(header)
            return loadImageFunctions
        }
        for function in functions {
            function(header, nil)
        }

        // +load runs without the runtime lock, classes before categories.
        for info in loadClasses {
            callLoad(info)
        }
        for category in loadCategories {
            guard let cls = category.pointee.cls, let info = Runtime.info(cls) else { continue }
            callLoad(info)
            if let imp = MethodList.find(Sel.load, in: category.pointee.class_methods) {
                load(imp, ObjectPointer(cls))
            }
        }
    }

    /// Adds a category's methods and protocols to its class. A category on
    /// a weak-linked class that is missing has a nil class and is skipped.
    static func attach(_ category: UnsafeMutablePointer<perry_category>) {
        guard let cls = category.pointee.cls, let info = Runtime.info(cls) else { return }
        lock.withLock {
            if let methods = category.pointee.instance_methods {
                info.addMethods(methods, replacing: true)
            }
            if let methods = category.pointee.class_methods, let meta = info.partner {
                meta.addMethods(methods, replacing: true)
            }
            if let protocols = category.pointee.protocols {
                info.protocolLists.append(protocols)
            }
            if let properties = category.pointee.instance_properties {
                info.propertyLists.append(properties)
            }
        }
        flushCaches()
    }

    /// Calls a class's own +load once, after its superclass's. Category
    /// +load methods are not inherited and are called separately.
    static func callLoad(_ info: ClassInfo) {
        if let superInfo = info.superInfo {
            callLoad(superInfo)
        }
        let first = lock.withLock {
            defer { info.loadCalled = true }
            return !info.loadCalled
        }
        guard first, let imp = MethodList.find(Sel.load, in: info.partner?.baseMethods) else { return }
        load(imp, ObjectPointer(info.cls))
    }

    /// Calls a +load. On ppc through call_ppc.S, which sets r12 to the
    /// method as Darwin's code built -mdynamic-no-pic expects (Xcode 2's
    /// classes find their data from it) and keeps r2.
    private static func load(_ imp: IMP, _ cls: ObjectPointer) {
        #if arch(powerpc)
        _ = perry_ppc_call_imp(UnsafeRawPointer(imp), UnsafeMutableRawPointer(cls), UnsafeRawPointer(Sel.load))
        #else
        typealias Load = @convention(c) (ObjectPointer, SEL) -> Void
        unsafeBitCast(imp, to: Load.self)(cls, Sel.load)
        #endif
    }
}

/// Protocol conformance, compared by name: images each emit their own copy
/// of a protocol, and the canonical one may not be the copy a class lists.
public enum Protocols {
    public static func lookUp(_ name: UnsafePointer<CChar>) -> UnsafeMutablePointer<perry_protocol>? {
        Runtime.lock.withLock { Runtime.protocolsByName[CStringKey(pointer: name)] }
    }

    /// The canonical protocol for a copy: the one @protocol() and
    /// objc_getProtocol give, as Apple's runtime remaps every protocol list
    /// to it, so the protocols a class or protocol lists compare equal to
    /// them by pointer (J2ObjC's do).
    static func canonical(_ proto: UnsafeMutablePointer<perry_protocol>) -> UnsafeMutablePointer<perry_protocol> {
        proto.pointee.name.flatMap(lookUp) ?? proto
    }

    static func sameProtocol(_ a: UnsafePointer<perry_protocol>, _ b: UnsafePointer<perry_protocol>) -> Bool {
        if a == b { return true }
        guard let nameA = a.pointee.name, let nameB = b.pointee.name else { return false }
        return strcmp(nameA, nameB) == 0
    }

    /// Whether `proto` is `target` or adopts it, directly or indirectly.
    public static func conforms(_ proto: UnsafePointer<perry_protocol>, to target: UnsafePointer<perry_protocol>) -> Bool {
        if sameProtocol(proto, target) { return true }
        guard let list = proto.pointee.protocols else { return false }
        return listContains(list, target)
    }

    static func listContains(_ list: UnsafeRawPointer, _ target: UnsafePointer<perry_protocol>) -> Bool {
        let count = Int(list.load(as: UInt.self))
        for index in 0..<count {
            if let proto = list.load(fromByteOffset: Layout.protocolEntry(index), as: UnsafePointer<perry_protocol>?.self),
               conforms(proto, to: target) {
                return true
            }
        }
        return false
    }

    /// class_conformsToProtocol: the class's own protocols and its
    /// categories', not its superclasses'.
    public static func classConforms(_ info: ClassInfo, to target: UnsafePointer<perry_protocol>) -> Bool {
        let lists = Runtime.lock.withLock { info.protocolLists }
        return lists.contains { listContains($0, target) }
    }

    /// +conformsToProtocol:, which also checks superclasses.
    public static func classOrSuperclassConforms(_ info: ClassInfo, to target: UnsafePointer<perry_protocol>) -> Bool {
        var current: ClassInfo? = info
        while let cls = current {
            if classConforms(cls, to: target) { return true }
            current = cls.superInfo
        }
        return false
    }
}

// MARK: - Protocol introspection

extension Protocols {
    /// The protocols a protocol adopts, from its list: count, then pointers.
    public static func adopted(_ proto: UnsafePointer<perry_protocol>) -> [UnsafeMutablePointer<perry_protocol>] {
        guard let list = proto.pointee.protocols else { return [] }
        let count = Int(list.load(as: UInt.self))
        return (0..<count).compactMap { list.load(fromByteOffset: Layout.protocolEntry($0), as: UnsafeMutablePointer<perry_protocol>?.self) }
            .map(canonical)
    }

    /// The protocols a class lists itself, its categories' included.
    public static func listed(by info: ClassInfo) -> [UnsafeMutablePointer<perry_protocol>] {
        let lists = Runtime.lock.withLock { info.protocolLists }
        return lists.flatMap { list -> [UnsafeMutablePointer<perry_protocol>] in
            let count = Int(list.load(as: UInt.self))
            return (0..<count).compactMap { list.load(fromByteOffset: Layout.protocolEntry($0), as: UnsafeMutablePointer<perry_protocol>?.self) }
        }.map(canonical)
    }

    /// A protocol's method descriptions of one kind: selectors and types.
    public static func methods(_ proto: UnsafePointer<perry_protocol>, required: Bool, instance: Bool) -> [(SEL, UnsafePointer<CChar>?)] {
        #if arch(i386) || arch(powerpc)
        // Code's own address for a protocol is only its first five words.
        let proto = proto.pointee.name.flatMap(lookUp).map { UnsafePointer($0) } ?? proto
        #endif
        let list: UnsafeRawPointer? = switch (required, instance) {
        case (true, true): proto.pointee.instance_methods
        case (true, false): proto.pointee.class_methods
        case (false, true): proto.pointee.optional_instance_methods
        case (false, false): proto.pointee.optional_class_methods
        }
        guard let list else { return [] }
        var methods: [(SEL, UnsafePointer<CChar>?)] = []
        MethodList.forEach(list) { selector, types, _ in methods.append((selector, types)) }
        return methods
    }

    /// The extended type table follows the fixed protocol fields and keeps
    /// the method-list order, including the signatures of block arguments.
    public static func extendedMethodTypes(_ proto: UnsafeMutablePointer<perry_protocol>, selector: SEL,
                                           required: Bool, instance: Bool) -> UnsafePointer<CChar>? {
        #if arch(i386) || arch(powerpc)
        guard let name = proto.pointee.name, let proto = lookUp(name) else { return nil }
        #endif
        var visited: Set<UnsafeMutablePointer<perry_protocol>> = []
        func find(_ proto: UnsafeMutablePointer<perry_protocol>) -> UnsafePointer<CChar>? {
            guard visited.insert(proto).inserted else { return nil }
            let offset = MemoryLayout<perry_protocol>.size
            let tableSize = MemoryLayout<UnsafeRawPointer?>.size
            if proto.pointee.size >= offset + tableSize,
               let table = UnsafeRawPointer(proto).load(fromByteOffset: offset, as: UnsafeRawPointer?.self) {
                let methodLists = [proto.pointee.instance_methods, proto.pointee.class_methods,
                                   proto.pointee.optional_instance_methods, proto.pointee.optional_class_methods]
                let index = (required ? 0 : 2) + (instance ? 0 : 1)
                let preceding = methodLists.prefix(index).reduce(0) {
                    $0 + Int($1?.load(fromByteOffset: 4, as: UInt32.self) ?? 0)
                }
                if let match = methods(proto, required: required, instance: instance).firstIndex(where: { $0.0 == selector }) {
                    return table.load(fromByteOffset: (preceding + match) * tableSize, as: UnsafePointer<CChar>?.self)
                }
            }
            for parent in adopted(UnsafePointer(proto)) {
                if let encoding = find(parent) { return encoding }
            }
            return nil
        }
        return find(proto)
    }

    /// A protocol's declared properties (property_t: name, attributes).
    public static func properties(_ proto: UnsafePointer<perry_protocol>, instance: Bool = true) -> [UnsafeRawPointer] {
        #if arch(i386) || arch(powerpc)
        let proto = proto.pointee.name.flatMap(lookUp).map { UnsafePointer($0) } ?? proto
        #endif
        let list: UnsafeRawPointer?
        if instance {
            list = proto.pointee.instance_properties
        } else {
            // Modern protocol_t adds class properties after the extended
            // method types and the demangled name. Older records end earlier.
            let word = MemoryLayout<UnsafeRawPointer?>.size
            let offset = MemoryLayout<perry_protocol>.size + 2 * word
            guard proto.pointee.size >= offset + word else { return [] }
            list = UnsafeRawPointer(proto).load(fromByteOffset: offset, as: UnsafeRawPointer?.self)
        }
        guard let list else { return [] }
        let entsize = Int(list.load(as: UInt32.self))
        let count = Int(list.load(fromByteOffset: 4, as: UInt32.self))
        return (0..<count).map { list + 8 + $0 * entsize }
    }
}

/// The garbage collector programs were built for, which isn't here.
public enum GarbageCollector {
    /// Whether an image requires it, as Darwin then runs the program with
    /// it on.
    nonisolated(unsafe) public static var required = false
}
