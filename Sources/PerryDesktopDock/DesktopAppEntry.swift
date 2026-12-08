/// A Mac app's desktop entry: the file a dock, a launcher and an app grid
/// read for its name, its icon and the command that starts it. Its name is
/// the app's `app_id` (its bundle identifier), which is how a dock ties the
/// app's windows and its launcher entry to it.
public struct DesktopAppEntry: Equatable, Sendable {

    /// The app's name, as its bundle gives it.
    public var name: String
    /// The command that starts the app: Perry, and the bundle.
    public var command: [String]
    /// The icon's file, or nil for none.
    public var icon: String?
    /// The windows' `app_id`.
    public var appID: String
    /// The app's bundle, which marks the entry as one Perry wrote.
    public var bundle: String

    public init(name: String, command: [String], icon: String?, appID: String, bundle: String) {
        self.name = name
        self.command = command
        self.icon = icon
        self.appID = appID
        self.bundle = bundle
    }

    /// The key that marks an entry as Perry's, with the bundle it is for.
    public static let bundleKey = "X-Perry-Bundle"

    /// The file's contents.
    public var contents: String {
        var lines = [
            "[Desktop Entry]",
            "Type=Application",
            "Name=" + Self.escaped(name),
            "Exec=" + command.map(Self.argument).joined(separator: " "),
        ]
        if let icon { lines.append("Icon=" + Self.escaped(icon)) }
        lines += [
            "StartupWMClass=" + Self.escaped(appID),
            Self.bundleKey + "=" + Self.escaped(bundle),
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    /// Whether a file's contents are an entry Perry wrote, which it may
    /// write again; another's is left as it is.
    public static func isOwn(_ contents: String) -> Bool {
        contents.split(separator: "\n").contains { $0.hasPrefix(bundleKey + "=") }
    }

    /// A string value: a backslash before a backslash, and line ends
    /// written out.
    static func escaped(_ value: String) -> String {
        var result = ""
        for character in value {
            switch character {
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: result.append(character)
            }
        }
        return result
    }

    /// One argument of Exec: quoted where it has a character the entry's
    /// own syntax reserves, with a percent sign doubled, then escaped as
    /// any string value is.
    static func argument(_ value: String) -> String {
        let reserved: Set<Character> = [" ", "\t", "\n", "\"", "'", "\\", ">", "<", "~", "|", "&", ";", "$", "*", "?", "#", "(", ")", "`"]
        var result = ""
        for character in value {
            switch character {
            case "\"", "`", "$", "\\": result += "\\" + String(character)
            case "%": result += "%%"
            default: result.append(character)
            }
        }
        if value.isEmpty || value.contains(where: reserved.contains) { result = "\"" + result + "\"" }
        return escaped(result)
    }
}
