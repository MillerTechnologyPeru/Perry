import Glibc

// The system's users and groups as OpenDirectory's records: their
// attributes, which attributes a record type has, and how a query matches.
// Values are strings, as OpenDirectory gives them.

enum RecordTypes {
    static let users = "dsRecTypeStandard:Users"
    static let groups = "dsRecTypeStandard:Groups"

    /// The record types a local node supports, as a Mac's does.
    static let supported = [
        "dsRecTypeStandard:AFPUserAliases", "dsRecTypeStandard:Aliases", "dsRecTypeStandard:Automount", "dsRecTypeStandard:AutomountMap",
        "dsRecTypeStandard:ComputerGroups", "dsRecTypeStandard:ComputerLists", "dsRecTypeStandard:Computers", "dsRecTypeStandard:Config",
        "dsRecTypeStandard:Ethernets", "dsRecTypeStandard:Groups", "dsRecTypeStandard:Hosts", "dsRecTypeStandard:Mounts",
        "dsRecTypeStandard:NetGroups", "dsRecTypeStandard:Networks", "dsRecTypeStandard:People", "dsRecTypeStandard:PresetComputerGroups",
        "dsRecTypeStandard:PresetComputerLists", "dsRecTypeStandard:PresetComputers", "dsRecTypeStandard:PresetGroups",
        "dsRecTypeStandard:PresetUsers", "dsRecTypeStandard:Protocols", "dsRecTypeStandard:RPC", "dsRecTypeStandard:Services",
        "dsRecTypeStandard:SharePoints", "dsRecTypeStandard:Users",
    ]
}

enum Attributes {
    static let prefix = "dsAttrTypeStandard:"
    static let standardAll = "dsAttributesStandardAll"
    static let all = "dsAttributesAll"
    static let nodeLocation = prefix + "AppleMetaNodeLocation"
    static let guid = prefix + "GeneratedUID"
    static let recordName = prefix + "RecordName"
    static let recordType = prefix + "RecordType"
    static let uniqueID = prefix + "UniqueID"
    static let primaryGroupID = prefix + "PrimaryGroupID"
    static let realName = prefix + "RealName"
    static let homeDirectory = prefix + "NFSHomeDirectory"
    static let shell = prefix + "UserShell"
    static let password = prefix + "Password"
    static let membership = prefix + "GroupMembership"
    static let members = prefix + "GroupMembers"

    /// What a record is given whatever else is asked for.
    static let always = [nodeLocation, guid, recordName, recordType]

    static let user = [
        "AddressLine1", "AdminLimits", "AltSecurityIdentities", "AuthenticationAuthority", "AuthenticationHint", "Birthday", "Building",
        "Change", "City", "Comment", "Company", "CopyTimestamp", "Country", "Department", "EMailAddress", "EMailContacts", "Expire",
        "FAXNumber", "FirstName", "GeneratedUID", "HomeDirectory", "HomeDirectoryQuota", "HomeDirectorySoftQuota", "HomePhoneNumber",
        "IMHandle", "JPEGPhoto", "JobTitle", "Keywords", "LastName", "MCXFlags", "MCXSettings", "MailAttribute", "MapCoordinates", "MapGUID",
        "MapURI", "MobileNumber", "NFSHomeDirectory", "NamePrefix", "NameSuffix", "NickName", "OrganizationInfo", "OrganizationName",
        "OriginalAuthenticationAuthority", "OriginalHomeDirectory", "OriginalNFSHomeDirectory", "OriginalNodeName", "PagerNumber", "Password",
        "PasswordPolicyOptions", "PhoneContacts", "PhoneNumber", "Picture", "PostalAddress", "PostalAddressContacts", "PostalCode",
        "PrimaryGroupID", "PrintServiceUserData", "RealName", "RecordName", "Relationships", "SMBAccountFlags", "SMBGroupRID", "SMBHome",
        "SMBHomeDrive", "SMBKickoffTime", "SMBLogoffTime", "SMBLogonTime", "SMBPasswordLastSet", "SMBPrimaryGroupSID", "SMBProfilePath",
        "SMBRID", "SMBSID", "SMBScriptPath", "SMBUserWorkstations", "ServicesLocator", "State", "Street", "URL", "UniqueID",
        "UserCertificate", "UserPKCS12Data", "UserSMIMECertificate", "UserShell", "WeblogURI", "XMLPlist",
    ].map { prefix + $0 }

    static let group = [
        "Comment", "ContactGUID", "EMailAddress", "GeneratedUID", "GroupMembers", "GroupMembership", "GroupServices", "HomeDirectory",
        "HomeLocOwner", "JPEGPhoto", "Keywords", "MCXFlags", "MCXSettings", "NestedGroups", "OwnerGUID", "Password", "Picture",
        "PrimaryGroupID", "RealName", "RecordName", "SMBGroupRID", "SMBRID", "SMBSID", "ServicesLocator", "TimeToLive", "URL", "XMLPlist",
    ].map { prefix + $0 }

    /// The attributes a record type has; nil for a type that is not supported.
    static func supported(for type: String?) -> [String]? {
        switch type {
        case nil: return Array(Set(user + group)).sorted()
        case RecordTypes.users?: return user
        case RecordTypes.groups?: return group
        case let type? where RecordTypes.supported.contains(type): return [recordName, guid, realName]
        default: return nil
        }
    }

    /// Attributes whose values are numbers, which compare as numbers.
    static let numeric: Set<String> = [uniqueID, primaryGroupID, prefix + "SMBRID", prefix + "SMBGroupRID"]
}

/// A user or group of the system.
struct Entry {
    var type: String
    var name: String
    var id: UInt32
    /// A user's primary group.
    var primaryGroup: UInt32 = 0
    var realName = ""
    var home = ""
    var shell = ""
    /// A group's member names.
    var members: [String] = []

    var isUser: Bool { type == RecordTypes.users }

    /// A user's UID and a group's GID as a Mac's local node makes a
    /// generated UID from them.
    var generatedUID: String {
        let digits = String(id, radix: 16, uppercase: true)
        let number = String(repeating: "0", count: 8 - digits.count) + digits
        return (isUser ? "FFFFEEEE-DDDD-CCCC-BBBB-AAAA" : "ABCDEFAB-CDEF-ABCD-EFAB-CDEF") + number
    }

    /// Every attribute the record has, by name.
    var attributes: [String: [String]] {
        var values: [String: [String]] = [
            Attributes.nodeLocation: ["/Local/Default"], Attributes.guid: [generatedUID], Attributes.recordName: [name],
            Attributes.recordType: [type], Attributes.password: ["*"], Attributes.realName: [realName.isEmpty ? name : realName],
        ]
        if isUser {
            values[Attributes.uniqueID] = [String(id)]
            values[Attributes.primaryGroupID] = [String(primaryGroup)]
            values[Attributes.homeDirectory] = [home]
            values[Attributes.shell] = [shell]
        } else {
            values[Attributes.primaryGroupID] = [String(id)]
            if !members.isEmpty {
                values[Attributes.membership] = members
                let guids = members.compactMap { Directory.user(named: $0)?.generatedUID }
                if !guids.isEmpty { values[Attributes.members] = guids }
            }
        }
        return values
    }

    /// The attributes a record has when asked for the standard ones.
    static let standard: Set<String> = [
        Attributes.nodeLocation, Attributes.guid, Attributes.recordName, Attributes.recordType, Attributes.password, Attributes.realName,
        Attributes.uniqueID, Attributes.primaryGroupID, Attributes.homeDirectory, Attributes.shell, Attributes.membership, Attributes.members,
    ]

    /// The attributes a record is given for the ones asked for: all of them
    /// for none or "all", the standard ones for "standard", else those, with
    /// the ones every record has.
    func details(for requested: [String]?) -> [String: [String]] {
        let everything = attributes
        guard let requested else { return everything }
        if requested.contains(Attributes.all) { return everything }
        var keys = Set(requested.filter { $0 != Attributes.standardAll })
        if requested.contains(Attributes.standardAll) { keys.formUnion(Entry.standard) }
        keys.formUnion(Attributes.always)
        return everything.filter { keys.contains($0.key) }
    }
}

enum Directory {
    private static let lock = Lock()

    private static func entry(_ user: UnsafeMutablePointer<passwd>) -> Entry {
        let gecos = user.pointee.pw_gecos.map { String(cString: $0) } ?? ""
        return Entry(type: RecordTypes.users, name: String(cString: user.pointee.pw_name), id: user.pointee.pw_uid,
                     primaryGroup: user.pointee.pw_gid, realName: gecos.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? "",
                     home: user.pointee.pw_dir.map { String(cString: $0) } ?? "", shell: user.pointee.pw_shell.map { String(cString: $0) } ?? "")
    }

    private static func entry(_ group: UnsafeMutablePointer<group>) -> Entry {
        var members: [String] = []
        if var list = group.pointee.gr_mem {
            while let member = list.pointee {
                members.append(String(cString: member))
                list += 1
            }
        }
        return Entry(type: RecordTypes.groups, name: String(cString: group.pointee.gr_name), id: group.pointee.gr_gid, members: members)
    }

    static func user(named name: String) -> Entry? {
        lock.withLock { name.withCString { getpwnam($0) }.map(entry) }
    }

    static func group(named name: String) -> Entry? {
        lock.withLock { name.withCString { getgrnam($0) }.map(entry) }
    }

    static func users() -> [Entry] {
        lock.withLock {
            setpwent()
            defer { endpwent() }
            var found: [Entry] = []
            while let user = getpwent() { found.append(entry(user)) }
            return found.sorted { $0.id < $1.id }
        }
    }

    static func groups() -> [Entry] {
        lock.withLock {
            setgrent()
            defer { endgrent() }
            var found: [Entry] = []
            while let group = getgrent() { found.append(entry(group)) }
            return found.sorted { $0.id < $1.id }
        }
    }

    /// The records of a type; none for a supported type without any here.
    static func records(of type: String) -> [Entry] {
        switch type {
        case RecordTypes.users: return users()
        case RecordTypes.groups: return groups()
        default: return []
        }
    }

    static func record(of type: String, named name: String) -> Entry? {
        switch type {
        case RecordTypes.users: return user(named: name)
        case RecordTypes.groups: return group(named: name)
        default: return nil
        }
    }

    // MARK: Matching

    /// Whether the record's values for the attribute match, as OpenDirectory's
    /// match types say: equality and prefix, suffix and substring ignore
    /// case; greater and less compare numbers.
    static func matches(_ values: [String]?, attribute: String, match: UInt32, queryValues: [String]) -> Bool {
        guard let values else { return false }
        return queryValues.contains { wanted in
            values.contains { value in
                switch match {
                case 0x2001, 0x2101:
                    if Attributes.numeric.contains(attribute), let a = Int64(value), let b = Int64(wanted) { return a == b }
                    return value.lowercased() == wanted.lowercased()
                case 0x2002, 0x2102: return value.lowercased().hasPrefix(wanted.lowercased())
                case 0x2003, 0x2103: return value.lowercased().hasSuffix(wanted.lowercased())
                case 0x2004, 0x2104: return value.lowercased().contains(wanted.lowercased())
                case 0x2006: return Int64(value).flatMap { a in Int64(wanted).map { a > $0 } } ?? false
                case 0x2007: return Int64(value).flatMap { a in Int64(wanted).map { a < $0 } } ?? false
                default: return false
                }
            }
        }
    }
}

/// A recursive mutex.
final class Lock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)

    init() {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE))
        pthread_mutex_init(mutex, &attributes)
        pthread_mutexattr_destroy(&attributes)
    }

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return try body()
    }
}
