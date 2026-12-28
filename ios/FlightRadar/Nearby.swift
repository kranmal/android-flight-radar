import SwiftUI

struct Nearby: View {
    @Environment(Radar.self) private var radar

    private var list: [Plane] {
        switch radar.sort {
        case .nearest: radar.seen
        case .lowest: radar.seen.sorted { ($0.alt ?? .max) < ($1.alt ?? .max) }
        case .callsign: radar.seen.sorted { $0.name < $1.name }
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Header(title: "Nearby", note: radar.status)
                HStack(spacing: 8) {
                    ForEach([(Radar.Sort.nearest, "Nearest"), (.lowest, "Lowest"), (.callsign, "Callsign")], id: \.1) { o in
                        Chip(text: o.1, on: radar.sort == o.0) { radar.sort = o.0 }
                    }
                }
                .padding(.vertical, 12)
                if list.isEmpty {
                    Empty(radar.time == nil ? "Looking for aircraft" : radar.inRange.isEmpty ? "No aircraft in range. Widen the circle on the radar." : "Everything in range is hidden by your filters.")
                }
                ForEach(list) { p in
                    Line()
                    Button { radar.open(.plane(p.hex)) } label: { row(p) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
        }
        .background(Color.ground.ignoresSafeArea())
    }

    private func row(_ p: Plane) -> some View {
        HStack(spacing: 14) {
            PlaneIcon(plane: p)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.b612(17, bold: true)).foregroundStyle(Color.ink)
                Text(p.trip).font(.b612(14)).foregroundStyle(Color.ink)
                Text(p.who).font(.small).foregroundStyle(Color.soft)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(radar.units.dist(p.nm)).font(.b612(17, bold: true)).foregroundStyle(Color.ink)
                Text(radar.units.height(p.alt) + p.arrow).font(.small).foregroundStyle(Color.height(p.alt))
            }
            .fixedSize()
        }
        .padding(.vertical, 12).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

struct Detail: View {
    let hex: String
    @Environment(Radar.self) private var radar
    @State private var adding = false

    var body: some View {
        Group {
            if let p = radar.known[hex] { page(p) } else { Screen { Empty("That aircraft has gone out of range.") } }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func page(_ p: Plane) -> some View {
        let here = radar.planes.contains { $0.hex == hex }, u = radar.units
        return Screen {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.b612(36, bold: true, .largeTitle)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Text(p.who).font(.main).foregroundStyle(Color.soft)
            }
            if let l = p.leg { way(l) }
            if !here, let t = radar.seenAt[hex] {
                Text("Signal lost. Last seen at \(Core.clock(t)).").font(.main).foregroundStyle(Color.warn).padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 14).fill(Color.warnFill))
            }
            Card {
                HStack(spacing: 16) {
                    Dial(brg: p.brg)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(looking(p)).font(.b612(17, bold: true)).foregroundStyle(Color.ink)
                        Text(moving(p)).font(.main).foregroundStyle(Color.soft)
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 16) {
                Stat(label: "Altitude", value: u.height(p.alt), color: .height(p.alt))
                Stat(label: (p.rate ?? 0) > 250 ? "Climbing" : (p.rate ?? 0) < -250 ? "Descending" : "Climb rate", value: climb(p))
                Stat(label: "Ground speed", value: u.speed(p.kt))
                Stat(label: "Heading", value: p.hdg.map { "\(Int($0.rounded()) % 360)°" } ?? "Unknown")
                Stat(label: "Registration", value: p.reg.isEmpty ? "Unknown" : p.reg)
                Stat(label: "Squawk", value: p.squawk.isEmpty ? "None" : p.squawk)
            }
            .padding(.vertical, 8)
            Chart(spots: (radar.trails[hex] ?? []).filter { $0.alt != nil }, units: u)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button(radar.follow == hex ? "Stop following" : "Follow on radar") {
                    if radar.follow == hex { radar.follow = nil } else {
                        radar.follow = hex
                        radar.chosen = hex
                        radar.paths[radar.tab] = []
                        radar.tab = .radar
                        radar.paths[.radar] = []
                    }
                }
                .buttonStyle(Big())
                Button("Add alert") { adding = true }.buttonStyle(Big(kind: .quiet)).frame(width: 132)
            }
            .padding(.horizontal, 12).padding(.vertical, 8).background(Color.ground)
        }
        .sheet(isPresented: $adding) { NewAlert(plane: p) }
    }

    private func looking(_ p: Plane) -> String {
        guard let e = p.elevation else { return "Look " + p.look }
        return "Look \(p.look), " + (e < 1 ? "on the horizon" : "\(Int(e.rounded()))° up")
    }

    private func moving(_ p: Plane) -> String {
        let away = "\(radar.units.dist(p.nm)) away"
        guard let nm = p.cpaNm, let t = p.cpaMin else {
            return away + ((p.kt ?? 0) >= 30 && p.hdg != nil ? " and moving away." : ".")
        }
        let m = Int(t.rounded()), minutes = t < 1 ? "under a minute" : "about \(m) minute" + (m == 1 ? "" : "s")
        if nm <= 1 { return "\(away) and coming towards you. Passes overhead in \(minutes)." }
        return "\(away) and closest in \(minutes), \(radar.units.dist(nm)) from you."
    }

    private func climb(_ p: Plane) -> String {
        guard let r = p.rate else { return "Unknown" }
        let r1 = abs(r) > 250 ? abs(r) : r
        return radar.units.id == 2 ? String(format: "%.1f m/s", Double(r1) * 0.00508) : Core.whole(Double(r1)) + " fpm"
    }

    private func way(_ l: Leg) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading) { Text(l.from).font(.b612(24, bold: true)); Text(l.fromCity).font(.tiny).foregroundStyle(Color.soft) }
                Spacer()
                VStack(alignment: .trailing) { Text(l.to).font(.b612(24, bold: true)); Text(l.toCity).font(.tiny).foregroundStyle(Color.soft) }
            }
            .foregroundStyle(Color.ink)
            GeometryReader { g in
                let x = g.size.width * min(max(l.done, 0), 1)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.ring).frame(height: 2)
                    Rectangle().fill(Color.low).frame(width: x, height: 2)
                    PlaneShape().fill(Color.low).frame(width: 22, height: 22).rotationEffect(.degrees(90)).offset(x: min(max(0, x - 11), g.size.width - 22))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 24)
        }
        .padding(.top, 8).accessibilityElement(children: .ignore)
        .accessibilityLabel("\(l.fromCity) to \(l.toCity), \(Int(l.done * 100)) percent of the way")
    }
}

/// Which way to look, with north at the top.
struct Dial: View {
    let brg: Double
    var body: some View {
        Canvas { g, s in
            let c = s.width / 2
            g.stroke(Path(ellipseIn: CGRect(x: 1, y: 1, width: s.width - 2, height: s.width - 2)), with: .color(.edge), lineWidth: 1.5)
            for i in 1..<4 {
                let a = Double(i) * .pi / 2
                g.stroke(Path { p in p.move(to: CGPoint(x: c + (c - 3) * sin(a), y: c - (c - 3) * cos(a))); p.addLine(to: CGPoint(x: c + (c - 9) * sin(a), y: c - (c - 9) * cos(a))) }, with: .color(.ring), lineWidth: 1.5)
            }
            g.draw(Text("N").font(.fixed(12, bold: true)).foregroundColor(.ink), at: CGPoint(x: c, y: 14))
            var h = g
            h.translateBy(x: c, y: c)
            h.rotate(by: .degrees(brg))
            h.fill(Path(CGRect(x: -1.25, y: -24, width: 2.5, height: 24)), with: .color(.low))
            h.fill(Path { p in p.move(to: CGPoint(x: 0, y: -36)); p.addLine(to: CGPoint(x: 6, y: -21)); p.addLine(to: CGPoint(x: -6, y: -21)); p.closeSubpath() }, with: .color(.low))
            h.fill(Path(ellipseIn: CGRect(x: -3.5, y: -3.5, width: 7, height: 7)), with: .color(.ink))
        }
        .frame(width: 96, height: 96).accessibilityHidden(true)
    }
}

struct Chart: View {
    let spots: [Radar.Spot], units: Units
    var body: some View {
        if spots.count < 3 { Text("The altitude chart fills in as this aircraft is tracked.").font(.main).foregroundStyle(Color.soft) } else {
            let alts = spots.map { Double($0.alt!) }, t0 = spots[0].t, span = max(1, spots.last!.t.timeIntervalSince(t0))
            let mins = max(1, Int((span / 60).rounded())), low = alts.min()!, high = max(alts.max()!, low + 1000)
            VStack(spacing: 10) {
                HStack {
                    Text("Altitude, last " + (mins == 1 ? "minute" : "\(mins) minutes")).font(.b612(14, bold: true)).foregroundStyle(Color.ink)
                    Spacer()
                    Text("\(units.height(spots[0].alt)) to \(units.height(spots.last!.alt))").font(.small).foregroundStyle(Color.soft)
                }
                Canvas { g, s in
                    let pts = zip(spots, alts).map { CGPoint(x: 5 + (s.width - 10) * $0.0.t.timeIntervalSince(t0) / span, y: 6 + (s.height - 18) * (1 - ($0.1 - low) / (high - low))) }
                    var line = Path()
                    line.addLines(pts)
                    var area = line
                    area.addLine(to: CGPoint(x: pts.last!.x, y: s.height))
                    area.addLine(to: CGPoint(x: pts[0].x, y: s.height))
                    g.fill(area, with: .color(.panel))
                    g.fill(Path(CGRect(x: 0, y: s.height - 1, width: s.width, height: 1)), with: .color(.ring))
                    g.stroke(line, with: .color(.low), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    g.fill(Path(ellipseIn: CGRect(x: pts.last!.x - 5, y: pts.last!.y - 5, width: 10, height: 10)), with: .color(.low))
                }
                .frame(height: 90)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
