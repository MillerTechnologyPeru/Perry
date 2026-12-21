import CPerryGeometry
import Glibc
import PerryObjCInterop
import SpriteKitPrivate

// SpriteKit's tile maps: a grid of cells, each a tile group's and one of its definitions (a texture, or textures
// it animates through), from a tile set of groups. A group's rules say which of its definitions go where its
// neighbours are; a cell set to a group takes the first definition of its first rule. A map in an archive keeps
// its cells as little-endian words, bottom row first: a group's index in its set in the high half, its
// definition's in the low (the set's definitions numbered in the order its groups' rules list them), or 0x7fffffff
// for an empty cell.

// MARK: - Definitions, rules, groups and sets

final class SKTileDefinitionState: ObjectState {
    var textures: [SKTexture] = []
    var normalTextures: [SKTexture] = []
    var size = CGSize.zero
    var timePerFrame: CGFloat = 0
    var placementWeight = 1
    var name: String?
    var userData: NSObject?
    var rotation = 0
    var flipVertically = false, flipHorizontally = false
}

@ObjCClass("SKTileDefinition")
open class SKTileDefinition: NSObject {
    static let states = StateTable<SKTileDefinitionState>()
    var definition: SKTileDefinitionState { SKTileDefinition.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKTileDefinition.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKTileDefinition.objCClass.pointer)
    }

    private static func make(_ cls: ObjCClass) -> SKTileDefinition { cls.object.allocated().unsafeCast(to: SKTileDefinition.self) }

    @ObjCClassMethod("tileDefinitionWithTexture:")
    static func definition(_ cls: ObjCClass, texture: SKTexture) -> SKTileDefinition { make(cls).initialize(texture: texture) }
    @ObjCClassMethod("tileDefinitionWithTexture:size:")
    static func definition(_ cls: ObjCClass, texture: SKTexture, size: CGSize) -> SKTileDefinition { make(cls).initialize(texture: texture, size: size) }
    @ObjCClassMethod("tileDefinitionWithTexture:normalTexture:size:")
    static func definition(_ cls: ObjCClass, texture: SKTexture, normalTexture: SKTexture?, size: CGSize) -> SKTileDefinition {
        make(cls).initialize(texture: texture, normalTexture: normalTexture, size: size)
    }
    @ObjCClassMethod("tileDefinitionWithTextures:size:timePerFrame:")
    static func definition(_ cls: ObjCClass, textures: NSArray, size: CGSize, timePerFrame: CGFloat) -> SKTileDefinition {
        make(cls).initialize(textures: textures, size: size, timePerFrame: timePerFrame)
    }
    @ObjCClassMethod("tileDefinitionWithTextures:normalTextures:size:timePerFrame:")
    static func definition(_ cls: ObjCClass, textures: NSArray, normalTextures: NSArray?, size: CGSize, timePerFrame: CGFloat) -> SKTileDefinition {
        make(cls).initialize(textures: textures, normalTextures: normalTextures, size: size, timePerFrame: timePerFrame)
    }

    @ObjCMethod("init") func initialize() -> Self { self }
    @ObjCMethod("initWithTexture:") func initialize(texture: SKTexture) -> Self { initialize(texture: texture, size: texture.state.size) }
    @ObjCMethod("initWithTexture:size:")
    func initialize(texture: SKTexture, size: CGSize) -> Self {
        (definition.textures, definition.size) = ([texture], size)
        return self
    }
    @ObjCMethod("initWithTexture:normalTexture:size:")
    func initialize(texture: SKTexture, normalTexture: SKTexture?, size: CGSize) -> Self {
        definition.normalTextures = normalTexture.map { [$0] } ?? []
        return initialize(texture: texture, size: size)
    }
    @ObjCMethod("initWithTextures:size:timePerFrame:")
    func initialize(textures: NSArray, size: CGSize, timePerFrame: CGFloat) -> Self {
        definition.textures = textures.elements.filter { $0.is(SKTexture.self) }.map { $0.unsafeCast(to: SKTexture.self) }
        (definition.size, definition.timePerFrame) = (size, timePerFrame)
        return self
    }
    @ObjCMethod("initWithTextures:normalTextures:size:timePerFrame:")
    func initialize(textures: NSArray, normalTextures: NSArray?, size: CGSize, timePerFrame: CGFloat) -> Self {
        definition.normalTextures = normalTextures?.elements.filter { $0.is(SKTexture.self) }.map { $0.unsafeCast(to: SKTexture.self) } ?? []
        return initialize(textures: textures, size: size, timePerFrame: timePerFrame)
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        definition.textures = c.array("_textures").filter { $0.is(SKTexture.self) }.map { $0.unsafeCast(to: SKTexture.self) }
        definition.normalTextures = c.array("_normals").filter { $0.is(SKTexture.self) }.map { $0.unsafeCast(to: SKTexture.self) }
        definition.size = CGSize(width: c.number("_width"), height: c.number("_height"))
        definition.timePerFrame = c.number("_timePerFrame")
        definition.placementWeight = c.integer("_placementWeight", 1)
        definition.name = c.string("_name")
        definition.userData = c.object("_userData")
        return self
    }

    @ObjCMethod("textures") func textures() -> NSObject { NSMutableArray.of(definition.textures) }
    @ObjCMethod("setTextures:") func setTextures(_ textures: NSArray?) {
        definition.textures = textures?.elements.filter { $0.is(SKTexture.self) }.map { $0.unsafeCast(to: SKTexture.self) } ?? []
    }
    @ObjCMethod("normalTextures") func normalTextures() -> NSObject { NSMutableArray.of(definition.normalTextures) }
    @ObjCMethod("setNormalTextures:") func setNormalTextures(_ textures: NSArray?) {
        definition.normalTextures = textures?.elements.filter { $0.is(SKTexture.self) }.map { $0.unsafeCast(to: SKTexture.self) } ?? []
    }
    @ObjCMethod("size") func size() -> CGSize { definition.size }
    @ObjCMethod("setSize:") func setSize(_ size: CGSize) { definition.size = size }
    @ObjCMethod("timePerFrame") func timePerFrame() -> CGFloat { definition.timePerFrame }
    @ObjCMethod("setTimePerFrame:") func setTimePerFrame(_ time: CGFloat) { definition.timePerFrame = time }
    @ObjCMethod("placementWeight") func placementWeight() -> Int { definition.placementWeight }
    @ObjCMethod("setPlacementWeight:") func setPlacementWeight(_ weight: Int) { definition.placementWeight = weight }
    @ObjCMethod("name") func name() -> String? { definition.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { definition.name = name }
    @ObjCMethod("userData") func userData() -> NSObject? { definition.userData }
    @ObjCMethod("setUserData:") func setUserData(_ data: NSObject?) { definition.userData = data }
    @ObjCMethod("rotation") func rotation() -> Int { definition.rotation }
    @ObjCMethod("setRotation:") func setRotation(_ rotation: Int) { definition.rotation = rotation }
    @ObjCMethod("flipVertically") func flipVertically() -> Bool { definition.flipVertically }
    @ObjCMethod("setFlipVertically:") func setFlipVertically(_ flip: Bool) { definition.flipVertically = flip }
    @ObjCMethod("flipHorizontally") func flipHorizontally() -> Bool { definition.flipHorizontally }
    @ObjCMethod("setFlipHorizontally:") func setFlipHorizontally(_ flip: Bool) { definition.flipHorizontally = flip }

    /// The texture shown `time` seconds in.
    func texture(at time: Double) -> SKTexture? {
        let textures = definition.textures
        guard textures.count > 1, definition.timePerFrame > 0 else { return textures.first }
        return textures[Int(time / Double(definition.timePerFrame)) % textures.count]
    }
}

final class SKTileGroupRuleState: ObjectState {
    /// SKTileAdjacencyMask: all eight neighbours by default.
    var adjacency = Int(TileAdjacency.all.rawValue)
    var definitions: [SKTileDefinition] = []
    var name: String?
}

@ObjCClass("SKTileGroupRule")
open class SKTileGroupRule: NSObject {
    static let states = StateTable<SKTileGroupRuleState>()
    var rule: SKTileGroupRuleState { SKTileGroupRule.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKTileGroupRule.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKTileGroupRule.objCClass.pointer)
    }

    @ObjCClassMethod("tileGroupRuleWithAdjacency:tileDefinitions:")
    static func rule(_ cls: ObjCClass, adjacency: Int, tileDefinitions: NSArray) -> SKTileGroupRule {
        cls.object.allocated().unsafeCast(to: SKTileGroupRule.self).initialize(adjacency: adjacency, tileDefinitions: tileDefinitions)
    }

    @ObjCMethod("initWithAdjacency:tileDefinitions:")
    func initialize(adjacency: Int, tileDefinitions: NSArray) -> Self {
        rule.adjacency = adjacency
        rule.definitions = SKTileGroupRule.definitions(tileDefinitions.elements)
        return self
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        rule.adjacency = c.integer("_adjacency", Int(TileAdjacency.all.rawValue))
        rule.definitions = SKTileGroupRule.definitions(c.array("_tileDefinitions"))
        rule.name = c.string("_name")
        return self
    }

    static func definitions(_ objects: [NSObject]) -> [SKTileDefinition] {
        objects.filter { $0.is(SKTileDefinition.self) }.map { $0.unsafeCast(to: SKTileDefinition.self) }
    }

    @ObjCMethod("adjacency") func adjacency() -> Int { rule.adjacency }
    @ObjCMethod("setAdjacency:") func setAdjacency(_ adjacency: Int) { rule.adjacency = adjacency }
    @ObjCMethod("tileDefinitions") func tileDefinitions() -> NSObject { NSMutableArray.of(rule.definitions) }
    @ObjCMethod("setTileDefinitions:") func setTileDefinitions(_ definitions: NSArray?) { rule.definitions = SKTileGroupRule.definitions(definitions?.elements ?? []) }
    @ObjCMethod("name") func name() -> String? { rule.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { rule.name = name }
}

final class SKTileGroupState: ObjectState {
    var rules: [SKTileGroupRule] = []
    var name: String?
}

@ObjCClass("SKTileGroup")
open class SKTileGroup: NSObject {
    static let states = StateTable<SKTileGroupState>()
    var group: SKTileGroupState { SKTileGroup.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKTileGroup.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKTileGroup.objCClass.pointer)
    }

    private static func make(_ cls: ObjCClass) -> SKTileGroup { cls.object.allocated().unsafeCast(to: SKTileGroup.self) }

    @ObjCClassMethod("tileGroupWithTileDefinition:")
    static func group(_ cls: ObjCClass, tileDefinition: SKTileDefinition) -> SKTileGroup { make(cls).initialize(tileDefinition: tileDefinition) }
    @ObjCClassMethod("tileGroupWithRules:")
    static func group(_ cls: ObjCClass, rules: NSArray) -> SKTileGroup { make(cls).initialize(rules: rules) }
    @ObjCClassMethod("emptyTileGroup") static func empty(_ cls: ObjCClass) -> SKTileGroup { make(cls) }

    @ObjCMethod("init") func initialize() -> Self { self }

    /// One definition, as the rule for a tile whatever its neighbours.
    @ObjCMethod("initWithTileDefinition:")
    func initialize(tileDefinition: SKTileDefinition) -> Self {
        let rule = SKTileGroupRule.objCClass.object.allocated().unsafeCast(to: SKTileGroupRule.self)
        rule.rule.definitions = [tileDefinition]
        group.rules = [rule]
        return self
    }

    @ObjCMethod("initWithRules:")
    func initialize(rules: NSArray) -> Self {
        group.rules = SKTileGroup.rules(rules.elements)
        return self
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        group.rules = SKTileGroup.rules(c.array("_rules"))
        group.name = c.string("_name")
        return self
    }

    static func rules(_ objects: [NSObject]) -> [SKTileGroupRule] {
        objects.filter { $0.is(SKTileGroupRule.self) }.map { $0.unsafeCast(to: SKTileGroupRule.self) }
    }

    @ObjCMethod("rules") func rules() -> NSObject { NSMutableArray.of(group.rules) }
    @ObjCMethod("setRules:") func setRules(_ rules: NSArray?) { group.rules = SKTileGroup.rules(rules?.elements ?? []) }
    @ObjCMethod("name") func name() -> String? { group.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { group.name = name }

    /// The definition a cell of this group takes: its first rule's first.
    var firstDefinition: SKTileDefinition? { group.rules.lazy.compactMap { $0.rule.definitions.first }.first }
}

final class SKTileSetState: ObjectState {
    var groups: [SKTileGroup] = []
    var name: String?
    /// SKTileSetType: grid 0, isometric 1, hexagonal flat 2, hexagonal pointy 3.
    var type = 0
    var defaultTileSize = CGSize.zero
    var defaultGroup: SKTileGroup?

    /// Its definitions, numbered as an archived map's cells number them: by group, rule and place, each once.
    var definitions: [SKTileDefinition] {
        var seen = Set<UnsafeMutableRawPointer>(), list: [SKTileDefinition] = []
        for group in groups {
            for rule in group.group.rules {
                for definition in rule.rule.definitions where seen.insert(definition.objcObject).inserted { list.append(definition) }
            }
        }
        return list
    }
}

@ObjCClass("SKTileSet")
open class SKTileSet: NSObject {
    static let states = StateTable<SKTileSetState>()
    var set: SKTileSetState { SKTileSet.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        SKTileSet.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SKTileSet.objCClass.pointer)
    }

    private static func make(_ cls: ObjCClass) -> SKTileSet { cls.object.allocated().unsafeCast(to: SKTileSet.self) }

    @ObjCClassMethod("tileSetWithTileGroups:")
    static func set(_ cls: ObjCClass, tileGroups: NSArray) -> SKTileSet { make(cls).initialize(tileGroups: tileGroups) }
    @ObjCClassMethod("tileSetWithTileGroups:tileSetType:")
    static func set(_ cls: ObjCClass, tileGroups: NSArray, tileSetType type: Int) -> SKTileSet {
        make(cls).initialize(tileGroups: tileGroups, tileSetType: type)
    }

    /// A tile set the main bundle's .sks files hold (one alone, or an array of them as Xcode's tile set file),
    /// by its name.
    @ObjCClassMethod("tileSetNamed:")
    static func named(_ cls: ObjCClass, name: String) -> SKTileSet? {
        for path in SKArchives.bundleFiles(ofType: "sks") {
            guard let data = NSData.contents(ofFile: path), let root = SKArchives.rootClassName(data.skByteArray),
                  root == "SKTileSet" || root == "NSArray" || root == "NSMutableArray", let decoded = SKArchives.unarchive(path) else { continue }
            let sets = decoded.is(SKTileSet.self) ? [decoded] : decoded.as(NSArray.self)?.elements ?? []
            if let found = sets.first(where: { $0.is(SKTileSet.self) && $0.unsafeCast(to: SKTileSet.self).set.name == name }) {
                return found.unsafeCast(to: SKTileSet.self)
            }
        }
        return nil
    }

    @ObjCClassMethod("tileSetFromURL:")
    static func set(_ cls: ObjCClass, fromURL url: NSObject?) -> SKTileSet? {
        guard let url, url.responds(to: "path"), let decoded = SKArchives.unarchive(url.scnSendPath()) else { return nil }
        if decoded.is(SKTileSet.self) { return decoded.unsafeCast(to: SKTileSet.self) }
        return decoded.as(NSArray.self)?.elements.first { $0.is(SKTileSet.self) }?.unsafeCast(to: SKTileSet.self)
    }

    @ObjCMethod("init") func initialize() -> Self { self }
    @ObjCMethod("initWithTileGroups:")
    func initialize(tileGroups: NSArray) -> Self {
        set.groups = SKTileSet.groups(tileGroups.elements)
        set.defaultTileSize = set.groups.lazy.compactMap { $0.firstDefinition?.definition.size }.first ?? .zero
        return self
    }
    @ObjCMethod("initWithTileGroups:tileSetType:")
    func initialize(tileGroups: NSArray, tileSetType type: Int) -> Self {
        set.type = type
        return initialize(tileGroups: tileGroups)
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        set.groups = SKTileSet.groups(c.array("_groups"))
        set.name = c.string("_name")
        set.type = c.integer("_type")
        set.defaultTileSize = CGSize(width: c.number("_defaultTileSize.width"), height: c.number("_defaultTileSize.height"))
        set.defaultGroup = c.object("_defaultTileGroup")?.as(SKTileGroup.self)
        return self
    }

    static func groups(_ objects: [NSObject]) -> [SKTileGroup] {
        objects.filter { $0.is(SKTileGroup.self) }.map { $0.unsafeCast(to: SKTileGroup.self) }
    }

    @ObjCMethod("tileGroups") func tileGroups() -> NSObject { NSMutableArray.of(set.groups) }
    @ObjCMethod("setTileGroups:") func setTileGroups(_ groups: NSArray?) { set.groups = SKTileSet.groups(groups?.elements ?? []) }
    @ObjCMethod("name") func name() -> String? { set.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { set.name = name }
    @ObjCMethod("type") func type() -> Int { set.type }
    @ObjCMethod("setType:") func setType(_ type: Int) { set.type = type }
    @ObjCMethod("defaultTileSize") func defaultTileSize() -> CGSize { set.defaultTileSize }
    @ObjCMethod("setDefaultTileSize:") func setDefaultTileSize(_ size: CGSize) { set.defaultTileSize = size }
    @ObjCMethod("defaultTileGroup") func defaultTileGroup() -> SKTileGroup? { set.defaultGroup }
    @ObjCMethod("setDefaultTileGroup:") func setDefaultTileGroup(_ group: SKTileGroup?) { set.defaultGroup = group }
}

// MARK: - Maps

final class SKTileMapState: ObjectState {
    var columns = 0, rows = 0
    var tileSize = CGSize.zero
    var tileSet: SKTileSet?
    var anchor = CGPoint(x: 0.5, y: 0.5)
    var color: UnsafeMutableRawPointer?
    var colorBlendFactor: CGFloat = 0
    var blendMode = 0
    var automapping = true
    /// Each cell's group and definition, bottom row first.
    var cells: [(group: SKTileGroup, definition: SKTileDefinition?)?] = []
    deinit { ObjCRuntime.release(color) }

    func copy(from other: SKTileMapState) {
        (columns, rows, tileSize, tileSet, anchor) = (other.columns, other.rows, other.tileSize, other.tileSet, other.anchor)
        (colorBlendFactor, blendMode, automapping, cells) = (other.colorBlendFactor, other.blendMode, other.automapping, other.cells)
        SKSupport.replace(&color, with: other.color)
    }

    /// Cells for a grid of its size, as many as there were where they still fit.
    func resize() {
        cells = cells.count == columns * rows ? cells : Array(repeating: nil, count: max(columns * rows, 0))
    }

    func index(_ column: Int, _ row: Int) -> Int? {
        guard column >= 0, row >= 0, column < columns, row < rows, cells.count == columns * rows else { return nil }
        return row * columns + column
    }
}

@ObjCClass("SKTileMapNode")
open class SKTileMapNode: SKNode {
    static let mapStates = StateTable<SKTileMapState>()
    var map: SKTileMapState { SKTileMapNode.mapStates[objcObject] }

    @ObjCMethod("dealloc")
    override func dealloc() {
        SKTileMapNode.mapStates.remove(objcObject)
        super.dealloc()
    }

    private static func allocate(_ cls: ObjCClass) -> SKTileMapNode { cls.object.allocated().unsafeCast(to: SKTileMapNode.self) }

    @ObjCClassMethod("tileMapNodeWithTileSet:columns:rows:tileSize:")
    static func map(_ cls: ObjCClass, tileSet: SKTileSet, columns: Int, rows: Int, tileSize: CGSize) -> SKTileMapNode {
        allocate(cls).initialize(tileSet: tileSet, columns: columns, rows: rows, tileSize: tileSize)
    }
    @ObjCClassMethod("tileMapNodeWithTileSet:columns:rows:tileSize:fillWithTileGroup:")
    static func map(_ cls: ObjCClass, tileSet: SKTileSet, columns: Int, rows: Int, tileSize: CGSize, fillWithTileGroup group: SKTileGroup?) -> SKTileMapNode {
        allocate(cls).initialize(tileSet: tileSet, columns: columns, rows: rows, tileSize: tileSize, fillWithTileGroup: group)
    }

    @ObjCMethod("initWithTileSet:columns:rows:tileSize:")
    func initialize(tileSet: SKTileSet, columns: Int, rows: Int, tileSize: CGSize) -> Self {
        (map.tileSet, map.columns, map.rows, map.tileSize) = (tileSet, columns, rows, tileSize)
        map.resize()
        return self
    }

    @ObjCMethod("initWithTileSet:columns:rows:tileSize:fillWithTileGroup:")
    func initialize(tileSet: SKTileSet, columns: Int, rows: Int, tileSize: CGSize, fillWithTileGroup group: SKTileGroup?) -> Self {
        _ = initialize(tileSet: tileSet, columns: columns, rows: rows, tileSize: tileSize)
        fill(with: group)
        return self
    }

    /// A map as the scene editor saves one: its grid, its set (or its set's name), and its cells.
    @ObjCMethod("initWithCoder:")
    func initializeMap(coder: NSObject) -> Self {
        decodeNode(coder)
        let c = SKCoder(coder)
        let state = map
        (state.columns, state.rows) = (c.integer("_currentColumns"), c.integer("_currentRows"))
        state.tileSize = CGSize(width: c.number("_tileWidth"), height: c.number("_tileHeight"))
        state.anchor = c.point("_anchorPoint", CGPoint(x: 0.5, y: 0.5))
        if let color = c.color("_baseColor") { setColor(color) }
        state.blendMode = c.integer("_blendMode")
        state.automapping = c.bool("_enableAutomapping", true)
        state.tileSet = c.object("_tileSet")?.as(SKTileSet.self)
            ?? c.string("_tileSetName").flatMap { SKTileSet.named(SKTileSet.objCClass, name: $0) }
        state.resize()
        let groups = state.tileSet?.set.groups ?? [], definitions = state.tileSet?.set.definitions ?? []
        let bytes = c.object("_rawTiles")?.skByteArray ?? []
        for index in 0..<min(bytes.count / 4, state.cells.count) {
            let word = (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[index * 4 + $1]) << (8 * $1) }
            guard word != 0x7fff_ffff else { continue }
            let group = Int(word >> 16), definition = Int(word & 0xffff)
            guard groups.indices.contains(group) else { continue }
            state.cells[index] = (groups[group], definitions.indices.contains(definition) ? definitions[definition] : groups[group].firstDefinition)
        }
        return self
    }

    @ObjCMethod("numberOfColumns") func numberOfColumns() -> Int { map.columns }
    @ObjCMethod("setNumberOfColumns:") func setNumberOfColumns(_ count: Int) { map.columns = count; map.resize() }
    @ObjCMethod("numberOfRows") func numberOfRows() -> Int { map.rows }
    @ObjCMethod("setNumberOfRows:") func setNumberOfRows(_ count: Int) { map.rows = count; map.resize() }
    @ObjCMethod("tileSize") func tileSize() -> CGSize { map.tileSize }
    @ObjCMethod("setTileSize:") func setTileSize(_ size: CGSize) { map.tileSize = size }
    @ObjCMethod("mapSize") func mapSize() -> CGSize {
        CGSize(width: CGFloat(map.columns) * map.tileSize.width, height: CGFloat(map.rows) * map.tileSize.height)
    }
    @ObjCMethod("tileSet") func tileSet() -> SKTileSet? { map.tileSet }
    @ObjCMethod("setTileSet:") func setTileSet(_ set: SKTileSet?) { map.tileSet = set }
    @ObjCMethod("anchorPoint") func anchorPoint() -> CGPoint { map.anchor }
    @ObjCMethod("setAnchorPoint:") func setAnchorPoint(_ point: CGPoint) { map.anchor = point }
    @ObjCMethod("color") func color() -> NSObject? { map.color.map { NSObject($0) } }
    @ObjCMethod("setColor:") func setColor(_ color: NSObject?) { SKSupport.replace(&map.color, with: color?.objcObject) }
    @ObjCMethod("colorBlendFactor") func colorBlendFactor() -> CGFloat { map.colorBlendFactor }
    @ObjCMethod("setColorBlendFactor:") func setColorBlendFactor(_ factor: CGFloat) { map.colorBlendFactor = factor }
    @ObjCMethod("blendMode") func blendMode() -> Int { map.blendMode }
    @ObjCMethod("setBlendMode:") func setBlendMode(_ mode: Int) { map.blendMode = mode }
    @ObjCMethod("enableAutomapping") func enableAutomapping() -> Bool { map.automapping }
    @ObjCMethod("setEnableAutomapping:") func setEnableAutomapping(_ enable: Bool) { map.automapping = enable }

    @ObjCMethod("tileDefinitionAtColumn:row:")
    func tileDefinition(atColumn column: Int, row: Int) -> SKTileDefinition? { map.index(column, row).flatMap { map.cells[$0]?.definition } }
    @ObjCMethod("tileGroupAtColumn:row:")
    func tileGroup(atColumn column: Int, row: Int) -> SKTileGroup? { map.index(column, row).flatMap { map.cells[$0]?.group } }

    @ObjCMethod("setTileGroup:forColumn:row:")
    func setTileGroup(_ group: SKTileGroup?, forColumn column: Int, row: Int) {
        guard let index = map.index(column, row) else { return }
        map.cells[index] = group.map { ($0, $0.firstDefinition) }
    }

    @ObjCMethod("setTileGroup:andTileDefinition:forColumn:row:")
    func setTileGroup(_ group: SKTileGroup?, andTileDefinition definition: SKTileDefinition?, forColumn column: Int, row: Int) {
        guard let index = map.index(column, row) else { return }
        map.cells[index] = group.map { ($0, definition) }
    }

    @ObjCMethod("fillWithTileGroup:")
    func fill(with group: SKTileGroup?) {
        map.resize()
        map.cells = Array(repeating: group.map { ($0, $0.firstDefinition) }, count: map.cells.count)
    }

    /// A cell's centre, in the map's coordinates: its anchor is where its origin is.
    @ObjCMethod("centerOfTileAtColumn:row:")
    func centerOfTile(atColumn column: Int, row: Int) -> CGPoint {
        let size = mapSize()
        return CGPoint(x: (CGFloat(column) + 0.5) * map.tileSize.width - map.anchor.x * size.width,
                       y: (CGFloat(row) + 0.5) * map.tileSize.height - map.anchor.y * size.height)
    }
    @ObjCMethod("tileColumnIndexFromPosition:") func tileColumnIndex(fromPosition position: CGPoint) -> Int {
        map.tileSize.width > 0 ? Int(((position.x + map.anchor.x * mapSize().width) / map.tileSize.width).rounded(.down)) : 0
    }
    @ObjCMethod("tileRowIndexFromPosition:") func tileRowIndex(fromPosition position: CGPoint) -> Int {
        map.tileSize.height > 0 ? Int(((position.y + map.anchor.y * mapSize().height) / map.tileSize.height).rounded(.down)) : 0
    }
}
