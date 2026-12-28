import SwiftUI

struct SettingsScreen: View {
    @Environment(Radar.self) private var radar
    @State private var place = ""
    @State private var receiver = ""

    var body: some View {
        @Bindable var radar = radar
        Screen {
            item("Radar centre", "Now centred on \(radar.s.place)") {
                Segments(options: [(true, "My location"), (false, "Fixed point")], pick: $radar.s.gps)
                if !radar.s.gps {
                    HStack(spacing: 10) {
                        Field(hint: "Town, postcode or 51.50, -0.12", text: $place, done: find)
                        Button("Set", action: find).buttonStyle(Big(kind: .quiet)).frame(width: 84)
                    }
                }
            }
            item("Units", "Used for distance, height and speed") {
                Segments(options: [(0, "nm, ft, kt"), (1, "mi, ft, mph"), (2, "km, m, km/h")], pick: $radar.s.units)
            }
            Line()
            Switch(title: "Towns and airports", note: "Names on the radar, stored in the app", on: $radar.s.towns)
            Line()
            Switch(title: "Flight info on the radar", note: "Airline, route and height beside each aircraft", on: $radar.s.info)
            item("Refresh", "Slower saves battery and data") {
                Segments(options: [(5, "5 s"), (10, "10 s"), (30, "30 s")], pick: $radar.s.refresh)
            }
            item("Live data from", "Your own receiver works over home Wi-Fi") {
                Segments(options: [(false, "Online feed"), (true, "My receiver")], pick: $radar.s.receiverOn)
                if radar.s.receiverOn {
                    HStack(spacing: 10) {
                        Field(hint: "Such as 192.168.1.50", text: $receiver, keys: .URL) { useReceiver() }.textInputAutocapitalization(.never)
                        Button("Set", action: useReceiver).buttonStyle(Big(kind: .quiet)).frame(width: 84)
                    }
                }
            }
            item("Desk mode", "Turns a phone on a stand into a round radar display. The screen stays on until you close it.") {
                Button("Open desk mode") { radar.desk = true }.buttonStyle(Big(kind: .outline))
            }
            item("Widget", "Shows the nearest aircraft on your Home Screen. Touch and hold the Home Screen, tap Edit, then Add Widget, and search for Flight Radar.") {}
            Line().padding(.top, 8)
            Section2("Where the data comes from")
            Text(credits).font(.small).foregroundStyle(Color.soft).tint(Color.go).lineSpacing(4)
        }
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        .onAppear { receiver = radar.s.receiver }
    }

    private func find() {
        let t = place.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return }
        hideKeyboard()
        Task { await radar.search(t); place = "" }
    }

    private func useReceiver() {
        hideKeyboard()
        radar.s.receiver = receiver.trimmingCharacters(in: .whitespaces)
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func item<C: View>(_ title: String, _ note: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Line()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.bold).foregroundStyle(Color.ink)
                Text(note).font(.small).foregroundStyle(Color.soft)
            }
            c()
        }
        .padding(.vertical, 6)
    }

    private let credits: LocalizedStringKey = """
    Live aircraft: [adsb.fi](https://adsb.fi), with [adsb.lol](https://www.adsb.lol) (ODbL) as backup and for routes. For personal use.
    Rain: [RainViewer](https://www.rainviewer.com)
    Airline names: [OpenFlights](https://openflights.org/data) (ODbL)
    Space Station orbit: [CelesTrak](https://celestrak.org)
    Towns: [GeoNames](https://www.geonames.org) (CC BY 4.0)

    Coverage has gaps and routes can be wrong. Never use this for navigation.
    """
}

/// A round radar for a phone on a stand.
struct Desk: View {
    @Environment(Radar.self) private var radar

    var body: some View {
        GeometryReader { box in
            let wide = box.size.width > box.size.height
            let size = wide ? min(box.size.height - 24, box.size.width * 0.5) : min(box.size.width - 24, box.size.height * 0.55)
            let look = wide ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 20))
            look {
                Scope(size: max(120, size), desk: true)
                side.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(12)
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden().persistentSystemOverlays(.hidden)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; Turn.allow(.landscape) }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; Turn.allow(.portrait) }
    }

    @ViewBuilder private var side: some View {
        let list = radar.seen, p = list.first { $0.hex == radar.follow } ?? list.first
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(radar.error != nil || p == nil ? radar.status : (p!.hex == radar.follow ? "Following, " : "Nearest, ") + radar.units.dist(p!.nm) + " " + p!.look)
                    .font(.main).foregroundStyle(Color.soft).padding(.top, 14)
                Spacer()
                Round(icon: "xmark", label: "Close desk mode") { radar.desk = false }
            }
            if let p {
                Text(p.name).font(.b612(48, bold: true, .largeTitle)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.5)
                Text(p.trip).font(.b612(18)).foregroundStyle(Color.ink)
                Text(p.who).font(.main).foregroundStyle(Color.soft)
                Spacer(minLength: 8)
                HStack {
                    Stat(label: "Altitude", value: radar.units.height(p.alt) + p.arrow, color: .height(p.alt), size: 26)
                    Stat(label: "Speed", value: radar.units.speed(p.kt), size: 26)
                }
            } else { Text("Clear skies").font(.b612(36, bold: true, .largeTitle)).foregroundStyle(Color.ink) }
        }
    }
}
