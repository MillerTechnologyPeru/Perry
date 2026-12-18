import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryate: the provider for /usr/lib/libate.dylib, Apple's texture
// encoder. Its encoders are objects (OS_at_encoder), as at_encoder_t is an
// OS object that os_retain and os_release count; the work is in CPerryASTC.

private let libobjc = "/usr/lib/libobjc.A.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }) else {
        let line = "perry: AppleTextureEncoder: *** AppleTextureEncoder needs libPerryobjc, which is missing or incomplete\n"
        line.withCString { _ = write(2, $0, strlen($0)) }
        abort()
    }
    return true
}
