import PerryObjCInterop

// Core Text's font manager: the fonts there are, and the files an app
// registers. Registering lasts as long as the process, the only scope there
// is here: asking for a wider one gives the errors Core Text has for it.

public enum FontRegistry {
    static let errorDomain = "com.apple.CoreText.CTFontManagerErrorDomain"

    /// The paths of the files registered.
    static var registered: [String] { Graphics.copyRegistered?().map { Wrapped.Array(objCOwned: $0).elements.map(\.text) } ?? [] }

    private static func path(_ url: NSObject) -> String? { url.as(Wrapped.URL.self)?.path() }

    /// Registers a font file or takes it away: 0, or a CTFontManagerError.
    @discardableResult
    public static func setRegistered(_ path: String, _ isRegistered: Bool) -> Int32 {
        let string = path.objCOwnedReturnValue()
        defer { ObjCRuntime.release(string) }
        return Graphics.setRegistered?(string, isRegistered) ?? 101
    }

    static func error(_ code: Int, domain: String = errorDomain, _ key: String? = "CTFontManagerErrorFontURLs", _ about: [NSObject] = []) -> NSObject {
        let information = key.map { Wrapped.MutableDictionary.of([($0, Wrapped.MutableArray.of(about))]) }
        return Wrapped.Error.make(domain: domain, code: code, userInfo: information)
    }

    /// Why nothing can be registered at a scope; nil for the process's.
    private static func error(scope: UInt32, _ urls: [NSObject]) -> NSObject? {
        switch scope {
        case 1: nil
        // paramErr.
        case 0: error(-50, domain: "NSOSStatusErrorDomain", "CTFontManagerErrorFontURLs", urls)
        // The user's isn't supported, and the session's needs an entitlement.
        case 2: error(307, "CTFontManagerErrorFontURLs", urls)
        default: error(302, "CTFontManagerErrorFontURLs", urls)
        }
    }

    /// Registers files or takes them away, and what went wrong.
    static func set(_ urls: [NSObject], _ isRegistered: Bool, scope: UInt32) -> [NSObject] {
        if let error = error(scope: scope, urls) { return [error] }
        var errors: [NSObject] = [], unregistered: [NSObject] = [], isChanged = false
        for url in urls {
            let code = path(url).map { setRegistered($0, isRegistered) } ?? 101
            if code == 0 { isChanged = true }
            if code == 201 { unregistered.append(url) } else if code != 0 { errors.append(error(Int(code), "CTFontManagerErrorFontURLs", [url])) }
        }
        if !unregistered.isEmpty { errors.append(error(201, "CTFontManagerErrorFontURLs", unregistered)) }
        if isChanged { changed() }
        return errors
    }

    static func changed() { Wrapped.NotificationCenter.standard().post("CTFontManagerFontChangedNotification", object: nil) }

    /// Gives a registration's handler its errors: it is done at once.
    static func finish(_ handler: ObjectRef?, _ errors: [NSObject]) {
        typealias Handler = @convention(c) (ObjectRef, ObjectRef?, Bool) -> Bool
        guard let handler, let invoke = Block.invoke(handler, as: Handler.self) else { return }
        _ = invoke(handler, Wrapped.MutableArray.of(errors).objcObject, true)
    }

    /// The files descriptors' fonts are in, each once.
    static func urls(of descriptors: ObjectRef?) -> [NSObject] {
        var seen: Set<String> = []
        return (descriptors.map { Wrapped.Array($0).elements } ?? []).compactMap { descriptor in
            guard let url = Descriptors.attribute(FontKeys.url, descriptor), let path = path(url), seen.insert(path).inserted else { return nil }
            return url
        }
    }

    static func setEnabled(_ descriptors: [NSObject], _ isEnabled: Bool) {
        descriptors.compactMap(Descriptors.name).forEach { FontCatalog.setEnabled($0, isEnabled) }
    }

    /// The descriptors of a file's fonts.
    static func descriptors(_ faces: ObjectRef?) -> [NSObject] {
        faces.map { Wrapped.Array(objCOwned: $0).elements.compactMap(Descriptors.ofFile) } ?? []
    }

    static func descriptors(path: String) -> [NSObject] {
        let string = path.objCOwnedReturnValue()
        defer { ObjCRuntime.release(string) }
        return descriptors(Graphics.copyFaces?(string))
    }

    static func descriptors(url: ObjectRef?) -> [NSObject] { url.flatMap { path(NSObject($0)) }.map(descriptors(path:)) ?? [] }

    /// kCTFontManagerScopeProcess 1 for a file that was registered, the
    /// system's 2 for another FontConfig has, and 0 for the rest.
    static func scope(url: ObjectRef?) -> UInt32 {
        guard let path = url.flatMap({ path(NSObject($0)) }) else { return 0 }
        return registered.contains(path) ? 1 : FontCatalog.entries.contains { $0.path == path } ? 2 : 0
    }

    /// As a font menu has them: by letters whatever their case, and numbers
    /// by their values.
    static func compare(_ a: String, _ b: String) -> Int {
        let a = Wrapped.Text(NSObject.string(a).objcObject)
        // NSCaseInsensitiveSearch and NSNumericSearch.
        return a.compare(.string(b), options: 1 | 64)
    }
}

// MARK: - The fonts there are

private func array(_ objects: [NSObject]) -> ObjectRef? { Wrapped.MutableArray.of(objects).objCOwnedReturnValue() }

@c(_CTFontManagerCopyAvailablePostScriptNames)
public func CTFontManagerCopyAvailablePostScriptNames() -> ObjectRef? { array(FontCatalog.entries.map(\.name).sorted().map { .string($0) }) }

@c(_CTFontManagerCopyAvailableFontFamilyNames)
public func CTFontManagerCopyAvailableFontFamilyNames() -> ObjectRef? {
    array(Set(FontCatalog.entries.map(\.family)).sorted { ($0.lowercased(), $0) < ($1.lowercased(), $1) }.map { .string($0) })
}

/// A URL for each font, and so as many of a file as it has.
@c(_CTFontManagerCopyAvailableFontURLs)
public func CTFontManagerCopyAvailableFontURLs() -> ObjectRef? { array(FontCatalog.entries.compactMap { Wrapped.URL.make(path: $0.path) }) }

@c(_CTFontManagerCompareFontFamilyNames)
public func CTFontManagerCompareFontFamilyNames(_ a: ObjectRef?, _ b: ObjectRef?, _ context: ObjectRef?) -> Int {
    guard let a, let b else { return 0 }
    return FontRegistry.compare(String(objCArgument: a), String(objCArgument: b))
}

@c(_CTFontManagerIsSupportedFont)
public func CTFontManagerIsSupportedFont(_ url: ObjectRef?) -> Bool { !FontRegistry.descriptors(url: url).isEmpty }

@c(_CTFontManagerGetScopeForURL)
public func CTFontManagerGetScopeForURL(_ url: ObjectRef?) -> UInt32 { FontRegistry.scope(url: url) }

// MARK: - Fonts of files

/// The descriptors of a file's fonts (+1), which can be made without
/// registering it; NULL when it has none.
@c(_CTFontManagerCreateFontDescriptorsFromURL)
public func CTFontManagerCreateFontDescriptorsFromURL(_ url: ObjectRef?) -> ObjectRef? {
    let descriptors = FontRegistry.descriptors(url: url)
    return descriptors.isEmpty ? nil : array(descriptors)
}

/// The descriptor of the first font in data (+1); NULL when there is none.
@c(_CTFontManagerCreateFontDescriptorFromData)
public func CTFontManagerCreateFontDescriptorFromData(_ data: ObjectRef?) -> ObjectRef? {
    data.flatMap { FontRegistry.descriptors(Graphics.copyFacesOfData?($0)).first?.objCOwnedReturnValue() }
}

/// The descriptors of the fonts in data (+1), an empty array for none.
@c(_CTFontManagerCreateFontDescriptorsFromData)
public func CTFontManagerCreateFontDescriptorsFromData(_ data: ObjectRef?) -> ObjectRef? {
    array(data.map { FontRegistry.descriptors(Graphics.copyFacesOfData?($0)) } ?? [])
}

// MARK: - Registering

private func set(_ url: ObjectRef?, _ isRegistered: Bool, _ scope: UInt32, _ error: UnsafeMutablePointer<ObjectRef?>?) -> Bool {
    error?.pointee = nil
    guard let url, let failure = FontRegistry.set([NSObject(url)], isRegistered, scope: scope).first else { return url != nil }
    error?.pointee = failure.objCOwnedReturnValue()
    return false
}

@c(_CTFontManagerRegisterFontsForURL)
public func CTFontManagerRegisterFontsForURL(_ url: ObjectRef?, _ scope: UInt32, _ error: UnsafeMutablePointer<ObjectRef?>?) -> Bool {
    set(url, true, scope, error)
}

@c(_CTFontManagerUnregisterFontsForURL)
public func CTFontManagerUnregisterFontsForURL(_ url: ObjectRef?, _ scope: UInt32, _ error: UnsafeMutablePointer<ObjectRef?>?) -> Bool {
    set(url, false, scope, error)
}

private func set(_ urls: ObjectRef?, _ isRegistered: Bool, _ scope: UInt32, errors: UnsafeMutablePointer<ObjectRef?>?) -> Bool {
    errors?.pointee = nil
    guard let urls else { return false }
    let failures = FontRegistry.set(Wrapped.Array(urls).elements, isRegistered, scope: scope)
    if !failures.isEmpty { errors?.pointee = array(failures) }
    return failures.isEmpty
}

@c(_CTFontManagerRegisterFontsForURLs)
public func CTFontManagerRegisterFontsForURLs(_ urls: ObjectRef?, _ scope: UInt32, _ errors: UnsafeMutablePointer<ObjectRef?>?) -> Bool {
    set(urls, true, scope, errors: errors)
}

@c(_CTFontManagerUnregisterFontsForURLs)
public func CTFontManagerUnregisterFontsForURLs(_ urls: ObjectRef?, _ scope: UInt32, _ errors: UnsafeMutablePointer<ObjectRef?>?) -> Bool {
    set(urls, false, scope, errors: errors)
}

@c(_CTFontManagerRegisterFontURLs)
public func CTFontManagerRegisterFontURLs(_ urls: ObjectRef?, _ scope: UInt32, _ enabled: Bool, _ handler: ObjectRef?) {
    let files = urls.map { Wrapped.Array($0).elements } ?? []
    let errors = FontRegistry.set(files, true, scope: scope)
    if !enabled, scope == 1 { FontRegistry.setEnabled(files.flatMap { FontRegistry.descriptors(url: $0.objcObject) }, false) }
    FontRegistry.finish(handler, errors)
}

@c(_CTFontManagerUnregisterFontURLs)
public func CTFontManagerUnregisterFontURLs(_ urls: ObjectRef?, _ scope: UInt32, _ handler: ObjectRef?) {
    FontRegistry.finish(handler, FontRegistry.set(urls.map { Wrapped.Array($0).elements } ?? [], false, scope: scope))
}

/// Registers the files descriptors' fonts are in.
@c(_CTFontManagerRegisterFontDescriptors)
public func CTFontManagerRegisterFontDescriptors(_ descriptors: ObjectRef?, _ scope: UInt32, _ enabled: Bool, _ handler: ObjectRef?) {
    let errors = FontRegistry.set(FontRegistry.urls(of: descriptors), true, scope: scope)
    if !enabled, scope == 1, let descriptors { FontRegistry.setEnabled(Wrapped.Array(descriptors).elements, false) }
    FontRegistry.finish(handler, errors)
}

@c(_CTFontManagerUnregisterFontDescriptors)
public func CTFontManagerUnregisterFontDescriptors(_ descriptors: ObjectRef?, _ scope: UInt32, _ handler: ObjectRef?) {
    FontRegistry.finish(handler, FontRegistry.set(FontRegistry.urls(of: descriptors), false, scope: scope))
}

/// Asset catalogs have no fonts here: each name is one that isn't found.
@c(_CTFontManagerRegisterFontsWithAssetNames)
public func CTFontManagerRegisterFontsWithAssetNames(_ names: ObjectRef?, _ bundle: ObjectRef?, _ scope: UInt32, _ enabled: Bool, _ handler: ObjectRef?) {
    let names = names.map { Wrapped.Array($0).elements } ?? []
    FontRegistry.finish(handler, names.map { FontRegistry.error(107, "CTFontManagerErrorFontAssetNameKey", [$0]) })
}

/// The fonts an app registered (+1), or those of them turned off.
@c(_CTFontManagerCopyRegisteredFontDescriptors)
public func CTFontManagerCopyRegisteredFontDescriptors(_ scope: UInt32, _ enabled: Bool) -> ObjectRef? {
    guard scope == 1 else { return array([]) }
    let files = FontRegistry.registered
    return array(FontCatalog.entries.filter { files.contains($0.path) && FontCatalog.isEnabled($0.name) == enabled }.map { Descriptors.named($0.name) })
}

/// Fonts that are turned off are found by nothing but their names.
@c(_CTFontManagerEnableFontDescriptors)
public func CTFontManagerEnableFontDescriptors(_ descriptors: ObjectRef?, _ enable: Bool) {
    guard let descriptors else { return }
    FontRegistry.setEnabled(Wrapped.Array(descriptors).elements, enable)
    FontRegistry.changed()
}

/// Registering a graphics font again changes nothing.
@c(_CTFontManagerRegisterGraphicsFont)
public func CTFontManagerRegisterGraphicsFont(_ font: ObjectRef?, _ error: UnsafeMutablePointer<ObjectRef?>?) -> Bool {
    error?.pointee = nil
    guard let font, Graphics.register?(font) == true else { return false }
    FontRegistry.changed()
    return true
}

@c(_CTFontManagerUnregisterGraphicsFont)
public func CTFontManagerUnregisterGraphicsFont(_ font: ObjectRef?, _ error: UnsafeMutablePointer<ObjectRef?>?) -> Bool {
    error?.pointee = nil
    guard let font else { return false }
    guard Graphics.unregister?(font) == true else {
        error?.pointee = FontRegistry.error(-1, nil).objCOwnedReturnValue()
        return false
    }
    FontRegistry.changed()
    return true
}

// MARK: - Fonts that aren't there

/// The descriptors no font is for, as there is no one to ask for more.
@c(_CTFontManagerRequestFonts)
public func CTFontManagerRequestFonts(_ descriptors: ObjectRef?, _ handler: ObjectRef?) {
    typealias Handler = @convention(c) (ObjectRef, ObjectRef?) -> Void
    guard let handler, let invoke = Block.invoke(handler, as: Handler.self) else { return }
    let missing = (descriptors.map { Wrapped.Array($0).elements } ?? []).filter { Descriptors.matches($0).isEmpty }
    invoke(handler, Wrapped.MutableArray.of(missing).objcObject)
}

/// No fonts are activated when an app asks for them.
@c(_CTFontManagerCreateFontRequestRunLoopSource)
public func CTFontManagerCreateFontRequestRunLoopSource(_ order: Int, _ handler: ObjectRef?) -> ObjectRef? { nil }

@c(_CTFontManagerSetAutoActivationSetting)
public func CTFontManagerSetAutoActivationSetting(_ bundleIdentifier: ObjectRef?, _ setting: UInt32) {}

@c(_CTFontManagerGetAutoActivationSetting)
public func CTFontManagerGetAutoActivationSetting(_ bundleIdentifier: ObjectRef?) -> UInt32 { 0 }
