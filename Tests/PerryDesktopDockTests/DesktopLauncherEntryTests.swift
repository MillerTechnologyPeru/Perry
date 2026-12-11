import DBus
@testable import PerryDesktopDock
import Testing

/// `Update`'s properties, by name.
private func properties(_ state: DesktopLauncherEntry.State) -> [String: DBusMessageArgument] {
    let arguments = DesktopLauncherEntry.arguments(appURI: "application://com.example.Mail.desktop", state: state)
    guard arguments.count == 2, case let .dictionary(dictionary) = arguments[1] else { return [:] }
    var values: [String: DBusMessageArgument] = [:]
    for entry in dictionary {
        guard case let .string(key) = entry.key, case let .variant(variant) = entry.value else { continue }
        values[key] = variant.element
    }
    return values
}

@Test func appURINamesTheDesktopEntry() {
    let arguments = DesktopLauncherEntry.arguments(appURI: "application://com.example.Mail.desktop", state: .init())
    #expect(arguments.first == .string("application://com.example.Mail.desktop"))
}

@Test func badgeAndAttention() {
    let values = properties(.init(count: 7, urgent: true))
    #expect(values["count"] == .int64(7))
    #expect(values["count-visible"] == .boolean(true))
    #expect(values["progress-visible"] == .boolean(false))
    #expect(values["urgent"] == .boolean(true))
}

@Test func nothingShownSendsEveryPropertyOff() {
    // So a dock that missed an update still hears every property.
    let values = properties(.init())
    #expect(values["count-visible"] == .boolean(false))
    #expect(values["progress-visible"] == .boolean(false))
    #expect(values["urgent"] == .boolean(false))
}

@Test func progressIsClamped() {
    #expect(properties(.init(progress: 1.5))["progress"] == .double(1))
    #expect(properties(.init(progress: 0.25))["progress"] == .double(0.25))
}

@Test func wordsOnTheBadgeGoBesideTheCount() {
    // A count is the count alone; words go in the label, with no count.
    let words = properties(.init(label: "New"))
    #expect(words["x-badge-label"] == .string("New"))
    #expect(words["count-visible"] == .boolean(false))
    let count = properties(.init(count: 3, label: "New"))
    #expect(count["x-badge-label"] == .string(""))
    #expect(count["count-visible"] == .boolean(true))
}

@Test func quicklistNamesTheMenuWhileThereIsOne() {
    func quicklist(hasMenu: Bool) -> DBusMessageArgument? {
        let arguments = DesktopLauncherEntry.arguments(appURI: "application://com.example.Mail.desktop", state: .init(), hasMenu: hasMenu)
        guard case let .dictionary(dictionary) = arguments[1] else { return nil }
        for entry in dictionary {
            if case .string("quicklist") = entry.key, case let .variant(variant) = entry.value { return variant.element }
        }
        return nil
    }
    #expect(quicklist(hasMenu: true) == .string("/com/canonical/unity/launcherentry/perry/menu"))
    #expect(quicklist(hasMenu: false) == .string(""))
}

@Test func aPictureForTheIconIsSentAsItsBytes() {
    let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
    #expect(properties(.init(icon: png))["x-icon-png"] == .array(.init(type: .byte, png.map { .byte($0) })!))
    // Without one, the property is sent empty, so the dock drops the last.
    #expect(properties(.init())["x-icon-png"] == .array(.init(type: .byte)))
}

@Test func theAppIsAskedForwardAtThePathItsIDGives() {
    #expect(DesktopLauncherEntry.applicationPath(appID: "com.example.Mail")?.rawValue == "/com/example/Mail")
    #expect(DesktopLauncherEntry.applicationPath(appID: "org.m0k.transmission")?.rawValue == "/org/m0k/transmission")
    #expect(DesktopLauncherEntry.applicationPath(appID: "com.example.my-app")?.rawValue == "/com/example/my_app")
    #expect(DesktopLauncherEntry.applicationPath(appID: "") == nil)
    #expect(DesktopLauncherEntry.applicationPath(appID: "two..dots") == nil)
}

@Test func theAppOwnsItsIDAsItsNameWhereThatMakesOne() {
    #expect(DesktopLauncherEntry.busName(appID: "org.m0k.transmission")?.rawValue == "org.m0k.transmission")
    #expect(DesktopLauncherEntry.busName(appID: "com.example.my-app")?.rawValue == "com.example.my-app")
    #expect(DesktopLauncherEntry.busName(appID: "Transmission") == nil)
    #expect(DesktopLauncherEntry.busName(appID: "com.example.3d") == nil)
    #expect(DesktopLauncherEntry.busName(appID: "") == nil)
}

@Test func withNoBusNoLaunchHandsOver() async {
    #expect(await DesktopLauncherEntry.handOver(appID: "com.example.Mail", address: "unix:path=/nonexistent/bus") == false)
    #expect(await DesktopLauncherEntry.handOver(appID: "Mail", address: "unix:path=/nonexistent/bus") == false)
}

@Test func filesGoToTheRunningAppAsURIsAndComeBackAsPaths() {
    #expect(DesktopLauncherEntry.fileURI(path: "/home/me/a.torrent") == "file:///home/me/a.torrent")
    #expect(DesktopLauncherEntry.fileURI(path: "/home/me/My File #1.txt") == "file:///home/me/My%20File%20%231.txt")
    for path in ["/home/me/a.torrent", "/home/me/My File #1.txt", "/tmp/caf\u{E9}/100%.txt"] {
        #expect(DesktopLauncherEntry.path(fileURI: DesktopLauncherEntry.fileURI(path: path)) == path)
    }
    #expect(DesktopLauncherEntry.path(fileURI: "file://localhost/tmp/a") == "/tmp/a")
    #expect(DesktopLauncherEntry.path(fileURI: "file://elsewhere/tmp/a") == nil)
    #expect(DesktopLauncherEntry.path(fileURI: "https://example.com/a") == nil)
    #expect(DesktopLauncherEntry.path(fileURI: "file:///tmp/%zz") == nil)
    #expect(DesktopLauncherEntry.path(fileURI: "file:///tmp/%00") == nil)
    #expect(DesktopLauncherEntry.path(fileURI: "file:///tmp/%4") == nil)
}
