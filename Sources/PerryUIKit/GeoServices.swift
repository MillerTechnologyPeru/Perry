import struct Foundation.Locale
import Glibc
import PerryObjCInterop

@ObjCClass("GEOCountryConfiguration")
open class GEOCountryConfiguration: NSObject {
    nonisolated(unsafe) private static let shared = GEOCountryConfiguration()

    @ObjCClassMethod("sharedConfiguration")
    static func sharedConfiguration() -> GEOCountryConfiguration { shared }

    @ObjCMethod("countryCode")
    func countryCode() -> String? {
        // Foundation's default locale on Linux can be en_001 even when the
        // desktop supplies a more specific region in its locale variables.
        for key in ["LC_ALL", "LC_ADDRESS", "LANG"] {
            guard let value = getenv(key), value.pointee != 0 else { continue }
            if let region = Locale(identifier: String(cString: value)).region {
                return region.identifier
            }
            break
        }
        return Locale.current.region?.identifier
    }
}
