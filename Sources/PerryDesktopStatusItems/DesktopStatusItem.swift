public import CacaoDBusMenu
import DBus
import Synchronization

/// A Mac app's status item on the desktop, at the right of Cacao's menu bar
/// and other desktops' panels.
///
/// Where Cacao's menu bar hosts apps' own status items
/// (`org.pureswift.Cacao.StatusItems`, see Cacao's `MenuBarItemInterface`),
/// the item is one of those: the bar shows the app's own drawing of it, as
/// wide as it is, and each click says where the item is on the screen, so
/// the app's window can open under it. Elsewhere it's an
/// `org.kde.StatusNotifierItem`, whose panel shows the drawing as an icon
/// and says where the pointer was.
///
/// Each item has a connection of its own to the session bus, or the bus at
/// `address`, with its menu, as `com.canonical.dbusmenu`, at `/MenuBar`. A
/// StatusNotifierItem is at `/StatusNotifierItem`, and registers with the
/// `org.kde.StatusNotifierWatcher`, and again whenever a watcher starts, so
/// an item made before the panel shows once the panel is there. Removing
/// the item closes its connection, which takes it off the bar.
///
/// An item whose menu a click opens shows it when clicked; a click on any
/// other is the app's: `onClick` hears it, with the button and where the
/// item is, or else `onActivate` hears a click of the primary button. The bar's `AboutToShow` hands the menu's
/// identifier to `onMenuAboutToShow`, so the app can bring the menu up to
/// date and publish it, and the bar is answered once what the app published
/// is served; a click on one of its items is handed to `onMenuClick`. The
/// handlers run on tasks of their own. Requests are sent in order from a
/// task of its own; with no bus, nothing is shown.
public final class DesktopStatusItem: Sendable {

    /// What the bar shows of the item.
    public struct Properties: Equatable, Sendable {

        /// Whether the item wants to be seen.
        public enum Status: String, Sendable {
            /// Hidden: the bar doesn't show it.
            case passive = "Passive"
            case active = "Active"
            /// Asking for the user's attention.
            case needsAttention = "NeedsAttention"
        }

        /// The app's drawing of the item.
        public struct Image: Equatable, Sendable {
            /// The drawing as a PNG.
            public var png: [UInt8]
            /// The drawing's pixels: `width` by `height`, each alpha, red,
            /// green and blue, not premultiplied, rows from the top: for
            /// panels that take an icon's pixels.
            public var argb: [UInt8]
            public var width: Int
            public var height: Int
            /// Pixels per point.
            public var scale: Double
            /// Whether only the alpha counts, drawn in the bar's text color.
            public var isTemplate: Bool

            public init(png: [UInt8], argb: [UInt8], width: Int, height: Int, scale: Double = 1, isTemplate: Bool = false) {
                self.png = png
                self.argb = argb
                self.width = width
                self.height = height
                self.scale = scale
                self.isTemplate = isTemplate
            }
        }

        /// The app's name for the item.
        public var id: String
        public var title: String
        public var toolTip: String
        public var status: Status
        /// Whether the item has a menu.
        public var hasMenu: Bool
        /// Whether a click shows the menu, instead of being the app's to
        /// answer: a menu that isn't opened by clicks opens when the app
        /// asks, with `showMenu()`.
        public var opensMenu: Bool
        public var image: Image?

        public init(id: String, title: String = "", toolTip: String = "", status: Status = .active, hasMenu: Bool = false,
                    opensMenu: Bool? = nil, image: Image? = nil) {
            self.id = id
            self.title = title
            self.toolTip = toolTip
            self.status = status
            self.hasMenu = hasMenu
            self.opensMenu = opensMenu ?? hasMenu
            self.image = image
        }
    }

    /// A click on the item: the button, and where the item is on the screen.
    public typealias Click = MenuBarItemClick

    private enum Request: Sendable {
        case update(Properties)
        case menu(DBusMenuItem)
        case showMenu
        /// Resumes once the requests before it are done.
        case barrier(CheckedContinuation<Void, Never>)
        case remove
    }

    private let requests: AsyncStream<Request>.Continuation
    /// Waits for initialization and all requests queued so far.
    let waitUntilServed: @Sendable () async -> Void

    /// Shows an item on the session bus, or the bus at `address`.
    public init(_ properties: Properties, address: String? = nil,
                onActivate: @escaping @Sendable () -> Void,
                onMenuClick: @escaping @Sendable (_ id: Int32) -> Void = { _ in },
                onMenuAboutToShow: @escaping @Sendable (_ id: Int32) async -> Void = { _ in },
                onClick: (@Sendable (Click) -> Void)? = nil) {
        let (stream, continuation) = AsyncStream.makeStream(of: Request.self)
        requests = continuation
        let waitUntilServed: @Sendable () async -> Void = {
            await withCheckedContinuation { waiter in
                // Once the item is gone, nothing is left to wait for.
                if case .terminated = continuation.yield(.barrier(waiter)) { waiter.resume() }
            }
        }
        self.waitUntilServed = waitUntilServed
        let click: @Sendable (Click) -> Void = onClick ?? { click in
            if click.button == .primary { onActivate() }
        }
        // Items reach the bar in the order they were made, each on a
        // connection of its own: one starts once the one before it is in
        // the bar, or has given up.
        let (shown, show) = AsyncStream.makeStream(of: Void.self)
        let turn = Task.detached { for await _ in shown { } }
        let before = Self.lastShown.withLock { last in
            let before = last
            last = turn
            return before
        }
        let handlers = Handlers(click: click, menuClick: onMenuClick,
                                menuAboutToShow: onMenuAboutToShow, served: waitUntilServed,
                                shown: { show.finish() })
        Task.detached {
            await before?.value
            await Self.run(stream, properties: properties, address: address, handlers: handlers)
        }
    }

    deinit {
        requests.finish()
    }

    /// Shows the item as it is now.
    public func update(_ properties: Properties) {
        requests.yield(.update(properties))
    }

    /// Serves a newer menu: the bar hears what changed.
    public func publish(_ menu: DBusMenuItem) {
        requests.yield(.menu(menu))
    }

    /// Asks the bar to open the item's menu under it, as a click on an item
    /// whose menu clicks open does. Only Cacao's menu bar does.
    public func showMenu() {
        requests.yield(.showMenu)
    }

    /// Takes the item off the bar.
    public func remove() {
        requests.yield(.remove)
        requests.finish()
    }

    // MARK: The bus

    static let itemPath = DBusObjectPath(rawValue: "/StatusNotifierItem")!
    static let menuPath = DBusObjectPath(rawValue: "/MenuBar")!
    static let itemInterface = DBusInterface(rawValue: "org.kde.StatusNotifierItem")!
    static let watcherName = DBusBusName(rawValue: "org.kde.StatusNotifierWatcher")!
    static let watcherPath = DBusObjectPath(rawValue: "/StatusNotifierWatcher")!
    static let watcherInterface = DBusInterface(rawValue: "org.kde.StatusNotifierWatcher")!

    private struct Handlers: Sendable {
        let click: @Sendable (Click) -> Void
        let menuClick: @Sendable (Int32) -> Void
        let menuAboutToShow: @Sendable (Int32) async -> Void
        /// Waits until the requests made so far are done.
        let served: @Sendable () async -> Void
        /// The item is in the bar, or won't be: the next one may start.
        let shown: @Sendable () -> Void
    }

    /// Ends once the item made last is in the bar.
    private static let lastShown = Mutex<Task<Void, Never>?>(nil)

    /// The item's properties, read by the bar while they change.
    private actor State {
        var properties: Properties

        init(_ properties: Properties) {
            self.properties = properties
        }

        /// Stores newer properties, and returns the ones they replace.
        func replace(with properties: Properties) -> Properties {
            defer { self.properties = properties }
            return self.properties
        }
    }

    /// The signals that tell the bar to read the item again, for what
    /// changed from one set of properties to the next.
    static func signals(from old: Properties, to new: Properties) -> [(name: String, arguments: [DBusMessageArgument])] {
        var signals: [(name: String, arguments: [DBusMessageArgument])] = []
        if old.title != new.title || old.id != new.id { signals.append(("NewTitle", [])) }
        if old.toolTip != new.toolTip { signals.append(("NewToolTip", [])) }
        if old.status != new.status { signals.append(("NewStatus", [.string(new.status.rawValue)])) }
        if old.hasMenu != new.hasMenu || old.opensMenu != new.opensMenu { signals.append(("NewMenu", [])) }
        if old.image != new.image { signals.append(("NewIcon", [])) }
        return signals
    }

    private static func run(_ requests: AsyncStream<Request>, properties: Properties, address: String?, handlers: Handlers) async {
        let connection: DBusConnection
        do {
            if let address {
                connection = try await DBusConnection.connect(to: address)
            } else {
                connection = try await DBusConnection.connect(to: .session)
            }
        } catch {
            handlers.shown()
            // Nothing is shown; barriers still pass.
            for await request in requests {
                if case let .barrier(continuation) = request { continuation.resume() }
            }
            return
        }
        let state = State(properties)
        let exporter = DBusMenuExporter(connection: connection, path: menuPath, menu: .root([])) { event in
            guard event.kind == .clicked else { return }
            handlers.menuClick(event.id)
        } onAboutToShow: { id in
            await handlers.menuAboutToShow(id)
            await handlers.served()
        }
        await exporter.export()
        if await MenuBarItemClient.isHostAvailable(on: connection) {
            await runAsMenuBarItem(requests, properties: properties, connection: connection, exporter: exporter, handlers: handlers)
            return
        }
        await connection.export(DBusExportedObject([implementation(state, handlers)]), at: itemPath)

        // Registered now, and again whenever a watcher starts.
        let owners = try? await connection.signals(
            interface: DBusInterface(rawValue: "org.freedesktop.DBus")!,
            member: DBusMember(rawValue: "NameOwnerChanged")!,
            sender: DBusBusName(rawValue: "org.freedesktop.DBus")!
        )
        let following = owners.map { owners in
            Task {
                for await message in owners {
                    guard message.arguments.count == 3,
                          case let .string(name) = message.arguments[0], name == watcherName.rawValue,
                          case let .string(owner) = message.arguments[2], !owner.isEmpty
                    else { continue }
                    await register(on: connection)
                }
            }
        }
        await register(on: connection)
        handlers.shown()

        serving: for await request in requests {
            switch request {
            case let .update(properties):
                let old = await state.replace(with: properties)
                for signal in signals(from: old, to: properties) {
                    let message = DBusMessage.Signal(path: itemPath, interface: itemInterface, name: DBusMember(rawValue: signal.name)!)
                    try? await connection.emit(message, arguments: signal.arguments)
                }
            case let .menu(menu):
                await exporter.update(menu)
            case .showMenu:
                // A panel opens a StatusNotifierItem's menu only itself.
                break
            case let .barrier(continuation):
                continuation.resume()
            case .remove:
                break serving
            }
        }
        following?.cancel()
        await exporter.unexport()
        await connection.unexport(at: itemPath)
        // Answered after the messages sent before it are written.
        _ = try? await connection.getBusID()
        await connection.close()
        // Barriers left after the item went: nothing waits for the bus.
        for await request in requests {
            if case let .barrier(continuation) = request { continuation.resume() }
        }
    }

    /// The item as one of Cacao's menu bar's own.
    static func menuBarItem(_ properties: Properties) -> MenuBarItem {
        MenuBarItem(
            identifier: properties.id,
            // Beside a drawing, as a Mac shows a title; alone, the title or
            // else the app's name.
            title: properties.title.isEmpty && properties.image == nil ? properties.id : properties.title,
            toolTip: properties.toolTip,
            image: properties.image.map { MenuBarItem.Image(png: $0.png, scale: $0.scale, isTemplate: $0.isTemplate) },
            isVisible: properties.status != .passive,
            menu: properties.hasMenu ? menuPath : nil,
            opensMenu: properties.hasMenu && properties.opensMenu
        )
    }

    /// Serves the item to Cacao's menu bar, until it's removed.
    private static func runAsMenuBarItem(_ requests: AsyncStream<Request>, properties: Properties, connection: DBusConnection,
                                         exporter: DBusMenuExporter, handlers: Handlers) async {
        let client = MenuBarItemClient(connection: connection, item: menuBarItem(properties)) { click in
            handlers.click(click)
        }
        await client.show()
        handlers.shown()
        serving: for await request in requests {
            switch request {
            case let .update(properties):
                await client.update(menuBarItem(properties))
            case let .menu(menu):
                await exporter.update(menu)
            case .showMenu:
                try? await client.showMenu()
            case let .barrier(continuation):
                continuation.resume()
            case .remove:
                break serving
            }
        }
        await client.remove()
        await exporter.unexport()
        // Answered after the messages sent before it are written.
        _ = try? await connection.getBusID()
        await connection.close()
        // Barriers left after the item went: nothing waits for the bus.
        for await request in requests {
            if case let .barrier(continuation) = request { continuation.resume() }
        }
    }

    private static func register(on connection: DBusConnection) async {
        _ = try? await connection.callMethod(
            destination: watcherName,
            path: watcherPath,
            interface: watcherInterface,
            method: DBusMember(rawValue: "RegisterStatusNotifierItem")!,
            arguments: [.string(itemPath.rawValue)]
        )
    }

    // MARK: The interface

    /// The type a signature of one complete type names.
    private static func type(_ signature: String) -> DBusSignature.ValueType {
        DBusSignature(rawValue: signature)![0]
    }

    /// The item's drawing as an icon's pixmaps, `a(iiay)`: its width and
    /// height in pixels, then its pixels, each alpha, red, green and blue.
    static func iconPixmaps(_ image: Properties.Image?) -> DBusMessageArgument {
        guard let image, image.width > 0, image.height > 0, image.argb.count == image.width * image.height * 4,
              let bytes = DBusMessageArgument.Array(type: .byte, image.argb.map { .byte($0) }),
              let pixmap = DBusMessageArgument.Structure([.int32(Int32(image.width)), .int32(Int32(image.height)), .array(bytes)]),
              let pixmaps = DBusMessageArgument.Array(type: type("(iiay)"), [.struct(pixmap)])
        else { return noPixmaps }
        return .array(pixmaps)
    }

    /// No icons: icon pixmaps, `a(iiay)`, are empty.
    private static let noPixmaps = DBusMessageArgument.array(DBusMessageArgument.Array(type: type("(iiay)"), [])!)

    /// The `(sa(iiay)ss)` tool tip: an icon name, its pixmaps, a title and
    /// a description.
    static func toolTip(_ text: String) -> DBusMessageArgument {
        .struct(DBusMessageArgument.Structure([.string(""), noPixmaps, .string(text), .string("")])!)
    }

    private static func implementation(_ state: State, _ handlers: Handlers) -> DBusInterfaceImplementation {
        func string(_ name: String, _ value: @escaping @Sendable (Properties) -> String) -> DBusInterfaceImplementation.Property {
            .init(name: name, type: .string) { .string(value(await state.properties)) }
        }
        func pixmaps(_ name: String) -> DBusInterfaceImplementation.Property {
            .init(name: name, type: type("a(iiay)")) { noPixmaps }
        }
        // Points: where the pointer was on the screen. The bar shows the
        // menu itself.
        let point = DBusSignature(rawValue: "ii")!
        /// A click near a point: the item is taken to be around it, as tall
        /// as a bar is.
        @Sendable func click(_ button: Click.Button, _ call: DBusMethodCall) {
            var x: Int32 = 0, y: Int32 = 0
            if call.arguments.count == 2, case let .int32(px) = call.arguments[0], case let .int32(py) = call.arguments[1] {
                x = px
                y = py
            }
            let size: Int32 = 24
            handlers.click(Click(button: button, frame: .init(x: x - size / 2, y: max(0, y - size / 2), width: size, height: size)))
        }
        return DBusInterfaceImplementation(
            name: itemInterface,
            methods: [
                .init(name: DBusMember(rawValue: "Activate")!, inputSignature: point, inputNames: ["x", "y"]) { call in
                    click(.primary, call)
                    return []
                },
                .init(name: DBusMember(rawValue: "SecondaryActivate")!, inputSignature: point, inputNames: ["x", "y"]) { call in
                    click(.middle, call)
                    return []
                },
                .init(name: DBusMember(rawValue: "ContextMenu")!, inputSignature: point, inputNames: ["x", "y"]) { call in
                    click(.secondary, call)
                    return []
                },
                .init(name: DBusMember(rawValue: "Scroll")!, inputSignature: DBusSignature(rawValue: "is")!,
                      inputNames: ["delta", "orientation"]) { _ in [] },
            ],
            properties: [
                .init(name: "Category", type: .string) { .string("ApplicationStatus") },
                string("Id") { $0.id },
                string("Title") { $0.title },
                string("Status") { $0.status.rawValue },
                .init(name: "WindowId", type: .int32) { .int32(0) },
                .init(name: "IconName", type: .string) { .string("") },
                .init(name: "IconPixmap", type: type("a(iiay)")) { iconPixmaps(await state.properties.image) },
                .init(name: "OverlayIconName", type: .string) { .string("") },
                pixmaps("OverlayIconPixmap"),
                .init(name: "AttentionIconName", type: .string) { .string("") },
                pixmaps("AttentionIconPixmap"),
                .init(name: "AttentionMovieName", type: .string) { .string("") },
                .init(name: "ToolTip", type: type("(sa(iiay)ss)")) {
                    toolTip(await state.properties.toolTip)
                },
                .init(name: "ItemIsMenu", type: .boolean) {
                    let properties = await state.properties
                    return .boolean(properties.hasMenu && properties.opensMenu)
                },
                .init(name: "Menu", type: .objectPath) {
                    .objectPath(await state.properties.hasMenu ? menuPath : DBusObjectPath(rawValue: "/")!)
                },
            ],
            signals: [
                .init(name: DBusMember(rawValue: "NewTitle")!),
                .init(name: DBusMember(rawValue: "NewIcon")!),
                .init(name: DBusMember(rawValue: "NewAttentionIcon")!),
                .init(name: DBusMember(rawValue: "NewOverlayIcon")!),
                .init(name: DBusMember(rawValue: "NewToolTip")!),
                .init(name: DBusMember(rawValue: "NewStatus")!, signature: DBusSignature(rawValue: "s")!, argumentNames: ["status"]),
                .init(name: DBusMember(rawValue: "NewMenu")!),
            ]
        )
    }
}
