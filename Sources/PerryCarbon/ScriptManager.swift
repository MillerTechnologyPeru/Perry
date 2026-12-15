import GraphiteCore

// The Script Manager's answers for one Roman script, English and the
// United States: Graphite's ScriptManager.

/// long GetScriptVariable(short script, short selector).
@c(_GetScriptVariable)
public func GetScriptVariable(_ script: Int16, _ selector: Int16) -> Int {
    ScriptManager.scriptVariable(script: script, selector: ScriptVariable(rawValue: selector))
}

/// long GetScriptManagerVariable(short selector).
@c(_GetScriptManagerVariable)
public func GetScriptManagerVariable(_ selector: Int16) -> Int {
    ScriptManager.managerVariable(ScriptManagerVariable(rawValue: selector))
}

/// ScriptCode IntlScript(void).
@c(_IntlScript)
public func IntlScript() -> Int16 {
    ScriptManager.systemScript
}

@c(_FillParseTable)
public func FillParseTable(_ table: UnsafeMutablePointer<UInt8>?, _ script: Int16) -> UInt8 {
    guard let table else { return 0 }
    guard let bytes = ScriptManager.parseTable(for: script) else { return 0 }
    table.update(from: bytes, count: bytes.count)
    return 1
}

/// The system script's text direction, as a QuickDraw justification.
@c(_GetSysDirection)
public func GetSysDirection() -> Int16 {
    ScriptManager.scriptVariable(script: ScriptManager.systemScript, selector: .rightToLeft) == 0 ? 0 : -1
}
