// Compile in the Foundation module alongside ObservationToken.swift.
// The C entry point exercises the same Objective-C center used by SDK apps.
@available(*, unavailable)
@_cdecl("exercise")
public func exercise(_ c: NSNotificationCenter, _ a: NSObject, _ b: NSObject,
                     _ post: @convention(c) () -> Int32) -> Int32 {
    typealias Token = NSNotificationCenter.ObservationToken
    var first: Token? = Token(center: c, observer: a)
    let second = Token(center: c, observer: b)
    var copy = first
    guard copy == first, copy != second, copy.hashValue == first.hashValue else { return 1 }
    first = nil
    guard withExtendedLifetime(copy, { post() }) == 2 else { return 2 }
    copy = nil
    guard post() == 1 else { return 3 }
    c.removeObserver(second)
    c.removeObserver(second)
    return post() == 0 ? 0 : 4
}
