import SwiftUI

struct Book: View {
    @Environment(Radar.self) private var radar
    @State private var asking = false

    var body: some View {
        Screen {
            Header(title: "Logbook", note: "Every aircraft that comes within \(radar.units.near(5)) of you")
            if let b = radar.book { if b.all == 0 { Empty("Nothing yet. The next aircraft to pass near you will be your first entry.") } else { full(b) } }
            else { Empty("Opening the logbook") }
        }
        .task { await radar.openBook() }
    }

    private func num(_ n: Int) -> String { Core.whole(Double(n)) }

    @ViewBuilder private func full(_ b: Logbook.Summary) -> some View {
        HStack {
            Stat(label: "Today", value: num(b.today), size: 26, below: true)
            Stat(label: "In all", value: num(b.all), size: 26, below: true)
            Stat(label: b.types == 1 ? "Type" : "Types", value: num(b.types), size: 26, below: true)
            Stat(label: b.airlines == 1 ? "Airline" : "Airlines", value: num(b.airlines), size: 26, below: true)
        }
        if let r = b.rarest {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Rarest catch").font(.small).foregroundStyle(Color.soft)
                    Text(r.type).font(.b612(20, bold: true)).foregroundStyle(Color.ink)
                    Text("\([r.airline, r.name].filter { !$0.isEmpty }.joined(separator: " ")), \(Words.when(r.last)). \(Words.times(r.count))").font(.b612(14)).foregroundStyle(Color.ink)
                }
            }
        }
        Section2("Last 7 days")
        let most = max(1, b.days.map(\.count).max() ?? 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(b.days.enumerated()), id: \.offset) { i, d in
                let last = i == b.days.count - 1
                VStack(spacing: 4) {
                    Text(num(d.count)).font(.fixed(13)).foregroundStyle(Color.ink)
                    UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(last ? Color.go : .column).frame(height: max(2, 64 * CGFloat(d.count) / CGFloat(most)))
                    Text(last ? "Today" : d.label).font(.fixed(12)).foregroundStyle(Color.soft)
                }
                .frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("\(last ? "Today" : d.label): \(d.count)")
            }
        }
        .frame(minHeight: 104, alignment: .bottom)
        Section2("Most seen")
        let top = CGFloat(max(1, b.top.first?.count ?? 1))
        ForEach(b.top, id: \.type) { t in
            VStack(spacing: 4) {
                HStack { Text(t.type).font(.main); Spacer(); Text(num(t.count)).font(.bold) }.foregroundStyle(Color.ink)
                GeometryReader { g in Capsule().fill(Color.column).frame(width: max(5, g.size.width * CGFloat(t.count) / top)) }.frame(height: 5)
            }
            .accessibilityElement(children: .combine)
        }
        Section2("Latest")
        VStack(spacing: 0) {
            ForEach(b.recent) { e in
                Line()
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(e.name).font(.bold).foregroundStyle(Color.ink)
                            if e.newType || e.newAirline {
                                Text(e.newType ? "New type" : "New airline").font(.tiny).foregroundStyle(Color.go).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().strokeBorder(Color.edge))
                            }
                        }
                        Text(e.route.isEmpty ? "Route not known" : e.route).font(.b612(14)).foregroundStyle(Color.ink)
                        Text([e.airline, e.type].filter { !$0.isEmpty }.joined(separator: ", ")).font(.small).foregroundStyle(Color.soft)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Words.when(e.last)).font(.main).foregroundStyle(Color.ink)
                        Text(radar.units.dist(e.nm)).font(.small).foregroundStyle(Color.soft)
                    }
                }
                .padding(.vertical, 12).accessibilityElement(children: .combine)
            }
        }
        Text(radar.s.background ? "Logs while the app is open, and now and then while it is closed." : "Logs while the app is open. Close it and passing aircraft are missed.")
            .font(.main).foregroundStyle(Color.soft).padding(.vertical, 8)
        Button("Clear logbook") { asking = true }.buttonStyle(Big(kind: .outline))
            .alert("Clear the logbook?", isPresented: $asking) {
                Button("Keep it", role: .cancel) {}
                Button("Delete all", role: .destructive) { Task { await radar.clearBook() } }
            } message: { Text("This deletes all \(num(b.all)) sighting\(b.all == 1 ? "" : "s") from your phone. It can't be undone.") }
    }
}
