import AppKit
import Foundation
import OpenGL.GL

// Pixel formats described by attribute data and archived, contexts over Core
// OpenGL contexts, the older drawables, and OpenGL layers. The values were
// read back from the system's own AppKit on macOS 27.0.1 with the same calls.

// Messages deprecated before macOS 10.10 cannot be named in Swift, so they
// are sent through their implementations.

private func glSend(_ receiver: AnyObject, _ selector: String) -> AnyObject? {
    let sel = NSSelectorFromString(selector)
    guard let method = class_getMethodImplementation(object_getClass(receiver), sel) else { return nil }
    return unsafeBitCast(method, to: (@convention(c) (AnyObject, Selector) -> AnyObject?).self)(receiver, sel)
}

private func glSend(_ receiver: AnyObject, _ selector: String, _ argument: AnyObject?) {
    let sel = NSSelectorFromString(selector)
    guard let method = class_getMethodImplementation(object_getClass(receiver), sel) else { return }
    unsafeBitCast(method, to: (@convention(c) (AnyObject, Selector, AnyObject?) -> Void).self)(receiver, sel, argument)
}

private func glNumber(_ receiver: AnyObject, _ selector: String) -> UInt32 {
    let sel = NSSelectorFromString(selector)
    guard let method = class_getMethodImplementation(object_getClass(receiver), sel) else { return .max }
    return unsafeBitCast(method, to: (@convention(c) (AnyObject, Selector) -> UInt32).self)(receiver, sel)
}

/// A pixel format made with -initWithData:, which takes over the allocated object.
private func formatFromData(_ data: NSData?) -> NSOpenGLPixelFormat? {
    let sel = NSSelectorFromString("initWithData:")
    guard let allocated = (NSOpenGLPixelFormat.self as AnyObject).perform(NSSelectorFromString("alloc")) else { return nil }
    typealias Initializer = @convention(c) (UnsafeMutableRawPointer, Selector, NSData?) -> UnsafeMutableRawPointer?
    let method = unsafeBitCast(NSOpenGLPixelFormat.instanceMethod(for: sel), to: Initializer.self)
    return method(allocated.toOpaque(), sel, data).map { Unmanaged<NSOpenGLPixelFormat>.fromOpaque($0).takeRetainedValue() }
}

private func attributeData(_ values: [UInt32]) -> NSData { values.withUnsafeBytes { NSData(bytes: $0.baseAddress, length: $0.count) } }

private func value(_ format: NSOpenGLPixelFormat, _ attribute: Int) -> GLint {
    var result: GLint = -1
    format.getValues(&result, forAttribute: NSOpenGLPixelFormatAttribute(attribute), forVirtualScreen: 0)
    return result
}

func runOpenGLServicesTests() {
    let list: [NSOpenGLPixelFormatAttribute] = [NSOpenGLPixelFormatAttribute(NSOpenGLPFAAccelerated), NSOpenGLPixelFormatAttribute(NSOpenGLPFAColorSize), 24, 0]
    guard let format = NSOpenGLPixelFormat(attributes: list) else { return check(false, "an accelerated format") }

    // Attribute data.
    check(glSend(format, "attributes") == nil, "a format made from a list has no attribute data")
    let data = attributeData(list)
    guard let fromData = formatFromData(data) else { return check(false, "a format from data") }
    check(fromData.cglPixelFormatObj != nil && (glSend(fromData, "attributes") as? NSData) == data, "the data is kept and chosen from")
    let doubled = attributeData([UInt32(NSOpenGLPFADoubleBuffer), 0])
    glSend(fromData, "setAttributes:", doubled)
    check((glSend(fromData, "attributes") as? NSData) == doubled && value(fromData, NSOpenGLPFADoubleBuffer) == 0,
          "setting data keeps it and leaves the format as it was")
    let impossible = attributeData([UInt32(NSOpenGLPFAColorSize), 200, 0])
    let none = formatFromData(impossible)
    check(none != nil && none?.cglPixelFormatObj == nil && (none.flatMap { glSend($0, "attributes") } as? NSData) == impossible,
          "data no renderer has still makes a format, with no Core OpenGL format")
    check(formatFromData(nil)?.cglPixelFormatObj != nil, "nil data asks for nothing")

    // Archives.
    if let archived = try? NSKeyedArchiver.archivedData(withRootObject: fromData, requiringSecureCoding: false),
       let objects = (try? PropertyListSerialization.propertyList(from: archived, format: nil) as? [String: Any])?["$objects"] as? [Any] {
        let root = objects[1] as? [String: Any]
        check(root?.keys.sorted() == ["$class", "NSPixelAttributes"], "the archive's keys: \(root?.keys.sorted() ?? [])")
        let bytes = objects.compactMap { ($0 as? [String: Any])?["NS.data"] as? Data }.first ?? (objects.first { $0 is Data } as? Data)
        check(bytes.map { [UInt8]($0.prefix(4)) } == [0, 0, 0, 5], "the attributes are big-endian: \(bytes.map { [UInt8]($0) } ?? [])")
        let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: archived)
        unarchiver?.requiresSecureCoding = false
        let back = unarchiver?.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSOpenGLPixelFormat
        check(back.flatMap { glSend($0, "attributes") } as? NSData == doubled && back?.cglPixelFormatObj != nil, "the archive gives the format back")
    } else {
        check(false, "formats archive")
    }

    // Contexts.
    guard let context = NSOpenGLContext(format: format, share: nil), let cgl = context.cglContextObj else { return check(false, "a context") }
    check(NSOpenGLContext(cglContextObj: cgl) === context, "a Core OpenGL context a context stands for gives that context")
    var made: CGLContextObj?
    CGLCreateContext(format.cglPixelFormatObj!, nil, &made)
    if let made {
        let wrapper = NSOpenGLContext(cglContextObj: made)
        check(wrapper != nil && wrapper !== context && wrapper?.cglContextObj == made && CGLGetContextRetainCount(made) == 2,
              "another Core OpenGL context gets a new context that retains it")
        check(wrapper?.pixelFormat.cglPixelFormatObj == CGLGetPixelFormat(made), "with a format over its pixel format")
        CGLReleaseContext(made)
    }
    context.lock()
    context.unlock()
    check(glSend(context, "pixelBuffer") == nil && glNumber(context, "pixelBufferCubeMapFace") == 0 && glNumber(context, "pixelBufferMipMapLevel") == 0,
          "no pixel buffer is drawn into")

    // Layers.
    let layer = NSOpenGLLayer()
    check(layer.view == nil && layer.openGLPixelFormat == nil && layer.openGLContext == nil, "a new layer has nothing")
    check((layer.openGLPixelFormat(forDisplayMask: 0) as NSOpenGLPixelFormat?) == nil, "no displays, no format")
    let main = CGDisplayIDToOpenGLDisplayMask(CGMainDisplayID())
    if let chosen = layer.openGLPixelFormat(forDisplayMask: main) as NSOpenGLPixelFormat? {
        check(value(chosen, NSOpenGLPFAAccelerated) == 1 && value(chosen, NSOpenGLPFAColorSize) == 32 && value(chosen, NSOpenGLPFAAlphaSize) == 8
              && value(chosen, NSOpenGLPFADoubleBuffer) == 0 && value(chosen, NSOpenGLPFANoRecovery) == 1 && value(chosen, NSOpenGLPFAAllowOfflineRenderers) == 1
              && value(chosen, NSOpenGLPFAScreenMask) == GLint(main), "the layer's format")
        let layerContext = layer.openGLContext(for: chosen)
        var interval: GLint = -1
        layerContext.getValues(&interval, for: .swapInterval)
        check(layerContext.pixelFormat === chosen && interval == 1 && layer.openGLContext == nil, "the layer's context is made, not kept")
        var time = CVTimeStamp()
        check(layer.canDraw(in: layerContext, pixelFormat: chosen, forLayerTime: 0, displayTime: &time), "the layer always draws")
        layer.draw(in: layerContext, pixelFormat: chosen, forLayerTime: 0, displayTime: &time)
        let cglFormat: CGLPixelFormatObj? = layer.copyCGLPixelFormat(forDisplayMask: main)
        check(cglFormat != nil && layer.openGLPixelFormat != nil, "Core Animation's request keeps the format")
        if let cglFormat {
            let cglContext: CGLContextObj? = layer.copyCGLContext(forPixelFormat: cglFormat)
            check(cglContext != nil && layer.openGLContext?.cglContextObj == cglContext, "and the context")
            if let cglContext { layer.releaseCGLContext(cglContext) }
            layer.releaseCGLPixelFormat(cglFormat)
        }
    }
}
