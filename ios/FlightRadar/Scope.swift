import SwiftUI

/// Where everything goes on the radar. Names are only placed where they don't cover anything else.
struct ScopePlan {
    struct Ground { let name: String, dot: CGPoint, text: CGRect, airport: Bool, left: Bool; var dim: Bool }
    struct Craft { let plane: Plane, at: CGPoint, icon: CGFloat }
    struct Label { let plane: Plane, box: CGRect, left: Bool, extra: [String] }

    var ground: [Ground] = [], craft: [Craft] = [], labels: [Label] = []

    static func at(_ brg: Double, _ nm: Double, _ head: Double, _ range: Double, _ size: CGFloat) -> CGPoint {
        let a = (brg - head) * .pi / 180, c = size / 2, d = CGFloat(nm / range) * (c - 1)
        return CGPoint(x: c + d * sin(a), y: c - d * cos(a))
    }

    init(planes: [Plane], places: (airports: [Place.Spot], towns: [Place.Spot]), chosen: String?, info: Bool, units: Units,
         head: Double, range: Double, size: CGFloat) {
        let c = size / 2, r = c - 1
        let inside = { (b: CGRect, limit: CGFloat) in
            [(b.minX, b.minY), (b.maxX, b.minY), (b.minX, b.maxY), (b.maxX, b.maxY)].allSatisfy { hypot($0.0 - c, $0.1 - c) <= limit }
        }
        let around = { (p: CGPoint, half: CGFloat) in CGRect(x: p.x - half, y: p.y - half, width: half * 2, height: half * 2) }
        let icon: CGFloat = planes.count > 40 ? 18 : 24
        craft = planes.map { Craft(plane: $0, at: ScopePlan.at($0.brg, $0.nm, head, range, size), icon: icon) }

        let turn = -head * .pi / 180, north = CGPoint(x: c + (r - 14) * sin(turn), y: c - (r - 14) * cos(turn))
        var taken = [around(CGPoint(x: c, y: c), 9), around(north, 9), CGRect(x: c, y: size - 24, width: 46, height: 20)]
        var towns = 0
        for (spot, airport) in places.airports.map({ ($0, true) }) + places.towns.map({ ($0, false) }) {
            if !airport && towns == 7 { break }
            let p = ScopePlan.at(spot.brg, spot.nm, head, range, size), w = CGFloat(spot.name.count) * 7 + 2
            let spots = [CGRect(x: p.x + 6, y: p.y - 7, width: w, height: 14), CGRect(x: p.x - 6 - w, y: p.y - 7, width: w, height: 14),
                         CGRect(x: p.x - w / 2, y: p.y + 5, width: w, height: 14), CGRect(x: p.x - w / 2, y: p.y - 19, width: w, height: 14)]
            let dot = around(p, 4)
            guard !taken.contains(where: { $0.intersects(dot) }),
                  let i = spots.firstIndex(where: { b in inside(b, r - 3) && !taken.contains { $0.intersects(b) } }) else { continue }
            taken += [spots[i], dot]
            let covered = spots[i].insetBy(dx: -9, dy: -9)
            ground.append(Ground(name: spot.name, dot: p, text: spots[i], airport: airport, left: i == 1, dim: craft.contains { covered.contains($0.at) }))
            if !airport { towns += 1 }
        }

        var boxes = craft.map { around($0.at, 11) } + [around(CGPoint(x: c, y: c), 7)]
        let towned = ground.map(\.text)
        let order = craft.filter { $0.plane.hex == chosen } + craft.filter { $0.plane.hex != chosen }
        for k in order.prefix(12) {
            let p = k.plane
            let trip = (p.leg.map { $0.from + "-" + $0.to } ?? p.code) + (p.alt.map { " " + units.feet($0) + p.arrow } ?? "")
            let airline = p.airline.isEmpty ? [] : [p.airline], way = trip.trimmingCharacters(in: .whitespaces), last = way.isEmpty ? [] : [way]
            var options = info ? [airline + last, airline, last, []] : [[]]
            options = options.enumerated().filter { i, o in options.firstIndex(of: o) == i }.map(\.element)
            let gap: CGFloat = p.hex == chosen ? 19 : 14
            search: for extra in options {
                let w = max(CGFloat(p.name.count) * 7.6, CGFloat(extra.map(\.count).max() ?? 0) * 6.6) + 2, h = 14 + 13 * CGFloat(extra.count)
                let at = k.at
                let spots = [CGRect(x: at.x + gap, y: at.y - h / 2, width: w, height: h), CGRect(x: at.x - gap - w, y: at.y - h / 2, width: w, height: h),
                             CGRect(x: at.x - w / 2, y: at.y + gap, width: w, height: h), CGRect(x: at.x - w / 2, y: at.y - gap - h, width: w, height: h)]
                for (i, b) in spots.enumerated() where inside(b, r - 2) && !boxes.contains(where: { $0.intersects(b) }) && !towned.contains(where: { $0.intersects(b) }) {
                    labels.append(Label(plane: p, box: b, left: i == 1, extra: extra))
                    boxes.append(b)
                    break search
                }
            }
        }
    }
}

/// The round radar.
struct Scope: View {
    let size: CGFloat
    var desk = false
    @Environment(Radar.self) private var radar
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var turn = 0.0

    private var focus: String? { radar.follow ?? radar.chosen }

    var body: some View {
        let plan = ScopePlan(planes: radar.seen, places: radar.s.towns ? NearPlaces.get(radar.s.lat, radar.s.lon, radar.rangeNm) : ([], []),
                             chosen: focus, info: radar.s.info, units: radar.units, head: radar.head, range: radar.rangeNm, size: size)
        ZStack {
            Circle().fill(desk ? Color.deskDish : .dish)
            if let pic = radar.rainNow {
                Image(uiImage: pic.image).resizable().interpolation(.none)
                    .frame(width: size * Core.rainNm / radar.rangeNm, height: size * Core.rainNm / radar.rangeNm)
                    .rotationEffect(.degrees(-radar.head))
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            }
            if !still {
                Circle()
                    .fill(AngularGradient(stops: [.init(color: .edge.opacity(0), location: 0.75), .init(color: .edge.opacity(0.42), location: 1)], center: .center))
                    .rotationEffect(.degrees(turn))
                    .onAppear { withAnimation(.linear(duration: 6).repeatForever(autoreverses: false)) { turn = 360 } }
            }
            Canvas { g, _ in draw(&g, plan) }
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .onTapGesture { p in if !desk { pick(p, plan) } }
        .accessibilityElement()
        .accessibilityLabel("Radar, \(radar.status). The Nearby tab lists each aircraft.")
        .accessibilityIdentifier("scope")
    }

    private func pick(_ p: CGPoint, _ plan: ScopePlan) {
        let off = { (c: ScopePlan.Craft) in hypot(c.at.x - p.x, c.at.y - p.y) }
        guard let c = plan.craft.min(by: { off($0) < off($1) }), off(c) <= 34 else { return }
        radar.chosen = c.plane.hex
        if radar.follow != c.plane.hex { radar.follow = nil }
    }

    private func draw(_ g: inout GraphicsContext, _ plan: ScopePlan) {
        let c = size / 2, r = c - 1, mid = CGPoint(x: c, y: c)
        let circle = { (r: CGFloat) in Path(ellipseIn: CGRect(x: c - r, y: c - r, width: r * 2, height: r * 2)) }
        g.stroke(circle(r * 2 / 3), with: .color(.ring), lineWidth: 1)
        g.stroke(circle(r / 3), with: .color(.ring), lineWidth: 1)
        g.stroke(circle(r), with: .color(.edge), lineWidth: 1.5)
        var cross = Path()
        cross.move(to: CGPoint(x: 1, y: c)); cross.addLine(to: CGPoint(x: size - 1, y: c))
        cross.move(to: CGPoint(x: c, y: 1)); cross.addLine(to: CGPoint(x: c, y: size - 1))
        g.stroke(cross, with: .color(.ring), style: StrokeStyle(lineWidth: 1, dash: [2, 6]))
        let a = -radar.head * .pi / 180
        g.draw(Text("N").font(.fixed(13, bold: true)).foregroundColor(.ink), at: CGPoint(x: c + (r - 14) * sin(a), y: c - (r - 14) * cos(a)))
        g.draw(Text("\(Units.ranges[radar.s.range]) \(radar.units.distance)").font(.fixed(12)).foregroundColor(.soft), at: CGPoint(x: c + (cos(a) < -0.9 && sin(a) > -0.12 ? 14 : 5), y: size - 7), anchor: .bottomLeading)

        for t in plan.ground {
            var h = g
            h.opacity = t.dim ? 0.3 : 1
            if t.airport { h.stroke(Path(CGRect(x: t.dot.x - 3, y: t.dot.y - 3, width: 6, height: 6)), with: .color(.town), lineWidth: 1) }
            else { h.fill(Path(ellipseIn: CGRect(x: t.dot.x - 2, y: t.dot.y - 2, width: 4, height: 4)), with: .color(.town)) }
            write(h, t.name, .fixed(12), .town, CGPoint(x: t.left ? t.text.maxX : t.text.minX, y: t.text.midY), t.left ? .trailing : .leading)
        }

        var sky = g
        sky.opacity = radar.rainIsOld ? 0.3 : 1
        if let f = radar.follow, let trail = radar.trails[f] {
            var line = Path()
            for s in trail {
                let nm = Core.distance(radar.s.lat, radar.s.lon, s.lat, s.lon)
                if nm > radar.rangeNm { continue }
                let p = ScopePlan.at(Core.bearing(radar.s.lat, radar.s.lon, s.lat, s.lon), nm, radar.head, radar.rangeNm, size)
                if line.isEmpty { line.move(to: p) } else { line.addLine(to: p) }
            }
            var h = sky
            h.opacity *= 0.7
            h.stroke(line, with: .color(.low), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        for k in plan.craft.reversed() {
            var h = sky
            h.translateBy(x: k.at.x, y: k.at.y)
            if k.plane.hex == focus { h.stroke(Path(ellipseIn: CGRect(x: -16, y: -16, width: 32, height: 32)), with: .color(.ink), lineWidth: 1.5) }
            h.rotate(by: .degrees((k.plane.hdg ?? 0) - radar.head))
            let shape = PlaneShape().path(in: CGRect(x: -k.icon / 2, y: -k.icon / 2, width: k.icon, height: k.icon))
            h.stroke(shape, with: .color(.dish), lineWidth: 3)
            h.fill(shape, with: .color(.height(k.plane.alt)))
        }
        for l in plan.labels {
            let x = l.left ? l.box.maxX : l.box.minX, side: UnitPoint = l.left ? .trailing : .leading
            write(sky, l.plane.name, .fixed(13), .height(l.plane.alt), CGPoint(x: x, y: l.box.minY + 7), side)
            for (i, e) in l.extra.enumerated() { write(sky, e, .fixed(11), .ink, CGPoint(x: x, y: l.box.minY + 20.5 + 13 * CGFloat(i)), side) }
        }
        g.fill(Path(ellipseIn: CGRect(x: mid.x - 4, y: mid.y - 4, width: 8, height: 8)), with: .color(.ink))
    }

    /// Text with a dark edge, so it stays readable over rain and the sweep.
    private func write(_ g: GraphicsContext, _ t: String, _ font: Font, _ color: Color, _ at: CGPoint, _ side: UnitPoint) {
        var h = g
        h.addFilter(.shadow(color: .dish, radius: 1.5))
        h.addFilter(.shadow(color: .dish, radius: 1.5))
        h.draw(Text(t).font(font).foregroundColor(color), at: at, anchor: side)
    }
}
