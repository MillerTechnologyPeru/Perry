import CPerryGeometry
import PerryObjCInterop

// CLGeocoder, with no geocoding service: each request completes on the
// main queue with no placemarks and kCLErrorNetwork. CLPlacemark holds a
// location and an address dictionary, as MKPlacemark makes them.

/// CLError: network 2.
private let networkError = 2

@ObjCClass("CLGeocoder")
open class CLGeocoder: NSObject {
    /// void (^)(NSArray<CLPlacemark *> *placemarks, NSError *error).
    private func fail(_ completionHandler: ObjCBlock?) {
        guard let completionHandler else { return }
        Dispatch.onMain {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
            completionHandler.function(as: Invoke.self)(completionHandler.object, nil, NSError.location(networkError).objcObject)
        }
    }

    @ObjCMethod("isGeocoding") func isGeocoding() -> Bool { false }
    @ObjCMethod("cancelGeocode") func cancelGeocode() {}

    @ObjCMethod("geocodeAddressString:completionHandler:")
    func geocode(addressString: String?, completionHandler: ObjCBlock?) { fail(completionHandler) }

    @ObjCMethod("geocodeAddressString:inRegion:completionHandler:")
    func geocode(addressString: String?, in region: NSObject?, completionHandler: ObjCBlock?) { fail(completionHandler) }

    @ObjCMethod("geocodeAddressString:inRegion:preferredLocale:completionHandler:")
    func geocode(addressString: String?, in region: NSObject?, preferredLocale: NSObject?, completionHandler: ObjCBlock?) {
        fail(completionHandler)
    }

    @ObjCMethod("geocodeAddressDictionary:completionHandler:")
    func geocode(addressDictionary: NSObject?, completionHandler: ObjCBlock?) { fail(completionHandler) }

    @ObjCMethod("geocodePostalAddress:completionHandler:")
    func geocode(postalAddress: NSObject?, completionHandler: ObjCBlock?) { fail(completionHandler) }

    @ObjCMethod("reverseGeocodeLocation:completionHandler:")
    func reverseGeocode(_ location: NSObject?, completionHandler: ObjCBlock?) { fail(completionHandler) }

    @ObjCMethod("reverseGeocodeLocation:preferredLocale:completionHandler:")
    func reverseGeocode(_ location: NSObject?, preferredLocale: NSObject?, completionHandler: ObjCBlock?) { fail(completionHandler) }
}

final class PlacemarkState: ObjectState {
    var location: CLLocation?
    var addressDictionary: NSDictionary?
    var region: NSObject?
    var areasOfInterest: NSObject?
    var name: String?
    var postalAddress: NSObject?
    var timeZone: NSObject?
}

@ObjCClass("CLPlacemark")
open class CLPlacemark: NSObject {
    static let states = StateTable<PlacemarkState>()
    var placemark: PlacemarkState { CLPlacemark.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        CLPlacemark.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CLPlacemark.objCClass.pointer)
    }

    @ObjCMethod("initWithPlacemark:")
    func initialize(placemark other: CLPlacemark) -> Self {
        let state = placemark, source = other.placemark
        (state.location, state.addressDictionary, state.region, state.areasOfInterest) =
            (source.location, source.addressDictionary, source.region, source.areasOfInterest)
        (state.name, state.postalAddress, state.timeZone) = (source.name, source.postalAddress, source.timeZone)
        return self
    }

    /// Darwin's own initializer, which MKPlacemark's call.
    @ObjCMethod("initWithLocation:addressDictionary:region:areasOfInterest:")
    func initialize(location: CLLocation?, addressDictionary: NSDictionary?, region: NSObject?, areasOfInterest: NSObject?) -> Self {
        (placemark.location, placemark.addressDictionary, placemark.region, placemark.areasOfInterest) =
            (location, addressDictionary, region, areasOfInterest)
        return self
    }

    @ObjCClassMethod("placemarkWithLocation:name:postalAddress:")
    static func make(_ cls: ObjCClass, location: CLLocation?, name: String?, postalAddress: NSObject?) -> CLPlacemark {
        let mark = cls.object.newInstance().unsafeCast(to: CLPlacemark.self)
        mark.placemark.location = location
        mark.placemark.name = name
        mark.placemark.postalAddress = postalAddress
        return mark
    }

    /// GeoServices supplies a map item at the requested coordinate, with
    /// address and time-zone information from its geocoding result.
    @ObjCClassMethod("placemarkWithGEOMapItem:")
    static func make(_ cls: ObjCClass, mapItem: NSObject?) -> CLPlacemark? {
        guard let mapItem, mapItem.responds(to: "coordinate") else { return nil }
        let coordinate = mapItem.geoCoordinate()
        guard Coordinates.isValid(coordinate) else { return nil }
        let mark = cls.object.newInstance().unsafeCast(to: CLPlacemark.self)
        mark.placemark.location = CLLocation.objCClass.object.allocated().unsafeCast(to: CLLocation.self)
            .initialize(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if mapItem.responds(to: "addressDictionary") { mark.placemark.addressDictionary = mapItem.geoAddressDictionary() }
        if mapItem.responds(to: "timeZone") { mark.placemark.timeZone = mapItem.geoTimeZone() }
        if mapItem.responds(to: "name") { mark.placemark.name = mapItem.geoName() }
        return mark
    }

    @ObjCMethod("location") func location() -> CLLocation? { placemark.location }
    @ObjCMethod("region") func region() -> NSObject? { placemark.region }
    @ObjCMethod("areasOfInterest") func areasOfInterest() -> NSObject? { placemark.areasOfInterest }
    @ObjCMethod("addressDictionary") func addressDictionary() -> NSDictionary? { placemark.addressDictionary }
    @ObjCMethod("timeZone") func timeZone() -> NSObject? { placemark.timeZone }
    @ObjCMethod("postalAddress") func postalAddress() -> NSObject? { placemark.postalAddress }
    @ObjCMethod("inlandWater") func inlandWater() -> String? { nil }
    @ObjCMethod("ocean") func ocean() -> String? { nil }

    /// The address's fields, under the Address Book keys Darwin uses.
    private func field(_ key: String, postal selector: String? = nil) -> String? {
        if let value = placemark.addressDictionary?.object(forKey: key)?.stringValue { return value }
        guard let address = placemark.postalAddress, let selector, address.responds(to: selector) else { return nil }
        typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
        let value = unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(address.objcObject, ObjCRuntime.selector(selector))
        return value.map { String(objCArgument: $0) }
    }

    @ObjCMethod("name") func name() -> String? { placemark.name ?? field("Name") }
    @ObjCMethod("thoroughfare") func thoroughfare() -> String? { field("Thoroughfare", postal: "street") }
    @ObjCMethod("subThoroughfare") func subThoroughfare() -> String? { field("SubThoroughfare") }
    @ObjCMethod("locality") func locality() -> String? { field("City", postal: "city") }
    @ObjCMethod("subLocality") func subLocality() -> String? { field("SubLocality", postal: "subLocality") }
    @ObjCMethod("administrativeArea") func administrativeArea() -> String? { field("State", postal: "state") }
    @ObjCMethod("subAdministrativeArea") func subAdministrativeArea() -> String? { field("SubAdministrativeArea", postal: "subAdministrativeArea") }
    @ObjCMethod("postalCode") func postalCode() -> String? { field("ZIP", postal: "postalCode") }
    @ObjCMethod("ISOcountryCode") func isoCountryCode() -> String? { field("CountryCode", postal: "ISOCountryCode") }
    @ObjCMethod("country") func country() -> String? { field("Country", postal: "country") }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { ObjCRuntime.retain(objcObject) }
}

extension NSObject {
    var stringValue: String { String(objCArgument: objcObject) }

    @ObjCMethod("coordinate") func geoCoordinate() -> CLLocationCoordinate2D
    @ObjCMethod("addressDictionary") func geoAddressDictionary() -> NSDictionary?
    @ObjCMethod("timeZone") func geoTimeZone() -> NSObject?
    @ObjCMethod("name") func geoName() -> String?
}
