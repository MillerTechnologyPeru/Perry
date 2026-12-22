import AppKit
import Foundation

// Records the delegate's messages in order.
final class AppDelegateLog: NSObject, NSApplicationDelegate {
    var log: [String] = []
    var reply = NSApplication.TerminateReply.terminateNow
    var launchInfo: [AnyHashable: Any]?
    func applicationWillFinishLaunching(_ notification: Notification) { log.append("willFinish") }
    func applicationDidFinishLaunching(_ notification: Notification) { log.append("didFinish"); launchInfo = notification.userInfo }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { log.append("shouldTerminate"); return reply }
    func applicationWillTerminate(_ notification: Notification) { log.append("willTerminate") }
    func applicationWillBecomeActive(_ notification: Notification) { log.append("willBecomeActive") }
    func applicationDidBecomeActive(_ notification: Notification) { log.append("didBecomeActive") }
    func applicationWillResignActive(_ notification: Notification) { log.append("willResignActive") }
    func applicationDidResignActive(_ notification: Notification) { log.append("didResignActive") }
    func applicationWillHide(_ notification: Notification) { log.append("willHide") }
    func applicationDidHide(_ notification: Notification) { log.append("didHide") }
    func applicationWillUnhide(_ notification: Notification) { log.append("willUnhide") }
    func applicationDidUnhide(_ notification: Notification) { log.append("didUnhide") }
    func applicationWillUpdate(_ notification: Notification) { log.append("willUpdate") }
    func applicationDidUpdate(_ notification: Notification) { log.append("didUpdate") }
    @objc func performIt(_ sender: Any?) { log.append("performIt") }
}

// A responder that takes one action and records the sender.
final class ActionTarget: NSResponder {
    var senders: [AnyObject] = []
    @objc func doIt(_ sender: Any?) { if let sender { senders.append(sender as AnyObject) } }
    var keys: [String] = []
    override func keyDown(with event: NSEvent) { keys.append(event.characters ?? "") }
}

func event(_ type: NSEvent.EventType, window: Int = 0, data: Int = 0) -> NSEvent {
    NSEvent.otherEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window, context: nil, subtype: 1, data1: data, data2: 0)!
}

func keyEvent(_ characters: String, window: Int = 0, flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 1)!
}

func runAppTests() {
    let app = NSApplication.shared
    check(NSApplication.shared === app && NSApplication.shared === NSApplication.shared, "there is one shared application")

    // Starting state. The test program is not an application bundle.
    // QUIRK: a program outside a .app bundle is prohibited, as on the Mac (AppTests pins it).
    check(app.activationPolicy() == .prohibited, "a plain program is prohibited")
    check(app.setActivationPolicy(.accessory) && app.activationPolicy() == .accessory, "the policy can be changed")
    check(app.setActivationPolicy(.regular) && app.activationPolicy() == .regular, "regular is accepted")
    check(app.setActivationPolicy(.prohibited) && app.activationPolicy() == .prohibited, "prohibited is accepted")
    check(NSApplication.ActivationPolicy.regular.rawValue == 0 && NSApplication.ActivationPolicy.accessory.rawValue == 1 && NSApplication.ActivationPolicy.prohibited.rawValue == 2, "policy values")
    check(NSApplication.TerminateReply.terminateCancel.rawValue == 0 && NSApplication.TerminateReply.terminateNow.rawValue == 1 && NSApplication.TerminateReply.terminateLater.rawValue == 2, "terminate reply values")
    check(!app.isActive && !app.isRunning && !app.isHidden, "not active, running or hidden to begin with")
    check(app.mainMenu == nil && app.delegate == nil && app.currentEvent == nil, "no menu, delegate or current event to begin with")

    // Windows.
    let before = app.windows.count
    let first = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let second = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    check(app.windows.count == before + 2, "a window that was never shown is in the list")
    check(Array(app.windows.suffix(2)) == [first, second], "windows are in the order they were made")
    check(app.keyWindow == nil && app.mainWindow == nil, "no key or main window before one is shown")
    first.makeKeyAndOrderFront(nil)
    check(app.keyWindow === first && app.mainWindow === first, "the key and main window follow the window")
    check(app.window(withWindowNumber: first.windowNumber) === first, "a window is found by number")
    check(app.window(withWindowNumber: 99999) == nil, "an unknown number finds nothing")

    // The delegate and activation.
    let delegate = AppDelegateLog()
    app.delegate = delegate
    var names: [String] = []
    let observer = NotificationCenter.default.addObserver(forName: nil, object: app, queue: nil) { names.append($0.name.rawValue) }
    app.activate()
    check(app.isActive && delegate.log == ["willBecomeActive", "didBecomeActive"], "activating tells the delegate")
    check(names == ["NSApplicationWillBecomeActiveNotification", "NSApplicationDidBecomeActiveNotification"], "and observers, after the delegate")
    delegate.log = []
    app.activate()
    check(delegate.log.isEmpty, "activating twice tells nobody the second time")
    app.deactivate()
    check(!app.isActive && delegate.log == ["willResignActive", "didResignActive"], "deactivating tells the delegate")
    delegate.log = []
    app.hide(nil)
    check(app.isHidden && delegate.log == ["willHide", "didHide"], "hiding tells the delegate")
    app.unhide(nil)
    check(!app.isHidden && delegate.log == ["willHide", "didHide", "willUnhide", "didUnhide"], "unhiding tells the delegate")
    delegate.log = []

    // updateWindows.
    delegate.log = []
    names = []
    app.updateWindows()
    check(delegate.log == ["willUpdate", "didUpdate"], "updating the windows tells the delegate")
    check(names == ["NSApplicationWillUpdateNotification", "NSApplicationDidUpdateNotification"], "and observers")

    // The event queue.
    check(app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) == nil, "an empty queue gives nil")
    let a = event(.applicationDefined, data: 1), b = event(.applicationDefined, data: 2), c = event(.systemDefined, data: 3)
    app.postEvent(a, atStart: false)
    app.postEvent(b, atStart: false)
    app.postEvent(c, atStart: true)
    check(app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: false) === c, "an event posted at the start is first, and peeking leaves it")
    check(app.currentEvent == nil, "peeking does not set the current event")
    check(app.nextEvent(matching: NSEvent.EventTypeMask(rawValue: 1 << 15), until: .distantPast, inMode: .default, dequeue: true) === a, "the mask skips events of other kinds")
    check(app.currentEvent === a, "taking an event makes it current")
    check(app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) === c, "the skipped event is still first")
    check(app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) === b && app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) == nil, "and the rest follow in order")
    let d = event(.applicationDefined, data: 4), e = event(.systemDefined, data: 5), f = event(.applicationDefined, data: 6)
    for x in [d, e, f] { app.postEvent(x, atStart: false) }
    app.discardEvents(matching: NSEvent.EventTypeMask(rawValue: 1 << 15), before: f)
    check(app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) === e, "discarding drops the matching events before the given one")
    check(app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) === f, "and keeps the given one")
    app.postEvent(d, atStart: false)
    app.discardEvents(matching: .any, before: nil)
    check(app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) == nil, "discarding with no event drops them all")


    // Actions.
    let target = ActionTarget()
    let sender = NSObject()
    check(app.sendAction(Selector(("doIt:")), to: target, from: sender) && target.senders.count == 1 && target.senders[0] === sender, "sending an action passes the sender")
    check(!app.sendAction(Selector(("noSuchAction:")), to: nil, from: nil), "an action nobody handles is not sent")
    check(app.target(forAction: Selector(("noSuchAction:")), to: target, from: nil) as AnyObject === target, "an explicit target is returned though it does not respond")
    check(app.target(forAction: Selector(("noSuchAction:"))) == nil, "no target is found for an action nobody handles")
    check(app.target(forAction: Selector(("doIt:")), to: nil, from: nil) == nil, "an action the chain does not have is not found")
    let view = KeyCatcher(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    first.contentView?.addSubview(view)
    let chainTarget = ActionTarget()
    view.nextResponder = chainTarget
    _ = first.makeFirstResponder(view)
    check(app.target(forAction: Selector(("doIt:"))) as AnyObject? === chainTarget, "the key window's responder chain is searched")
    view.nextResponder = first.contentView
    _ = first.makeFirstResponder(first)
    delegate.log = []
    check(app.target(forAction: Selector(("performIt:"))) as AnyObject? === delegate, "the application delegate is last in the search")
    check(app.sendAction(Selector(("performIt:")), to: nil, from: sender) && delegate.log == ["performIt"], "an action with no target reaches the delegate")
    check(app.validateMenuItem(NSMenuItem()) && app.validateUserInterfaceItem(NSMenuItem()), "the application validates everything")

    // Sending events: a key goes to the first responder of the key window.
    let keyed = KeyCatcher(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
    first.contentView?.addSubview(keyed)
    check(first.makeFirstResponder(keyed), "a view that accepts first responder takes it")
    app.sendEvent(keyEvent("x", window: first.windowNumber))
    check(keyed.keys == ["x"], "a key event goes to the window it names")
    app.sendEvent(keyEvent("y"))
    check(keyed.keys == ["x", "y"], "a key event with no window goes to the key window")
    second.makeKeyAndOrderFront(nil)
    app.sendEvent(keyEvent("z"))
    check(keyed.keys == ["x", "y"], "and not to a window that is not key")
    first.makeKeyAndOrderFront(nil)
    app.sendEvent(event(.applicationDefined))
    check(keyed.keys == ["x", "y"], "an application-defined event goes nowhere")

    // A key equivalent goes to the main menu before the window.
    let menu = NSMenu(title: "Main")
    let hit = ActionTarget()
    let item = menu.addItem(withTitle: "Do", action: Selector(("doIt:")), keyEquivalent: "d")
    item.target = hit
    app.mainMenu = menu
    check(app.mainMenu === menu, "the main menu is kept")
    app.sendEvent(keyEvent("d", flags: [.command]))
    check(hit.senders.count == 1 && hit.senders[0] === item && keyed.keys == ["x", "y"], "a key equivalent is taken by the main menu")
    app.sendEvent(keyEvent("d"))
    check(hit.senders.count == 1 && keyed.keys == ["x", "y", "d"], "without the modifier the key goes on to the window")
    app.mainMenu = nil

    // finishLaunching: only will-finish at once, did-finish from the loop.
    // QUIRK: on the Mac finishLaunching sends only applicationWillFinishLaunching, and sending it twice sends it twice; did-finish comes from the run loop (observed 27.0.1).
    delegate.log = []
    app.finishLaunching()
    check(delegate.log == ["willFinish"], "finishLaunching sends only will-finish")
    app.finishLaunching()
    check(delegate.log == ["willFinish", "willFinish"], "and sends it again when called again")
    delegate.log = []
    names = []

    // run: the order of the delegate's messages, stopped from a queued block.
    DispatchQueue.main.async {
        check(app.isRunning, "the application is running inside run")
        app.stop(nil)
    }
    app.run()
    check(!app.isRunning, "stop ends run")
    check(delegate.log.first == "willUpdate" && delegate.log.contains("didFinish") && delegate.log.firstIndex(of: "willUpdate")! < delegate.log.firstIndex(of: "didFinish")!, "the window update comes before did-finish: \(delegate.log)")
    check(delegate.launchInfo?["NSApplicationLaunchIsDefaultLaunchKey"] as? Bool == true, "did-finish says it is the default launch")
    check(delegate.log.filter { $0 == "didFinish" }.count == 1, "did-finish is sent once")

    // run sends the events it takes.
    delegate.log = []
    keyed.keys = []
    app.postEvent(keyEvent("q", window: first.windowNumber), atStart: false)
    // Stopping takes effect once an event is handled: one is posted to end the loop.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { app.stop(nil); app.postEvent(event(.applicationDefined), atStart: false) }
    app.run()
    check(keyed.keys == ["q"], "run sends the events in the queue")
    check(!delegate.log.contains("willFinish"), "launching is not finished again by a second run")

    app.stop(nil)
    check(app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) == nil, "stop when not running does nothing")

    NotificationCenter.default.removeObserver(observer)

    check(NSProtocolFromString("NSApplicationDelegate") != nil, "NSApplicationDelegate exists as a protocol")
}

// A view that takes the keyboard and remembers the keys.
final class KeyCatcher: NSView {
    var keys: [String] = []
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { keys.append(event.characters ?? "") }
}
