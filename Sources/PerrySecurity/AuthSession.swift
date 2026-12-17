import Glibc

private let callerSecuritySession = UInt32.max
private let errSessionInvalidId: Int32 = -60500
private let errSessionInternal: Int32 = -60008
private let sessionHasGraphicAccess: UInt32 = 0x0010
private let sessionHasTTY: UInt32 = 0x0020
private let sessionIsRemote: UInt32 = 0x1000

/// Use the inherited POSIX session ID for the calling process's session.
/// Attributes are derived from the caller's environment and controlling terminal.
@c(_SessionGetInfo)
public func SessionGetInfo(_ session: UInt32, _ sessionID: UnsafeMutablePointer<UInt32>?,
                           _ attributes: UnsafeMutablePointer<UInt32>?) -> Int32 {
    let current = getsid(0)
    guard current > 0 else { return errSessionInternal }
    guard session == callerSecuritySession || session == UInt32(current) else { return errSessionInvalidId }

    sessionID?.pointee = UInt32(current)
    if let attributes {
        var flags: UInt32 = 0
        if getenv("WAYLAND_DISPLAY")?.pointee ?? 0 != 0 || getenv("DISPLAY")?.pointee ?? 0 != 0 {
            flags |= sessionHasGraphicAccess
        }
        let terminal = open("/dev/tty", O_RDONLY | O_CLOEXEC | O_NOCTTY)
        if terminal >= 0 {
            close(terminal)
            flags |= sessionHasTTY
        }
        if getenv("SSH_CONNECTION")?.pointee ?? 0 != 0 {
            flags |= sessionIsRemote
        }
        attributes.pointee = flags
    }
    return 0
}
