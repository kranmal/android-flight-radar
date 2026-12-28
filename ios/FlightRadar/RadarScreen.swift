import SwiftUI

struct RadarScreen: View {
    @Environment(Radar.self) private var radar
    @State private var filtering = false

    var body: some View {
        GeometryReader { box in
            let size = min(box.size.width - 40, max(300, box.size.height * 0.52)).rounded()
            Screen {
                HStack(alignment: .top) {
                    Header(title: "Over \(radar.s.place)", note: radar.status)
                    Round(icon: "viewfinder", label: "Desk mode", plain: true) { radar.desk = true }
                    Round(icon: "slider.horizontal.3", label: "Settings", plain: true) { radar.open(.settings) }
                }
                ZStack {
                    Scope(size: size)
                    VStack {
                        HStack {
                            if radar.hasCompass { Round(icon: "plus.viewfinder", label: "Point at the sky") { radar.open(.sky(false)) } }
                            Spacer()
                            Round(icon: "cloud.rain", label: "Rain", on: radar.s.rain) { radar.toggleRain() }
                        }
                        Spacer()
                        HStack {
                            if radar.hasCompass { Round(icon: "location.north", label: "Turn with me", on: radar.s.headUp) { radar.toggleHead() } }
                            Spacer()
                            Round(icon: "line.3.horizontal.decrease", label: "Show only", on: !radar.only.isEmpty) { filtering = true }
                        }
                    }
                    .padding(.horizontal, -8)
                }
                .frame(height: size).frame(maxWidth: .infinity)
                controls
                cards
            }
        }
        .sheet(isPresented: $filtering) { ShowOnly() }
    }

    private var controls: some View {
        @Bindable var radar = radar
        return HStack(spacing: 0) {
            band(0, "Low", .low); band(1, "Mid", .mid); band(2, "High", .high)
            Spacer(minLength: 6)
            Segments(options: Units.ranges.indices.map { ($0, "\(Units.ranges[$0]) \(radar.units.distance)") }, pick: $radar.s.range, wide: false)
        }
    }

    private func band(_ i: Int, _ name: String, _ color: Color) -> some View {
        let on = Array(radar.s.bands)[i] == "1"
        return Button {
            var b = Array(radar.s.bands)
            b[i] = on ? "0" : "1"
            radar.s.bands = String(b)
        } label: {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).strokeBorder(color, lineWidth: 1.5).background(RoundedRectangle(cornerRadius: 2).fill(on ? color : .clear)).frame(width: 10, height: 10)
                Text(name).font(.small).foregroundStyle(on ? Color.ink : .soft).strikethrough(!on).lineLimit(1).fixedSize()
            }
            .padding(.trailing, 9).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("\(name) aircraft").accessibilityValue(on ? "Shown" : "Hidden")
    }

    private var shown: Plane? {
        let list = radar.seen
        return list.first { $0.hex == radar.follow } ?? list.first { $0.hex == radar.chosen } ?? list.first
    }

    @ViewBuilder private var cards: some View {
        let passes = radar.comingPasses, near = passes.first?.from.map { $0.date.timeIntervalSinceNow < 3600 } ?? false
        if radar.s.rain { RainCard() }
        if near { StationStrip() }
        if let p = shown { selected(p) } else {
            Card { Text(radar.time == nil ? "Aircraft will appear here in a moment." : radar.inRange.isEmpty ? "Nothing in range. Try a wider circle." : "Everything in range is hidden by your filters.").font(.main).foregroundStyle(Color.soft) }
        }
        if radar.time != nil { overhead }
        if !near && radar.orbits != nil { StationStrip() }
    }

    private func selected(_ p: Plane) -> some View {
        Button { radar.open(.plane(p.hex)) } label: {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(p.name).font(.b612(24, bold: true)).foregroundStyle(Color.ink)
                        Spacer()
                        Text(p.type).font(.small).foregroundStyle(Color.soft).lineLimit(1)
                    }
                    if !p.airline.isEmpty { Text(p.airline).font(.bold).foregroundStyle(Color.ink) }
                    Text(p.trip).font(.main).foregroundStyle(Color.ink)
                    HStack {
                        Stat(label: "Altitude", value: radar.units.height(p.alt) + p.arrow, color: .height(p.alt))
                        Stat(label: "Speed", value: radar.units.speed(p.kt))
                        Stat(label: "From you", value: radar.units.dist(p.nm))
                    }
                    .padding(.top, 8)
                }
                .multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain).accessibilityHint("Shows details").accessibilityIdentifier("selected")
    }

    @ViewBuilder private var overhead: some View {
        if let p = Core.nextOver(radar.seen) {
            Button { radar.open(.plane(p.hex)) } label: {
                Strip(title: "Next overhead", bold: p.name, rest: ", " + p.trip, end: Words.soon(p.cpaMin ?? 0))
            }
            .buttonStyle(.plain)
        } else { Strip(title: "Next overhead", rest: "Nothing due overhead in the next 15 minutes") }
    }
}

struct Strip: View {
    let title: String
    var bold = "", rest = "", end = "", live = false
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.small).foregroundStyle(Color.soft)
                Text("\(Text(bold).font(.bold))\(Text(rest))").font(.main).foregroundStyle(Color.ink)
            }
            .multilineTextAlignment(.leading)
            Spacer()
            if !end.isEmpty { Text(end).font(.b612(17, bold: true)).foregroundStyle(live ? Color.go : .ink).fixedSize() }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).strokeBorder(live ? Color.go : .line))
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

struct StationStrip: View {
    @Environment(Radar.self) private var radar
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { now in
            Button { radar.open(.station) } label: {
                if let p = radar.comingPasses.first, let f = p.from {
                    if f.date <= now.date { Strip(title: "Space Station", bold: "In the sky now", end: "Look up", live: true) }
                    else { Strip(title: "Space Station", rest: "\(Words.day(f.date)), look \(Core.compass(f.brg))", end: Core.clock(f.date)) }
                } else { Strip(title: "Space Station", rest: "No visible passes in the next 10 days") }
            }
            .buttonStyle(.plain)
        }
    }
}

struct RainCard: View {
    @Environment(Radar.self) private var radar
    var body: some View {
        Card(filled: false) {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Text(radar.rainText).font(.b612(13, bold: true)).foregroundStyle(Color.ink)
                    Spacer(minLength: 0)
                    ForEach([("Light", 1), ("Steady", 2), ("Heavy", 3)], id: \.1) { k in
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 1).fill(Color(hex: Core.shades[k.1] & 0xffffff)).frame(width: 9, height: 9)
                            Text(k.0).font(.tiny).foregroundStyle(Color.soft).fixedSize()
                        }
                    }
                }
                HStack(spacing: 6) {
                    Button { radar.playRain() } label: {
                        Image(systemName: radar.rainPlaying ? "stop.fill" : "play").foregroundStyle(Color.go).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(radar.rainPlaying ? "Stop" : "Play the last two hours")
                    if radar.rainTimes.count > 1 {
                        Slider(value: Binding(get: { Double(radar.rainAt) }, set: { let i = Int($0.rounded()); if i != radar.rainAt { radar.pickRain(i) } }),
                               in: 0...Double(radar.rainTimes.count - 1), step: 1)
                            .tint(Color.go).accessibilityLabel("Time, over the last two hours").accessibilityValue(Core.clock(radar.rainTimes[radar.rainAt]))
                    } else { Slider(value: .constant(1)).tint(Color.go) }
                }
                .disabled(radar.rainTimes.count < 2)
            }
        }
    }
}

struct ShowOnly: View {
    @Environment(Radar.self) private var radar
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""

    private var chips: [(String, Int)] {
        var n: [String: Int] = [:]
        for p in radar.inRange { for v in Set([p.airline, p.type]) where !v.isEmpty && v != "Unknown type" { n[v, default: 0] += 1 } }
        return n.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(10).map { ($0.key, $0.value) }
    }
    private func use(_ t: String) { radar.show(only: t); dismiss() }

    var body: some View {
        Screen {
            Text("Show only").font(.h1).padding(.top, 16).accessibilityAddTraits(.isHeader)
            Text("Aircraft matching").font(.small).foregroundStyle(Color.soft)
            Field(hint: "Airline, type or place", text: $typed) { use(typed) }
                .onChange(of: typed) { if typed.count > 30 { typed = String(typed.prefix(30)) } }
            if !chips.isEmpty {
                Section2("In range now")
                Flow { ForEach(chips, id: \.0) { c in Chip(text: "\(c.0) (\(c.1))", on: radar.only == c.0) { use(c.0) } } }
            }
            HStack(spacing: 12) {
                Button("Show all") { use("") }.buttonStyle(Big(kind: .quiet))
                Button("Apply") { use(typed) }.buttonStyle(Big())
            }
            .padding(.top, 12)
        }
        .foregroundStyle(Color.ink).onAppear { typed = radar.only }
        .presentationDetents([.medium, .large]).presentationBackground(Color.ground).presentationDragIndicator(.visible)
    }
}
