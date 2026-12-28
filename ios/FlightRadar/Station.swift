import Foundation
import JavaScriptCore

/// Where the Space Station is at one moment, as iss.js works it out.
struct Look: Codable, Equatable {
    let t: Double, brg: Double, elev: Double, km: Double
    let lit: Bool, dark: Bool, seen: Bool
    var date: Date { Date(timeIntervalSince1970: t / 1000) }
}

struct Pass: Codable, Equatable, Identifiable {
    let rise: Double, set: Double
    let peak: Look, path: [Look], visible: Bool
    let from: Look?, top: Look?, to: Look?, fades: Bool?
    var id: Double { rise }
    var minutes: Int { max(1, Int((((to?.t ?? set) - (from?.t ?? rise)) / 60000).rounded())) }
    var lasts: String { "\(minutes) minute" + (minutes == 1 ? "" : "s") }
}

/// Runs the same orbit code as the Android app (satellite.min.js and iss.js) off the main thread.
actor Station {
    private let js: JSContext
    private(set) var lines: [String]?
    private var fetched = Date.distantPast, tried = Date.distantPast

    init() {
        js = JSContext()
        for f in ["satellite.min", "iss"] {
            if let u = Bundle.main.url(forResource: f, withExtension: "js"), let s = try? String(contentsOf: u, encoding: .utf8) { js.evaluateScript(s) }
        }
        js.evaluateScript("var ORBIT = null;")
        if let saved = UserDefaults.standard.stringArray(forKey: "orbit"), saved.count == 2 {
            fetched = UserDefaults.standard.object(forKey: "orbitAt") as? Date ?? .distantPast
            Station.set(saved, js)
            lines = saved
        }
    }

    private static func set(_ l: [String], _ js: JSContext) {
        js.setObject(l, forKeyedSubscript: "LINES" as NSString)
        js.evaluateScript("ORBIT = ISS.orbit(LINES[0], LINES[1]);")
    }

    func use(_ l: [String]) {
        lines = l
        Station.set(l, js)
    }

    /// Fetches a new orbit twice a day. True if there is one to work with.
    func refresh() async -> Bool {
        let now = Date()
        if now.timeIntervalSince(fetched) < 12 * 3600 || now.timeIntervalSince(tried) < 600 { return lines != nil }
        tried = now
        for u in ["https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=TLE", "https://api.wheretheiss.at/v1/satellites/25544/tles"] {
            guard let d = try? await Web.get(u), let l = Core.orbit(String(decoding: d, as: UTF8.self)) else { continue }
            use(l)
            fetched = now
            UserDefaults.standard.set(l, forKey: "orbit")
            UserDefaults.standard.set(now, forKey: "orbitAt")
            return true
        }
        return lines != nil
    }

    private func eval<T: Decodable>(_ code: String) -> T? {
        guard let s = js.evaluateScript("JSON.stringify(\(code))"), s.isString, let d = s.toString().data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    func look(_ lat: Double, _ lon: Double, _ at: Date) -> Look? {
        eval("ORBIT && ISS.look(ORBIT, \(lat), \(lon), \(at.timeIntervalSince1970 * 1000))")
    }

    /// Ten days of passes, or nil if the orbit is more than two weeks old and has drifted too far to trust.
    func passes(_ lat: Double, _ lon: Double, _ now: Date) -> [Pass]? {
        let ms = now.timeIntervalSince1970 * 1000
        guard let epoch: Double = eval("ORBIT && ISS.epoch(ORBIT)"), ms - epoch < 14 * 86400000 else { return nil }
        return eval("ISS.passes(ORBIT, \(lat), \(lon), \(ms - 12 * 60000), 10)")
    }
}
