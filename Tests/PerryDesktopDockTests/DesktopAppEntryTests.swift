@testable import PerryDesktopDock
import Testing

@Test func entryNamesTheAppItsIconAndItsCommand() {
    let entry = DesktopAppEntry(name: "Mail", command: ["/usr/bin/perry", "/Applications/Mail.app"],
                                icon: "/home/me/.local/share/perry/icons/com.example.Mail.png",
                                appID: "com.example.Mail", bundle: "/Applications/Mail.app")
    #expect(entry.contents == """
        [Desktop Entry]
        Type=Application
        Name=Mail
        Exec=/usr/bin/perry /Applications/Mail.app
        Icon=/home/me/.local/share/perry/icons/com.example.Mail.png
        StartupWMClass=com.example.Mail
        X-Perry-Bundle=/Applications/Mail.app

        """)
    #expect(DesktopAppEntry.isOwn(entry.contents))
}

@Test func withoutAnIconNoIconIsNamed() {
    let entry = DesktopAppEntry(name: "Mail", command: ["perry"], icon: nil, appID: "mail", bundle: "/Mail.app")
    #expect(!entry.contents.contains("Icon="))
}

@Test func argumentsWithReservedCharactersAreQuoted() {
    #expect(DesktopAppEntry.argument("/Applications/Mail.app") == "/Applications/Mail.app")
    #expect(DesktopAppEntry.argument("/Applications/Text Edit.app") == "\"/Applications/Text Edit.app\"")
    // Quoted, a dollar sign and a backslash take a backslash, which the
    // string's own escaping doubles; a percent sign is doubled.
    #expect(DesktopAppEntry.argument("a $b") == "\"a \\\\$b\"")
    #expect(DesktopAppEntry.argument("100%") == "100%%")
    #expect(DesktopAppEntry.argument("") == "\"\"")
}

@Test func anotherProgramsEntryIsNotPerrys() {
    #expect(!DesktopAppEntry.isOwn("[Desktop Entry]\nType=Application\nName=Mail\nExec=mail\n"))
}
