import Foundation
import FoundationXML

/// City-level locations from the desktop's installed weather location catalog.
/// No position or search query has to leave the machine to look up a city.
struct GeoCity: Sendable {
    let name: String
    let state: String?
    let country: String
    let countryCode: String
    let timeZone: String
    let latitude: Double
    let longitude: Double

    func distance(latitude: Double, longitude: Double) -> Double {
        let radians = Double.pi / 180
        let first = self.latitude * radians
        let second = latitude * radians
        let dLat = second - first
        let dLon = (longitude - self.longitude) * radians
        let a = pow(sin(dLat / 2), 2) + cos(first) * cos(second) * pow(sin(dLon / 2), 2)
        return 6_371_008.8 * 2 * asin(min(1, sqrt(max(0, a))))
    }
}

enum GeoCityCatalog {
    static let cities: [GeoCity] = {
        let path = ProcessInfo.processInfo.environment["PERRY_GEO_CITY_DATABASE"]
            ?? "/usr/share/libgweather-4/Locations.xml"
        guard let parser = XMLParser(contentsOf: URL(fileURLWithPath: path)) else { return [] }
        let catalog = CityParser()
        parser.delegate = catalog
        parser.shouldResolveExternalEntities = false
        return parser.parse() ? catalog.cities : []
    }()

    static func nearest(latitude: Double, longitude: Double) -> GeoCity? {
        guard abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        let closest = cities.min { $0.distance(latitude: latitude, longitude: longitude) < $1.distance(latitude: latitude, longitude: longitude) }
        // A city catalog is unsuitable for reverse geocoding in remote areas.
        guard let closest, closest.distance(latitude: latitude, longitude: longitude) <= 100_000 else { return nil }
        return closest
    }

    static func matching(_ query: String, limit: Int) -> [GeoCity] {
        let words = normalized(query).split { $0.isWhitespace || $0 == "," }
        guard !words.isEmpty, limit > 0 else { return [] }
        return Array(cities.lazy.filter { city in
            let description = normalized([city.name, city.state ?? "", city.country, city.countryCode].joined(separator: " "))
            return words.allSatisfy { description.contains($0) }
        }.prefix(limit))
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

private final class CityParser: NSObject, XMLParserDelegate {
    private struct Scope {
        let kind: String
        let depth: Int
        var name = ""
        var countryCode = ""
        var timeZone = ""
        var coordinates = ""
    }

    private var scope: [Scope] = []
    private var depth = 0
    private var field: String?
    private var text = ""
    var cities: [GeoCity] = []

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        depth += 1
        if ["country", "state", "city"].contains(name) {
            scope.append(Scope(kind: name, depth: depth))
        } else if scope.last?.depth == depth - 1, ["_name", "iso-code", "tz-hint", "coordinates"].contains(name) {
            field = name
            text = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if field != nil { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        defer { depth -= 1 }
        if field == name, !scope.isEmpty {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let index = scope.count - 1
            switch name {
            case "_name": scope[index].name = value
            case "iso-code": scope[index].countryCode = value
            case "tz-hint": scope[index].timeZone = value
            case "coordinates": scope[index].coordinates = value
            default: break
            }
            field = nil
        }
        guard scope.last?.depth == depth else { return }
        let current = scope.removeLast()
        guard current.kind == "city", !current.name.isEmpty,
              let country = scope.last(where: { $0.kind == "country" }), !country.countryCode.isEmpty else { return }
        let coordinates = current.coordinates.split(whereSeparator: \.isWhitespace)
        guard coordinates.count == 2, let latitude = Double(coordinates[0]), let longitude = Double(coordinates[1]),
              abs(latitude) <= 90, abs(longitude) <= 180 else { return }
        let zone = ([current] + Array(scope.reversed())).first { !$0.timeZone.isEmpty }?.timeZone
        guard let zone, TimeZone(identifier: zone) != nil else { return }
        cities.append(GeoCity(name: current.name, state: scope.last(where: { $0.kind == "state" })?.name,
                              country: country.name, countryCode: country.countryCode, timeZone: zone,
                              latitude: latitude, longitude: longitude))
    }
}
