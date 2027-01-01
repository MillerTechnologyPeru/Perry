import Foundation
import Testing

/// Steamworks over a stand-in for the Linux client's steamclient.so
/// (Tests/Fixtures/steam).
@Suite(.enabled(if: TestEnvironment.canRunFixtures, "needs an arm64 host, clang and ld64.lld"))
struct SteamAPITests {

    /// The game, beside the libsteam_api.dylib it ships, and the settings
    /// that have it find the stand-in running.
    private func game(shipsLibrary: Bool = true) throws -> (URL, [String: String]) {
        let directory = try FixtureBuilder.directory(shipsLibrary ? "steam-game" : "steam-game-alone")
        let library = directory.appending(path: "libsteam_api.dylib")
        let game = directory.appending(path: "game")
        try FixtureBuilder.build(["steam/steam_api.c"], output: library, dylibInstallName: "@rpath/libsteam_api.dylib")
        try FixtureBuilder.build(["steam/game.c"], output: game, linkFlags: ["-rpath", "@executable_path"], libraries: [library])
        if !shipsLibrary {
            try FileManager.default.removeItem(at: library)
        }
        let client = directory.appending(path: "steamclient.so")
        let result = try run(#require(TestEnvironment.llvmBin).appending(path: "clang"), [
            "-shared", "-fPIC", "-o", client.path, TestEnvironment.fixtures.appending(path: "steam/steamclient.c").path,
        ])
        guard result.status == 0 else { throw TestError.commandFailed("clang steamclient.c", result) }
        let home = directory.appending(path: "home/.steam")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("\(ProcessInfo.processInfo.processIdentifier)\n".utf8).write(to: home.appending(path: "steam.pid"))
        return (game, [
            "PERRY_STEAM_HOME": directory.appending(path: "home").path, "PERRY_STEAMCLIENT": client.path, "SteamAppId": "480",
        ])
    }

    @Test("A game that links the flat functions calls them from its own libsteam_api")
    func flatFunctions() throws {
        let (game, environment) = try game()
        let result = try runPerry([game.path], environment: environment)
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout.lines == [
            "before 0",
            "init 0",
            "apps STEAMAPPS_INTERFACE_VERSION009",
            "utils SteamUtils010",
            "sockets SteamNetworkingSockets012",
            "server 0",
            "same 1",
            "sum 285.875",
            "sum 285.875",
        ])
    }

    @Test("A flat function the game's library doesn't have is reported when it is called")
    func missingFlatFunction() throws {
        let (game, environment) = try game(shipsLibrary: false)
        let result = try runPerry([game.path], environment: environment)
        #expect(result.signaled)
        #expect(result.stdout.lines == ["before 0", "init 0"])
        #expect(result.stderr.contains("perry: unimplemented: _SteamAPI_ISteamApps_GetCurrentGameLanguage"))
    }
}
