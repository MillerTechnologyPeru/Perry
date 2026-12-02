import PerryObjCInterop

// ODQuery: a search for records of some types by an attribute's value. The
// results are those of the first call, as on a Mac; a second asks for them
// again and finds none.

@ObjCClass("ODQuery")
open class ODQuery: NSObject {
    var node: ODNode?
    var recordTypes: [String] = []
    var attribute: String?
    var match: UInt32 = 0
    var queryValues: [String] = []
    var returnAttributes: [String]?
    var maximum = 0
    var delegateObject: NSObject?
    var queue: NSObject?
    var finished = false

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithNode:forRecordTypes:attribute:matchType:queryValues:returnAttributes:maximumResults:error:")
    public required init(node: ODNode?, recordTypes: NSObject?, attribute: String?, matchType: UInt32, queryValues: NSObject?,
                         returnAttributes: NSObject?, maximumResults: UInt, error: ErrorOut) {
        super.init()
        set(node: node, recordTypes: recordTypes, attribute: attribute, matchType: matchType, queryValues: queryValues,
            returnAttributes: returnAttributes, maximumResults: maximumResults)
    }

    private func set(node: ODNode?, recordTypes: NSObject?, attribute: String?, matchType: UInt32, queryValues: NSObject?,
                     returnAttributes: NSObject?, maximumResults: UInt) {
        self.node = node
        self.recordTypes = Strings.list(recordTypes) ?? []
        self.attribute = attribute
        match = matchType
        self.queryValues = Strings.list(queryValues) ?? []
        self.returnAttributes = Strings.list(returnAttributes)
        maximum = Int(maximumResults)
    }

    @ObjCClassMethod("queryWithNode:forRecordTypes:attribute:matchType:queryValues:returnAttributes:maximumResults:error:")
    static func query(_ cls: ObjCClass, node: ODNode?, recordTypes: NSObject?, attribute: String?, matchType: UInt32, queryValues: NSObject?,
                      returnAttributes: NSObject?, maximumResults: UInt, error: ErrorOut) -> ODQuery {
        let query = ODQuery()
        query.set(node: node, recordTypes: recordTypes, attribute: attribute, matchType: matchType, queryValues: queryValues,
                  returnAttributes: returnAttributes, maximumResults: maximumResults)
        return query
    }

    @ObjCMethod("resultsAllowingPartial:error:")
    func results(allowingPartial: Bool, error: ErrorOut) -> NSMutableArray? {
        if finished { return NSMutableArray.empty() }
        // A type or attribute the node does not have is an error.
        for type in recordTypes where !RecordTypes.supported.contains(type) {
            ODError.fail(error, ODError.attributeUnknownType)
            return nil
        }
        if let attribute, let known = Attributes.supported(for: recordTypes.count == 1 ? recordTypes[0] : nil), !known.contains(attribute) {
            ODError.fail(error, ODError.attributeUnknownType)
            return nil
        }
        finished = true
        var records: [ODRecord] = []
        guard let node, node.hasRecords else { return NSMutableArray.empty() }
        search: for type in recordTypes {
            for entry in Directory.records(of: type) {
                if match != 1 {
                    guard let attribute, Directory.matches(entry.attributes[attribute], attribute: attribute, match: match, queryValues: queryValues) else { continue }
                }
                records.append(ODRecord.make(entry, requested: returnAttributes, node: node))
                if maximum > 0, records.count >= maximum { break search }
            }
        }
        return NSMutableArray.of(records)
    }

    @ObjCMethod("delegate") func delegate() -> NSObject? { delegateObject }
    @ObjCMethod("setDelegate:")
    func setDelegate(_ delegate: NSObject?) {
        delegateObject = delegate
    }

    @ObjCMethod("operationQueue") func operationQueue() -> NSObject? { queue }
    @ObjCMethod("setOperationQueue:")
    func setOperationQueue(_ operationQueue: NSObject?) {
        queue = operationQueue
    }

    @ObjCMethod("scheduleInRunLoop:forMode:") func schedule(in runLoop: NSObject?, forMode mode: String?) {}
    @ObjCMethod("removeFromRunLoop:forMode:") func remove(from runLoop: NSObject?, forMode mode: String?) {}
    @ObjCMethod("synchronize") func synchronize() { finished = false }
}
