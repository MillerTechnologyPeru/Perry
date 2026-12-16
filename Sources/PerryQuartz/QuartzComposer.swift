import CPerryGeometry
import PerryInterface
import PerryObjCInterop
import Synchronization

// Quartz Composer's process-wide log sink. The callback is a guest
// function pointer, owned by the caller. Passing NULL clears the sink.
private let logCallback = Mutex<UInt>(0)

@c(_GFSetLogMessageCallback)
public func GFSetLogMessageCallback(_ callback: UnsafeRawPointer?) {
    logCallback.withLock { $0 = UInt(bitPattern: callback) }
}

func loadQuartzDigest(_ info: perry_startup_info) {
    guard let lookup = info.lookup_symbol else { return }
    md5 = "/usr/lib/libSystem.B.dylib".withCString { library in
        "_CC_MD5".withCString { lookup(library, $0) }.map { unsafeBitCast($0, to: Digest.self) }
    }
}

private typealias Digest = @convention(c) (UnsafeRawPointer?, UInt32, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
nonisolated(unsafe) private var md5: Digest?

@c(_QCMD5WithString)
public func QCMD5WithString(_ string: UnsafeMutableRawPointer?) -> PerryQCMD5 {
    var result = PerryQCMD5()
    guard let string, let md5 else { return result }
    var text = String(objCArgument: string)
    text.withUTF8 { bytes in
        guard let length = UInt32(exactly: bytes.count) else { return }
        _ = md5(bytes.baseAddress, length, &result)
    }
    return result
}
