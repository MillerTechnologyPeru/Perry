import CPerryGeometry
import struct Foundation.Locale
import Glibc
import PerryObjCInterop
import Synchronization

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

@ObjCWrapper("NSTimeZone")
class GeoTimeZone: NSObject {
    @ObjCClassMethod("timeZoneWithName:") static func make(_ name: String) -> GeoTimeZone?
}

@ObjCProtocol("GEOMapItem")
protocol GeoMapItemProtocol {
    @ObjCRequired("coordinate") func coordinate() -> CLLocationCoordinate2D
    @ObjCRequired("name") func name() -> String
}

/// A city-level map item with the actual input coordinate for a reverse
/// lookup, or the catalog's city coordinates for a search result.
@ObjCClass("PerryGeoMapItem")
final class GeoMapItem: NSObject, GeoMapItemProtocol {
    private var city: GeoCity?
    private var position = CLLocationCoordinate2D()

    init(city: GeoCity, coordinate: CLLocationCoordinate2D) {
        self.city = city
        position = coordinate
        super.init()
    }

    required init(objcObject: UnsafeMutableRawPointer, ownership: ObjCOwnership) {
        super.init(objcObject: objcObject, ownership: ownership)
    }

    @ObjCMethod("coordinate") func coordinate() -> CLLocationCoordinate2D { position }
    @ObjCMethod("name") func name() -> String { city?.name ?? "" }
    @ObjCMethod("locality") func locality() -> String? { city?.name }
    @ObjCMethod("administrativeArea") func administrativeArea() -> String? { city?.state }
    @ObjCMethod("country") func country() -> String? { city?.country }
    @ObjCMethod("countryCode") func countryCode() -> String? { city?.countryCode }
    @ObjCMethod("timeZone") func timeZone() -> GeoTimeZone? { city.flatMap { GeoTimeZone.make($0.timeZone) } }

    @ObjCMethod("addressDictionary")
    func addressDictionary() -> NSObject {
        let dictionary = NSMutableDictionary.empty()
        if let city {
            dictionary.set(string: city.name, forKey: "Name")
            dictionary.set(string: city.name, forKey: "City")
            if let state = city.state { dictionary.set(string: state, forKey: "State") }
            dictionary.set(string: city.country, forKey: "Country")
            dictionary.set(string: city.countryCode, forKey: "CountryCode")
        }
        return dictionary
    }
}

@ObjCClass("PerryGeoMapServiceTicket")
final class GeoMapServiceTicket: NSObject {
    private let cancelled = Mutex(false)
    private var items: [GeoMapItem] = []

    init(items: [GeoMapItem]) {
        self.items = items
        super.init()
    }

    required init(objcObject: UnsafeMutableRawPointer, ownership: ObjCOwnership) {
        super.init(objcObject: objcObject, ownership: ownership)
    }

    @ObjCMethod("cancel") func cancel() { cancelled.withLock { $0 = true } }

    private final class Delivery {
        let ticket: GeoMapServiceTicket
        let handler: ObjCBlock

        init(ticket: GeoMapServiceTicket, handler: ObjCBlock) {
            self.ticket = ticket
            self.handler = handler
        }

        func deliver() {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
            ObjCRuntime.autoreleasepool {
                let wasCancelled = ticket.cancelled.withLock { $0 }
                let items = wasCancelled ? [] : ticket.items
                let results = items.isEmpty ? nil : NSMutableArray.of(items)
                let error = items.isEmpty ? NSErrorObject.make(domain: "kCLErrorDomain", code: wasCancelled ? 10 : 8, userInfo: nil) : nil
                handler.function(as: Invoke.self)(handler.object, results?.objcObject, error?.objcObject)
            }
        }
    }

    @ObjCMethod("submitWithHandler:auditToken:timeout:networkActivity:queue:")
    func submit(handler: ObjCBlock?, auditToken: NSObject?, timeout: Int64, networkActivity: ObjCBlock?, queue: NSObject?) {
        guard let handler else { return }
        let context = Unmanaged.passRetained(Delivery(ticket: self, handler: handler)).toOpaque()
        Updates.dispatchAsync(queue?.objcObject ?? Updates.mainQueue, context) { raw in
            guard let raw else { return }
            Unmanaged<Delivery>.fromOpaque(raw).takeRetainedValue().deliver()
        }
    }
}

@ObjCClass("GEOMapServiceTraits")
final class GeoMapServiceTraits: NSObject {
    private var requestedLocale: NSObject?
    private var requestedDisplayRegion: String?

    @ObjCMethod("locale") func locale() -> NSObject? { requestedLocale }
    @ObjCMethod("setLocale:") func setLocale(_ locale: NSObject?) { requestedLocale = locale }

    @ObjCMethod("displayRegion") func displayRegion() -> String? { requestedDisplayRegion }
    @ObjCMethod("setDisplayRegion:") func setDisplayRegion(_ region: String?) { requestedDisplayRegion = region }

    @ObjCMethod("copyWithZone:")
    func copy(_ zone: UnsafeRawPointer?) -> GeoMapServiceTraits {
        let copy = GeoMapServiceTraits()
        copy.requestedLocale = requestedLocale
        copy.requestedDisplayRegion = requestedDisplayRegion
        return copy
    }
}

/// GeoServices' searches at city granularity, using the installed desktop
/// weather location catalog. A ticket delivers its results on the caller's
/// queue, just as a network-backed GeoServices request does.
@ObjCClass("GEOMapService")
final class GEOMapService: NSObject {
    nonisolated(unsafe) private static let shared = GEOMapService()

    @ObjCClassMethod("sharedService") static func sharedService() -> GEOMapService { shared }
    @ObjCMethod("defaultTraits") func defaultTraits() -> GeoMapServiceTraits { GeoMapServiceTraits() }

    /// Offline city lookups do not have an Apple Maps client metadata blob.
    @ObjCMethod("serializedClientMetadataForTraits:")
    func serializedClientMetadata(for traits: NSObject?) -> NSObject? { nil }

    @ObjCMethod("ticketForReverseGeocodeCoordinate:shiftLocationsIfNeeded:preserveOriginalLocation:traits:")
    func reverseGeocode(_ coordinate: CLLocationCoordinate2D, shift: Bool, preserve: Bool, traits: NSObject?) -> GeoMapServiceTicket {
        let item = GeoCityCatalog.nearest(latitude: coordinate.latitude, longitude: coordinate.longitude).map {
            GeoMapItem(city: $0, coordinate: coordinate)
        }
        return GeoMapServiceTicket(items: item.map { [$0] } ?? [])
    }

    @ObjCMethod("ticketForForwardGeocodeString:maxResults:traits:")
    func forwardGeocode(_ query: String?, maxResults: UInt32, traits: NSObject?) -> GeoMapServiceTicket {
        let items = GeoCityCatalog.matching(query ?? "", limit: Int(maxResults)).map { city in
            GeoMapItem(city: city, coordinate: CLLocationCoordinate2D(latitude: city.latitude, longitude: city.longitude))
        }
        return GeoMapServiceTicket(items: items)
    }
}
