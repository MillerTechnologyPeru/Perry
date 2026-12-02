import PerryObjCInterop

// ODNode: a place records are kept. /Local/Default holds this system's
// users and groups, and /Search, which the authentication type names, finds
// them there; /Contacts has no records.

@ObjCClass("ODNode")
open class ODNode: NSObject {
    /// The nodes a session lists.
    static let names = ["/Contacts", "/Local/Default", "/Search"]

    var nodeNameValue = ""
    var sessionObject: ODSession?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithSession:name:error:")
    public required init(session: ODSession?, name: String?, error: ErrorOut) {
        super.init()
        configure(session: session, name: name, error: error)
    }

    @ObjCMethod("initWithSession:name:options:error:")
    public required init(session: ODSession?, name: String?, options: NSObject?, error: ErrorOut) {
        super.init()
        configure(session: session, name: name, error: error)
    }

    @ObjCMethod("initWithSession:type:error:")
    public required init(session: ODSession?, type: UInt32, error: ErrorOut) {
        super.init()
        configure(session: session, name: ODNode.name(ofType: type), error: error)
    }

    @ObjCMethod("initWithSession:type:options:error:")
    public required init(session: ODSession?, type: UInt32, options: NSObject?, error: ErrorOut) {
        super.init()
        configure(session: session, name: ODNode.name(ofType: type), error: error)
    }

    /// The node a node type stands for: local nodes, authentication (the
    /// search node, as the deprecated network type is), contacts, and the
    /// configuration node.
    static func name(ofType type: UInt32) -> String? {
        switch type {
        case 0x2200: return "/Local/Default"
        case 0x2201, 0x2205: return "/Search"
        case 0x2204: return "/Contacts"
        case 0x2202: return "/Configure"
        default: return nil
        }
    }

    private func configure(session: ODSession?, name: String?, error: ErrorOut) {
        sessionObject = session ?? ODSession.defaultSession(ODSession.objCClass)
        if let name, ODNode.names.contains(name) || name == "/Configure" {
            nodeNameValue = name
        } else if name == nil {
            ODError.fail(error, ODError.recordInvalidType)
        } else {
            ODError.fail(error, ODError.nodeUnknownName)
        }
    }

    @ObjCClassMethod("nodeWithSession:type:error:")
    static func node(_ cls: ObjCClass, session: ODSession?, type: UInt32, error: ErrorOut) -> ODNode? {
        guard let name = name(ofType: type) else {
            ODError.fail(error, ODError.recordInvalidType)
            return nil
        }
        return make(session: session, name: name)
    }

    @ObjCClassMethod("nodeWithSession:type:options:error:")
    static func node(_ cls: ObjCClass, session: ODSession?, type: UInt32, options: NSObject?, error: ErrorOut) -> ODNode? {
        node(cls, session: session, type: type, error: error)
    }

    @ObjCClassMethod("nodeWithSession:name:error:")
    static func node(_ cls: ObjCClass, session: ODSession?, name: String?, error: ErrorOut) -> ODNode? {
        guard let name, names.contains(name) || name == "/Configure" else {
            ODError.fail(error, ODError.nodeUnknownName)
            return nil
        }
        return make(session: session, name: name)
    }

    @ObjCClassMethod("nodeWithSession:name:options:error:")
    static func node(_ cls: ObjCClass, session: ODSession?, name: String?, options: NSObject?, error: ErrorOut) -> ODNode? {
        node(cls, session: session, name: name, error: error)
    }

    private static func make(session: ODSession?, name: String) -> ODNode {
        let node = ODNode()
        node.configure(session: session, name: name, error: nil)
        return node
    }

    @ObjCMethod("nodeName") func nodeName() -> String? { nodeNameValue.isEmpty ? nil : nodeNameValue }
    @ObjCMethod("session") func session() -> ODSession? { sessionObject }

    @ObjCMethod("copy")
    func copy() -> ODNode { ODNode.make(session: sessionObject, name: nodeNameValue) }

    @ObjCMethod("description")
    func description() -> String {
        "<ODNode 0x\(String(UInt(bitPattern: objcObject), radix: 16)) [name: \(nodeNameValue)] [session: 00000000-0000-0000-0000-000000000000]>"
    }

    // MARK: Schema

    @ObjCMethod("supportedRecordTypesAndReturnError:")
    func supportedRecordTypes(error: ErrorOut) -> NSMutableArray { NSMutableArray.of(strings: RecordTypes.supported) }

    @ObjCMethod("supportedAttributesForRecordType:error:")
    func supportedAttributes(recordType: String?, error: ErrorOut) -> NSMutableArray? {
        guard let attributes = Attributes.supported(for: recordType) else {
            ODError.fail(error, ODError.attributeUnknownType)
            return nil
        }
        return NSMutableArray.of(strings: attributes)
    }

    @ObjCMethod("subnodeNamesAndReturnError:")
    func subnodeNames(error: ErrorOut) -> NSMutableArray? {
        // Only the search node has subnodes, and they are the local node.
        guard nodeNameValue == "/Search" else {
            ODError.fail(error, ODError.unsupported)
            return nil
        }
        return NSMutableArray.of(strings: ["/Local/Default"])
    }

    @ObjCMethod("unreachableSubnodeNamesAndReturnError:")
    func unreachableSubnodeNames(error: ErrorOut) -> NSMutableArray { NSMutableArray.empty() }

    // MARK: Records

    /// Whether this node holds the records of the system's database.
    var hasRecords: Bool { nodeNameValue == "/Local/Default" || nodeNameValue == "/Search" }

    @ObjCMethod("recordWithRecordType:name:attributes:error:")
    func record(recordType: String?, name: String?, attributes: NSObject?, error: ErrorOut) -> ODRecord? {
        guard let recordType, RecordTypes.supported.contains(recordType) else {
            ODError.fail(error, ODError.attributeUnknownType)
            return nil
        }
        guard hasRecords, let name, let entry = Directory.record(of: recordType, named: name) else { return nil }
        return ODRecord.make(entry, requested: Strings.list(attributes), node: self)
    }

    @ObjCMethod("createRecordWithRecordType:name:attributes:error:")
    func createRecord(recordType: String?, name: String?, attributes: NSObject?, error: ErrorOut) -> ODRecord? {
        ODError.fail(error, ODError.recordPermission)
        return nil
    }

    // MARK: Credentials

    @ObjCMethod("setCredentialsWithRecordType:recordName:password:error:")
    func setCredentials(recordType: String?, recordName: String?, password: String?, error: ErrorOut) -> Bool {
        guard let recordName, let password, let failure = Passwords.verify(user: recordName, password: password) else { return true }
        ODError.fail(error, failure)
        return false
    }
}

/// Strings from an NSString or an NSArray of them, as OpenDirectory's
/// arguments are either.
enum Strings {
    static func list(_ object: NSObject?) -> [String]? {
        guard let object else { return nil }
        if object.is(NSArray.self) { return object.unsafeCast(to: NSArray.self).elements.map(\.stringValue) }
        return [object.stringValue]
    }
}
