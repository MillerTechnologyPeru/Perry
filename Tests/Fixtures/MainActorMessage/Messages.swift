// Build alongside the Foundation overlay in the Foundation module.
@available(*, unavailable)
private struct Changed: NSNotificationCenter.MainActorMessage {
    typealias Subject = NSObject
    let revision: Int
}

@available(*, unavailable)
private struct Unrelated: NSNotificationCenter.MainActorMessage {
    typealias Subject = NSObject
}

@available(*, unavailable)
@MainActor
@_cdecl("checkMessages")
public func checkMessages(_ center: NSNotificationCenter, _ first: NSObject, _ second: NSObject) -> Int32 {
    var filteredTotal = 0
    var total = 0
    let identifier = NSNotificationCenter.BaseMessageIdentifier<Changed>()
    let filtered = center.addObserver(of: first, for: identifier) { filteredTotal += $0.revision }
    let all = center.addObserver(for: Changed.self) { total += $0.revision }
    center.post(Unrelated(), subject: first)
    guard total == 0, filteredTotal == 0 else { return 4 }
    center.post(Changed(revision: 1), subject: first)
    center.post(Changed(revision: 2), subject: second)
    guard filteredTotal == 1, total == 3 else { return 1 }
    center.removeObserver(filtered)
    center.post(Changed(revision: 4), subject: first)
    guard filteredTotal == 1, total == 7 else { return 2 }
    center.removeObserver(all)
    center.post(Changed(revision: 8), subject: second)
    return total == 7 ? 0 : 3
}
