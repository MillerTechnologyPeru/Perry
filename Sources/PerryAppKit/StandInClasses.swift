import Glibc
import CPerryGeometry
import PerryObjCInterop

// Classes Perry has no implementation of, registered as plain subclasses of
// the nearest class it has, so a program that looks them up by name finds
// them: AppKit controls and controllers not written yet, one of AppKit's
// private cells, and the views and controllers of frameworks there is no
// provider for (AddressBook, Automator, DiscRecording, ImageKit, OSAKit,
// Quartz Composer, QTKit). Xcode 4's Interface Builder looks up
// every class it integrates when it starts, and stops at a missing one.
// A stand-in does what its superclass does: a token field is a text field.

enum StandInClasses {
    /// Each class, after its superclass where that is a stand-in too.
    static let classes: [(name: String, superclass: String)] = [
        // AppKit.
        ("NSToolTipManager", "NSObject"),
        ("NSThemeFrame", "NSView"), ("NSTitledFrame", "NSThemeFrame"),
        ("NSThemeDocumentButton", "NSButton"), ("NSDrawerWindow", "NSWindow"),
        ("NSComboBoxWindow", "NSWindow"), ("NSTextViewCompletionController", "NSObject"),
        ("NSCarbonMenuImpl", "NSObject"), ("NSCGSContext", "NSGraphicsContext"),
        ("NSColorScaleSliderCell", "NSSliderCell"),
        ("NSStepperCell", "NSActionCell"),
        ("NSTokenField", "NSTextField"), ("NSTokenFieldCell", "NSTextFieldCell"),
        ("NSForm", "NSMatrix"), ("NSCollectionViewItem", "NSViewController"),
        ("NSRuleEditor", "NSControl"), ("NSPredicateEditor", "NSRuleEditor"), ("NSPredicateEditorRowTemplate", "NSObject"),
        ("NSRuleEditorViewSlice", "NSView"), ("NSRuleEditorViewSliceRow", "NSRuleEditorViewSlice"),
        ("NSMenuItemCell", "NSButtonCell"), ("NSToolbarSeparatorItem", "NSToolbarItem"),
        ("NSDictionaryController", "NSArrayController"), ("NSPageController", "NSViewController"), ("NSTextFinder", "NSObject"),
        // AddressBook.
        ("ABPeoplePickerView", "NSView"), ("ABPersonView", "NSView"),
        // Automator.
        ("AMGroupBox", "NSBox"), ("AMPopUpButton", "NSPopUpButton"), ("AMPathPopUpButton", "NSPopUpButton"),
        ("_AMVariablePopUpButton", "NSPopUpButton"), ("_AMVariablePopUpButtonCell", "NSPopUpButtonCell"),
        ("AMTokenField", "NSTokenField"), ("AMTokenFieldCell", "NSTokenFieldCell"),
        ("AMWorkflowController", "NSController"), ("AMWorkflowView", "NSView"),
        // DiscRecording.
        ("DRMSFFormatter", "NSFormatter"),
        // ImageKit.
        ("IKCameraDeviceView", "NSView"), ("IKDeviceBrowserView", "NSView"), ("IKImageBrowserView", "NSView"),
        ("IKImageView", "NSView"), ("IKScannerDeviceView", "NSView"),
        // OSAKit.
        ("OSAScriptController", "NSController"), ("OSAScriptView", "NSTextView"), ("OSASplitView", "NSSplitView"),
        ("OSADictionaryController", "NSObject"), ("OSADictionaryView", "NSView"), ("OSAImageTextCell", "NSTextFieldCell"),
        // Quartz Composer.
        ("QCView", "NSView"), ("QCPatchController", "NSObjectController"), ("QCCompositionParameterView", "NSView"),
        ("QCCompositionPickerView", "NSView"), ("QCPatchParametersView", "NSView"), ("QCPatchEditorView", "NSView"),
        ("QCPatchBrowserView", "NSView"), ("GFGraphEditorView", "NSView"), ("GFGraphBrowserView", "NSView"),
        // QTKit.
        ("QTMovieView", "NSView"), ("QTCaptureView", "NSView"),
        // A nib's stand-in for a class Interface Builder swapped in by name,
        // which Perry's nib loader reads itself.
        ("NSClassSwapper", "NSObject"),
    ]

    /// Methods stand-ins answer, that a program looks up on them (Interface
    /// Builder swizzles them): -initWithCoder: answers the object, the
    /// others nothing.
    static let methods: [(cls: String, selector: String, types: String)] = [
        ("NSClassSwapper", "initWithCoder:", "@24@0:8@16"),
        ("NSPredicateEditor", "_forceUseDelegate", "c16@0:8"),
    ]

    private static let returnsSelf: @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? = { object, _, _ in object }
    private static let returnsZero: @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Int = { _, _ in 0 }

    nonisolated(unsafe) private static var registered = false

    /// A stand-in's class or metaclass, for an image that imports it from
    /// AppKit (Interface Builder swizzles NSClassSwapper's -initWithCoder:
    /// through its class reference).
    static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        let metaclassPrefix = "_OBJC_METACLASS_$_", classPrefix = "_OBJC_CLASS_$_"
        let isMeta = name.hasPrefix(metaclassPrefix)
        guard isMeta || name.hasPrefix(classPrefix) else { return nil }
        let className = String(name.dropFirst(isMeta ? metaclassPrefix.count : classPrefix.count))
        guard classes.contains(where: { $0.name == className }) else { return nil }
        // ProKit subclasses some of these classes before provider startup.
        // Bind its superclass pointers to the storage we initialize below.
        if !ObjCRuntime.isInstalled {
            guard className != "QTMovieView", className != "QTCaptureView" else { return nil }
            ObjCClassExports.shared.register([className])
            return ObjCClassExports.shared.symbol(name)
        }
        register()
        guard let cls = ObjCRuntime.functions.getClass(className) else { return nil }
        return isMeta ? ObjCRuntime.functions.objectGetClass(cls) : cls
    }

    private static func isDefinedInQTKit(_ name: String) -> Bool {
        guard name == "QTMovieView" || name == "QTCaptureView" else { return false }
        let library = "/System/Library/Frameworks/QTKit.framework/Versions/A/QTKit"
        // AppKit starts before the Objective-C metadata of the mapped framework
        // is registered. A stand-in registered now would hide its real class.
        return Symbols.symbol(library, "_OBJC_CLASS_$_" + name) != nil ||
            Symbols.symbol(library, ".objc_class_name_" + name) != nil
    }

    // The first caller may be a subclass that provides its own theme.
    private static let toolTipLock = RecursiveLock()
    nonisolated(unsafe) private static var toolTipManager: UnsafeMutableRawPointer?
    private static let sharedToolTipManager: @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> UnsafeMutableRawPointer? = { cls, _ in
        toolTipLock.withLock {
            if toolTipManager == nil { toolTipManager = Send.object(cls, "new") }
            return toolTipManager
        }
    }

    // Some SwiftUI runtimes ship RenderBox without a display-list animation
    // engine. SwiftUI discards the old list immediately for a zero duration,
    // leaving the destination to its ordinary renderer. Never replace an
    // implementation provided by the framework.
    static func registerDisplayListFallbacks() {
        let runtime = ObjCRuntime.functions
        guard let animation = runtime.getClass("RBAnimation"),
              let interpolator = runtime.getClass("RBDisplayListInterpolator"),
              let meta = runtime.objectGetClass(interpolator),
              !Send.responds(interpolator, "newInterpolatorWithFrom:to:options:") else { return }
        let bezier: @convention(c) (Send.Object, Send.Selector, Double, CGPoint, CGPoint) -> Void = { object, _, _, _, _ in
            Send.void(object, "removeAll")
        }
        let make: @convention(c) (Send.Object, Send.Selector, Send.Object?, Send.Object?, Send.Object?) -> Send.Object? = {
            cls, _, from, to, options in
            guard let instance = Send.object(cls, "alloc") else { return nil }
            if Send.responds(instance, "initWithFrom:to:options:") {
                return Send.object(instance, "initWithFrom:to:options:", from, to, options)
            }
            // A default interpolator has no active interval.
            return Send.object(instance, "init")
        }
        let types = "v@:d" + CGPoint.objCTypeEncoding + CGPoint.objCTypeEncoding
        _ = runtime.addMethod(animation, runtime.registerSelector("addBezierDuration:controlPoint1:controlPoint2:"),
                              unsafeBitCast(bezier, to: UnsafeRawPointer.self), UnsafePointer(strdup(types)!))
        _ = runtime.addMethod(meta, runtime.registerSelector("newInterpolatorWithFrom:to:options:"),
                              unsafeBitCast(make, to: UnsafeRawPointer.self), "@@:@@@")
    }

    /// Registers each class no image or provider defines, once.
    static func register() {
        guard !registered else { return }
        registered = true
        let functions = ObjCRuntime.functions
        for (name, superclass) in classes {
            guard functions.getClass(name) == nil, !isDefinedInQTKit(name),
                  let parent = functions.getClass(superclass) else { continue }
            let created = name.withCString { pointer in
                if let (cls, meta) = ObjCClassExports.shared.storage(for: name) {
                    return functions.initializeClassPair(parent, pointer, cls, meta)
                }
                return functions.allocateClassPair(parent, pointer, 0)
            }
            guard let cls = created else { continue }
            if name == "NSToolTipManager", let meta = functions.objectGetClass(cls) {
                _ = functions.addMethod(meta, functions.registerSelector("sharedToolTipManager"),
                                        unsafeBitCast(sharedToolTipManager, to: UnsafeRawPointer.self), "@@:")
            }
            functions.registerClassPair(cls)
        }
        for (name, selector, types) in methods {
            guard let cls = functions.getClass(name) else { continue }
            let imp = types.hasPrefix("@24") ? unsafeBitCast(returnsSelf, to: UnsafeRawPointer.self) : unsafeBitCast(returnsZero, to: UnsafeRawPointer.self)
            _ = functions.addMethod(cls, functions.registerSelector(selector), imp, types)
        }
    }
}
