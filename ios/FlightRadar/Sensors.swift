import AVFoundation
import CoreLocation
import CoreMotion
import UserNotifications

/// Which way the phone is pointing, smoothed, about 15 times a second. Axes are east, north and up.
@MainActor final class Compass {
    struct Tilt: Equatable {
        var right = SIMD3<Double>(1, 0, 0), top = SIMD3<Double>(0, 1, 0), out = SIMD3<Double>(0, 0, 1)
        var sure = true
        /// Works with the phone flat or upright: the top edge and the back of the phone both point ahead.
        var heading: Double { (atan2(top.x - out.x, top.y - out.y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360) }
    }

    private let motion = CMMotionManager()
    private var last: Tilt?

    #if DEBUG && targetEnvironment(simulator)
    // The simulator has no compass. `defaults write` heading and lift to point it somewhere.
    var available: Bool { UserDefaults.standard.object(forKey: "heading") != nil }
    private var fake: Timer?
    func start(_ turn: @escaping @MainActor (Tilt) -> Void) {
        guard available, fake == nil else { return }
        fake = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated {
                let h = UserDefaults.standard.double(forKey: "heading") * .pi / 180, l = UserDefaults.standard.double(forKey: "lift") * .pi / 180
                turn(Tilt(right: [cos(h), -sin(h), 0], top: [-sin(h) * sin(l), -cos(h) * sin(l), cos(l)], out: [-sin(h) * cos(l), -cos(h) * cos(l), -sin(l)]))
            }
        }
    }
    func stop() { fake?.invalidate(); fake = nil }
    #else
    var available: Bool { motion.isDeviceMotionAvailable && CMMotionManager.availableAttitudeReferenceFrames().contains(.xTrueNorthZVertical) }

    func start(_ turn: @escaping @MainActor (Tilt) -> Void) {
        guard available, !motion.isDeviceMotionActive else { return }
        last = nil
        motion.deviceMotionUpdateInterval = 1.0 / 15
        motion.showsDeviceMovementDisplay = true
        motion.startDeviceMotionUpdates(using: .xTrueNorthZVertical, to: .main) { [weak self] m, _ in
            MainActor.assumeIsolated {
                guard let self, let m else { return }
                // Each row is one of the phone's axes measured along north, west and up.
                let r = m.attitude.rotationMatrix
                var t = Tilt(right: [-r.m12, r.m11, r.m13], top: [-r.m22, r.m21, r.m23], out: [-r.m32, r.m31, r.m33])
                if let l = self.last {
                    t.right = l.right + (t.right - l.right) * 0.4
                    t.top = l.top + (t.top - l.top) * 0.4
                    t.out = l.out + (t.out - l.out) * 0.4
                }
                t.sure = [.medium, .high].contains(m.magneticField.accuracy)
                self.last = t
                turn(t)
            }
        }
    }

    func stop() { motion.stopDeviceMotionUpdates() }
    #endif
}

/// The phone's position, only while the app is open.
@MainActor final class Finder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var found: ((CLLocation) -> Void)?
    var refused: (() -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 300
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: refused?()
        default: manager.startUpdatingLocation()
        }
    }

    func stop() { manager.stopUpdatingLocation() }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        MainActor.assumeIsolated { if manager.authorizationStatus != .notDetermined && found != nil { start() } }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        MainActor.assumeIsolated { if let l = l.last { found?(l) } }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) {}

    static func name(_ l: CLLocation) async -> String? {
        let p = try? await CLGeocoder().reverseGeocodeLocation(l, preferredLocale: Core.british).first
        return p?.locality ?? p?.subAdministrativeArea ?? p?.administrativeArea
    }

    /// Accepts "51.5, -0.12", a town or a postcode.
    static func search(_ typed: String) async -> (CLLocation, String)? {
        if let m = typed.wholeMatch(of: /\s*(-?\d+(?:\.\d+)?)\s*[, ]\s*(-?\d+(?:\.\d+)?)\s*/), let la = Double(m.1), let lo = Double(m.2) {
            guard abs(la) <= 85, abs(lo) <= 180 else { return nil }
            let l = CLLocation(latitude: la, longitude: lo)
            return (l, await name(l) ?? "your point")
        }
        guard let p = try? await CLGeocoder().geocodeAddressString(typed, in: nil, preferredLocale: Core.british).first, let l = p.location else { return nil }
        return (l, p.locality ?? p.name ?? typed)
    }
}

/// Reads alerts aloud with the phone's own voice, lowering any music for a moment.
@MainActor final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        synth.delegate = self
    }

    func say(_ text: String) {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .voicePrompt, options: .duckOthers)
        try? audio.setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "en-GB")
        synth.speak(u)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        if !s.isSpeaking { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}

enum Notify {
    static func allowed() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func send(_ id: String, _ title: String, _ body: String, _ hex: String, at: Date? = nil) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        c.userInfo = ["hex": hex]
        let wait = at.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0.timeIntervalSinceNow), repeats: false) }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: wait))
    }

    /// Replaces every planned Space Station reminder. Quiet hours are left out.
    static func remind(_ passes: [Pass], _ s: Settings) {
        let centre = UNUserNotificationCenter.current()
        centre.getPendingNotificationRequests { old in
            centre.removePendingNotificationRequests(withIdentifiers: old.map(\.identifier).filter { $0.hasPrefix("iss") })
            guard s.station else { return }
            for p in passes.prefix(30) {
                guard let f = p.from, let top = p.top, f.date.timeIntervalSinceNow > 600 else { continue }
                let at = f.date - 600
                if s.hushed(at: at) { continue }
                send("iss\(Int(f.t))", "Space Station passing soon",
                     "\(Core.clock(f.date)), look \(Core.compass(f.brg)). In view for \(p.lasts), climbing to \(Int(top.elev.rounded()))°.", "ISS", at: at)
            }
        }
    }
}
