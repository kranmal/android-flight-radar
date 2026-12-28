import Foundation

/// Towns and airports stored in the app, read from the same places.js the Android app uses.
struct Place {
    let name: String, lat: Double, lon: Double

    static let towns = load("TOWNS"), airports = load("AIRPORTS")

    private static let text: String = Bundle.main.url(forResource: "places", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    private static func load(_ list: String) -> [Place] {
        guard let a = text.range(of: "const \(list) = \""), let b = text[a.upperBound...].firstIndex(of: "\"") else { return [] }
        return text[a.upperBound..<b].split(separator: ";").compactMap { row in
            let c = row.split(separator: "|")
            guard c.count == 3, let la = Double(c[1]), let lo = Double(c[2]) else { return nil }
            return Place(name: String(c[0]), lat: la, lon: lo)
        }
    }

    /// Those within reach of a point, with distance and bearing, in list order.
    static func near(_ list: [Place], _ lat: Double, _ lon: Double, _ nm: Double) -> [Spot] {
        let dLat = nm / 60, dLon = nm / (60 * max(0.05, cos(lat * .pi / 180)))
        return list.compactMap { p in
            guard abs(p.lat - lat) <= dLat, abs((p.lon - lon + 540).truncatingRemainder(dividingBy: 360) - 180) <= dLon else { return nil }
            let d = Core.distance(lat, lon, p.lat, p.lon)
            return d <= nm ? Spot(name: p.name, nm: d, brg: Core.bearing(lat, lon, p.lat, p.lon)) : nil
        }
    }
    struct Spot: Equatable { let name: String, nm: Double, brg: Double }
}

/// Remembers the places near the last centre, so turning the radar doesn't search thousands of towns.
@MainActor enum NearPlaces {
    private static var key = "", towns: [Place.Spot] = [], airports: [Place.Spot] = []

    static func get(_ lat: Double, _ lon: Double, _ nm: Double) -> (airports: [Place.Spot], towns: [Place.Spot]) {
        let k = "\(lat) \(lon) \(nm)"
        if k != key {
            key = k
            airports = Array(Place.near(Place.airports, lat, lon, nm).sorted { $0.nm < $1.nm }.prefix(4))
            towns = Array(Place.near(Place.towns, lat, lon, nm).prefix(60))
        }
        return (airports, towns)
    }
}
