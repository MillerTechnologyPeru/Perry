import PerryObjCInterop

// Legacy preference panes subclass these AppKit classes directly.
@ObjCClass("NSPreferences")
open class NSPreferences: NSObject {}

@ObjCClass("NSPreferencesModule")
open class NSPreferencesModule: NSObject {}
