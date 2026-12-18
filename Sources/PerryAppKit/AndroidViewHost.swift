#if os(Android)
import CPerryGeometry
import CSDL3
import Glibc
import SwiftJava
import SwiftJavaJNICore

// The Android view host: android.view.View objects of Perry's native code
// in a Perry window, where an NSView is. AppKit draws into SDL's surface;
// the host puts the view in the activity's layout above it (through
// PerryViewHost.java), at the NSView's frame in pixels, clipped to the
// part of it that shows, and follows the NSView as it moves, resizes,
// hides, scrolls, or has its window go away.
//
//     let host = AndroidViewHost(view: nsView) { activity in
//         EditText(activity)
//     }
//     host.run { activity, view in view?.as(EditText.self)?.setHint("Name".javaCharSequence) }
//     host.onFocusChange = { focused in ... }
//     host.remove()  // when the NSView goes away
//
// The views are swift-java wrappers (AndroidViewKit.swift has the classes
// declared; a provider declares more the same way). Android's View calls
// belong to the UI thread; Perry's code runs on SDL's. The closures given to
// AndroidViewHost run on the UI thread, and everything else here may be
// called from Perry's main thread without waiting for it: the UI thread is
// never waited for, as it may be waiting for this one (pausing the activity
// does).

/// The JNI side: the PerryViewHost Java class, found through the activity's
/// class loader, which native threads' FindClass does not use for the app's
/// classes, and the native methods it calls back.
enum AndroidBridge {
    nonisolated(unsafe) private static var hostClass: jclass?
    nonisolated(unsafe) private static var postMethod: jmethodID?
    nonisolated(unsafe) private static var updateMethod: jmethodID?
    nonisolated(unsafe) private static var removeMethod: jmethodID?
    nonisolated(unsafe) private static var reclaimMethod: jmethodID?
    nonisolated(unsafe) private static var setViewMethod: jmethodID?
    nonisolated(unsafe) private static var getViewMethod: jmethodID?
    nonisolated(unsafe) private static var started = false
    nonisolated(unsafe) static var onRun: ((UnsafeMutableRawPointer, JNIEnvironment) -> Void)?
    nonisolated(unsafe) static var onFocus: ((Int32, Bool) -> Void)?
    nonisolated(unsafe) static var onLifecycle: ((Int32) -> Void)?

    /// The current thread's JNIEnv: SDL attaches the thread.
    static func environment() -> JNIEnvironment? {
        SDL_GetAndroidJNIEnv()?.assumingMemoryBound(to: JNIEnv?.self)
    }

    /// The activity, as a wrapper made on this thread: a new local reference each time.
    static func activity(_ environment: JNIEnvironment) -> Activity? {
        guard let object = SDL_GetAndroidActivity() else { return nil }
        return Activity(javaHolder: JavaObjectHolder(object: object, environment: environment))
    }

    /// Finds PerryViewHost and registers its native methods; false when there is no activity or class.
    static func start() -> Bool {
        if started { return true }
        guard let environment = environment() else { return false }
        var machine: UnsafeMutablePointer<JavaVM?>?
        guard environment.interface.GetJavaVM(environment, &machine) == 0, let machine else { return false }
        JavaVirtualMachine.setSharedJVM(JavaVirtualMachine(adoptingJVM: machine))
        guard let activity = activity(environment),
              let loader = activity.getClass()?.getClassLoader(),
              let found = try? loader.loadClass("dev.perry.app.PerryViewHost"),
              let local = found.javaHolder.object,
              let type = environment.interface.NewGlobalRef(environment, local) else {
            appKitWarning("the Android view host has no PerryViewHost class")
            return false
        }
        hostClass = type
        func name(_ text: String) -> UnsafePointer<CChar> { UnsafePointer(strdup(text)!) }
        let run: @convention(c) (UnsafeMutablePointer<JNIEnv?>?, jclass?, jlong) -> Void = { environment, _, closure in
            guard let environment, let pointer = UnsafeMutableRawPointer(bitPattern: Int(closure)) else { return }
            AndroidBridge.onRun?(pointer, environment)
        }
        let focus: @convention(c) (UnsafeMutablePointer<JNIEnv?>?, jclass?, jint, jboolean) -> Void = { _, _, id, focused in
            AndroidBridge.onFocus?(id, focused != 0)
        }
        let lifecycle: @convention(c) (UnsafeMutablePointer<JNIEnv?>?, jclass?, jint) -> Void = { _, _, event in
            AndroidBridge.onLifecycle?(event)
        }
        var natives = [
            JNINativeMethod(name: name("nativeRun"), signature: name("(J)V"), fnPtr: unsafeBitCast(run, to: UnsafeMutableRawPointer.self)),
            JNINativeMethod(name: name("nativeFocus"), signature: name("(IZ)V"), fnPtr: unsafeBitCast(focus, to: UnsafeMutableRawPointer.self)),
            JNINativeMethod(name: name("nativeLifecycle"), signature: name("(I)V"), fnPtr: unsafeBitCast(lifecycle, to: UnsafeMutableRawPointer.self)),
        ]
        _ = environment.interface.RegisterNatives(environment, type, &natives, Int32(natives.count))
        func method(_ method: String, _ signature: String) -> jmethodID? {
            environment.interface.GetStaticMethodID(environment, type, method, signature)
        }
        postMethod = method("post", "(J)V")
        updateMethod = method("update", "(IIIIIIIIIIF)V")
        removeMethod = method("remove", "(I)V")
        reclaimMethod = method("reclaimFocus", "()V")
        setViewMethod = method("setView", "(ILandroid/view/View;)V")
        getViewMethod = method("getView", "(I)Landroid/view/View;")
        if let start = method("start", "(Landroid/app/Activity;)V"), let object = activity.javaHolder.object {
            var arguments = [jvalue(l: object)]
            environment.interface.CallStaticVoidMethodA(environment, type, start, &arguments)
        }
        check(environment)
        started = !hasPending(environment)
        return started
    }

    private static func hasPending(_ environment: JNIEnvironment) -> Bool { environment.interface.ExceptionCheck(environment) != 0 }

    /// Logs and clears a Java exception.
    static func check(_ environment: JNIEnvironment) {
        guard hasPending(environment) else { return }
        environment.interface.ExceptionDescribe(environment)
        environment.interface.ExceptionClear(environment)
    }

    /// PerryViewHost.post(closure): `onRun` runs with it on the UI thread.
    static func post(_ closure: UnsafeMutableRawPointer) {
        guard let environment = environment(), let type = hostClass, let method = postMethod else { return }
        var arguments = [jvalue(j: jlong(Int(bitPattern: closure)))]
        environment.interface.CallStaticVoidMethodA(environment, type, method, &arguments)
        check(environment)
    }

    static func update(_ id: Int32, _ place: AndroidViewHost.Placement) {
        guard let environment = environment(), let type = hostClass, let method = updateMethod else { return }
        var arguments = [jvalue(i: id), jvalue(i: Int32(place.x)), jvalue(i: Int32(place.y)), jvalue(i: Int32(place.width)),
                         jvalue(i: Int32(place.height)), jvalue(i: Int32(place.visibleX)), jvalue(i: Int32(place.visibleY)),
                         jvalue(i: Int32(place.visibleWidth)), jvalue(i: Int32(place.visibleHeight)),
                         jvalue(i: place.visible ? 1 : 0), jvalue(f: place.alpha)]
        environment.interface.CallStaticVoidMethodA(environment, type, method, &arguments)
        check(environment)
    }

    static func remove(_ id: Int32) {
        guard let environment = environment(), let type = hostClass, let method = removeMethod else { return }
        var arguments = [jvalue(i: id)]
        environment.interface.CallStaticVoidMethodA(environment, type, method, &arguments)
        check(environment)
    }

    static func reclaimFocus() {
        guard let environment = environment(), let type = hostClass, let method = reclaimMethod else { return }
        environment.interface.CallStaticVoidMethodA(environment, type, method, nil)
        check(environment)
    }

    /// PerryViewHost.setView(id, view), on the UI thread.
    static func setView(_ id: Int32, _ view: View?, _ environment: JNIEnvironment) {
        guard let type = hostClass, let method = setViewMethod else { return }
        var arguments = [jvalue(i: id), jvalue(l: view?.javaHolder.object)]
        environment.interface.CallStaticVoidMethodA(environment, type, method, &arguments)
        check(environment)
    }

    /// PerryViewHost.getView(id), on the UI thread.
    static func view(_ id: Int32, _ environment: JNIEnvironment) -> View? {
        guard let type = hostClass, let method = getViewMethod else { return nil }
        var arguments = [jvalue(i: id)]
        guard let object = environment.interface.CallStaticObjectMethodA(environment, type, method, &arguments) else {
            check(environment)
            return nil
        }
        return View(javaHolder: JavaObjectHolder(object: object, environment: environment))
    }
}

/// An android.view.View kept in a Perry window at an NSView's frame.
public final class AndroidViewHost {
    /// The view this host's is placed at.
    public private(set) weak var view: NSView?
    let id: Int32
    private let create: (Activity) -> View?
    private var sent: Placement?
    /// Called on Perry's main thread when the view or one inside it gains or
    /// loses Android's keyboard focus. While a native view has it, Perry's
    /// own text input waits.
    public var onFocusChange: ((Bool) -> Void)?
    /// Called on Perry's main thread as the activity pauses (false) and
    /// resumes (true).
    public var onResumedChange: ((Bool) -> Void)?
    /// Called on the UI thread with the new view when the activity was
    /// made again and `create` made the view again.
    public var onRecreate: ((Activity, View?) -> Void)?

    /// Puts the view `create` makes (on the UI thread, with the activity
    /// as its context) in `view`'s window, at its frame. Nil when there is
    /// no activity to put it in.
    public init?(view: NSView, create: @escaping (Activity) -> View?) {
        guard AndroidViewHosts.start() else { return nil }
        self.view = view
        self.create = create
        id = AndroidViewHosts.nextID
        AndroidViewHosts.nextID += 1
        AndroidViewHosts.all[id] = self
        makeView()
        view.window?.touchWindowForViewHost()
    }

    deinit { AndroidViewHosts.all[id] = nil }

    private func makeView() {
        let id = id, create = create
        AndroidViewHosts.post { activity, environment in
            AndroidBridge.setView(id, create(activity), environment)
        }
    }

    /// Runs `body` on the UI thread, with the host's view (nil if it has none).
    public func run(_ body: @escaping (Activity, View?) -> Void) {
        let id = id
        AndroidViewHosts.post { activity, environment in
            body(activity, AndroidBridge.view(id, environment))
        }
    }

    /// Takes the view out of the window. Call it when the NSView goes away.
    public func remove() {
        AndroidBridge.remove(id)
        AndroidViewHosts.all[id] = nil
    }

    /// Makes the view's place be sent again.
    public func setNeedsSync() { sent = nil }

    fileprivate func recreate() {
        let id = id, create = create
        sent = nil
        AndroidViewHosts.post { [weak self] activity, environment in
            let made = create(activity)
            AndroidBridge.setView(id, made, environment)
            self?.onRecreate?(activity, made)
        }
    }

    struct Placement: Equatable {
        var x = 0, y = 0, width = 0, height = 0
        var visibleX = 0, visibleY = 0, visibleWidth = 0, visibleHeight = 0
        var visible = false
        var alpha: Float = 1
    }

    /// Where the view is, in the window's pixels from its top left.
    fileprivate func placement(topWindow: NSWindow?) -> Placement {
        var place = Placement()
        guard let view, let window = view.window, window === topWindow, let root = window.rootView,
              !view.isHiddenOrHasHiddenAncestor() else { return place }
        let scale = SDLSession.coordinateScale
        let height = root.bounds.height
        func pixels(_ rect: CGRect) -> (Int, Int, Int, Int) {
            let left = (rect.minX * scale).rounded(), right = (rect.maxX * scale).rounded()
            let top = ((height - rect.maxY) * scale).rounded(), bottom = ((height - rect.minY) * scale).rounded()
            return (Int(left), Int(top), Int(right - left), Int(bottom - top))
        }
        (place.x, place.y, place.width, place.height) = pixels(view.convert(view.bounds, to: nil))
        let shown = view.visibleRect()
        if shown.width > 0, shown.height > 0 {
            let inWindow = view.convert(shown, to: nil)
            let x0 = max(0, inWindow.minX), y0 = max(0, inWindow.minY)
            let x1 = min(root.bounds.width, inWindow.maxX), y1 = min(height, inWindow.maxY)
            if x1 > x0, y1 > y0 {
                (place.visibleX, place.visibleY, place.visibleWidth, place.visibleHeight) = pixels(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
            }
        }
        var alpha = window.alphaValue
        var ancestor: NSView? = view
        while let current = ancestor { alpha *= current.alphaValue; ancestor = current.superview }
        place.alpha = Float(max(0, min(1, alpha)))
        place.visible = place.visibleWidth > 0 && place.visibleHeight > 0 && place.width > 0 && place.height > 0
        return place
    }

    fileprivate func sync(topWindow: NSWindow?) {
        let place = placement(topWindow: topWindow)
        guard place != sent else { return }
        sent = place
        AndroidBridge.update(id, place)
    }

    fileprivate var window: NSWindow? { view?.window }
}

private final class UIWork {
    let body: (Activity, JNIEnvironment) -> Void
    init(_ body: @escaping (Activity, JNIEnvironment) -> Void) { self.body = body }
}

/// The hosts of the process: one activity has them all.
enum AndroidViewHosts {
    nonisolated(unsafe) static var all: [Int32: AndroidViewHost] = [:]
    nonisolated(unsafe) static var nextID: Int32 = 1
    nonisolated(unsafe) private static var started = false
    /// The hosts whose views have Android's keyboard focus.
    nonisolated(unsafe) private static var focused = Set<Int32>()

    /// The host whose view got Android's focus last, or -1, written on the UI
    /// thread as focus moves, so Perry's text input, which may start before the
    /// main thread hears of it, does not take the keyboard back.
    nonisolated(unsafe) private static var focusedNow: Int32 = -1

    /// Whether a native view has the keyboard: Perry's text input waits.
    static var nativeHasFocus: Bool { focusedNow >= 0 || !focused.isEmpty }

    static func start() -> Bool {
        if started { return true }
        AndroidBridge.onRun = { closure, environment in
            let work = Unmanaged<UIWork>.fromOpaque(closure).takeRetainedValue()
            guard let activity = AndroidBridge.activity(environment) else { return }
            work.body(activity, environment)
        }
        AndroidBridge.onFocus = { id, gained in
            if gained { AndroidViewHosts.focusedNow = id } else if AndroidViewHosts.focusedNow == id { AndroidViewHosts.focusedNow = -1 }
            Dispatch.onMain { AndroidViewHosts.focusChanged(id, gained) }
        }
        AndroidBridge.onLifecycle = { event in
            Dispatch.onMain { AndroidViewHosts.lifecycle(event) }
        }
        started = AndroidBridge.start()
        return started
    }

    static func post(_ body: @escaping (Activity, JNIEnvironment) -> Void) {
        AndroidBridge.post(Unmanaged.passRetained(UIWork(body)).toOpaque())
    }

    private static func focusChanged(_ id: Int32, _ gained: Bool) {
        if gained { focused.insert(id) } else { focused.remove(id) }
        // Perry's text input ends, so SDL's hidden field gives the keyboard up.
        if gained, let window = all[id]?.window, window.sdlWindow?.isTextInputActive == true { try? window.sdlWindow?.stopTextInput() }
        all[id]?.onFocusChange?(gained)
        if !gained, focused.isEmpty { all[id]?.window?.updateTextInput() }
    }

    /// 0 paused, 1 resumed, 2 destroyed, 3 created again.
    private static func lifecycle(_ event: Int32) {
        switch event {
        case 0, 1: for host in all.values { host.onResumedChange?(event == 1) }
        case 2: focused.removeAll(); focusedNow = -1
        case 3: for host in all.values { host.recreate() }
        default: break
        }
    }

    /// Puts each host's view where its NSView is: after the windows are drawn.
    static func syncAll() {
        guard started else { return }
        let top = Windows.all.last { $0.visible && !$0.miniaturized }
        for host in Array(all.values) {
            if host.view == nil { host.remove(); continue }
            host.sync(topWindow: top)
        }
    }

    /// Gives Android's keyboard focus back to SDL's surface, as a click on
    /// what Perry draws means the user left the native view.
    static func reclaimFocus() {
        guard !focused.isEmpty else { return }
        focused.removeAll()
        focusedNow = -1
        AndroidBridge.reclaimFocus()
    }
}

extension NSWindow {
    /// Has the hosts placed on the next frame.
    func touchWindowForViewHost() { Windows.layersChanged() }
}
#endif
