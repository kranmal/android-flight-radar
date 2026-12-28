import SwiftUI

/// Points in the sky as the phone sees them. Hold it up like a camera.
struct SkyView2: Equatable {
    var tilt: Compass.Tilt, size: CGSize

    static func toward(_ brg: Double, _ elev: Double) -> SIMD3<Double> {
        let b = brg * .pi / 180, e = elev * .pi / 180
        return [sin(b) * cos(e), cos(b) * cos(e), sin(e)]
    }

    func at(_ brg: Double, _ elev: Double) -> CGPoint? {
        let d = SkyView2.toward(brg, elev), z = dot(d, tilt.out)
        if z >= -0.15 { return nil }
        let f = size.width / 2 / tan(25 * .pi / 180)
        return CGPoint(x: size.width / 2 + dot(d, tilt.right) / -z * f, y: size.height / 2 - dot(d, tilt.top) / -z * f)
    }

    /// Degrees between the middle of the screen and a point in the sky.
    func off(_ brg: Double, _ elev: Double) -> Double { acos(max(-1, min(1, -dot(SkyView2.toward(brg, elev), tilt.out) / length(tilt.out)))) * 180 / .pi }

    func guide(_ brg: Double, _ elev: Double) -> String {
        let o = tilt.out, facing = atan2(-o.x, -o.y) * 180 / .pi, lift = asin(max(-1, min(1, -o.z))) * 180 / .pi
        let turn = (brg - facing + 540).truncatingRemainder(dividingBy: 360) - 180, up = elev - lift
        let say = [abs(turn) > 8 ? "turn \(turn > 0 ? "right" : "left") \(Int(abs(turn).rounded()))°" : nil, abs(up) > 8 ? "tilt \(up > 0 ? "up" : "down") \(Int(abs(up).rounded()))°" : nil].compactMap { $0 }.joined(separator: ", ")
        return say.isEmpty ? "Hold steady" : say.prefix(1).uppercased() + say.dropFirst()
    }

    private func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
    private func length(_ a: SIMD3<Double>) -> Double { dot(a, a).squareRoot() }
}

struct Sky: View {
    let seek: Bool
    @Environment(Radar.self) private var radar
    @State private var station: Look?

    private struct Seen { let plane: Plane, brg: Double, elev: Double, off: Double }

    var body: some View {
        GeometryReader { box in
            if let t = radar.tilt {
                let v = SkyView2(tilt: t, size: box.size), list = above(v), hit = list.first.flatMap { $0.off < 10 ? $0 : nil }
                Canvas { g, _ in draw(&g, v, list, hit) }
                    .contentShape(Rectangle())
                    .onTapGesture { p in
                        let near = list.compactMap { s in v.at(s.brg, s.elev).map { (s, hypot($0.x - p.x, $0.y - p.y)) } }.min { $0.1 < $1.1 }
                        if let near, near.1 < 44 { radar.open(.plane(near.0.plane.hex)) }
                    }
                    .accessibilityHidden(true)
                VStack {
                    if !t.sure { Text("Compass is unsure. Wave the phone in a figure of eight.").font(.main).foregroundStyle(Color.warn).padding(.horizontal, 20) }
                    Spacer()
                    Card { card(v, list, hit) }.padding(12)
                }
            } else { Text("Waiting for the compass").font(.main).foregroundStyle(Color.soft).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Color.ground.ignoresSafeArea())
        .navigationTitle("Point at the sky").navigationBarTitleDisplayMode(.inline)
        .task {
            await radar.askStation()
            while !Task.isCancelled { station = await radar.stationNow(); try? await Task.sleep(for: .seconds(1)) }
        }
    }

    /// Aircraft above the horizon, moved on from their last report, nearest the middle first.
    private func above(_ v: SkyView2) -> [Seen] {
        let age = min(60, Date().timeIntervalSince(radar.time ?? Date())), s = radar.s
        return radar.planes.filter { $0.nm <= 40 && $0.alt != nil && radar.passes($0) }.compactMap { p in
            var nm = p.nm, brg = p.brg
            if let h = p.hdg, let kt = p.kt {
                let run = kt * age / 3600, a = h * .pi / 180
                let lat = p.lat + run * cos(a) / 60, lon = p.lon + run * sin(a) / 60 / max(0.05, cos(p.lat * .pi / 180))
                nm = Core.distance(s.lat, s.lon, lat, lon)
                brg = Core.bearing(s.lat, s.lon, lat, lon)
            }
            let elev = Core.elevation(Double(p.alt!) + Double(p.rate ?? 0) * age / 60, nm)
            return elev > 0.5 ? Seen(plane: p, brg: brg, elev: elev, off: v.off(brg, elev)) : nil
        }
        .sorted { $0.off < $1.off }
    }

    private var pass: Pass? { radar.comingPasses.first }
    /// Where to point for the Space Station: where it is if it is up, otherwise where it will appear.
    private var target: (brg: Double, elev: Double, up: Bool)? {
        if let l = station, l.elev > 0, l.seen || !seek { return (l.brg, l.elev, true) }
        if let l = station, l.elev > 0, let f = pass?.from, f.date <= Date() { return (l.brg, l.elev, true) }
        guard seek, let f = pass?.from else { return nil }
        return (f.brg, f.elev, false)
    }

    private func draw(_ g: inout GraphicsContext, _ v: SkyView2, _ list: [Seen], _ hit: Seen?) {
        for e in [0.0, 30, 60] {
            var line = Path(), pen = false
            for b in stride(from: 0.0, through: 360, by: 3) {
                guard let p = v.at(b, e) else { pen = false; continue }
                if pen { line.addLine(to: p) } else { line.move(to: p) }
                pen = true
            }
            g.stroke(line, with: .color(e == 0 ? .edge : .ring), style: StrokeStyle(lineWidth: e == 0 ? 2 : 1, dash: e == 0 ? [] : [2, 6]))
        }
        for (i, n) in ["N", "NE", "E", "SE", "S", "SW", "W", "NW"].enumerated() {
            if let p = v.at(Double(i) * 45, 0) { g.draw(Text(n).font(.fixed(15, bold: true)).foregroundColor(.ink), at: CGPoint(x: p.x, y: p.y + 22)) }
        }
        if let t = target {
            if let path = pass?.path, seek || t.up {
                var line = Path(), pen = false
                for l in path {
                    guard let p = v.at(l.brg, l.elev) else { pen = false; continue }
                    if pen { line.addLine(to: p) } else { line.move(to: p) }
                    pen = true
                }
                g.stroke(line, with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 6]))
            }
            if let p = v.at(t.brg, t.elev) {
                g.draw(Text(Image(systemName: "star.fill")).font(.system(size: 22)).foregroundColor(.white), at: p)
                g.draw(Text(t.up ? "Space Station" : "Appears here " + Core.clock(pass?.from?.date ?? Date())).font(.fixed(13, bold: true)).foregroundColor(.white), at: CGPoint(x: p.x, y: p.y + 24))
            }
        }
        // Nearest the middle gets its label first; a label that would cover another is left out.
        var taken: [CGRect] = []
        for s in list {
            guard let p = v.at(s.brg, s.elev) else { continue }
            let on = s.plane.hex == hit?.plane.hex, k = 24 * (on ? 1.6 : max(0.7, 1.3 - s.plane.nm / 40))
            if on { g.stroke(Path(ellipseIn: CGRect(x: p.x - 26, y: p.y - 26, width: 52, height: 52)), with: .color(.ink), lineWidth: 1.5) }
            var h = g
            h.translateBy(x: p.x, y: p.y)
            // Shown as if from below: straight up means flying away from you.
            h.rotate(by: .degrees((s.plane.hdg ?? 0) - s.brg))
            h.fill(PlaneShape().path(in: CGRect(x: -k / 2, y: -k / 2, width: k, height: k)), with: .color(.height(s.plane.alt)))
            let name = g.resolve(Text(s.plane.name).font(.fixed(13, bold: on)).foregroundColor(.height(s.plane.alt)))
            let size = name.measure(in: v.size), at = CGPoint(x: p.x, y: p.y + (on ? 38 : 24))
            let room = CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height)
            if taken.contains(where: { $0.intersects(room) }) { continue }
            taken.append(room)
            g.draw(name, at: at)
        }
        let c = CGPoint(x: v.size.width / 2, y: v.size.height / 2)
        var cross = Path()
        for (x, y) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] { cross.move(to: CGPoint(x: c.x + 20 * x, y: c.y + 20 * y)); cross.addLine(to: CGPoint(x: c.x + 34 * x, y: c.y + 34 * y)) }
        g.stroke(cross, with: .color(.go), lineWidth: 2)
    }

    @ViewBuilder private func card(_ v: SkyView2, _ list: [Seen], _ hit: Seen?) -> some View {
        let u = radar.units
        if let t = target, seek || v.off(t.brg, t.elev) < 10 {
            if v.off(t.brg, t.elev) < 10 { words("Space Station", [stationText(t.up)], t.up ? u.dist((station?.km ?? 0) / 1.852) + " away" : "") }
            else { words(t.up ? "Space Station" : "Where the Space Station will appear", [v.guide(t.brg, t.elev)], "") }
        } else if seek { words("No visible pass coming up", [], "") }
        else if let h = hit { words(h.plane.name, [h.plane.who, h.plane.trip], "\(u.dist(h.plane.nm)) away, \(u.height(h.plane.alt))\(h.plane.arrow)") }
        else if let n = list.first { words("Closest is " + (n.plane.airline.isEmpty ? "" : n.plane.airline + " ") + n.plane.name, [v.guide(n.brg, n.elev)], "") }
        else { words("Nothing above the horizon", [], radar.planes.contains { !radar.passes($0) } ? "Your filters may be hiding some." : "Try again in a few minutes.") }
    }

    private func stationText(_ up: Bool) -> String {
        if !up, let f = pass?.from { return "Will appear here at \(Core.clock(f.date)), \(Words.lower(Words.day(f.date)))." }
        guard let l = station else { return "" }
        if l.seen { return "Look for a bright, steady light moving smoothly." }
        if !l.lit { return "In the earth's shadow, so you can't see it." }
        return l.dark ? "Very low, near the horizon." : "Up there, but the sky is too bright to see it."
    }

    private func words(_ title: String, _ lines: [String], _ foot: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.b612(20, bold: true)).foregroundStyle(Color.ink)
            ForEach(lines.filter { !$0.isEmpty }, id: \.self) { Text($0).font(.main).foregroundStyle(Color.ink) }
            if !foot.isEmpty { Text(foot).font(.main).foregroundStyle(Color.soft) }
        }
    }
}
