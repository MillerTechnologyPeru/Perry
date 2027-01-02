import CPerryGeometry
import Glibc
import PerryObjCInterop

// NSApplication: the one application, its delegate, and the event loop.
// -run finishes launching and then takes events with
// -nextEventMatchingMask:untilDate:inMode:dequeue: and sends them with
// -sendEvent:, as AppKit's does, so an app that overrides either, or runs
// its own loop with them, works the same. Waiting for an event runs the
// main run loop (timers, the main queue, performs) and draws the windows.

/// The host application has a Catalyst bridge delegate only when one has
/// been installed to provide AppKit windows for UIKit windows.
@c(_UINSSharedApplicationDelegate)
public func UINSSharedApplicationDelegate() -> UnsafeMutableRawPointer? {
    guard let delegate = App.shared?.appDelegate(), delegate.responds(to: "hostWindowForUIWindow:") else { return nil }
    return delegate.objcObject
}

/// An optional user-defaults override of the Catalyst UI scale factor.
@c(_UINSDefaultsScaleFactor)
public func UINSDefaultsScaleFactor() -> UnsafeMutableRawPointer? {
    let defaults = Send.object(Classes.named("NSUserDefaults")?.pointer, "standardUserDefaults")
    let key = "iOSMacScaleFactor".objCReturnValue()
    guard let value = Send.object(defaults, "objectForKey:", key),
          NSObject.objCInstance(value, ownership: .retain).responds(to: "doubleValue") else { return nil }
    return NSNumber.make(double: Send.double(value, "doubleValue")).objCReturnValue()
}

/// An optional user-defaults override of the application's declared idiom.
@c(_UINSDefaultsUserInterfaceIdiomMac)
public func UINSDefaultsUserInterfaceIdiomMac() -> UnsafeMutableRawPointer? {
    let defaults = Send.object(Classes.named("NSUserDefaults")?.pointer, "standardUserDefaults")
    let key = "UIUserInterfaceIdiomMac".objCReturnValue()
    guard Send.object(defaults, "objectForKey:", key) != nil else { return nil }
    return NSNumber.make(bool: Send.bool(defaults, "boolForKey:", key)).objCReturnValue()
}

@ObjCClass("NSApplication")
open class NSApplication: NSResponder {
    /// Not retained, as AppKit's.
    var delegateObject: UnsafeMutableRawPointer?
    var running = false
    var launched = false
    var activationPending = false
    var active = false
    var hidden = false
    var activationPolicy = 0
    var presentationOptions: UInt = 0
    var mainMenu: NSObject?
    var windowsMenu: NSObject?
    var servicesMenu: NSObject?
    /// The object that answers the Services menu's requests, which nothing
    /// sends here: kept for -servicesProvider (Bean sets it at launch).
    var servicesProvider: NSObject?
    var helpMenu: NSObject?
    var applicationIconImage: NSObject?
    var appearance: NSObject?
    var currentEvent: NSEvent?
    /// Events taken from SDL and posted, waiting to be asked for.
    var queue: [NSEvent] = []
    var modalWindow: NSWindow?
    var modalResponse = 0
    private var terminationPending = false
    /// The delegate is being asked to save, not to quit: a reply that says
    /// it may terminate doesn't.
    private var savingInBackground = false

    /// AppKit's -init sets NSApp, so a subclass's own -init makes the one
    /// application too.
    @ObjCMethod("init")
    public required init() {
        super.init()
        if App.shared == nil { App.shared = self }
    }

    static func wrap(_ object: UnsafeMutableRawPointer) -> NSApplication { NSApplication.objCInstance(object, ownership: .retain) }

    /// The application, made from the class asked the first time.
    @ObjCClassMethod("sharedApplication")
    static func sharedApplication(_ cls: ObjCClass) -> NSApplication? {
        if let shared = App.shared { return shared }
        let made = cls.object.allocated().initialized()
        guard App.shared?.objcObject == made.objcObject else {
            App.shared = made.as(NSApplication.self)
            return App.shared
        }
        return App.shared
    }

    // MARK: Delegate

    @ObjCMethod("delegate") func appDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { delegateObject = delegate?.objcObject }

    @ObjCMethod("servicesProvider") func appServicesProvider() -> NSObject? { servicesProvider }
    @ObjCMethod("setServicesProvider:") func setServicesProvider(_ provider: NSObject?) { servicesProvider = provider }

    @ObjCMethod("reportException:")
    func reportException(_ exception: NSObject?) {
        guard let exception else { return }
        let name = Send.object(exception.objcObject, "name").map { NSObject($0).stringValue } ?? "NSException"
        let reason = Send.object(exception.objcObject, "reason").map { NSObject($0).stringValue }
        appKitWarning(reason.map { "\(name): \($0)" } ?? name)
    }

    /// Tells the delegate, then posts the notification.
    func notify(_ selector: String, _ name: String, userInfo: NSObject? = nil) {
        let notification = NSNotification.make(name: name, object: self, userInfo: userInfo)
        if Send.responds(delegateObject, selector) { Send.void(delegateObject, selector, notification.objcObject) }
        NSNotificationCenter.defaultCenter().post(notification)
    }

    // MARK: Launching and running

    @ObjCMethod("isLaunchedForTesting")
    func isLaunchedForTesting() -> Bool {
        guard let controller = Classes.named("NSApplicationTestingController") else { return false }
        return Send.object(controller.pointer, "sharedTestingController") != nil
    }

    @ObjCMethod("finishLaunching")
    func finishLaunching() {
        guard !launched else { return }
        launched = true
        // Already running, and asked forward: this launch is done.
        if DockTile.handsOver { exit(0) }
        // Mapped SwiftUI classes are registered by now, after provider startup.
        StandInClasses.registerDisplayListFallbacks()
        Signals.install()
        RunLoop.prepareApplicationModes()
        // The desktop's appearance, and with it AppleInterfaceStyle, before
        // the delegate looks: the first window needs it anyway.
        _ = Appearances.desktop
        // Before a window shows: a dock looks for the entry as it does.
        DesktopEntryFile.write()
        // AppKit's handler for the event an app launches with takes the place
        // of one installed before now. One the app installs as it finishes
        // launching takes the place of AppKit's: iTunes 12 shows its window
        // in it. It's called before the launch is done.
        let launchEvent = LaunchEvent()
        notify("applicationWillFinishLaunching:", Constants.NSApplicationWillFinishLaunchingNotification)
        let opened = launchEvent.sendToNewHandler()
        let info = NSMutableDictionary.empty()
        info.set(NSNumber.make(bool: true), forKey: Constants.NSApplicationLaunchIsDefaultLaunchKey)
        notify("applicationDidFinishLaunching:", Constants.NSApplicationDidFinishLaunchingNotification, userInfo: info)
        if !opened { NSDocumentController.openAtLaunch(delegate: delegateObject) }
        // Activation is an event, delivered when the program next asks for
        // one: a game with its own loop finishes launching, then sets up.
        activationPending = true
    }

    /// With PERRY_APPKIT_TYPE set, its text is typed into the key window
    /// four seconds after launch, a key at a time ("\\n" is Return), to try
    /// an app's text input without a keyboard.
    @ObjCMethod("_perryTypeScriptedText")
    func typeScriptedText() {
        guard let text = getenv("PERRY_APPKIT_TYPE").map({ String(cString: $0) }) else { return }
        type(text)
    }

    /// Types `text` into the key window, a key at a time; AppKit's arrow
    /// key characters (U+F700 to U+F703) press the arrow keys.
    private func type(_ text: String) {
        let window = Windows.key ?? Windows.all.last { $0.visible }
        let arrows: [Character: UInt16] = ["\u{F700}": 0x7E, "\u{F701}": 0x7D, "\u{F702}": 0x7B, "\u{F703}": 0x7C]
        for character in text.replacingEscapes() {
            let (keyCode, characters): (UInt16, String) = character == "\n" ? (0x24, "\r") : character == "\t" ? (0x30, "\t")
                : arrows[character].map { ($0, String(character)) } ?? (0, String(character))
            // Arrow keys are function keys on the numeric pad, to AppKit.
            let flags: UInt = arrows[character] != nil ? 1 << 23 | 1 << 21 : 0
            guard let event = NSEvent.keyEvent(type: EventType.keyDown.rawValue, location: .zero, modifierFlags: flags, timestamp: Clock.now,
                                               windowNumber: window?.windowNumber ?? 0, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode) else { continue }
            Send.void(objcObject, "sendEvent:", event.objcObject)
            // As the run loop does after each event: Xcode's wizard enables
            // its Finish button from -update, once the name has been typed.
            Send.void(objcObject, "updateWindows")
        }
    }

    /// With PERRY_APPKIT_CLICKS set to "x,y;x,y…", clicks at those points
    /// of the first window shown (from its top left; the next one shown, once
    /// it closes), six seconds after launch and then each two seconds after
    /// the one before was handled (so a busy app doesn't get them at once),
    /// go to the window on top there: to try menus and controls without a mouse.
    /// An entry "s:x,y,dy" scrolls there instead, dy wheel lines (up
    /// positive), as a mouse wheel's notches; "m:Title" chooses the main
    /// menu's item of that title, wherever its menu is; "t:text" types the
    /// text into the key window ("\\n" is Return); "k:x,y" clicks at that
    /// point of the key window, wherever it is on the screen.
    nonisolated(unsafe) private static var scriptedClicks: [(point: CGPoint, scroll: CGFloat?, menuItem: String?, text: String?, key: Bool)]? = getenv("PERRY_APPKIT_CLICKS").map { value in
        String(cString: value).split(separator: ";").compactMap { entry in
            if entry.hasPrefix("m:") { return (.zero, nil, String(entry.dropFirst(2)), nil, false) }
            if entry.hasPrefix("t:") { return (.zero, nil, nil, String(entry.dropFirst(2)), false) }
            let scrolls = entry.hasPrefix("s:"), key = entry.hasPrefix("k:")
            let numbers = entry.dropFirst(scrolls || key ? 2 : 0).split(separator: ",").compactMap { Double($0.filter { $0 != " " }).map { CGFloat($0) } }
            if scrolls { return numbers.count == 3 ? (CGPoint(x: numbers[0], y: numbers[1]), CGFloat(numbers[2]), nil, nil, false) : nil }
            return numbers.count == 2 ? (CGPoint(x: numbers[0], y: numbers[1]), nil, nil, nil, key) : nil
        }
    }

    /// The item titled `title` in `menu` or its submenus.
    private static func menuItem(titled title: String, in menu: NSMenu?) -> NSMenuItem? {
        // An item that acts comes before a menu of the same title (Xcode's
        // Build menu has a Build item).
        var menuOfTitle: NSMenuItem?
        for item in menu?.items ?? [] {
            if item.title == title {
                if item.submenu == nil { return item }
                menuOfTitle = menuOfTitle ?? item
            }
            if let found = menuItem(titled: title, in: item.submenu), found.submenu == nil { return found }
        }
        return menuOfTitle
    }
    nonisolated(unsafe) private static var clickWindow: NSWindow?

    @ObjCMethod("_perryScriptedClick")
    func scriptedClick() {
        guard var clicks = NSApplication.scriptedClicks, !clicks.isEmpty else { return }
        let (point, scroll, title, text, inKeyWindow) = clicks.removeFirst()
        NSApplication.scriptedClicks = clicks
        if !clicks.isEmpty { scheduleScriptedClick(after: 2) }
        if let text {
            Trace.log("scripted typing of \(text)")
            type(text)
            return
        }
        if let title {
            guard let item = NSApplication.menuItem(titled: title, in: mainMenu?.as(NSMenu.self)) else {
                Trace.log("scripted menu item \(title): none")
                return
            }
            MenuTracking.perform(item)
            return
        }
        if inKeyWindow, let key = Windows.key {
            let local = CGPoint(x: point.x, y: key.frame.height - point.y)
            Trace.log("scripted click at \(point) of key window \(key.windowNumber), at \(local)")
            for type in [EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent(type, window: key, location: local)
                event.clickCount = 1
                queue.append(event)
            }
            return
        }
        if NSApplication.clickWindow?.visible != true { NSApplication.clickWindow = Windows.all.first { $0.visible } }
        if let base = NSApplication.clickWindow {
            let screen = CGPoint(x: base.frame.minX + point.x, y: base.frame.maxY - point.y)
            let target = Windows.all.last { $0.visible && $0.frame.contains(screen) } ?? base
            let local = CGPoint(x: screen.x - target.frame.minX, y: screen.y - target.frame.minY)
            if let scroll {
                Trace.log("scripted scroll of \(scroll) at \(point) in window \(target.windowNumber)")
                let event = NSEvent(.scrollWheel, window: target, location: local)
                (event.deltaY, event.scrollingDeltaY) = (scroll, scroll)
                queue.append(event)
                return
            }
            Trace.log("scripted click at \(point) of window \(base.windowNumber) in window \(target.windowNumber), at \(local)")
            for type in [EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent(type, window: target, location: local)
                event.clickCount = 1
                queue.append(event)
            }
        }
    }

    /// In the default and the modal panel modes, so that the next click or
    /// text comes while a modal window or an assistant's loop is running
    /// too, as it would from a person.
    private func scheduleScriptedClick(after delay: Double) {
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, Double, UnsafeMutableRawPointer?) -> Void
        let modes: [UnsafeMutableRawPointer?] = ["kCFRunLoopDefaultMode".objCArgument(), Constants.NSModalPanelRunLoopMode.objCArgument()]
        typealias Make = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafePointer<UnsafeMutableRawPointer?>, UInt) -> UnsafeMutableRawPointer?
        guard let arrayClass = Classes.named("NSArray"),
              let array = unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(arrayClass.pointer, ObjCRuntime.selector("arrayWithObjects:count:"),
                                                                            modes, UInt(modes.count)) else {
            typealias Plain = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, Double) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: Plain.self)(objcObject, ObjCRuntime.selector("performSelector:withObject:afterDelay:"),
                                                               ObjCRuntime.selector("_perryScriptedClick"), nil, delay)
            return
        }
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("performSelector:withObject:afterDelay:inModes:"),
                                                       ObjCRuntime.selector("_perryScriptedClick"), nil, delay, array)
    }

    /// Work for the main run loop in the default, modal panel and event
    /// tracking modes. Unlike the main queue's, it runs while a block on the
    /// main queue waits in a modal loop, as -terminate: from a signal does.
    nonisolated(unsafe) private static var performs: [() -> Void] = []

    /// Runs `body` on the main thread from the run loop, once the caller has
    /// gone on.
    static func perform(_ body: @escaping () -> Void) {
        guard Dispatch.isMainThread else { return Dispatch.onMain { perform(body) } }
        performs.append(body)
        guard performs.count == 1, let app = App.shared else { return }
        schedule("_perryRunPerforms", on: app.objcObject, after: 0)
    }

    /// Sends a message without arguments later, in the modes above.
    static func schedule(_ selector: String, on object: UnsafeMutableRawPointer, after delay: Double) {
        let modes = [Constants.NSModalPanelRunLoopMode, Constants.NSEventTrackingRunLoopMode].map { $0.objCArgument() }
            + ["kCFRunLoopDefaultMode".objCArgument()]
        typealias Make = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafePointer<UnsafeMutableRawPointer?>, UInt) -> UnsafeMutableRawPointer?
        typealias Schedule = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, Double,
                                             UnsafeMutableRawPointer?) -> Void
        guard let arrayClass = Classes.named("NSArray"),
              let array = unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(arrayClass.pointer, ObjCRuntime.selector("arrayWithObjects:count:"),
                                                                            modes, UInt(modes.count)) else { return }
        unsafeBitCast(ObjCRuntime.msgSend, to: Schedule.self)(object, ObjCRuntime.selector("performSelector:withObject:afterDelay:inModes:"),
                                                              ObjCRuntime.selector(selector), nil, delay, array)
    }

    @ObjCMethod("_perryRunPerforms")
    func runPerforms() {
        let work = Self.performs
        Self.performs = []
        for body in work { body() }
    }

    @ObjCMethod("run")
    func run() {
        // Launch delegates consult isRunning and may stop the loop before its first event.
        running = true
        Send.void(objcObject, "finishLaunching")
        if NSApplication.scriptedClicks?.isEmpty == false { scheduleScriptedClick(after: 6) }
        if getenv("PERRY_APPKIT_TYPE") != nil {
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, Double) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("performSelector:withObject:afterDelay:"),
                                                           ObjCRuntime.selector("_perryTypeScriptedText"), nil, 4)
        }
        // Held for the loop: an autoreleased string would go with whichever
        // pool outside it is drained first.
        let mode = NSObject.string("kCFRunLoopDefaultMode")
        let future = NSDate.distantFuture()
        while running {
            ObjCRuntime.autoreleasepool {
                if let event = Send.nextEvent(objcObject, mask: UInt64.max, until: future.objcObject, mode: mode.objcObject, dequeue: true) {
                    Send.void(objcObject, "sendEvent:", event)
                }
                Send.void(objcObject, "updateWindows")
            }
        }
    }

    @ObjCMethod("isRunning") func isRunning() -> Bool { running }

    /// Stops -run after the event being handled, as AppKit's does: an
    /// event is posted so a loop waiting for one wakes.
    @ObjCMethod("stop:")
    func stop(_ sender: NSObject?) {
        running = false
        queue.append(NSEvent(.applicationDefined, window: nil, location: .zero))
    }

    /// Shows an error in an alert; no recovery is attempted.
    @ObjCMethod("presentError:")
    override func presentError(_ error: NSObject?) -> Bool {
        _ = NSAlert.alert(error: error).runModal()
        return false
    }

    /// A deferred reply uses the modal run loop while the delegate finishes.
    @ObjCMethod("terminate:")
    func terminate(_ sender: NSObject?) {
        guard !terminationPending else { return }
        let selector = "preventsApplicationTerminationWhenModal"
        if Send.bool(modalWindow?.objcObject, selector) || Sheets.sheets.contains(where: { Send.bool($0.sheet.objcObject, selector) }) { return }
        terminationPending = true
        switch Send.reply(delegateObject, "applicationShouldTerminate:", objcObject) {
        case 0:
            terminationPending = false
        case 2:
            let mode = NSObject.string(Constants.NSModalPanelRunLoopMode)
            while terminationPending {
                ObjCRuntime.autoreleasepool {
                    let deadline = NSDate.make(timeIntervalSinceReferenceDate: Clock.absolute + 0.01)
                    if let event = Send.nextEvent(objcObject, mask: UInt64.max, until: deadline.objcObject,
                                                  mode: mode.objcObject, dequeue: true) {
                        Send.void(objcObject, "sendEvent:", event)
                    }
                }
            }
        default:
            end()
        }
    }

    /// A delegate's answer to -application:openFiles: or -printFiles:,
    /// which nothing here waits for.
    @ObjCMethod("replyToOpenOrPrint:") func replyToOpenOrPrint(_ reply: Int) {}

    @ObjCMethod("replyToApplicationShouldTerminate:")
    func reply(toApplicationShouldTerminate shouldTerminate: Bool) {
        guard Dispatch.isMainThread else {
            Dispatch.onMain { self.reply(toApplicationShouldTerminate: shouldTerminate) }
            return
        }
        if shouldTerminate && !savingInBackground { end() }
        terminationPending = false
        savingInBackground = false
    }

    #if os(Android)
    /// Android stops an app in the background and may end it without a word,
    /// so what a Mac app saves as it quits (TextMate's list of open
    /// documents) is saved as the app goes to the background: the delegate
    /// is asked whether it may terminate, and its answer is not acted on.
    func saveStateInBackground() {
        guard !terminationPending, launched else { return }
        let selector = "preventsApplicationTerminationWhenModal"
        if Send.bool(modalWindow?.objcObject, selector) || Sheets.sheets.contains(where: { Send.bool($0.sheet.objcObject, selector) }) { return }
        guard delegateObject != nil else { return }
        terminationPending = true
        savingInBackground = true
        // A deferred answer (NSTerminateLater) is ignored when it comes.
        if Send.reply(delegateObject, "applicationShouldTerminate:", objcObject) != 2 {
            terminationPending = false
            savingInBackground = false
        }
    }
    #endif

    func end() -> Never {
        notify("applicationWillTerminate:", Constants.NSApplicationWillTerminateNotification)
        DesktopMenus.stop()
        exit(0)
    }

    // MARK: Events

    /// Carbon queue inspection must not run timers or flush windows. Key
    /// repeats have a distinct Carbon kind, so match them separately.
    @ObjCMethod("_perryPeekEventMatchingMask:repeatMask:")
    func peekEvent(matching mask: UInt, repeatMask: UInt) -> NSEvent? {
        Events.pump()
        return queue.first { event in
            let wanted = event.type == .keyDown && event.isARepeat ? repeatMask : mask
            return event.type.mask & UInt64(wanted) != 0
        }
    }

    /// The next event matching `mask`, from those posted and SDL's, waiting
    /// until `date` (nil: not at all) while running the run loop and
    /// drawing the windows.
    @ObjCMethod("nextEventMatchingMask:untilDate:inMode:dequeue:")
    func nextEvent(matching wordMask: UInt, until date: NSObject?, inMode mode: NSObject?, dequeue: Bool) -> NSEvent? {
        let mask = NSEvent.mask(fromWord: wordMask)
        let deadline = date.map { $0.sendTimeIntervalSinceReferenceDate() } ?? -Double.infinity
        if activationPending {
            activationPending = false
            activate(true)
            // The delegate has set up by now: its dock menu, if it has one.
            DockTile.announce()
            DockTile.refreshMenu()
        }
        var ranLoop = false
        while true {
            Events.pump()
            while let index = queue.firstIndex(where: { $0.type.mask & mask != 0 }) {
                let event = queue[index]
                if !dequeue { return event }
                queue.remove(at: index)
                currentEvent = event
                // Local monitors may change the event, or take it.
                guard let filtered = Monitors.filter(event) else { continue }
                return filtered == event.objcObject ? event : NSEvent.objCInstance(filtered, ownership: .retain)
            }
            Windows.drawIfNeeded()
            let remaining = deadline - Clock.absolute
            guard remaining > 0 else {
                // A date already past (programs that poll pass distantPast)
                // still has the run loop run once without waiting, as it is
                // on a Mac: timers due, sources ready and blocks queued are
                // handled, then events looked for again.
                if ranLoop { return nil }
                ranLoop = true
                RunLoop.run(for: 0, mode: mode)
                continue
            }
            ranLoop = true
            // Timers and the main queue, for a little while; a run loop with
            // nothing to run returns at once, so the wait is a short one for
            // the main queue to have work (threads waiting in dispatch_sync
            // for the main thread go on as soon as it's run).
            let start = Clock.now
            RunLoop.run(for: min(remaining, 0.004), mode: mode)
            if Clock.now - start < 0.001 { Dispatch.waitForMainQueue(min(remaining, 0.002)) }
        }
    }

    @ObjCMethod("discardEventsMatchingMask:beforeEvent:")
    func discardEvents(matching wordMask: UInt, before event: NSEvent?) {
        let mask = NSEvent.mask(fromWord: wordMask)
        Events.pump()
        let limit = event?.eventNumber ?? Int.max
        let before = queue.count
        queue.removeAll { $0.type.mask & mask != 0 && $0.eventNumber < limit }
        if queue.count != before { Trace.log("application: discarded \(before - queue.count) events") }
    }

    @ObjCMethod("postEvent:atStart:")
    func postEvent(_ event: NSEvent?, atStart: Bool) {
        guard let event else { return }
        if atStart { queue.insert(event, at: 0) } else { queue.append(event) }
    }

    /// Sends an event to its window, or key events to the key window.
    @ObjCMethod("sendEvent:")
    func sendEvent(_ eventObject: NSObject?) {
        guard let event = eventObject?.as(NSEvent.self) else { return }
        currentEvent = event
        // A modal panel can have desktop focus while the parent still
        // holds AppKit key status. Honor keys addressed to that panel.
        if event.type.isKey, let modalWindow, modalWindow.visible,
           event.window === modalWindow, Windows.key !== modalWindow,
           Send.bool(modalWindow.objcObject, "canBecomeKeyWindow") {
            Send.void(modalWindow.objcObject, "makeKeyWindow")
        }
        let window = event.type.isKey ? (Windows.key ?? event.window) : (event.window ?? Windows.key)
        guard let window else { return }
        if event.type == .leftMouseDown {
            Trace.log("application: mouse down for window \(window.windowNumber)")
            // A dialog can already have desktop focus when its owner takes
            // key status back. A click then has no new SDL focus event.
            if Windows.key !== window, window.styleMask & 1 != 0,
               modalWindow == nil || modalWindow === window,
               Sheets.attached(to: window)?.visible != true,
               Send.bool(window.objcObject, "canBecomeKeyWindow") {
                Send.void(window.objcObject, "makeKeyWindow")
            }
        }
        Send.void(window.objcObject, "sendEvent:", event.objcObject)
    }

    @ObjCMethod("currentEvent") func appCurrentEvent() -> NSEvent? { currentEvent }
    /// After each event, each shown window's -update, between the
    /// application's will- and did-update notifications.
    @ObjCMethod("updateWindows")
    func updateWindows() {
        notify("applicationWillUpdate:", Constants.NSApplicationWillUpdateNotification)
        for window in Windows.all where window.visible { Send.void(window.objcObject, "update") }
        notify("applicationDidUpdate:", Constants.NSApplicationDidUpdateNotification)
    }
    @ObjCMethod("setWindowsNeedUpdate:") func setWindowsNeedUpdate(_ value: Bool) {}

    @ObjCMethod("sendAction:to:from:")
    func sendAction(_ action: ObjCSelector?, to target: NSObject?, from sender: NSObject?) -> Bool {
        guard let action else { return false }
        let name = action.name
        if let target {
            // Sent whether it says it responds or not, as AppKit does: a
            // target that forwards actions (Xcode's action manager) gets it.
            guard Send.responds(target.objcObject, name) || forwards(target.objcObject) else { return false }
            Send.void(target.objcObject, name, sender?.objcObject)
            return true
        }
        guard let receiver = self.receiver(forAction: name) else { return false }
        Send.void(receiver, name, sender?.objcObject)
        return true
    }

    /// Whether an object has its own -forwardInvocation:, to take
    /// messages it doesn't say it responds to.
    func forwards(_ object: UnsafeMutableRawPointer) -> Bool {
        guard let root = Classes.named("NSObject") else { return false }
        return Methods.overrides(object, "forwardInvocation:", of: root.pointer)
    }

    /// What an action with no target goes to, as AppKit finds it: along the
    /// key window's responders, its window controller and document, then its
    /// delegate. Next comes the main window, followed by the application.
    func receiver(forAction name: String) -> UnsafeMutableRawPointer? {
        var candidates: [UnsafeMutableRawPointer?] = []
        for window in [Windows.key, Windows.main].compactMap({ $0 }) {
            var responder: UnsafeMutableRawPointer? = window.firstResponderObject ?? window.objcObject
            var seen = 0
            while let current = responder, seen < 64 {
                candidates.append(current)
                responder = Send.object(current, "nextResponder")
                seen += 1
            }
            candidates.append(window.objcObject)
            let controller = window.windowControllerObject
            candidates.append(controller)
            if Send.responds(controller, "document") {
                candidates.append(Send.object(controller, "document"))
            }
            candidates.append(window.delegateObject)
        }
        candidates.append(objcObject)
        candidates.append(delegateObject)
        return candidates.lazy.compactMap { $0 }.first { Send.responds($0, name) }
    }

    @ObjCMethod("targetForAction:")
    func target(forAction action: ObjCSelector?) -> NSObject? {
        action.flatMap { receiver(forAction: $0.name) }.map(NSObject.init)
    }
    @ObjCMethod("targetForAction:to:from:")
    func target(forAction action: ObjCSelector?, to target: NSObject?, from sender: NSObject?) -> NSObject? {
        if let target { return target }
        return action.flatMap { receiver(forAction: $0.name) }.map(NSObject.init)
    }

    // MARK: Activation

    /// Becoming active or not, as the window gains or loses focus.
    func activate(_ on: Bool) {
        guard active != on, launched else { return }
        if on {
            notify("applicationWillBecomeActive:", Constants.NSApplicationWillBecomeActiveNotification)
            active = true
            notify("applicationDidBecomeActive:", Constants.NSApplicationDidBecomeActiveNotification)
        } else {
            notify("applicationWillResignActive:", Constants.NSApplicationWillResignActiveNotification)
            active = false
            notify("applicationDidResignActive:", Constants.NSApplicationDidResignActiveNotification)
        }
    }

    @ObjCMethod("isActive") func isActive() -> Bool { active }
    /// Menu items whose action the application has: enabled, as AppKit's
    /// answers to subclasses that ask their superclass (Xcode's).
    @ObjCMethod("validateMenuItem:") func validateMenuItem(_ item: NSObject?) -> Bool { true }
    @ObjCMethod("validateUserInterfaceItem:") func validateUserInterfaceItem(_ item: NSObject?) -> Bool { true }
    @ObjCMethod("activateIgnoringOtherApps:") func activate(ignoringOtherApps flag: Bool) { activate(true) }
    @ObjCMethod("activate") func activateApp() { activate(true) }
    @ObjCMethod("deactivate") func deactivate() { activate(false) }
    @ObjCMethod("yieldActivationToApplication:") func yieldActivation(to application: NSObject?) {}
    /// Private: that no panel of the app activates it when clicked. Panels
    /// here don't activate apps.
    @ObjCMethod("_setAllPanelsNonactivating:") func setAllPanelsNonactivating(_ value: Bool) {}
    @ObjCMethod("hide:")
    func hide(_ sender: NSObject?) {
        guard !hidden else { return }
        notify("applicationWillHide:", "NSApplicationWillHideNotification")
        hidden = true
        for window in Windows.all where window.visible { window.miniaturize(nil) }
        updateOcclusionState()
        notify("applicationDidHide:", Constants.NSApplicationDidHideNotification)
    }
    @ObjCMethod("unhide:")
    func unhide(_ sender: NSObject?) {
        guard hidden else { return }
        hidden = false
        updateOcclusionState()
        notify("applicationDidUnhide:", Constants.NSApplicationDidUnhideNotification)
    }
    @ObjCMethod("unhideWithoutActivation") func unhideWithoutActivation() { unhide(nil) }
    @ObjCMethod("isHidden") func isHidden() -> Bool { hidden }
    @ObjCMethod("hideOtherApplications:") func hideOtherApplications(_ sender: NSObject?) {}
    @ObjCMethod("unhideAllApplications:") func unhideAllApplications(_ sender: NSObject?) {}

    /// NSApplicationActivationPolicy: regular 0, accessory 1, prohibited 2.
    @ObjCMethod("activationPolicy") func appActivationPolicy() -> Int { activationPolicy }
    @ObjCMethod("setActivationPolicy:")
    func setActivationPolicy(_ policy: Int) -> Bool {
        activationPolicy = policy
        return true
    }
    @ObjCMethod("presentationOptions") func appPresentationOptions() -> UInt { presentationOptions }
    @ObjCMethod("setPresentationOptions:") func setPresentationOptions(_ options: UInt) { presentationOptions = options }
    @ObjCMethod("currentSystemPresentationOptions") func currentSystemPresentationOptions() -> UInt { presentationOptions }
    /// AppKit considers the application visible when any window is visible.
    @ObjCMethod("occlusionState")
    func occlusionState() -> UInt {
        !hidden && Windows.all.contains { $0.occlusionState() != 0 } ? 2 : 0
    }

    nonisolated(unsafe) private static var reportedOcclusion: UInt = 0

    final func updateOcclusionState() {
        let state = occlusionState()
        guard Self.reportedOcclusion != state else { return }
        Self.reportedOcclusion = state
        notify("applicationDidChangeOcclusionState:", Constants.NSApplicationDidChangeOcclusionStateNotification)
    }
    /// The desktop's dock marks the app's icon until it's cancelled.
    @ObjCMethod("requestUserAttention:") func requestUserAttention(_ type: UInt) -> Int { DockTile.requestAttention() }
    @ObjCMethod("cancelUserAttentionRequest:") func cancelUserAttentionRequest(_ request: Int) { DockTile.cancelAttention(request) }

    // MARK: Windows

    @ObjCMethod("windows") func windows() -> NSObject { NSMutableArray.of(Windows.all) }
    /// The app's Display PostScript context, which there has been none of
    /// since 10.4: nil, as AppKit's gives.
    @ObjCMethod("context") func applicationContext() -> NSObject? { nil }
    @ObjCMethod("_keyWindow") func currentKeyWindow() -> NSWindow? { keyWindow() }
    @ObjCMethod("keyWindow") func keyWindow() -> NSWindow? { Windows.key }
    @ObjCMethod("mainWindow") func mainWindow() -> NSWindow? { Windows.main }
    @ObjCMethod("windowWithWindowNumber:") func window(withWindowNumber number: Int) -> NSWindow? { Windows.numbered(number) }
    @ObjCMethod("orderedWindows") func orderedWindows() -> NSObject { NSMutableArray.of(Windows.all.reversed()) }
    @ObjCMethod("orderedDocuments") func orderedDocuments() -> NSObject {
        let documents = NSDocumentController.shared().documents
        return NSMutableArray.of(documents.reversed())
    }
    @ObjCMethod("makeWindowsPerform:inOrder:")
    func makeWindowsPerform(_ selector: ObjCSelector?, inOrder: Bool) -> NSWindow? {
        guard let selector else { return nil }
        for window in Windows.all.reversed() where Send.bool(window.objcObject, selector.name) { return window }
        return nil
    }
    @ObjCMethod("miniaturizeAll:") func miniaturizeAll(_ sender: NSObject?) { Windows.all.forEach { $0.miniaturize(nil) } }
    @ObjCMethod("arrangeInFront:") func arrangeInFront(_ sender: NSObject?) {}

    // MARK: Modal windows

    /// A modal window runs until -stopModal: the event loop goes on, with
    /// the window in front.
    @ObjCMethod("runModalForWindow:")
    func runModal(for window: NSWindow?) -> Int {
        guard let window else { return -1001 }
        modalWindow = window
        modalResponse = -1001     // NSModalResponseAbort until stopped
        Send.void(window.objcObject, "makeKeyAndOrderFront:", nil)
        // The mode and date are held for the whole loop: they are
        // autoreleased, and the run loop's turns inside it can outlive the
        // pool they were made in (MacDown's Sparkle prompt crashed on them
        // once events came while it was up).
        let mode = ObjCRuntime.retain(Constants.NSModalPanelRunLoopMode.objCArgument())
        let future = ObjCRuntime.retain(NSDate.distantFuture().objcObject)
        defer {
            ObjCRuntime.release(mode)
            ObjCRuntime.release(future)
        }
        while modalWindow === window {
            ObjCRuntime.autoreleasepool {
                if let event = Send.nextEvent(objcObject, mask: UInt64.max, until: future, mode: mode, dequeue: true) {
                    Send.void(objcObject, "sendEvent:", event)
                }
            }
        }
        return modalResponse
    }

    /// A sheet on a window, which tells the modal delegate it ended with
    /// -sheetDidEnd:returnCode:contextInfo: (or the selector given).
    @ObjCMethod("beginSheet:modalForWindow:modalDelegate:didEndSelector:contextInfo:")
    func beginSheet(_ sheet: NSWindow?, modalFor window: NSWindow?, modalDelegate: NSObject?, didEndSelector: ObjCSelector?,
                    contextInfo: UnsafeMutableRawPointer?) {
        guard let sheet else { return }
        Sheets.begin(sheet, on: window, ending: .delegate(modalDelegate?.objcObject, didEndSelector, contextInfo))
    }

    @ObjCMethod("endSheet:") func endSheet(_ sheet: NSWindow?) { endSheet(sheet, returnCode: 0) }   // NSModalResponseStop
    @ObjCMethod("endSheet:returnCode:") func endSheet(_ sheet: NSWindow?, returnCode: Int) { sheet.map { Sheets.end($0, returnCode: returnCode) } }

    @ObjCMethod("stopModal") func stopModal() { stopModal(withCode: -1000) }
    @ObjCMethod("stopModalWithCode:")
    func stopModal(withCode code: Int) {
        modalResponse = code
        modalWindow = nil
    }
    @ObjCMethod("abortModal") func abortModal() { stopModal(withCode: -1001) }
    @ObjCMethod("modalWindow") func appModalWindow() -> NSWindow? { modalWindow }
    // AppKit's own, which Firefox 3.6 asks.
    @ObjCMethod("_isRunningModal") func isRunningModal() -> Bool { modalWindow != nil }
    @ObjCMethod("_isRunningAppModal") func isRunningAppModal() -> Bool { modalWindow != nil }
    @ObjCMethod("beginModalSessionForWindow:")
    func beginModalSession(for window: NSWindow?) -> UnsafeMutableRawPointer? {
        guard let window else { return nil }
        modalWindow = window
        Send.void(window.objcObject, "makeKeyAndOrderFront:", nil)
        // A panel drawn entirely by one custom view has no AppKit text
        // fields to choose. Let that view handle the first key as well.
        if window.firstResponderObject == window.objcObject, let content = window.contentView,
           Send.bool(content.objcObject, "acceptsFirstResponder") {
            _ = window.makeFirstResponder(content)
        }
        return window.objcObject
    }
    /// NSModalResponseContinue (-1002) while the window is modal.
    @ObjCMethod("runModalSession:")
    func runModalSession(_ session: UnsafeMutableRawPointer?) -> Int {
        let now = NSDate.make(timeIntervalSinceReferenceDate: Clock.absolute)
        if let event = Send.nextEvent(objcObject, mask: UInt64.max, until: now.objcObject, mode: nil, dequeue: true) {
            Send.void(objcObject, "sendEvent:", event)
        }
        return modalWindow == nil ? modalResponse : -1002
    }
    @ObjCMethod("endModalSession:") func endModalSession(_ session: UnsafeMutableRawPointer?) { modalWindow = nil }

    // MARK: Menus, icon and appearance

    @ObjCMethod("mainMenu") func appMainMenu() -> NSObject? { mainMenu }
    @ObjCMethod("setMainMenu:") func setMainMenu(_ menu: NSObject?) {
        mainMenu = menu
        for window in Windows.all where window.visible { window.chromeChanged() }
    }
    @ObjCMethod("windowsMenu") func appWindowsMenu() -> NSObject? { windowsMenu }
    @ObjCMethod("setWindowsMenu:") func setWindowsMenu(_ menu: NSObject?) { windowsMenu = menu }

    @ObjCMethod("contextID")
    func contextID() -> Int32 {
        let name = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        typealias F = @convention(c) () -> Int32
        guard let function = Symbols.symbol(name, "_CGSMainConnectionID") else { return 0 }
        return unsafeBitCast(function, to: F.self)()
    }

    @ObjCMethod("changeWindowsItem:title:filename:")
    func changeWindowsItem(_ window: NSWindow?, title: String?, filename: Bool) {
        guard let window, let title, let menu = windowsMenu?.as(NSMenu.self) else { return }
        let count = Send.integer(menu.objcObject, "numberOfItems")
        typealias Item = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Int) -> UnsafeMutableRawPointer?
        let itemAt = unsafeBitCast(ObjCRuntime.msgSend, to: Item.self)
        for index in 0..<count {
            guard let item = itemAt(menu.objcObject, ObjCRuntime.selector("itemAtIndex:"), index),
                  Send.object(item, "target") == window.objcObject else { continue }
            let value = filename ? String(title.split(separator: "/").last ?? "") : title
            Send.void(item, "setTitle:", value.objCArgument())
        }
    }
    @ObjCMethod("servicesMenu") func appServicesMenu() -> NSObject? { servicesMenu }
    @ObjCMethod("setServicesMenu:") func setServicesMenu(_ menu: NSObject?) { servicesMenu = menu }
    @ObjCMethod("helpMenu") func appHelpMenu() -> NSObject? { helpMenu }
    @ObjCMethod("setHelpMenu:") func setHelpMenu(_ menu: NSObject?) { helpMenu = menu }
    @ObjCMethod("dockMenu") final func appDockMenu() -> NSObject? { DockTile.applicationMenu }
    @ObjCMethod("setDockMenu:") final func setDockMenu(_ menu: NSObject?) { DockTile.applicationMenu = menu }
    @ObjCMethod("setAppleMenu:") func setAppleMenu(_ menu: NSObject?) {}
    @ObjCMethod("applicationIconImage") func appApplicationIconImage() -> NSObject? { applicationIconImage ?? NSImage.bundleIcon() }
    @ObjCMethod("setApplicationIconImage:") func setApplicationIconImage(_ image: NSObject?) { applicationIconImage = image }
    @ObjCMethod("dockTile") func dockTile() -> NSObject? { DockTile.tile }
    @ObjCMethod("appearance") func appAppearance() -> NSObject? { appearance }
    @ObjCMethod("setAppearance:") func setAppearance(_ appearance: NSObject?) { self.appearance = appearance }
    /// The app's appearance, or the desktop's.
    @ObjCMethod("effectiveAppearance") func effectiveAppearance() -> NSObject? { appearance ?? NSAppearance.system }
    @ObjCMethod("userInterfaceLayoutDirection") func userInterfaceLayoutDirection() -> Int { 0 }
    @ObjCMethod("isFullKeyboardAccessEnabled") func isFullKeyboardAccessEnabled() -> Bool { false }
    /// Through the options method, which an app may override.
    @ObjCMethod("orderFrontStandardAboutPanel:") func orderFrontStandardAboutPanel(_ sender: NSObject?) {
        Send.void(objcObject, "orderFrontStandardAboutPanelWithOptions:", nil)
    }
    /// The shared color panel, brought to the front (Interface Builder
    /// swizzles this method, so it must be here).
    @ObjCMethod("orderFrontColorPanel:")
    func orderFrontColorPanel(_ sender: NSObject?) {
        if let inspector = Windows.key?.firstResponder()?.as(NSTextView.self)?.inspector {
            inspector.showTextColors()
            return
        }
        guard let cls = Classes.named("NSColorPanel"), let panel = Send.object(cls.pointer, "sharedColorPanel") else { return }
        Send.void(panel, "orderFront:", sender?.objcObject)
    }
    @ObjCMethod("orderFrontStandardAboutPanelWithOptions:") func orderFrontStandardAboutPanel(options: NSObject?) { AboutPanel.show(options: options) }
    @ObjCMethod("setAutomaticCustomizeTouchBarMenuItemEnabled:") func setAutomaticCustomizeTouchBarMenuItemEnabled(_ value: Bool) {}
    @ObjCMethod("registerForRemoteNotifications") func registerForRemoteNotifications() {}
    @ObjCMethod("unregisterForRemoteNotifications") func unregisterForRemoteNotifications() {}
    @ObjCMethod("isRegisteredForRemoteNotifications") func isRegisteredForRemoteNotifications() -> Bool { false }
    @ObjCMethod("registerForRemoteNotificationTypes:") func registerForRemoteNotificationTypes(_ types: UInt) {}
    @ObjCMethod("enabledRemoteNotificationTypes") func enabledRemoteNotificationTypes() -> UInt { 0 }
    @ObjCMethod("registerServicesMenuSendTypes:returnTypes:") func registerServicesMenuSendTypes(_ send: NSObject?, returnTypes: NSObject?) {}
    /// The Help menu's search of the app's own items (Xcode registers its
    /// documentation's): there is no Help menu search here, so it is never asked.
    @ObjCMethod("registerUserInterfaceItemSearchHandler:") func registerUserInterfaceItemSearchHandler(_ handler: NSObject?) {}
    @ObjCMethod("unregisterUserInterfaceItemSearchHandler:") func unregisterUserInterfaceItemSearchHandler(_ handler: NSObject?) {}
    @ObjCMethod("enumerateWindowsWithOptions:usingBlock:")
    func enumerateWindows(options: Int, using block: ObjCBlock) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutablePointer<Bool>) -> Void
        var stop = false
        for window in Windows.all.reversed() {
            block.function(as: Invoke.self)(block.object, window.objcObject, &stop)
            if stop { break }
        }
    }
}

/// BOOL NSApplicationLoad(void): AppKit made ready for a program that
/// runs its own event loop (Carbon's): the shared application, made.
@c(_NSApplicationLoad)
public func NSApplicationLoad() -> Bool {
    if let cls = Classes.named("NSApplication") { _ = Send.object(cls.pointer, "sharedApplication") }
    return true
}

/// int NSApplicationMain(int argc, const char *argv[]): the principal
/// class's shared application, with the main nib loaded, run.
@c(_NSApplicationMain)
public func NSApplicationMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32 {
    ObjCRuntime.autoreleasepool {
        let info = NSBundle.main()
        let principal = info.infoObject(forKey: "NSPrincipalClass")?.stringValue ?? "NSApplication"
        guard let cls = Classes.named(principal) ?? Classes.named("NSApplication") else {
            appKitFatal("Unable to find class: \(principal), exiting")
        }
        let application = Send.object(cls.pointer, "sharedApplication")
        // Before its windows load: an app already running comes forward.
        if DockTile.handsOver { exit(0) }
        if let nib = info.infoObject(forKey: "NSMainNibFile")?.stringValue, let application {
            NibLoader.loadMainNib(named: nib, owner: NSObject(application))
        }
        // The main storyboard: its menu, then its initial controller shown.
        if let name = info.infoObject(forKey: "NSMainStoryboardFile")?.stringValue, let application {
            if let storyboard = NSStoryboard.load(named: name, bundle: nil) {
                NSStoryboard.main = storyboard
                storyboard.loadMainMenu(owner: NSObject(application))
                if let controller = storyboard.instantiateInitialController() {
                    Nibs.kept.append(controller)
                    if let windowController = controller.as(NSWindowController.self) {
                        Send.void(windowController.objcObject, "showWindow:", nil)
                    } else if let viewController = controller.as(NSViewController.self) {
                        viewController.presentInWindow()
                    }
                }
            } else {
                appKitWarning("no main storyboard \(name)")
            }
        }
        Send.void(application, "run")
    }
    return 0
}

/// AppKit's Swift NSApplicationMain(_:_:), which apps built with a recent
/// SDK import from AppKit.framework by its mangled name: it takes and
/// returns what the C function does.
@c(_$s6AppKit17NSApplicationMainys5Int32VAD_SpySpys4Int8VGSgGtF)
public func NSApplicationMainSwift(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32 {
    NSApplicationMain(argc, argv)
}

/// Whether Tab can focus every eligible responder, as in full keyboard access.
@c(__NSKeyboardUISelectAnyValidResponder)
public func NSKeyboardUISelectAnyValidResponder() -> Bool {
    App.shared?.isFullKeyboardAccessEnabled() ?? false
}

/// NSBeep: nothing to hear.
@c(_NSBeep)
public func NSBeep() {}

/// NSPerformService: no application here offers services, so none is
/// performed (NO, as macOS answers for a service it doesn't have).
@c(_NSPerformService)
public func NSPerformService(_ itemName: UnsafeMutableRawPointer?, _ pasteboard: UnsafeMutableRawPointer?) -> Bool { false }

/// There are no registered services to refresh.
@c(_NSUpdateDynamicServices)
public func NSUpdateDynamicServices() {}

/// NSDisableScreenUpdates and NSEnableScreenUpdates: windows draw to the
/// screen as each frame is done, so there are no updates to hold back.
@c(_NSDisableScreenUpdates)
public func NSDisableScreenUpdates() {}

@c(_NSEnableScreenUpdates)
public func NSEnableScreenUpdates() {}

/// SIGTERM, SIGINT and SIGHUP end the app through -terminate:, as quitting
/// does, from the main run loop: not in a block on the main queue, whose
/// other work (an alert sheet asking whether to quit) would wait behind it
/// through the delegate's NSTerminateLater. A second one exits at once.
enum Signals {
    nonisolated(unsafe) static var installed = false
    nonisolated(unsafe) static var ending = false

    static func install() {
        guard !installed else { return }
        installed = true
        for signal in [SIGTERM, SIGINT, SIGHUP] {
            _ = Glibc.signal(signal) { _ in
                if Signals.ending { _exit(0) }
                Signals.ending = true
                Dispatch.onMain {
                    guard let app = App.shared else { exit(0) }
                    NSApplication.perform { Send.void(app.objcObject, "terminate:", nil) }
                }
            }
        }
    }
}

private extension String {
    /// "\\n" and "\\t" as the characters they stand for.
    func replacingEscapes() -> String {
        var result = ""
        var escaped = false
        for character in self {
            if escaped {
                result.append(character == "n" ? "\n" : character == "t" ? "\t" : character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        return result
    }
}

// MARK: - Window lists

/// The number of the app's windows on screen.
@c(_NSCountWindows)
public func NSCountWindows(_ count: UnsafeMutablePointer<Int>?) {
    count?.pointee = Windows.all.filter(\.visible).count
}

/// The numbers of the app's windows on screen, front to back, as many as
/// fit in `size`.
@c(_NSWindowList)
public func NSWindowList(_ size: Int, _ list: UnsafeMutablePointer<Int>?) {
    guard let list else { return }
    for (index, window) in Windows.all.reversed().filter(\.visible).prefix(max(size, 0)).enumerated() {
        list[index] = window.windowNumber
    }
}

/// The Apple event an app launches with: to open its files, or itself
/// without any. The handlers are CoreServices'.
private struct LaunchEvent {
    private let eventID: UInt32 = NSDocumentController.launchPaths.isEmpty ? 0x6F61_7070 : 0x6F64_6F63   // 'oapp', 'odoc'
    private let earlier: Int

    init() { earlier = Self.handler(eventID) }

    /// Which of the handlers installed is the event's, or 0.
    private static func handler(_ eventID: UInt32) -> Int {
        typealias Handler = @convention(c) (UInt32) -> Int
        return NSWorkspace.typesFunction("perry_apple_event_core_handler").map { unsafeBitCast($0, to: Handler.self)(eventID) } ?? 0
    }

    /// Sends it to a handler installed since, if there is one.
    func sendToNewHandler() -> Bool {
        let handler = Self.handler(eventID)
        guard handler != 0, handler != earlier,
              let symbol = NSWorkspace.typesFunction("perry_apple_event_send_core") else { return false }
        typealias Send = @convention(c) (UInt32) -> Bool
        let handled = unsafeBitCast(symbol, to: Send.self)(eventID)
        Trace.log("launch Apple event handled: \(handled)")
        return handled
    }
}
