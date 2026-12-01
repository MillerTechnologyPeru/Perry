// Exposing Swift classes to Objective-C.
//
//     @ObjCClass("NSMutableString")
//     public class NSMutableString: NSString {
//         @ObjCMethod("appendString:")
//         func append(_ other: String) { … }
//
//         @ObjCClassMethod("stringWithCapacity:")
//         static func string(capacity: UInt) -> NSMutableString { … }
//     }
//
//     NSMutableString.defineObjCClass()
//
// The Swift class inherits from the wrapper of the Objective-C superclass.
// Its @ObjCMethod and @ObjCClassMethod functions implement the selectors:
// `self` is a wrapper for the receiver and arguments and results are Swift
// values, converted through ObjCValue. @ObjCClass generates a C thunk for
// each, the class and superclass names, and registerObjCMethods(_:), which
// installs them; defineObjCClass(_:) creates the class from them.
//
// Categories add methods to a class that already exists, from an extension
// of its wrapper:
//
//     @ObjCCategory("Paths")
//     public extension NSString {
//         @ObjCMethod("lastPathComponent")
//         func lastPathComponent() -> String { … }
//     }
//
//     NSString.addObjCCategoryPaths()
//
// Swift does not let subclasses override methods declared in extensions, so
// a category's functions need Swift names that the class's subclasses do
// not also use.
//
// Swift calls Objective-C through the same attributes, on functions without
// a body, and through @ObjCProperty:
//
//     extension NSObject {
//         @ObjCMethod("isEqual:")
//         func isEqualTo(_ other: NSObject?) -> Bool
//
//         @ObjCClassMethod("new")
//         static func new() -> Self
//
//         @ObjCProperty(getter: "isProxy", readonly: true)
//         var isProxy: Bool
//     }
//
// Each sends the message through objc_msgSend, converting the arguments and
// the result through ObjCValue.

/// Installs methods into a class.
public protocol ObjCMethodRegistrar {
    func addMethod(_ selector: String, types: String, implementation: UnsafeRawPointer, isClassMethod: Bool)
}

/// A function that installs methods, such as a class's registerObjCMethods.
public typealias ObjCMethodRegistration = (any ObjCMethodRegistrar) -> Void

/// Exposes a Swift class, a subclass of an Objective-C class's wrapper, as
/// that Objective-C class.
@attached(member, names: named(objCClassName), named(objCSuperclassName), named(registerObjCMethods), named(init))
public macro ObjCClass(_ className: String) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCClassMacro")

/// A wrapper for an Objective-C class that another library defines, such
/// as Foundation's classes in UIKit. It names the class, for casts and
/// class methods, and its methods have no body: they call the class's.
/// Providers do not define these classes.
@attached(member, names: named(objCClassName), named(objCSuperclassName))
public macro ObjCWrapper(_ className: String) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCWrapperMacro")

/// Adds an extension's methods to the extended wrapper's Objective-C class,
/// as an Objective-C category does. Generates registerObjCCategory<Name>(_:)
/// and addObjCCategory<Name>(), named after the category so a class can
/// have several. A provider's generated startup adds the category unless
/// `addedAtStartup` is false, for method sets installed into chosen classes.
@attached(member, names: arbitrary)
public macro ObjCCategory(_ categoryName: String, addedAtStartup: Bool = true) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCCategoryMacro")

/// Exports a type's `static let` constants as Objective-C data symbols named
/// after them: `static let NSCocoaErrorDomain = "NSCocoaErrorDomain"` becomes
/// `NSString *const NSCocoaErrorDomain`. A string literal is an NSString, the
/// name of another constant the same object, and any other expression of
/// type UnsafeMutableRawPointer? is evaluated at export time. Generates the
/// ObjCConstantTable conformance and `<name>Object` accessors.
@attached(member, names: named(objCConstants), arbitrary)
@attached(extension, conformances: ObjCConstantTable)
public macro ObjCConstants() =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCConstantsMacro")

/// Exports the function as a C function named `name` ("_CGRectMake"), as
/// @c(name) would, with Darwin's calling convention for floating point,
/// 64-bit integers and structures of them (their ObjCType and
/// ObjCResultType), and as perry_native_<name without its underscore>
/// unchanged, for other providers. On ppc the Darwin entry takes Darwin's
/// registers as they are (DarwinCMacro.ppcEntry), or past the registers is
/// perry_ppc_moved_<name>, with __darwin_types_<function> giving its type
/// encoding to the loader.
@attached(peer, names: prefixed(__darwin_), prefixed(__native_), prefixed(__darwin_types_))
public macro DarwinC(_ name: String) =
    #externalMacro(module: "PerryObjCMacros", type: "DarwinCMacro")

/// An instance method. With a body, the function implements the selector;
/// without one, calling it sends the message. The function's arguments are
/// the selector's. The implementation holds a reference to the receiver
/// while it runs, unless it `borrowsReceiver`, as retain and release do:
/// for a method an object's own -release calls, so that releasing that
/// reference doesn't call it again.
@attached(body)
public macro ObjCMethod(_ selector: String, types: String? = nil, borrowsReceiver: Bool = false) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCMethodMacro")

/// A class method: a static or class function. With a body it implements
/// the selector, and may take the receiving class as a first parameter of
/// type ObjCClass; without one, calling it sends the message to the class.
@attached(body)
public macro ObjCClassMethod(_ selector: String, types: String? = nil) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCMethodMacro")

/// A Swift protocol for an Objective-C protocol. Its requirements are
/// marked @ObjCRequired or @ObjCOptional with their selectors:
///
///     @ObjCProtocol("UISceneDelegate")
///     public protocol UISceneDelegate {
///         @ObjCOptional("sceneDidBecomeActive:")
///         func sceneDidBecomeActive(_ scene: UIScene)
///     }
///
/// Generates `AnyUISceneDelegate`, a class wrapping any conforming object
/// that sends each requirement's message, checking first that the object
/// implements an optional one; default implementations of the optional
/// requirements, which do nothing; and the protocol's registration, which
/// a provider's generated startup runs. An optional method that returns a
/// value returns an Optional, nil when the object does not implement it. A
/// protocol may refine one other @ObjCProtocol protocol.
@attached(peer, names: prefixed(Any))
@attached(extension, names: arbitrary)
public macro ObjCProtocol(_ protocolName: String) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCProtocolMacro")

/// A required method of an @ObjCProtocol protocol.
@attached(peer)
public macro ObjCRequired(_ selector: String, types: String? = nil) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCRequirementMacro")

/// An optional method of an @ObjCProtocol protocol.
@attached(peer)
public macro ObjCOptional(_ selector: String, types: String? = nil) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCRequirementMacro")

/// A property whose accessors send its getter (the property's name, or
/// `getter`) and setter (`setName:`, unless `readonly`). A static property
/// is a class property.
@attached(accessor)
public macro ObjCProperty(getter: String? = nil, readonly: Bool = false) =
    #externalMacro(module: "PerryObjCMacros", type: "ObjCPropertyMacro")

// MARK: - Type encodings

/// Method type encodings, as clang writes them: return type, frame size,
/// then each argument at its offset ("S24@0:8Q16", or on 32-bit Darwin
/// "S16@0:4Q8").
public enum ObjCTypeEncoding {
    private static func size<Value: ObjCValue>(_ type: Value.Type) -> Int {
        max(MemoryLayout<Value.ObjCType>.size, 4)
    }

    public static func method(returning result: (any ObjCValue.Type)?, arguments: [any ObjCValue.Type]) -> String {
        let word = MemoryLayout<UInt>.size
        var offset = 2 * word
        var encoded = "@0:\(word)"
        for argument in arguments {
            encoded += "\(argument.objCTypeEncoding)\(offset)"
            offset += size(argument)
        }
        return (result?.objCTypeEncoding ?? "v") + "\(offset)" + encoded
    }
}
