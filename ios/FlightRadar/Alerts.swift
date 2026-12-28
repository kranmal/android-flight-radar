import SwiftUI

struct Alerts: View {
    @Environment(Radar.self) private var radar
    @State private var adding = false

    var body: some View {
        @Bindable var radar = radar
        Screen {
            Header(title: "Alerts", note: "Your phone buzzes when one of these flies over")
            if !radar.notify {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Notifications are off, so alerts are only listed here.").font(.main).foregroundStyle(Color.warn)
                    Button("Turn on") { Task { await radar.askNotify() } }.buttonStyle(Big(kind: .outline))
                }
                .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color.warnFill))
            }
            VStack(spacing: 0) {
                ForEach($radar.s.rules) { $r in
                    Line()
                    Switch(title: r.name, note: note(r), on: $r.on)
                    if r.id.hasPrefix("u") {
                        Button("Remove") { radar.s.rules.removeAll { $0.id == r.id } }.font(.bold).foregroundStyle(Color.go)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).accessibilityLabel("Remove \(r.name)")
                    }
                }
            }
            Button("New alert") { adding = true }.buttonStyle(Big(kind: .outline))
            VStack(alignment: .leading, spacing: 0) {
                Line().padding(.top, 8)
                Switch(title: "Keep watching when closed", note: "Checks now and then, when iOS allows it. Expect gaps of 15 minutes or more. For every alert, leave the app open.", on: $radar.s.background)
                Line()
                Switch(title: "Space Station passes", note: "10 minutes before each one you can see", on: remind)
                Button("See the times") { radar.open(.station) }.font(.main).foregroundStyle(Color.go).frame(minHeight: 44)
                Line()
                Switch(title: "Speak alerts", note: "Reads them aloud, such as \"Jet2 from Palma\"", on: $radar.s.speak)
                Line()
                Switch(title: "Quiet hours", note: "Alerts are listed here but stay silent", on: $radar.s.quiet)
                if radar.s.quiet {
                    HStack {
                        DatePicker("From", selection: time($radar.s.quietFrom), displayedComponents: .hourAndMinute)
                        Spacer(minLength: 24)
                        DatePicker("To", selection: time($radar.s.quietTo), displayedComponents: .hourAndMinute)
                    }
                    .font(.main).foregroundStyle(Color.ink).tint(Color.go).environment(\.locale, Core.british).padding(.bottom, 12)
                }
            }
            Section2("Spotted lately")
            if radar.s.log.isEmpty { Empty("Nothing yet. Alerts you get will be listed here.") }
            VStack(spacing: 0) {
                ForEach(Array(radar.s.log.prefix(12).enumerated()), id: \.offset) { _, a in
                    Line()
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(Words.when(a.t)).font(.small).foregroundStyle(Color.soft).frame(width: 56, alignment: .leading)
                        Text(a.name).font(.bold).foregroundStyle(Color.ink)
                        Spacer()
                        Text(a.what).font(.small).foregroundStyle(Color.soft)
                    }
                    .padding(.vertical, 12).accessibilityElement(children: .combine)
                }
            }
        }
        .sheet(isPresented: $adding) { NewAlert(plane: nil) }
    }

    private var remind: Binding<Bool> { Reminder.binding(radar) }

    private func note(_ r: Rule) -> String {
        let near = radar.units.near(r.nm)
        return switch r.kind {
        case "low": "Below \(radar.units.height(r.alt ?? 5000)) and within \(near)"
        case "squawk": "7500, 7600 or 7700, within \(near)"
        default: "Within \(near)"
        }
    }

    private func time(_ s: Binding<String>) -> Binding<Date> {
        Binding {
            let m = Core.minutes(s.wrappedValue, 0)
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        } set: { s.wrappedValue = Core.clock($0) }
    }
}

@MainActor enum Reminder {
    /// Turning reminders on also asks for notifications, which they can't work without.
    static func binding(_ radar: Radar) -> Binding<Bool> {
        Binding { radar.s.station } set: { on in
            radar.s.station = on
            if on && !radar.notify { Task { await radar.askNotify() } }
        }
    }
}

struct NewAlert: View {
    let plane: Plane?
    @Environment(Radar.self) private var radar
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "type"
    @State private var words: [String: String] = [:]
    @State private var alt = 5000
    @State private var nm = 25.0
    @State private var error = ""

    private var kinds: [(String, String)] {
        [("type", "Type"), ("flight", "Flight")] + (plane == nil || !plane!.airline.isEmpty ? [("airline", "Airline")] : []) + (plane == nil ? [("low", "Low")] : [])
    }

    var body: some View {
        Screen {
            Text("New alert").font(.h1).padding(.top, 16).accessibilityAddTraits(.isHeader)
            Segments(options: kinds, pick: $kind).onChange(of: kind) { nm = kind == "low" ? 5 : 25; error = "" }
            if kind == "low" {
                Text("Below").font(.small).foregroundStyle(Color.soft)
                Segments(options: [2000, 5000, 10000].map { ($0, radar.units.height($0)) }, pick: $alt)
            } else {
                let label = kind == "type" ? "Aircraft type" : kind == "airline" ? "Airline" : "Flight or registration"
                Text(label).font(.small).foregroundStyle(Color.soft)
                Field(hint: kind == "type" ? "Such as A380, 747 or Spitfire" : kind == "airline" ? "Such as Emirates or Jet2" : "Such as BAW14E or G-ABCD",
                      text: Binding { words[kind] ?? "" } set: { words[kind] = String($0.prefix(30)); error = "" }, done: save)
                if !error.isEmpty { Text(error).font(.small).foregroundStyle(Color.danger) }
            }
            Text("Within").font(.small).foregroundStyle(Color.soft)
            Segments(options: [5.0, 10, 25, 50].map { ($0, radar.units.near($0)) }, pick: $nm)
            HStack(spacing: 12) {
                Button("Cancel") { dismiss() }.buttonStyle(Big(kind: .quiet))
                Button("Save alert", action: save).buttonStyle(Big())
            }
            .padding(.top, 12)
        }
        .foregroundStyle(Color.ink)
        .onAppear {
            guard let p = plane, words.isEmpty else { return }
            words = ["type": p.code.isEmpty ? "" : p.type, "airline": p.airline, "flight": p.name]
            if p.code.isEmpty { kind = "flight" }
        }
        .presentationDetents([.medium, .large]).presentationBackground(Color.ground).presentationDragIndicator(.visible)
    }

    private func save() {
        let v = (words[kind] ?? "").trimmingCharacters(in: .whitespaces)
        if kind != "low" && v.filter({ $0.isASCII && ($0.isLetter || $0.isNumber) }).count < 2 {
            error = kind == "type" ? "Enter an aircraft type." : kind == "airline" ? "Enter an airline." : "Enter a flight or registration."
            AccessibilityNotification.Announcement(error).post()
            return
        }
        let r = Rule(id: "u\(Int(Date().timeIntervalSince1970 * 1000))", name: kind == "low" ? "Low flyover" : v, kind: kind,
                     value: kind == "low" ? nil : v, alt: kind == "low" ? alt : nil, nm: nm, on: true)
        radar.s.rules.append(r)
        radar.say("Alert added for \(r.name).")
        dismiss()
        if !radar.notify { Task { await radar.askNotify() } }
    }
}
