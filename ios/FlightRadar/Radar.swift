import CoreLocation
import SwiftUI
import UserNotifications
import WidgetKit

/// Everything the screens show, and the loop that keeps it up to date.
@MainActor @Observable final class Radar {
    static let shared = Radar()

    enum Tab: Hashable { case radar, list, logbook, alerts }
    enum Page: Hashable { case plane(String), settings, sky(Bool), station }
    enum Sort: CaseIterable { case nearest, lowest, callsign }
    struct Spot { let t: Date, lat: Double, lon: Double, alt: Int? }

    var s = Settings.load() {
        didSet {
            guard s != oldValue else { return }
            s.save()
            if s.units != oldValue.units || s.background != oldValue.background { WidgetCenter.shared.reloadAllTimelines() }
            if s.refresh != oldValue.refresh || s.receiverOn != oldValue.receiverOn || s.receiver != oldValue.receiver { refreshNow() }
            if s.gps != oldValue.gps { s.gps ? finder.start() : finder.stop() }
            if s.headUp != oldValue.headUp { sense() }
            if s.quiet != oldValue.quiet || s.quietFrom != oldValue.quietFrom || s.quietTo != oldValue.quietTo || s.station != oldValue.station { remind() }
        }
    }
    private(set) var planes: [Plane] = []
    private(set) var source = ""
    private(set) var time: Date?
    private(set) var error: Feed.Trouble?
    private(set) var known: [String: Plane] = [:]
    private(set) var trails: [String: [Spot]] = [:]
    private(set) var seenAt: [String: Date] = [:]

    var tab = Tab.radar { didSet { sense() } }
    var paths: [Tab: [Page]] = [:] { didSet { sense() } }
    var desk = false
    var chosen: String?
    var follow: String?
    var only = ""
    var sort = Sort.nearest
    private(set) var toast = ""
    private(set) var book: Logbook.Summary?
    private(set) var notify = false

    @ObservationIgnored private let feed = Feed()
    @ObservationIgnored private let logbook = Logbook()
    @ObservationIgnored private let rain = Rain()
    @ObservationIgnored private let iss = Station()
    @ObservationIgnored private let finder = Finder()
    @ObservationIgnored private let compass = Compass()
    @ObservationIgnored private let voice = Voice()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var pulse: Task<Void, Never>?
    @ObservationIgnored private var toasting: Task<Void, Never>?
    @ObservationIgnored private var fired = (UserDefaults.standard.dictionary(forKey: "fired") as? [String: Date]) ?? [:]

    var units: Units { Units(s.units) }
    var rangeNm: Double { Double(Units.ranges[s.range]) / units.perNm }

    private init() {
        finder.found = { [weak self] l in self?.moved(l) }
        finder.refused = { [weak self] in
            self?.s.gps = false
            self?.say("Location is off, so the radar stays centred on your fixed point.")
        }
    }

    // MARK: the loop

    func wake() {
        if s.gps { finder.start() }
        run(after: 0)
        pulse?.cancel()
        pulse = Task { [weak self] in
            while !Task.isCancelled {
                self?.askRain()
                await self?.askStation()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        Task { notify = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized }
        sense()
    }

    func rest() {
        loop?.cancel()
        pulse?.cancel()
        stopRain()
        finder.stop()
        compass.stop()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func refreshNow() { if loop != nil { run(after: 0.15) } }

    private func run(after delay: Double) {
        loop?.cancel()
        loop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            while !Task.isCancelled, let self {
                await self.cycle()
                try? await Task.sleep(for: .seconds(max(5, self.s.refresh)))
            }
        }
    }

    /// One look at the sky: fetch, show, look up routes, alert, log. Also run by iOS while the app is closed.
    func cycle() async {
        let asked = s
        do {
            let got = try await feed.planes(asked)
            if Task.isCancelled { return }
            error = nil
            source = got.source
            accept(got.planes)
            if let better = await feed.lookUp(got.planes), !Task.isCancelled { accept(better) }
            if Task.isCancelled { return }
            alert(planes)
            await logbook.record(planes)
            if book != nil { book = await logbook.summary() }
        } catch let e as Feed.Trouble {
            if !Task.isCancelled { error = e }
        } catch {}
    }

    private func accept(_ list: [Plane]) {
        let now = Date()
        if now.timeIntervalSince(time ?? .distantPast) > 1 || planes.isEmpty {
            for p in list {
                trails[p.hex, default: []].append(Spot(t: now, lat: p.lat, lon: p.lon, alt: p.alt))
            }
            for (k, v) in trails {
                let kept = v.filter { now.timeIntervalSince($0.t) < 20 * 60 }
                trails[k] = kept.isEmpty ? nil : kept
            }
            for (k, t) in seenAt where now.timeIntervalSince(t) > 30 * 60 { known[k] = nil; seenAt[k] = nil }
        }
        for p in list { known[p.hex] = p; seenAt[p.hex] = now }
        planes = list
        time = now
    }

    private func alert(_ list: [Plane]) {
        let now = Date(), hits = Core.check(s.rules, list, &fired, now)
        if hits.isEmpty { return }
        fired = fired.filter { now.timeIntervalSince($0.value) < Core.cooldown }
        UserDefaults.standard.set(fired, forKey: "fired")
        let hushed = s.hushed(at: now)
        for h in hits {
            let p = h.plane
            s.log.insert(AlertNote(t: now, time: Core.clock(now), name: p.name, what: h.rule.name, type: p.type), at: 0)
            if !hushed { Notify.send(p.hex, h.rule.name + ": " + p.name, p.who + ", " + Core.place(p, s.units), p.hex) }
        }
        s.log = Array(s.log.prefix(30))
        if s.speak && !hushed { for h in hits.prefix(2) { voice.say(Core.speech(h.rule, h.plane, h.plane.leg, s.units)) } }
    }

    // MARK: what is showing

    var inRange: [Plane] { planes.filter { $0.nm <= min(50, rangeNm) } }
    var seen: [Plane] { inRange.filter(passes) }

    private static func squash(_ t: String) -> String { t.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }

    /// The height buttons and the "show only" box. Aircraft with no known height are never hidden by height.
    func passes(_ p: Plane) -> Bool {
        if let a = p.alt, Array(s.bands)[a < 5000 ? 0 : a < 20000 ? 1 : 2] == "0" { return false }
        if only.isEmpty { return true }
        let want = Radar.squash(only)
        return [p.name, p.reg, p.airline, p.type, p.code, p.leg?.from, p.leg?.to, p.leg?.fromCity, p.leg?.toCity].contains { Radar.squash($0 ?? "").contains(want) }
    }

    func show(only typed: String) { only = Radar.squash(typed).isEmpty ? "" : typed.trimmingCharacters(in: .whitespaces) }

    var status: String {
        if let error {
            let text = switch error {
            case .offline: "No connection. Trying again."
            case .limit: "The flight feed is busy. Trying again shortly."
            case .feed: "The flight feed isn't answering properly. Trying again."
            case .receiver: "Can't reach your receiver. Check its address in Settings."
            }
            return text + (time.map { " Showing \(Core.clock($0))." } ?? "")
        }
        if time == nil { return "Looking for aircraft" }
        let n = seen.count, all = inRange.count, within = "within \(Units.ranges[s.range]) \(units.distance)"
        if n < all { return (only.isEmpty ? "" : "Only \(only): ") + "\(n) of \(all) aircraft \(within)" }
        return n > 0 ? "\(n) aircraft \(within)" : "Nothing \(within) right now"
    }

    func say(_ text: String) {
        toast = text
        AccessibilityNotification.Announcement(text).post()
        toasting?.cancel()
        toasting = Task { try? await Task.sleep(for: .seconds(4.5)); if !Task.isCancelled { toast = "" } }
    }

    func open(_ page: Page) { paths[tab, default: []].append(page) }

    func openPlane(_ hex: String) {
        desk = false
        tab = .radar
        paths[.radar] = hex == "ISS" ? [.station] : [.plane(hex)]
    }

    func openBook() async { book = await logbook.summary() }
    func clearBook() async { await logbook.clear(); book = await logbook.summary() }

    func askNotify() async {
        notify = await Notify.allowed()
        if !notify, let u = URL(string: UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(u) }
    }

    // MARK: the centre

    private func moved(_ l: CLLocation) {
        guard s.gps else { return }
        let far = Core.distance(s.lat, s.lon, l.coordinate.latitude, l.coordinate.longitude)
        if far <= 0.3 { return }
        centre(l.coordinate, nil)
        if far > 1.5 { Task { if let n = await Finder.name(l), s.gps { s.place = n; WidgetCenter.shared.reloadAllTimelines() } } }
    }

    private func centre(_ c: CLLocationCoordinate2D, _ name: String?) {
        var n = s
        n.lat = c.latitude
        n.lon = c.longitude
        if let name { n.place = name }
        s = n
        for i in planes.indices {
            planes[i].nm = Core.distance(s.lat, s.lon, planes[i].lat, planes[i].lon)
            planes[i].brg = Core.bearing(s.lat, s.lon, planes[i].lat, planes[i].lon)
        }
        planes = planes.filter { $0.nm <= Feed.reachNm }.sorted { $0.nm < $1.nm }
        refreshNow()
        askRain()
        Task { await planPasses() }
    }

    func search(_ typed: String) async {
        guard let (l, name) = await Finder.search(typed) else {
            say("Couldn't find that place. Try a town, a postcode, or latitude, longitude.")
            return
        }
        s.gps = false
        centre(l.coordinate, name)
        WidgetCenter.shared.reloadAllTimelines()
        say("Radar centred on \(name).")
    }

    // MARK: rain

    private(set) var rainTimes: [Date] = []
    private(set) var rainPics: [Date: RainPicture] = [:]
    private(set) var rainFailed = false
    private(set) var rainPlaying = false
    /// Which picture is showing, or nil for the newest.
    private(set) var rainPick: Int?
    @ObservationIgnored private var rainSpot = (0.0, 0.0)
    @ObservationIgnored private var rainAsked = Date.distantPast
    @ObservationIgnored private var raining: Task<Void, Never>?
    @ObservationIgnored private var playing: Task<Void, Never>?

    var rainAt: Int { min(rainPick ?? .max, rainTimes.count - 1) }
    var rainNow: RainPicture? { s.rain && rainAt >= 0 ? rainPics[rainTimes[rainAt]] : nil }
    var rainIsOld: Bool { rainNow != nil && rainAt < rainTimes.count - 1 }
    private var rainMissing: Bool { rainTimes.contains { rainPics[$0] == nil } }

    var rainText: String {
        guard rainAt >= 0, let pic = rainPics[rainTimes[rainAt]] else { return rainFailed ? "Rain radar unavailable" : "Loading rain" }
        return (pic.wet ? "Rain at " : "No rain within \(units.near(50)) at ") + Core.clock(rainTimes[rainAt])
    }

    func askRain(past: Bool = false, force: Bool = false) {
        guard s.rain else { return }
        if abs(s.lat - rainSpot.0) + abs(s.lon - rainSpot.1) > 0.02 {
            rainPics = [:]
            rainTimes = []
            rainPick = nil
            rainSpot = (s.lat, s.lon)
        } else if !past && !force && Date().timeIntervalSince(rainAsked) < (rainFailed ? 60 : 240) { return }
        rainAsked = Date()
        let (lat, lon) = rainSpot
        raining?.cancel()
        raining = Task {
            do {
                let r = try await rain.frames()
                try Task.checkCancellation()
                rainTimes = r.frames.map(\.time)
                rainPics = rainPics.filter { rainTimes.contains($0.key) }
                for f in past ? r.frames.reversed() : r.frames.suffix(1) where rainPics[f.time] == nil {
                    let pic = try await rain.picture(r.host, f, lat, lon)
                    try Task.checkCancellation()
                    rainPics[f.time] = pic
                }
                rainFailed = false
            } catch {
                if !Task.isCancelled { rainFailed = true }
            }
        }
    }

    func toggleRain() {
        s.rain.toggle()
        stopRain()
        askRain(force: true)
    }

    func stopRain() {
        playing?.cancel()
        rainPlaying = false
        rainPick = nil
    }

    func pickRain(_ i: Int) {
        playing?.cancel()
        rainPlaying = false
        if rainMissing && raining?.isCancelled != false || rainPics.count < 2 { askRain(past: true) }
        rainPick = i >= rainTimes.count - 1 ? nil : i
    }

    func playRain() {
        if rainPlaying { stopRain(); return }
        if rainMissing { askRain(past: true) }
        rainPlaying = true
        rainPick = 0
        playing?.cancel()
        playing = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { return }
                let next = rainAt + 1
                if next >= rainTimes.count - 1 { stopRain(); return }
                // Waits for a picture that is still downloading, unless the download has failed.
                if rainPics[rainTimes[next]] == nil { if rainFailed { stopRain(); return }; continue }
                rainPick = next
            }
        }
    }

    // MARK: turning with the phone

    private(set) var head = 0.0
    private(set) var tilt: Compass.Tilt?
    @ObservationIgnored private var turnedAt = Date.distantPast
    var hasCompass: Bool { compass.available }

    private var skyOpen: Bool { if case .sky? = paths[tab]?.last { true } else { false } }

    private func sense() {
        let turning = s.headUp && tab == .radar && (paths[.radar] ?? []).isEmpty
        if !turning { head = 0 }
        guard turning || skyOpen else { compass.stop(); tilt = nil; return }
        compass.start { [weak self] t in
            guard let self else { return }
            if self.skyOpen { self.tilt = t; return }
            let h = t.heading, off = abs((h - self.head + 540).truncatingRemainder(dividingBy: 360) - 180)
            if off < 2 || Date().timeIntervalSince(self.turnedAt) < 0.2 { return }
            self.turnedAt = Date()
            self.head = h
        }
    }

    func toggleHead() {
        s.headUp.toggle()
        say(s.headUp ? "The radar turns with you. Hold the phone flat." : "North is at the top.")
    }

    // MARK: Space Station

    private(set) var orbits: [Pass]?
    private(set) var stationTried = false
    @ObservationIgnored private var planned = ""

    var comingPasses: [Pass] { (orbits ?? []).filter { $0.visible && ($0.to?.date ?? .distantPast) > Date() } }

    func askStation() async {
        let ok = await iss.refresh()
        if ok { await planPasses() }
        stationTried = true
    }

    /// Works the passes out again when the place, the orbit or the day changes.
    private func planPasses() async {
        guard let lines = await iss.lines else { return }
        let key = [String(format: "%.1f %.1f", s.lat, s.lon), lines[0], Core.stamp(Date(), "yyyyMMdd")].joined()
        if key == planned { return }
        planned = key
        orbits = await iss.passes(s.lat, s.lon, Date())
        remind()
    }

    private func remind() { Notify.remind(comingPasses, s) }

    func stationNow() async -> Look? { await iss.look(s.lat, s.lon, Date()) }
}
