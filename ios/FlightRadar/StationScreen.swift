import SwiftUI

struct StationScreen: View {
    @Environment(Radar.self) private var radar

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { now in
            Screen {
                if radar.orbits == nil { Empty(radar.stationTried ? "Couldn't get the orbit. It will try again in a few minutes." : "Getting the orbit") }
                else { page(now.date) }
            }
        }
        .navigationTitle("Space Station").navigationBarTitleDisplayMode(.inline)
        .task { await radar.askStation() }
    }

    @ViewBuilder private func page(_ now: Date) -> some View {
        let passes = radar.comingPasses
        if let p = passes.first, let f = p.from, let top = p.top {
            let up = f.date <= now, day = Words.day(f.date, now: now)
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(up ? "In the sky now" : day).font(.main).foregroundStyle(up ? Color.go : .soft)
                        Text(Core.clock(f.date)).font(.b612(40, bold: true, .largeTitle)).foregroundStyle(Color.ink)
                    }
                    HStack(spacing: 14) {
                        Dome(pass: p).frame(width: 160, height: 160)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Look \(Core.compass(f.brg))").font(.b612(17, bold: true)).foregroundStyle(Color.ink)
                            Text(story(p, f, top)).font(.main).foregroundStyle(Color.soft)
                            Text("\(p.lasts), " + (top.elev >= 60 ? "nearly overhead" : top.elev >= 30 ? "a good height" : "quite low")).font(.main).foregroundStyle(Color.soft)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if radar.hasCompass { Button("Show me where") { radar.open(.sky(true)) }.buttonStyle(Big()) }
                }
            }
            hidden(before: f.date, now)
        } else {
            Empty("No passes you can see in the next 10 days. They come in runs of a week or two, so check again soon.")
            hidden(before: .distantFuture, now)
        }
        Line().padding(.top, 8)
        Switch(title: "Remind me", note: "10 minutes before each pass you can see", on: Reminder.binding(radar))
        if passes.count > 1 {
            Section2("After that")
            VStack(spacing: 0) {
                ForEach(passes.dropFirst().prefix(12)) { p in
                    if let f = p.from, let to = p.to, let top = p.top {
                        Line()
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Words.day(f.date, now: now)).font(.bold).foregroundStyle(Color.ink)
                                Text("\(Core.compass(f.brg)) to \(Core.compass(to.brg)), \(p.lasts)").font(.main).foregroundStyle(Color.soft)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Core.clock(f.date)).font(.bold).foregroundStyle(Color.ink)
                                Text("up to \(Int(top.elev.rounded()))°").font(.main).foregroundStyle(Color.soft)
                            }
                        }
                        .padding(.vertical, 10).accessibilityElement(children: .combine)
                    }
                }
            }
        }
        Text("Times are for \(radar.s.place). Clouds aren't taken into account. Open the app at least once a week to keep the times accurate.")
            .font(.main).foregroundStyle(Color.soft).padding(.top, 10)
    }

    private func story(_ p: Pass, _ from: Look, _ top: Look) -> String {
        let early = top.t - from.t <= 20_000 && from.elev > 13
        let start = early ? "Appears out of the earth's shadow, \(Int(from.elev.rounded()))° up" : "Climbs to \(Int(top.elev.rounded()))° in the \(Core.compass(top.brg))"
        return start + (p.fades == true ? ", then fades in the " : ", then sets in the ") + Core.compass(p.to?.brg ?? 0) + "."
    }

    /// Explains a pass that can't be seen, so nobody waits outside for it.
    @ViewBuilder private func hidden(before: Date, _ now: Date) -> some View {
        if let n = (radar.orbits ?? []).first(where: { Date(timeIntervalSince1970: $0.set / 1000) > now }), !n.visible {
            let rise = Date(timeIntervalSince1970: n.rise / 1000)
            if rise < before {
                Text("It next goes over \(Words.lower(Words.day(rise, now: now))) at \(Core.clock(rise)), but " + (n.peak.dark ? "it will be hidden in the earth's shadow." : "the sky will be too bright to see it."))
                    .font(.main).foregroundStyle(Color.soft)
            }
        }
    }
}

/// The sky as a dome: the horizon is the edge and straight up is the middle.
struct Dome: View {
    let pass: Pass
    var body: some View {
        Canvas { g, size in
            // A margin, so the compass letters aren't cut off at the edge.
            let k = (size.width - 12) / 200
            g.translateBy(x: 6, y: 6)
            let at = { (l: Look) -> CGPoint in
                let d = (90 - max(0, l.elev)) / 90 * 90 * k, a = l.brg * .pi / 180
                return CGPoint(x: 100 * k + d * sin(a), y: 100 * k - d * cos(a))
            }
            for (r, c, w) in [(90.0, Color.edge, 1.5), (60, .ring, 1), (30, .ring, 1)] {
                g.stroke(Path(ellipseIn: CGRect(x: (100 - r) * k, y: (100 - r) * k, width: 2 * r * k, height: 2 * r * k)), with: .color(c), lineWidth: w)
            }
            for (t, x, y) in [("N", 100.0, 4.0), ("E", 196, 100), ("S", 100, 196), ("W", 4, 100)] {
                g.draw(Text(t).font(.fixed(10, bold: true)).foregroundColor(.ink), at: CGPoint(x: x * k, y: y * k))
            }
            var all = Path()
            all.addLines(pass.path.map(at))
            g.stroke(all, with: .color(Color(hex: 0x6F8A86)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
            guard let f = pass.from, let to = pass.to else { return }
            let part = pass.path.filter { $0.t >= f.t && $0.t <= to.t }.map(at)
            var seen = Path()
            seen.addLines(part)
            g.stroke(seen, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            if part.count > 3 {
                let m = part[part.count / 2], b = part[part.count / 2 - 1]
                var h = g
                h.translateBy(x: m.x, y: m.y)
                h.rotate(by: .radians(atan2(m.y - b.y, m.x - b.x)))
                h.fill(Path { p in p.move(to: CGPoint(x: 7, y: 0)); p.addLine(to: CGPoint(x: -5, y: -6)); p.addLine(to: CGPoint(x: -5, y: 6)); p.closeSubpath() }, with: .color(.white))
            }
            let a = at(f), z = at(to)
            g.fill(Path(ellipseIn: CGRect(x: z.x - 3.5, y: z.y - 3.5, width: 7, height: 7)), with: .color(.white))
            g.fill(Path(ellipseIn: CGRect(x: a.x - 5, y: a.y - 5, width: 10, height: 10)), with: .color(.go))
        }
        .accessibilityHidden(true)
    }
}
