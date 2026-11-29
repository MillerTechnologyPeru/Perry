import PerryObjCInterop

// The gl functions and constants SceneKit's and SpriteKit's renderers call
// for their framebuffers, renderbuffers and textures, with UIKit's names for
// them; GLHost finds the functions (SKGL and SCNGL have the rest).

enum GLES {
    nonisolated(unsafe) private static var loaded: Bool?

    nonisolated(unsafe) static var genFramebuffers: (@convention(c) (Int32, UnsafeMutablePointer<UInt32>?) -> Void)!
    nonisolated(unsafe) static var deleteFramebuffers: (@convention(c) (Int32, UnsafePointer<UInt32>?) -> Void)!
    nonisolated(unsafe) static var bindFramebuffer: (@convention(c) (UInt32, UInt32) -> Void)!
    nonisolated(unsafe) static var genRenderbuffers: (@convention(c) (Int32, UnsafeMutablePointer<UInt32>?) -> Void)!
    nonisolated(unsafe) static var deleteRenderbuffers: (@convention(c) (Int32, UnsafePointer<UInt32>?) -> Void)!
    nonisolated(unsafe) static var bindRenderbuffer: (@convention(c) (UInt32, UInt32) -> Void)!
    nonisolated(unsafe) static var renderbufferStorage: (@convention(c) (UInt32, UInt32, Int32, Int32) -> Void)!
    nonisolated(unsafe) static var framebufferRenderbuffer: (@convention(c) (UInt32, UInt32, UInt32, UInt32) -> Void)!
    nonisolated(unsafe) static var viewport: (@convention(c) (Int32, Int32, Int32, Int32) -> Void)!
    nonisolated(unsafe) static var genTextures: (@convention(c) (Int32, UnsafeMutablePointer<UInt32>?) -> Void)?
    nonisolated(unsafe) static var deleteTextures: (@convention(c) (Int32, UnsafePointer<UInt32>?) -> Void)?
    nonisolated(unsafe) static var bindTexture: (@convention(c) (UInt32, UInt32) -> Void)?
    nonisolated(unsafe) static var texParameteri: (@convention(c) (UInt32, UInt32, Int32) -> Void)?
    nonisolated(unsafe) static var texImage2D: (@convention(c) (UInt32, Int32, Int32, Int32, Int32, Int32, UInt32, UInt32, UnsafeRawPointer?) -> Void)?

    static let framebuffer: UInt32 = 0x8D40, renderbuffer: UInt32 = 0x8D41
    static let colorAttachment0: UInt32 = 0x8CE0, depthAttachment: UInt32 = 0x8D00
    static let rgba8: UInt32 = 0x8058, depth24: UInt32 = 0x81A6

    /// Whether the host has OpenGL ES 2 and its framebuffer functions.
    @discardableResult
    static func load() -> Bool {
        if let loaded { return loaded }
        func bind<T>(_ name: String) -> T? { symbol("_" + name).map { unsafeBitCast($0, to: T.self) } }
        genFramebuffers = bind("glGenFramebuffers")
        deleteFramebuffers = bind("glDeleteFramebuffers")
        bindFramebuffer = bind("glBindFramebuffer")
        genRenderbuffers = bind("glGenRenderbuffers")
        deleteRenderbuffers = bind("glDeleteRenderbuffers")
        bindRenderbuffer = bind("glBindRenderbuffer")
        renderbufferStorage = bind("glRenderbufferStorage")
        framebufferRenderbuffer = bind("glFramebufferRenderbuffer")
        viewport = bind("glViewport")
        genTextures = bind("glGenTextures")
        deleteTextures = bind("glDeleteTextures")
        bindTexture = bind("glBindTexture")
        texParameteri = bind("glTexParameteri")
        texImage2D = bind("glTexImage2D")
        let complete = genFramebuffers != nil && deleteFramebuffers != nil && bindFramebuffer != nil && genRenderbuffers != nil
            && deleteRenderbuffers != nil && bindRenderbuffer != nil && renderbufferStorage != nil && framebufferRenderbuffer != nil
            && viewport != nil
        loaded = complete
        return complete
    }

    /// A gl function by its Darwin name, such as "_glBindTexture".
    static func symbol(_ name: String) -> UnsafeMutableRawPointer? { GLHost.symbol(name) }
}
