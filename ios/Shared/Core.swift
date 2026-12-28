import Foundation

struct Plane: Identifiable, Equatable {
    var hex = "", call = "", reg = "", code = "", desc = "", squawk = ""
    var lat = 0.0, lon = 0.0, nm = 0.0, brg = 0.0
    var hdg: Double?, kt: Double?
    var alt: Int?, rate: Int?
    var special = false
    /// Closest approach: distance in nm and minutes from now. Nil when it is moving away.
    var cpaNm: Double?, cpaMin: Double?
    var leg: Leg?

    var id: String { hex }
    var name: String { !call.isEmpty ? call : !reg.isEmpty ? reg : hex.uppercased() }
    var type: String { Names.type(code, desc) }
    var airline: String { Names.airline(call) }
    var look: String { Core.compass(brg) }
    var elevation: Double? { alt.map { Core.elevation(Double($0), nm) } }
}

struct Airport: Equatable {
    var code = "", city = ""
    var lat = 0.0, lon = 0.0
}

struct Route: Equatable {
    var airports: [Airport?] = []
    /// Only the bulk look-up gives a verdict. Single look-ups leave this nil.
    var plausible: Bool?

    init(airports: [Airport?] = [], plausible: Bool? = nil) {
        self.airports = airports
        self.plausible = plausible
    }

    init(_ o: [String: Any]) {
        plausible = (o["plausible"] as? NSNumber)?.boolValue
        airports = (o["_airports"] as? [Any] ?? []).map { a in
            guard let j = a as? [String: Any], let la = Core.num(j, "lat"), let lo = Core.num(j, "lon") else { return nil }
            let iata = Core.str(j, "iata"), place = Core.str(j, "location")
            return Airport(code: iata.isEmpty ? Core.str(j, "icao") : iata, city: place.isEmpty ? Core.str(j, "name") : place, lat: la, lon: lo)
        }
    }
}

struct Leg: Equatable {
    var from = "", fromCity = "", to = "", toCity = ""
    var done = 0.0
}

struct Rule: Codable, Identifiable, Equatable {
    var id: String, name: String, kind: String
    var value: String? = nil
    var alt: Int? = nil
    var nm: Double
    var on: Bool

    static let defaults = [
        Rule(id: "low", name: "Low overhead", kind: "low", alt: 5000, nm: 3, on: true),
        Rule(id: "a380", name: "Airbus A380", kind: "type", value: "A388", nm: 25, on: true),
        Rule(id: "mil", name: "Military and rare types", kind: "special", nm: 50, on: false),
        Rule(id: "sos", name: "Emergency squawk", kind: "squawk", nm: 50, on: true)]
}

/// Everything that is plain maths, parsing and wording. A port of the Android app's Core.java.
enum Core {
    static let earthNm = 3440.065, ftPerNm = 6076.12
    static let cooldown: TimeInterval = 30 * 60

    // MARK: geometry

    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private static func deg(_ r: Double) -> Double { r * 180 / .pi }

    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let a = rad(lat1), b = rad(lat2), dl = rad(lon2 - lon1)
        let s = pow(sin((b - a) / 2), 2) + cos(a) * cos(b) * pow(sin(dl / 2), 2)
        return 2 * earthNm * asin(min(1, sqrt(s)))
    }

    static func bearing(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let a = rad(lat1), b = rad(lat2), dl = rad(lon2 - lon1)
        let y = sin(dl) * cos(b), x = cos(a) * sin(b) - sin(a) * cos(b) * cos(dl)
        return (deg(atan2(y, x)) + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Degrees above the horizon, allowing for the curve of the earth.
    static func elevation(_ altFt: Double, _ nm: Double) -> Double {
        deg(atan2(altFt / ftPerNm - nm * nm / (2 * earthNm), max(nm, 0.01)))
    }

    static func closest(_ p: inout Plane) {
        guard let hdg = p.hdg, let kt = p.kt, kt >= 30 else { return }
        let b = rad(p.brg), h = rad(hdg), v = kt / 60
        let x = p.nm * sin(b), y = p.nm * cos(b), vx = v * sin(h), vy = v * cos(h)
        let t = -(x * vx + y * vy) / (v * v)
        if t <= 0 { return }
        p.cpaMin = t
        p.cpaNm = hypot(x + vx * t, y + vy * t)
    }

    static func compass(_ brg: Double) -> String {
        ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"][Int((brg / 45).rounded()) % 8]
    }

    // MARK: feed

    struct BadReply: Error {}

    /// Reads both shapes in use: {"ac":[..]} from the online feeds, {"aircraft":[..]} from home receivers.
    static func parse(_ body: Data, _ lat: Double, _ lon: Double, _ maxNm: Double) throws -> [Plane] {
        guard let o = try JSONSerialization.jsonObject(with: body) as? [String: Any],
              let list = (o["ac"] ?? o["aircraft"]) as? [Any] else { throw BadReply() }
        var out: [Plane] = []
        for case let j as [String: Any] in list {
            guard let la = num(j, "lat"), let lo = num(j, "lon"), j["alt_baro"] as? String != "ground" else { continue }
            if let age = num(j, "seen_pos"), age > 60 { continue }
            var p = Plane()
            p.hex = str(j, "hex")
            if p.hex.isEmpty { continue }
            p.call = String(str(j, "flight").prefix(10))
            p.reg = str(j, "r")
            p.code = str(j, "t").uppercased()
            p.desc = str(j, "desc")
            p.squawk = str(j, "squawk")
            p.lat = la
            p.lon = lo
            p.nm = distance(lat, lon, la, lo)
            if p.nm > maxNm { continue }
            p.brg = bearing(lat, lon, la, lo)
            p.alt = whole(num(j, "alt_baro") ?? num(j, "alt_geom"))
            p.hdg = num(j, "track") ?? num(j, "true_heading")
            p.kt = num(j, "gs")
            p.rate = whole(num(j, "baro_rate") ?? num(j, "geom_rate"))
            p.special = (Int(exactly: num(j, "dbFlags") ?? 0) ?? 0) & 3 != 0
            closest(&p)
            out.append(p)
        }
        return out.sorted { $0.nm < $1.nm }
    }

    private static func whole(_ d: Double?) -> Int? {
        guard let d, abs(d) < 1e6 else { return nil }
        return Int((d + 0.5).rounded(.down))
    }

    static func num(_ j: [String: Any], _ k: String) -> Double? {
        guard let n = j[k] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    static func str(_ j: [String: Any], _ k: String) -> String {
        String((j[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
    }

    /// Picks the leg of a route the aircraft is actually flying, or nil if none is believable.
    static func leg(_ route: Route?, _ p: Plane) -> Leg? {
        guard let route, route.plausible ?? true else { return nil }
        var best: Leg?, bestScore = Double.greatestFiniteMagnitude
        for (f, t) in zip(route.airports, route.airports.dropFirst()) {
            guard let f, let t else { continue }
            let done = distance(f.lat, f.lon, p.lat, p.lon), left = distance(p.lat, p.lon, t.lat, t.lon)
            let direct = max(1, distance(f.lat, f.lon, t.lat, t.lon))
            var score = (done + left - direct) / direct
            // Single look-ups carry no verdict of their own, so a long way off the line means a wrong route.
            if route.plausible == nil && score > 0.35 { continue }
            if let hdg = p.hdg {
                score += abs((bearing(p.lat, p.lon, t.lat, t.lon) - hdg + 540).truncatingRemainder(dividingBy: 360) - 180) / 180
            }
            if score < bestScore {
                bestScore = score
                best = Leg(from: f.code, fromCity: f.city, to: t.code, toCity: t.city, done: done / max(1, done + left))
            }
        }
        return best
    }

    // MARK: Space Station

    /// Finds the station's two orbit lines in either source's reply, checking each line's own check digit.
    static func orbit(_ body: String) -> [String]? {
        var one: String?, two: String?
        for part in body.replacingOccurrences(of: "\\n", with: "\n").components(separatedBy: CharacterSet(charactersIn: "\r\n\"")) {
            let l = part.trimmingCharacters(in: .whitespaces)
            if l.count != 69 || !checks(l) { continue }
            if l.hasPrefix("1 25544") { one = l }
            if l.hasPrefix("2 25544") { two = l }
        }
        guard let one, let two else { return nil }
        return [one, two]
    }

    private static func checks(_ l: String) -> Bool {
        let c = Array(l)
        let sum = c[0..<68].reduce(0) { $0 + ($1 == "-" ? 1 : $1.isASCII ? $1.wholeNumberValue ?? 0 : 0) }
        return c[68].wholeNumberValue == sum % 10
    }

    // MARK: rain

    static let zoom = 7, tiles = 1 << 7, tile = 512
    static let rainNm = 50.0

    /// The square of map pixels that reaches rainNm either side of a point.
    struct Patch {
        let left: Int, top: Int, size: Int
        init(_ lat: Double, _ lon: Double) {
            let world = Double(tiles * tile), r = rad(lat)
            let x = (lon + 180) / 360 * world
            let y = (1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * world
            let half = rainNm / (360 * 60 * cos(r)) * world
            size = Int((half * 2).rounded())
            left = Int((x - half).rounded())
            top = Int((y - half).rounded())
        }
    }

    /// RainViewer's Universal Blue scale: colour, then 1 light (from 15 dBZ), 2 steady (30) or 3 heavy (40).
    private static let scale: [(Int, Int)] = [
        (0x88ddee, 1), (0x00a3e0, 1), (0x0077aa, 1), (0x005588, 2), (0xffee00, 2), (0xffaa00, 3),
        (0xff4400, 3), (0xc10000, 3), (0xffaaff, 3), (0xff77ff, 3), (0xffffff, 3)]
    /// Purple to pink, so rain never looks like an aircraft's altitude colour.
    static let shades: [UInt32] = [0, 0xFF514DA6, 0xFF8F62D6, 0xFFF0A6EE]

    static func rainLevel(_ argb: UInt32) -> Int {
        // Fainter than this is mostly mist and clutter that never reaches the ground.
        if argb >> 24 < 200 { return 0 }
        let c = Int(argb & 0xffffff)
        var best = Int.max, level = 0
        for (s, l) in scale {
            let r = (c >> 16 & 255) - (s >> 16 & 255), g = (c >> 8 & 255) - (s >> 8 & 255), b = (c & 255) - (s & 255)
            let d = r * r + g * g + b * b
            if d < best { best = d; level = l }
        }
        return level
    }

    // MARK: alerts

    static func matches(_ r: Rule, _ p: Plane) -> Bool {
        if !r.on || p.nm > r.nm { return false }
        let v = squash(r.value ?? "")
        switch r.kind {
        case "low": return p.alt.map { $0 <= r.alt ?? 5000 } ?? false
        case "special": return p.special
        case "squawk": return ["7500", "7600", "7700"].contains(p.squawk)
        case _ where v.isEmpty: return false
        case "type": return v == squash(p.code) || squash(p.type).contains(v)
        case "airline": return squash(p.airline).contains(v) || (v.count == 3 && !p.airline.isEmpty && p.call.hasPrefix(v))
        case "flight": return v == squash(p.call) || v == squash(p.reg)
        default: return false
        }
    }

    private static func squash(_ s: String) -> String {
        s.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    struct Hit {
        let rule: Rule, plane: Plane
    }

    /// One hit per aircraft at most, and the same aircraft stays quiet for a while afterwards.
    static func check(_ rules: [Rule], _ planes: [Plane], _ fired: inout [String: Date], _ now: Date) -> [Hit] {
        var hits: [Hit] = []
        for p in planes {
            var h: Hit?
            for r in rules where matches(r, p) {
                let key = r.id + "/" + p.hex, last = fired[key]
                fired[key] = now
                let fresh = last.map { now.timeIntervalSince($0) > cooldown } ?? true
                if fresh && (h == nil || r.kind == "squawk") { h = Hit(rule: r, plane: p) }
            }
            if let h { hits.append(h) }
        }
        return hits
    }

    /// True between two times of day in minutes, including a stretch that runs past midnight.
    static func quiet(_ now: Int, _ from: Int, _ to: Int) -> Bool {
        from <= to ? now >= from && now < to : now >= from || now < to
    }

    /// "22:30" to 1350. Anything unreadable gives the fallback.
    static func minutes(_ hhmm: String, _ fallback: Int) -> Int {
        guard hhmm.wholeMatch(of: /([01]\d|2[0-3]):[0-5]\d/) != nil else { return fallback }
        return Int(hhmm.prefix(2))! * 60 + Int(hhmm.suffix(2))!
    }

    /// Soonest to pass within 2 nm in the next 15 minutes.
    static func nextOver(_ planes: [Plane]) -> Plane? {
        planes.filter { ($0.cpaMin ?? 99) <= 15 && ($0.cpaNm ?? 99) <= 2 }.min { $0.cpaMin! < $1.cpaMin! }
    }

    // MARK: wording

    static let british = Locale(identifier: "en_GB")

    static func clock(_ d: Date) -> String { stamp(d, "HH:mm") }

    private static let stamps = NSCache<NSString, DateFormatter>()
    static func stamp(_ d: Date, _ format: String) -> String {
        let f = stamps.object(forKey: format as NSString) ?? {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_GB_POSIX")
            f.dateFormat = format
            stamps.setObject(f, forKey: format as NSString)
            return f
        }()
        return f.string(from: d)
    }

    static func whole(_ n: Double) -> String { Int(n.rounded()).formatted(.number.locale(british)) }

    /// What the voice says, such as "Jet2 from Palma to London, Boeing 737-800, passing overhead in 2 minutes."
    static func speech(_ rule: Rule, _ p: Plane, _ leg: Leg?, _ units: Int) -> String {
        var b = rule.kind == "squawk" ? "Emergency code. " : ""
        b += p.airline.isEmpty ? p.type : p.airline
        if let leg { b += " from \(leg.fromCity) to \(leg.toCity)" }
        if !p.airline.isEmpty { b += ", " + p.type }
        if let m = p.cpaMin, let near = p.cpaNm, m <= 10, near <= 2 {
            let m = Int(m.rounded())
            return b + (m < 1 ? ", passing overhead now." : ", passing overhead in \(m)" + (m == 1 ? " minute." : " minutes."))
        }
        let n = max(1, Int((p.nm * scaleOf(units)).rounded()))
        let unit = units == 1 ? "mile" : units == 2 ? "kilometre" : "nautical mile"
        return b + ", \(n) \(unit)\(n == 1 ? "" : "s") to the \(p.look)."
    }

    static func scaleOf(_ units: Int) -> Double { units == 1 ? 1.15078 : units == 2 ? 1.852 : 1 }

    static func place(_ p: Plane, _ units: Int) -> String {
        let s = String(format: "%.1f %@ %@", p.nm * scaleOf(units), units == 1 ? "mi" : units == 2 ? "km" : "nm", p.look)
        guard let alt = p.alt else { return s }
        return s + (units == 2 ? " at \(whole(Double(alt) * 0.3048)) m" : " at \(whole(Double(alt))) ft")
    }

    /// Turns "192.168.1.50" into the addresses the common receiver programs use.
    static func receiverUrls(_ typed: String) -> [String] {
        var s = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return [] }
        if s.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) == nil { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix(".json") { return [s] }
        var out = [s + "/tar1090/data/aircraft.json", s + "/data/aircraft.json", s + "/skyaware/data/aircraft.json"]
        if s.range(of: "^https?://[^/]+:\\d+", options: [.regularExpression, .caseInsensitive]) == nil { out.append(s + ":8080/data/aircraft.json") }
        return out
    }
}
