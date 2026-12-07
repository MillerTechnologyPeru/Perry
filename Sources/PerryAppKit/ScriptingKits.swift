import PerryObjCInterop

// OSAKit's and AppleScriptKit's names that Xcode 2.5's AppleScript Studio
// plug-ins and palette bind. There is no AppleScript engine here, so the
// classes do nothing: they let the plug-ins load. The loader gives both
// frameworks to this provider.

@ObjCClass("OSADictionary") open class OSADictionary: NSObject {}
@ObjCClass("OSAEventHandlerElement") open class OSAEventHandlerElement: NSObject {}
@ObjCClass("OSAGlobalElement") open class OSAGlobalElement: NSObject {}
@ObjCClass("OSAHandlerElement") open class OSAHandlerElement: NSObject {}
@ObjCClass("OSALongCommentElement") open class OSALongCommentElement: NSObject {}
@ObjCClass("OSAPropertyElement") open class OSAPropertyElement: NSObject {}
@ObjCClass("OSAScriptAssistantDataSource") open class OSAScriptAssistantDataSource: NSObject {}
@ObjCClass("OSAScriptElement") open class OSAScriptElement: NSObject {}
@ObjCClass("OSAScriptGenerator") open class OSAScriptGenerator: NSObject {}
@ObjCClass("OSAScriptObjectElement") open class OSAScriptObjectElement: NSObject {}
@ObjCClass("OSATerminologyManager") open class OSATerminologyManager: NSObject {}
@ObjCClass("OSATextElement") open class OSATextElement: NSObject {}

@ObjCClass("ASKDataSource") open class ASKDataSource: NSObject {}
@ObjCClass("ASKEventHandlerRegistry") open class ASKEventHandlerRegistry: NSObject {}
@ObjCClass("ASKNibConnector") open class ASKNibConnector: NSObject {}
@ObjCClass("ASKNibObjectInfo") open class ASKNibObjectInfo: NSObject {}
@ObjCClass("ASKNibObjectInfoManager") open class ASKNibObjectInfoManager: NSObject {}
@ObjCClass("ASKScript") open class ASKScript: NSObject {}
@ObjCClass("ASKScriptParser") open class ASKScriptParser: NSObject {}
@ObjCClass("ASKTargetActionEventHandlerImplementor")
open class ASKTargetActionEventHandlerImplementor: NSObject {}

@ObjCConstants
enum ScriptingKitNames {
    static let OSAScriptErrorMessage = "OSAScriptErrorMessage"
    static let OSAScriptErrorRange = "OSAScriptErrorRange"
    static let OSAStorageScriptType = "scpt"
}
