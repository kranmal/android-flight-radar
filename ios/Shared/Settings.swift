import Foundation

struct AlertNote: Codable, Equatable {
    var t: Date, time: String, name: String, what: String, type: String
}

struct Settings: Codable, Equatable {
    var gps = true
    var lat = 51.5072, lon = -0.1276, place = "London"
    var units = 0, refresh = 10
    var receiverOn = false, receiver = ""
    var range = 1
    var towns = true, rain = true, info = true
    var quiet = false, quietFrom = "22:00", quietTo = "07:00"
    var speak = false, headUp = false, bands = "111"
    var station = false, background = false
    var rules = Rule.defaults
    var log: [AlertNote] = []

    /// Shared with the widget. Falls back to the app's own store if the group is not set up.
    static let store = UserDefaults(suiteName: "group.io.github.kranmal.flightradar") ?? .standard

    static func load() -> Settings {
        guard let saved = store.data(forKey: "settings"), let s = try? JSONDecoder().decode(Settings.self, from: saved) else { return Settings() }
        return s
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { Settings.store.set(d, forKey: "settings") }
    }

    /// In quiet hours alerts are still listed in the app, but nothing buzzes or speaks.
    func hushed(at d: Date) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return quiet && Core.quiet(c.hour! * 60 + c.minute!, Core.minutes(quietFrom, 22 * 60), Core.minutes(quietTo, 7 * 60))
    }
}

extension Settings {
    /// Anything missing keeps its default, so a setting added later does not wipe the rest.
    init(from d: Decoder) throws {
        self.init()
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ into: inout T) { if let v = try? c.decode(T.self, forKey: k) { into = v } }
        get(.gps, &gps); get(.lat, &lat); get(.lon, &lon); get(.place, &place)
        get(.units, &units); get(.refresh, &refresh); get(.receiverOn, &receiverOn); get(.receiver, &receiver)
        get(.range, &range); get(.towns, &towns); get(.rain, &rain); get(.info, &info)
        get(.quiet, &quiet); get(.quietFrom, &quietFrom); get(.quietTo, &quietTo)
        get(.speak, &speak); get(.headUp, &headUp); get(.bands, &bands)
        get(.station, &station); get(.background, &background); get(.rules, &rules); get(.log, &log)
    }
}
