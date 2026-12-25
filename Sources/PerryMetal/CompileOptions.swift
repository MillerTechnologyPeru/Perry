import PerryObjCInterop
import PerryShaderCompiler

// MTLCompileOptions: how a library is made from source. What says how the
// source compiles is taken from it; the rest is kept for the app.

@ObjCClass("MTLCompileOptions")
open class MTLCompileOptions: NSObject {
    private var macros: NSObject?
    /// MTLMathMode: safe 0, relaxed 1, fast 2.
    private var math = 2
    private var mathFunctions = 0
    private var version: UInt = 0x3_0001
    private var type = 0
    private var name: String?
    private var linked: NSObject?
    private var invariance = false
    private var optimization = 0

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> MTLCompileOptions {
        let copy = MTLCompileOptions()
        copy.macros = macros
        copy.math = math
        copy.mathFunctions = mathFunctions
        copy.version = version
        copy.type = type
        copy.name = name
        copy.linked = linked
        copy.invariance = invariance
        copy.optimization = optimization
        return copy
    }

    /// Names to values, each a string or a number.
    @ObjCMethod("preprocessorMacros") func preprocessorMacros() -> NSObject? { macros }
    @ObjCMethod("setPreprocessorMacros:") func setPreprocessorMacros(_ value: NSObject?) { macros = value }
    @ObjCMethod("fastMathEnabled") func fastMathEnabled() -> Bool { math == 2 }
    @ObjCMethod("setFastMathEnabled:") func setFastMathEnabled(_ value: Bool) { math = value ? 2 : 0 }
    @ObjCMethod("mathMode") func mathMode() -> Int { math }
    @ObjCMethod("setMathMode:") func setMathMode(_ value: Int) { math = value }
    @ObjCMethod("mathFloatingPointFunctions") func mathFloatingPointFunctions() -> Int { mathFunctions }
    @ObjCMethod("setMathFloatingPointFunctions:") func setMathFloatingPointFunctions(_ value: Int) { mathFunctions = value }
    @ObjCMethod("languageVersion") func languageVersion() -> UInt { version }
    @ObjCMethod("setLanguageVersion:") func setLanguageVersion(_ value: UInt) { version = value }
    @ObjCMethod("libraryType") func libraryType() -> Int { type }
    @ObjCMethod("setLibraryType:") func setLibraryType(_ value: Int) { type = value }
    @ObjCMethod("installName") func installName() -> String? { name }
    @ObjCMethod("setInstallName:") func setInstallName(_ value: String?) { name = value }
    @ObjCMethod("libraries") func libraries() -> NSObject? { linked }
    @ObjCMethod("setLibraries:") func setLibraries(_ value: NSObject?) { linked = value }
    @ObjCMethod("preserveInvariance") func preserveInvariance() -> Bool { invariance }
    @ObjCMethod("setPreserveInvariance:") func setPreserveInvariance(_ value: Bool) { invariance = value }
    @ObjCMethod("optimizationLevel") func optimizationLevel() -> Int { optimization }
    @ObjCMethod("setOptimizationLevel:") func setOptimizationLevel(_ value: Int) { optimization = value }

    /// What the compiler is told.
    func shaderOptions() -> ShaderOptions {
        var options = ShaderOptions(fastMath: math == 2)
        if let macros = macros?.unsafeCast(to: CompileMacros.self), let names = macros.allKeys() {
            for index in 0..<names.count() {
                let name = names.object(at: index)
                guard let value = macros.object(forKey: name) else { continue }
                options.macros.append((name.describedByObject(), value.describedByObject()))
            }
        }
        return options
    }
}

/// The dictionary of a set of options' macros.
@ObjCWrapper("NSDictionary")
class CompileMacros: NSObject {
    @ObjCMethod("allKeys") func allKeys() -> CompileMacroNames?
    @ObjCMethod("objectForKey:") func object(forKey key: CompileMacro) -> CompileMacro?
}

@ObjCWrapper("NSArray")
class CompileMacroNames: NSObject {
    @ObjCMethod("count") func count() -> UInt
    @ObjCMethod("objectAtIndex:") func object(at index: UInt) -> CompileMacro
}

/// A macro's name or value: a string, or a number, by what describes it.
@ObjCWrapper("NSObject")
class CompileMacro: NSObject {
    @ObjCMethod("description") func describedByObject() -> String
}
