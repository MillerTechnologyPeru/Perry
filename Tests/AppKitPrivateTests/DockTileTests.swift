import Testing
@testable import AppKitPrivate
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Writes down what it is told.
private final class RecordingSink: DockTileSink {
    var events: [String] = []
    func setBadge(_ label: String?) { events.append("badge \(label ?? "nil")") }
    #if canImport(CoreGraphics)
    func setPicture(_ picture: CGImage?) { events.append("picture \(picture.map { "\($0.width)x\($0.height)" } ?? "nil")") }
    #endif
    func requestAttention(_ request: Int, critical: Bool) { events.append("attention \(request) \(critical)") }
    func cancelAttention(_ request: Int) { events.append("cancel \(request)") }
    func dockMenuChanged() { events.append("menu") }
}

@Suite("Dock tile", .serialized) struct DockTileTests {
    @Test func silentByDefault() {
        #expect(DockTileSinks.current is SilentDockTileSink)
    }

    @Test func installedSinkIsTold() {
        let sink = RecordingSink()
        let previous = DockTileSinks.current
        DockTileSinks.current = sink
        defer { DockTileSinks.current = previous }
        DockTileSinks.current.setBadge("3")
        DockTileSinks.current.setBadge(nil)
        DockTileSinks.current.requestAttention(0, critical: true)
        DockTileSinks.current.cancelAttention(0)
        DockTileSinks.current.dockMenuChanged()
        #expect(sink.events == ["badge 3", "badge nil", "attention 0 true", "cancel 0", "menu"])
    }

    @Test func attentionRequestsAreNumbered() {
        var requests = AttentionRequests()
        let first = requests.make(), second = requests.make()
        #expect(first == 0 && second == 1)
        #expect(requests.isOpen(first) && requests.cancel(first) && !requests.isOpen(first))
        #expect(!requests.cancel(first) && !requests.cancel(7))
        #expect(requests.make() == 2)
    }

    @Test func badgeText() {
        #expect(dockBadgeText(for: "12") == "12")
        #expect(dockBadgeText(for: nil) == nil)
        #expect(dockBadgeText(for: "") == nil)
        #expect(dockBadgeText(for: "  ") == nil)
    }
}
