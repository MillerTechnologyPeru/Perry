import PerryObjCInterop

// ODSession: a connection to the directory services. Linux has one
// directory, the system's own, so a session keeps nothing but its identity.

@ObjCClass("ODSession")
open class ODSession: NSObject {
    nonisolated(unsafe) static var shared: ODSession?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithOptions:error:")
    public required init(options: NSObject?, error: ErrorOut) { super.init() }

    @ObjCClassMethod("defaultSession")
    static func defaultSession(_ cls: ObjCClass) -> ODSession {
        if let shared { return shared }
        let session = ODSession()
        shared = session
        return session
    }

    @ObjCClassMethod("sessionWithOptions:error:")
    static func session(_ cls: ObjCClass, options: NSObject?, error: ErrorOut) -> ODSession { ODSession() }

    /// The nodes there are.
    @ObjCMethod("nodeNamesAndReturnError:")
    func nodeNames(error: ErrorOut) -> NSMutableArray { NSMutableArray.of(strings: ODNode.names) }

    @ObjCMethod("configurationTemplateNames") func configurationTemplateNames() -> NSMutableArray { NSMutableArray.empty() }
    @ObjCMethod("mappingTemplateNames") func mappingTemplateNames() -> NSMutableArray { NSMutableArray.empty() }

    @ObjCMethod("description")
    func description() -> String { "<ODSession 0x\(String(UInt(bitPattern: objcObject), radix: 16)) [UUID: 00000000-0000-0000-0000-000000000000]>" }
}
