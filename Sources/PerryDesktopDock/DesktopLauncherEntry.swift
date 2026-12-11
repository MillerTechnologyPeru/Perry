public import CacaoDBusMenu
import DBus
import Dispatch

/// What a Mac app shows on its icon in the desktop's dock: a count or a
/// few words, a progress bar, a request for attention, and a menu. Sent as
/// `com.canonical.Unity.LauncherEntry` updates, which docks such as Cacao's
/// and KDE's read, for the app's desktop entry, named by its `app_id` (its
/// bundle identifier). The menu is a `com.canonical.dbusmenu` object on the
/// same connection, which the update names as the entry's quicklist. Words
/// on the badge go in a property of Perry's own, `x-badge-label`, and a
/// picture the app draws for its icon in another, `x-icon-png`, which
/// Cacao's dock shows and other docks pass over.
///
/// The same connection answers `org.freedesktop.Application`'s `Activate`,
/// at the path the app's ID gives, which a dock calls to bring forward an
/// app it knows is running: one whose windows are all closed has no window
/// to raise. The connection also owns the app's ID as its name on the bus,
/// where the ID makes one, so a second launch of the app finds the first
/// and hands over to it.
///
/// Updates are sent in order from a task of their own on a session bus
/// connection kept for as long as the app runs: a dock forgets an app's
/// entry when its connection goes. With no session bus, nothing is sent.
public final class DesktopLauncherEntry: Sendable {

    /// What the icon shows.
    public struct State: Equatable, Sendable {
        /// The count on the badge, or nil for none.
        public var count: Int64?
        /// Words on the badge where it isn't a count, or nil for none.
        public var label: String?
        /// From 0 to 1, or nil for no progress bar.
        public var progress: Double?
        /// Whether the app wants attention.
        public var urgent = false
        /// A PNG the app drew to show in place of its icon, or nil for the
        /// icon of its desktop entry.
        public var icon: [UInt8]?

        public init(count: Int64? = nil, label: String? = nil, progress: Double? = nil, urgent: Bool = false,
                    icon: [UInt8]? = nil) {
            self.count = count
            self.label = label
            self.progress = progress
            self.urgent = urgent
            self.icon = icon
        }
    }

    /// The desktop entry's URI, as the interface names apps.
    public let appURI: String

    enum Request: Sendable {
        case state(State)
        case menu(DBusMenuItem?)
        /// Resumed once the requests before it are on the bus.
        case barrier(CheckedContinuation<Void, Never>)
    }

    private let updates: AsyncStream<Request>.Continuation

    /// Starts sending updates for the app with an `app_id`, on the session
    /// bus, or the bus at `address`. The handlers run on tasks of their
    /// own: `onMenuClick` with the item of the menu that was chosen, and
    /// `onMenuAboutToShow` before the dock opens the menu, or a submenu by
    /// its item, so the menu published by the time it returns is the one
    /// shown; and `onActivate` when the desktop asks the app to come
    /// forward.
    public init(appID: String, address: String? = nil,
                onMenuClick: @escaping @Sendable (Int32) -> Void = { _ in },
                onMenuAboutToShow: @escaping @Sendable (Int32) async -> Void = { _ in },
                onActivate: @escaping @Sendable () -> Void = {}) {
        let appURI = "application://\(appID).desktop"
        self.appURI = appURI
        let (stream, continuation) = AsyncStream.makeStream(of: Request.self)
        updates = continuation
        Task.detached {
            await Self.send(stream, appID: appID, appURI: appURI, address: address, onActivate: onActivate, onMenuClick: onMenuClick) { id in
                await onMenuAboutToShow(id)
                // The menu published meanwhile is served before the dock
                // is answered, so it is the one the dock reads and shows.
                await withCheckedContinuation { waiter in
                    if case .terminated = continuation.yield(.barrier(waiter)) { waiter.resume() }
                }
            }
        }
    }

    deinit {
        updates.finish()
    }

    /// Shows a state on the app's icon.
    public func update(_ state: State) {
        updates.yield(.state(state))
    }

    /// Serves the icon's menu, or takes it away with nil.
    public func publish(menu: DBusMenuItem?) {
        updates.yield(.menu(menu))
    }

    /// Where the menu is served, on the connection the updates come from.
    static let menuPath = DBusObjectPath(rawValue: "/com/canonical/unity/launcherentry/perry/menu")!

    /// Where an app serves `org.freedesktop.Application`: its ID with a
    /// slash for each dot and an underscore for each hyphen,
    /// `/com/example/Mail` for `com.example.Mail`; nil for an ID that
    /// makes no path.
    static func applicationPath(appID: String) -> DBusObjectPath? {
        guard !appID.isEmpty else { return nil }
        return DBusObjectPath(rawValue: "/" + appID.map { $0 == "." ? "/" : $0 == "-" ? "_" : String($0) }.joined())
    }

    /// `org.freedesktop.Application`, of which Activate is answered: its
    /// argument, the platform's data, isn't read.
    static func application(onActivate: @escaping @Sendable () -> Void) -> DBusInterfaceImplementation {
        DBusInterfaceImplementation(
            name: DBusInterface(rawValue: "org.freedesktop.Application")!,
            methods: [
                .init(name: DBusMember(rawValue: "Activate")!, inputSignature: DBusSignature(rawValue: "a{sv}")!,
                      inputNames: ["platform_data"]) { _ in
                    onActivate()
                    return []
                },
            ],
            properties: []
        )
    }

    /// The name an app owns on the bus: its ID, where that makes a name,
    /// which takes two elements or more, none starting with a digit.
    static func busName(appID: String) -> DBusBusName? {
        guard appID.contains(".") else { return nil }
        return DBusBusName(rawValue: appID)
    }

    /// How long a second launch waits for the first to answer.
    static let handOverWait = Duration.seconds(2)

    /// Asks the app already running with an `app_id`, if there is one, to
    /// come forward. True once it has answered: this launch has no more to
    /// do. False with no session bus, no such app, or no answer in time.
    public static func handOver(appID: String, address: String? = nil) async -> Bool {
        guard let name = busName(appID: appID), let path = applicationPath(appID: appID) else { return false }
        let connection: DBusConnection
        do {
            if let address {
                connection = try await DBusConnection.connect(to: address)
            } else {
                connection = try await DBusConnection.connect(to: .session)
            }
        } catch {
            return false
        }
        var answered = false
        if (try? await connection.nameHasOwner(name)) == true {
            let empty = DBusMessageArgument.Dictionary(keyType: .string, valueType: .variant, [])!
            answered = (try? await connection.callMethod(
                destination: name, path: path, interface: DBusInterface(rawValue: "org.freedesktop.Application")!,
                method: DBusMember(rawValue: "Activate")!, arguments: [.dictionary(empty)], timeout: handOverWait
            )) != nil
        }
        await connection.close()
        return answered
    }

    /// `handOver`, for a caller with no task to wait in: an app's main
    /// thread as it launches, which waits here.
    public static func handOverAndWait(appID: String, address: String? = nil) -> Bool {
        final class Answer: @unchecked Sendable { var value = false }
        let answer = Answer()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            answer.value = await handOver(appID: appID, address: address)
            done.signal()
        }
        done.wait()
        return answer.value
    }

    /// The signal, from an object path of the entry's own.
    static let updateSignal = DBusMessage.Signal(
        path: DBusObjectPath(rawValue: "/com/canonical/unity/launcherentry/perry")!,
        interface: DBusInterface(rawValue: "com.canonical.Unity.LauncherEntry")!,
        name: DBusMember(rawValue: "Update")!
    )

    /// `Update`'s arguments: the URI, and every property, so a dock that
    /// missed an update still has all of them. The quicklist is the menu's
    /// path, or empty with no menu; the icon is the PNG's bytes, or none.
    static func arguments(appURI: String, state: State, hasMenu: Bool = false) -> [DBusMessageArgument] {
        let properties: [(String, DBusMessageArgument)] = [
            ("x-badge-label", .string(state.count == nil ? state.label ?? "" : "")),
            ("quicklist", .string(hasMenu ? menuPath.rawValue : "")),
            ("count", .int64(state.count ?? 0)),
            ("count-visible", .boolean(state.count != nil)),
            ("progress", .double(min(max(state.progress ?? 0, 0), 1))),
            ("progress-visible", .boolean(state.progress != nil)),
            ("urgent", .boolean(state.urgent)),
            ("x-icon-png", .array(.init(type: .byte, (state.icon ?? []).map { .byte($0) }) ?? .init(type: .byte))),
        ]
        let entries = properties.map {
            DBusMessageArgument.Dictionary.Entry(key: .string($0.0), value: .variant(.init($0.1)))
        }
        return [
            .string(appURI),
            .dictionary(DBusMessageArgument.Dictionary(keyType: .string, valueType: .variant, entries)!),
        ]
    }

    private static func send(_ updates: AsyncStream<Request>, appID: String, appURI: String, address: String?,
                             onActivate: @escaping @Sendable () -> Void,
                             onMenuClick: @escaping @Sendable (Int32) -> Void,
                             onMenuAboutToShow: @escaping @Sendable (Int32) async -> Void) async {
        let connection: DBusConnection
        do {
            if let address {
                connection = try await DBusConnection.connect(to: address)
            } else {
                connection = try await DBusConnection.connect(to: .session)
            }
        } catch {
            for await request in updates {
                if case let .barrier(continuation) = request { continuation.resume() }
            }
            return
        }
        let applicationPath = applicationPath(appID: appID)
        if let applicationPath {
            await connection.export(DBusExportedObject([application(onActivate: onActivate)]), at: applicationPath)
        }
        // Once Activate is answered: a second launch calls it by this name.
        if let name = busName(appID: appID) { _ = try? await connection.requestName(name) }
        var state = State()
        var exporter: DBusMenuExporter?
        var hasMenu = false
        for await request in updates {
            switch request {
            case let .state(newer):
                state = newer
            case let .menu(menu?):
                if let exporter {
                    await exporter.update(menu)
                } else {
                    let made = DBusMenuExporter(connection: connection, path: menuPath, menu: menu) { event in
                        guard event.kind == .clicked else { return }
                        onMenuClick(event.id)
                    } onAboutToShow: { id in
                        await onMenuAboutToShow(id)
                    }
                    await made.export()
                    exporter = made
                }
                // Docks hear of the menu once: it changes where it is.
                guard !hasMenu else { continue }
                hasMenu = true
            case .menu(nil):
                guard hasMenu else { continue }
                hasMenu = false
            case let .barrier(continuation):
                continuation.resume()
                continue
            }
            try? await connection.emit(updateSignal, arguments: arguments(appURI: appURI, state: state, hasMenu: hasMenu))
        }
        await exporter?.unexport()
        if let applicationPath { await connection.unexport(at: applicationPath) }
        await connection.close()
    }
}
