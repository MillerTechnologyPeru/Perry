import PerryObjCInterop

#if !arch(arm)
// CoreServices SearchKit. In-memory indexes support plain text documents
// and literal, case-insensitive searches. No on-disk index format is read.
private enum Kind: UInt {
    case index = 0x534B_4901, iterator, group, results, search, summary, document
}

private final class SearchState: @unchecked Sendable {
    let kind: Kind
    let lock = Lock()
    var objects: [NSObject]
    var strings: [String] = []
    var type: UInt32 = 0
    var cursor = 0
    var hits: [Int] = []

    init(_ kind: Kind, _ objects: [NSObject] = []) {
        self.kind = kind
        self.objects = objects
    }

    func create() -> UnsafeMutableRawPointer {
        let object = SearchHandle.objCClass.ownedInstance()
        SearchHandle.states.set(object, self)
        return object
    }

    static func get(_ ref: UnsafeMutableRawPointer?, _ kind: Kind) -> SearchState? {
        guard let state = SearchHandle.states[ref], state.kind == kind else { return nil }
        return state
    }

    // Document IDs start at one. The first object retains the backing data.
    func matches(_ query: String) -> [(Int, NSObject)] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace })
        return lock.withLock {
            strings.indices.compactMap { i in
                let text = strings[i].lowercased()
                guard !words.isEmpty, words.allSatisfy({ text.contains($0) }) else { return nil }
                return (i + 1, objects[i + 1])
            }
        }
    }
}

@ObjCClass("PerrySearchHandle")
public final class SearchHandle: NSObject {
    fileprivate static let states = StateTable<SearchState>()
    @ObjCMethod("_cfTypeID") func typeID() -> UInt { SearchHandle.states[objcObject]?.kind.rawValue ?? 0 }
    @ObjCMethod("dealloc") func dealloc() {
        SearchHandle.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SearchHandle.objCClass.pointer)
    }
}

@c(_SKIndexGetTypeID) public func SKIndexGetTypeID() -> UInt { Kind.index.rawValue }
@c(_SKIndexDocumentIteratorGetTypeID) public func SKIndexDocumentIteratorGetTypeID() -> UInt { Kind.iterator.rawValue }
@c(_SKSearchGroupGetTypeID) public func SKSearchGroupGetTypeID() -> UInt { Kind.group.rawValue }
@c(_SKSearchResultsGetTypeID) public func SKSearchResultsGetTypeID() -> UInt { Kind.results.rawValue }
@c(_SKSearchGetTypeID) public func SKSearchGetTypeID() -> UInt { Kind.search.rawValue }
@c(_SKSummaryGetTypeID) public func SKSummaryGetTypeID() -> UInt { Kind.summary.rawValue }
@c(_SKDocumentGetTypeID) public func SKDocumentGetTypeID() -> UInt { Kind.document.rawValue }

@c(_SKIndexCreateWithMutableData)
public func SKIndexCreateWithMutableData(_ data: UnsafeMutableRawPointer?, _ name: UnsafeMutableRawPointer?,
                                         _ type: UInt32, _ properties: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let data, (1...3).contains(type) else { return nil }
    let index = SearchState(.index, [NSObject(data)])
    index.type = type
    return index.create()
}

@c(_SKIndexGetIndexType)
public func SKIndexGetIndexType(_ index: UnsafeMutableRawPointer?) -> UInt32 {
    SearchState.get(index, .index)?.type ?? 0
}

@c(_SKDocumentCreate)
public func SKDocumentCreate(_ scheme: UnsafeMutableRawPointer?, _ parent: UnsafeMutableRawPointer?,
                             _ name: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let scheme, let name else { return nil }
    let document = SearchState(.document, [NSObject(scheme), NSObject(name)])
    if let parent {
        guard SearchState.get(parent, .document) != nil else { return nil }
        document.objects.append(NSObject(parent))
    }
    return document.create()
}

@c(_SKDocumentGetName)
public func SKDocumentGetName(_ document: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    SearchState.get(document, .document)?.objects[1].objcObject
}

@c(_SKIndexAddDocumentWithText)
public func SKIndexAddDocumentWithText(_ index: UnsafeMutableRawPointer?, _ document: UnsafeMutableRawPointer?,
                                       _ text: UnsafeMutableRawPointer?, _ replace: Bool) -> Bool {
    guard let state = SearchState.get(index, .index), let document,
          SearchState.get(document, .document) != nil, let text else { return false }
    let value = String(objCArgument: text)
    return state.lock.withLock {
        if let i = state.objects.dropFirst().firstIndex(where: { $0.objcObject == document }) {
            guard replace else { return false }
            state.strings[i - 1] = value
        } else {
            state.objects.append(NSObject(document))
            state.strings.append(value)
        }
        return true
    }
}

@c(_SKIndexGetDocumentCount)
public func SKIndexGetDocumentCount(_ index: UnsafeMutableRawPointer?) -> Int {
    guard let state = SearchState.get(index, .index) else { return 0 }
    return state.lock.withLock { state.strings.count }
}

@c(_SKIndexDocumentIteratorCreate)
public func SKIndexDocumentIteratorCreate(_ index: UnsafeMutableRawPointer?, _ parent: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let state = SearchState.get(index, .index) else { return nil }
    let documents = state.lock.withLock { Array(state.objects.dropFirst()) }
    let children = documents.filter { doc in
        guard let item = SearchState.get(doc.objcObject, .document) else { return false }
        return item.objects.dropFirst(2).first?.objcObject == parent
    }
    return SearchState(.iterator, children).create()
}

@c(_SKIndexDocumentIteratorCopyNext)
public func SKIndexDocumentIteratorCopyNext(_ iterator: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let state = SearchState.get(iterator, .iterator) else { return nil }
    return state.lock.withLock {
        guard state.cursor < state.objects.count else { return nil }
        defer { state.cursor += 1 }
        return state.objects[state.cursor].objCOwnedReturnValue()
    }
}

@c(_SKSearchGroupCreate)
public func SKSearchGroupCreate(_ array: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let array, let indexes = NSObject(array).as(NSArray.self)?.elements,
          indexes.allSatisfy({ SearchState.get($0.objcObject, .index) != nil }) else { return nil }
    return SearchState(.group, indexes).create()
}

@c(_SKSearchGroupCopyIndexes)
public func SKSearchGroupCopyIndexes(_ group: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let state = SearchState.get(group, .group) else { return nil }
    return NSMutableArray.of(state.objects).objCOwnedReturnValue()
}

@c(_SKSearchResultsCreateWithQuery)
public func SKSearchResultsCreateWithQuery(_ group: UnsafeMutableRawPointer?, _ query: UnsafeMutableRawPointer?,
    _ type: UInt32, _ maximum: Int, _ context: UnsafeMutableRawPointer?, _ filter: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let state = SearchState.get(group, .group), let query, maximum > 0 else { return nil }
    typealias Filter = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Bool
    let accept = filter.map { unsafeBitCast($0, to: Filter.self) }
    let results = SearchState(.results)
    let text = String(objCArgument: query)
    for index in state.objects {
        guard let source = SearchState.get(index.objcObject, .index) else { continue }
        for (_, document) in source.matches(text) {
            if accept?(index.objcObject, document.objcObject, context) == false { continue }
            results.objects.append(document)
            if results.objects.count == maximum { return results.create() }
        }
    }
    return results.create()
}

@c(_SKSearchResultsGetCount)
public func SKSearchResultsGetCount(_ results: UnsafeMutableRawPointer?) -> Int {
    SearchState.get(results, .results)?.objects.count ?? 0
}

@c(_SKSearchCreate)
public func SKSearchCreate(_ index: UnsafeMutableRawPointer?, _ query: UnsafeMutableRawPointer?,
                           _ options: UInt32) -> UnsafeMutableRawPointer? {
    guard let state = SearchState.get(index, .index), let query else { return nil }
    let search = SearchState(.search)
    search.hits = state.matches(String(objCArgument: query)).map { $0.0 }
    return search.create()
}

@c(_SKSearchFindMatches)
public func SKSearchFindMatches(_ search: UnsafeMutableRawPointer?, _ maximum: Int, _ ids: UnsafeMutablePointer<Int>?,
    _ scores: UnsafeMutablePointer<Float>?, _ timeout: Double, _ found: UnsafeMutablePointer<Int>?) -> Bool {
    found?.pointee = 0
    guard let state = SearchState.get(search, .search), maximum > 0 else { return false }
    return state.lock.withLock {
        let count = min(maximum, state.hits.count - state.cursor)
        for i in 0..<count {
            ids?[i] = state.hits[state.cursor + i]
            scores?[i] = 1
        }
        state.cursor += count
        found?.pointee = count
        return state.cursor < state.hits.count
    }
}

@c(_SKSummaryCreateWithString)
public func SKSummaryCreateWithString(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string else { return nil }
    let summary = SearchState(.summary)
    summary.strings = String(objCArgument: string).split(whereSeparator: { $0.isNewline }).map(String.init)
    return summary.create()
}

@c(_SKSummaryGetParagraphCount)
public func SKSummaryGetParagraphCount(_ summary: UnsafeMutableRawPointer?) -> Int {
    SearchState.get(summary, .summary)?.strings.count ?? 0
}
#endif
