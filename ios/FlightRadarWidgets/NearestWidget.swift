import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    var date: Date
    var plane: Plane?
    var next: (time: Date, name: String)?
    var units = 0
    var failed = false
}

struct Source: TimelineProvider {
    private var sample: Entry {
        var p = Plane()
        p.hex = "sample"; p.call = "BAW14E"; p.code = "A388"; p.nm = 4.2; p.brg = 225; p.alt = 6200
        return Entry(date: Date(), plane: p, next: (Date().addingTimeInterval(240), "Emirates UAE19"))
    }

    func placeholder(in c: Context) -> Entry { sample }

    func getSnapshot(in c: Context, completion: @escaping (Entry) -> Void) {
        if c.isPreview { completion(sample) } else { Task { completion(await look()) } }
    }

    func getTimeline(in c: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task { completion(Timeline(entries: [await look()], policy: .after(Date().addingTimeInterval(30 * 60)))) }
    }

    private func look() async -> Entry {
        let s = Settings.load()
        var e = Entry(date: Date(), units: s.units)
        do {
            let found = try await Feed().planes(s).planes.sorted { $0.nm < $1.nm }
            e.plane = found.first
            if let n = Core.nextOver(found), let m = n.cpaMin {
                e.next = (e.date.addingTimeInterval(m * 60), n.airline.isEmpty ? n.name : n.airline + " " + n.name)
            }
        } catch { e.failed = true }
        return e
    }
}

struct NearestView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Nearest").foregroundStyle(Color.go)
                Spacer()
                Text(Core.clock(entry.date)).foregroundStyle(Color.soft)
            }
            .font(.fixed(12))
            Spacer(minLength: 2)
            if let p = entry.plane {
                Text(p.name).font(.fixed(family == .systemSmall ? 21 : 26, bold: true)).foregroundStyle(Color.ink).minimumScaleFactor(0.7)
                Text([p.airline, p.type].filter { !$0.isEmpty }.joined(separator: ", ")).font(.fixed(13)).foregroundStyle(Color.ink)
                Text(Core.place(p, entry.units)).font(.fixed(12)).foregroundStyle(Color.height(p.alt)).lineLimit(2)
            } else {
                Text(entry.failed ? "No update" : "Clear skies").font(.fixed(20, bold: true)).foregroundStyle(Color.ink)
                Text(entry.failed ? "Tap to open the radar" : "Nothing within \(Units(entry.units).near(50))").font(.fixed(13)).foregroundStyle(Color.soft)
            }
            Spacer(minLength: 2)
            if family != .systemSmall && !entry.failed {
                Text(entry.next.map { "Overhead about \(Core.clock($0.time)): \($0.name)" } ?? "Nothing due overhead").font(.fixed(12)).foregroundStyle(Color.soft)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(Color.ground, for: .widget)
        .widgetURL(URL(string: entry.plane.map { "flightradar://plane/\($0.hex)" } ?? "flightradar://radar"))
    }
}

@main struct NearestWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "nearest", provider: Source()) { NearestView(entry: $0) }
            .configurationDisplayName("Nearest aircraft")
            .description("The closest aircraft to you, and the next one due overhead. Updates about every half hour.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
