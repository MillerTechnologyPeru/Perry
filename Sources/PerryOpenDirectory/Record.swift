import Glibc
import PerryObjCInterop

// ODRecord: a user or group, with the attributes it was found with and any
// others asked for. Records are read-only here: changes are refused with
// the permission error an unprivileged Mac user gets.

@ObjCClass("ODRecord")
open class ODRecord: NSObject {
    var entry = Entry(type: "", name: "", id: 0)
    /// The attributes the record was found with.
    var found: [String: [String]] = [:]
    var node: ODNode?

    @ObjCMethod("init") public required override init() { super.init() }

    static func make(_ entry: Entry, requested: [String]?, node: ODNode?) -> ODRecord {
        let record = ODRecord()
        record.entry = entry
        record.found = entry.details(for: requested)
        record.node = node
        return record
    }

    @ObjCMethod("recordName") func recordName() -> String { entry.name }
    @ObjCMethod("recordType") func recordType() -> String { entry.type }

    /// The values of an attribute, found or not; nil when the record has none.
    @ObjCMethod("valuesForAttribute:error:")
    func values(attribute: String?, error: ErrorOut) -> NSMutableArray? {
        guard let attribute, let values = entry.attributes[attribute] else { return nil }
        return NSMutableArray.of(strings: values)
    }

    /// The attributes found, or those asked for that the record has.
    @ObjCMethod("recordDetailsForAttributes:error:")
    func details(attributes: NSObject?, error: ErrorOut) -> NSMutableDictionary {
        let all = entry.attributes
        let chosen: [String: [String]]
        if let asked = Strings.list(attributes) {
            chosen = all.filter { asked.contains($0.key) }
        } else {
            chosen = found
        }
        let dictionary = NSMutableDictionary.empty()
        for (name, values) in chosen { dictionary.set(NSMutableArray.of(strings: values), forKey: name) }
        return dictionary
    }

    // MARK: Membership

    /// Whether the user is in this group: by the group's member list, or
    /// as their primary group.
    @ObjCMethod("isMemberRecord:error:")
    func isMember(record: ODRecord?, error: ErrorOut) -> Bool {
        guard let record, !entry.isUser, record.entry.isUser else { return false }
        return entry.members.contains(record.entry.name) || record.entry.primaryGroup == entry.id
    }

    @ObjCMethod("isMemberRecordRefresh:error:")
    func isMemberRefresh(record: ODRecord?, error: ErrorOut) -> Bool { isMember(record: record, error: error) }

    // MARK: Authentication

    @ObjCMethod("verifyPassword:error:")
    func verify(password: String?, error: ErrorOut) -> Bool {
        guard entry.isUser, let password else {
            ODError.fail(error, ODError.credentialsMethodNotSupported)
            return false
        }
        guard let failure = Passwords.verify(user: entry.name, password: password) else { return true }
        ODError.fail(error, failure)
        return false
    }

    @ObjCMethod("verifyPassword:withOptions:error:")
    func verify(password: String?, options: NSObject?, error: ErrorOut) -> Bool { verify(password: password, error: error) }

    @ObjCMethod("authenticationAllowedAndReturnError:") func authenticationAllowed(error: ErrorOut) -> Bool { entry.isUser }

    // MARK: Changes, which are refused

    @ObjCMethod("synchronizeAndReturnError:") func synchronize(error: ErrorOut) -> Bool { true }

    @ObjCMethod("setValue:forAttribute:error:")
    func set(value: NSObject?, attribute: String?, error: ErrorOut) -> Bool { refuse(error) }
    @ObjCMethod("addValue:toAttribute:error:")
    func add(value: NSObject?, attribute: String?, error: ErrorOut) -> Bool { refuse(error) }
    @ObjCMethod("removeValue:fromAttribute:error:")
    func remove(value: NSObject?, attribute: String?, error: ErrorOut) -> Bool { refuse(error) }
    @ObjCMethod("removeValuesForAttribute:error:")
    func removeValues(attribute: String?, error: ErrorOut) -> Bool { refuse(error) }
    @ObjCMethod("deleteRecordAndReturnError:") func delete(error: ErrorOut) -> Bool { refuse(error) }
    @ObjCMethod("changePassword:toPassword:error:")
    func changePassword(old: String?, new: String?, error: ErrorOut) -> Bool { refuse(error) }
    @ObjCMethod("addMemberRecord:error:") func addMember(record: ODRecord?, error: ErrorOut) -> Bool { refuse(error) }
    @ObjCMethod("removeMemberRecord:error:") func removeMember(record: ODRecord?, error: ErrorOut) -> Bool { refuse(error) }

    private func refuse(_ error: ErrorOut) -> Bool {
        ODError.fail(error, ODError.recordPermission)
        return false
    }

    @ObjCMethod("description")
    func description() -> String { "<ODRecord 0x\(String(UInt(bitPattern: objcObject), radix: 16)) [\(entry.type) \(entry.name)]>" }
}

/// Password checks against the shadow file, which only a privileged process
/// reads, with libcrypt's hash opened at run time.
enum Passwords {
    private typealias Crypt = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
    private static let lock = Lock()

    private static let crypt: Crypt? = {
        guard let library = dlopen("libcrypt.so.1", RTLD_NOW | RTLD_LOCAL) ?? dlopen("libcrypt.so.2", RTLD_NOW | RTLD_LOCAL),
              let symbol = dlsym(library, "crypt") else { return nil }
        return unsafeBitCast(symbol, to: Crypt.self)
    }()

    /// The user's password hash: nil when the shadow file cannot be read or
    /// has none for the user.
    private static func hash(of user: String) -> String? {
        guard let file = fopen("/etc/shadow", "r") else { return nil }
        defer { fclose(file) }
        var line: UnsafeMutablePointer<CChar>?
        var capacity = 0
        defer { free(line) }
        while getline(&line, &capacity, file) >= 0, let line {
            let fields = String(cString: line).split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            if fields.count > 1, fields[0] == user { return String(fields[1]) }
        }
        return nil
    }

    /// nil when the password is the user's; else the error: invalid
    /// credentials for a wrong password, and method not supported where
    /// there is no password to check (the account has none or locked, or the
    /// shadow file is not readable).
    static func verify(user: String, password: String) -> Int? {
        guard let hash = hash(of: user), !hash.isEmpty, !hash.hasPrefix("!"), !hash.hasPrefix("*"), let crypt else {
            return ODError.credentialsMethodNotSupported
        }
        let computed = lock.withLock { crypt(password, hash).map { String(cString: $0) } }
        return computed == hash ? nil : ODError.credentialsInvalid
    }
}
