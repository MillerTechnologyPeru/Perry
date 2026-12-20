import PerryObjCInterop

private final class ResponderCommands: ObjectState {
    var commands: [UIKeyCommand] = []
    var userActivity: NSObject?
    var activityItemsConfiguration: NSObject?
}

/// UIResponder: the responder chain. A plain responder has no next
/// responder and does not become first responder.
@ObjCClass("UIResponder")
open class UIResponder: NSObject {
    private static let commandStates = StateTable<ResponderCommands>()
    @ObjCMethod("dealloc")
    final func deallocResponder() {
        UIResponder.commandStates.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIResponder.objCClass.pointer)
    }

    @ObjCMethod("addKeyCommand:")
    final func addKeyCommand(_ command: UIKeyCommand) {
        let state = UIResponder.commandStates[objcObject]
        if !state.commands.contains(where: { $0.objcObject == command.objcObject }) {
            state.commands.append(command)
        }
    }

    @ObjCMethod("removeKeyCommand:")
    final func removeKeyCommand(_ command: UIKeyCommand) {
        UIResponder.commandStates[objcObject].commands.removeAll { $0.objcObject == command.objcObject }
    }

    @ObjCMethod("keyCommands")
    final func keyCommands() -> NSObject? {
        let commands = UIResponder.commandStates[objcObject].commands
        return commands.isEmpty ? nil : NSMutableArray.of(commands)
    }

    @ObjCMethod("userActivity")
    final func userActivity() -> NSObject? { UIResponder.commandStates[objcObject].userActivity }

    @ObjCMethod("setUserActivity:")
    final func setUserActivity(_ activity: NSObject?) {
        UIResponder.commandStates[objcObject].userActivity = activity
    }

    @ObjCMethod("activityItemsConfiguration")
    final func activityItemsConfiguration() -> NSObject? {
        UIResponder.commandStates[objcObject].activityItemsConfiguration
    }

    @ObjCMethod("setActivityItemsConfiguration:")
    final func setActivityItemsConfiguration(_ configuration: NSObject?) {
        UIResponder.commandStates[objcObject].activityItemsConfiguration = configuration
    }

    // The system menu builder is already populated; responders may customize it.
    @ObjCMethod("buildMenuWithBuilder:")
    func buildResponderMenu(_ builder: PerryMainMenuBuilder) {}

    @ObjCMethod("validateCommand:")
    func validateResponderCommand(_ command: UICommand) {}

    @ObjCMethod("nextResponder")
    func nextResponder() -> NSObject? { nil }

    @ObjCMethod("canBecomeFirstResponder") func canBecomeFirstResponder() -> Bool { false }
    @ObjCMethod("becomeFirstResponder") func becomeFirstResponder() -> Bool { false }
    @ObjCMethod("canResignFirstResponder") func canResignFirstResponder() -> Bool { true }
    @ObjCMethod("resignFirstResponder") func resignFirstResponder() -> Bool { true }
    @ObjCMethod("isFirstResponder") func isFirstResponder() -> Bool { false }
    /// The keyboard and its accessory are the system's here, so there is nothing to reload.
    @ObjCMethod("reloadInputViews") func reloadInputViews() {}
    /// There is no undo here: apps that clear a field's undo stack message nil.
    @ObjCMethod("undoManager") func undoManager() -> NSObject? { nil }

    // UIResponderStandardEditActions, which responders that edit override.
    @ObjCMethod("selectAll:") func selectAll(_ sender: NSObject?) {}
    @ObjCMethod("select:") func select(_ sender: NSObject?) {}
    @ObjCMethod("copy:") func copy(_ sender: NSObject?) {}
    @ObjCMethod("cut:") func cut(_ sender: NSObject?) {}
    @ObjCMethod("paste:") func paste(_ sender: NSObject?) {}
    @ObjCMethod("delete:") func delete(_ sender: NSObject?) {}
}
