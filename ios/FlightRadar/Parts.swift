import SwiftUI

/// Pieces shared by the screens.
struct Card<C: View>: View {
    var filled = true
    @ViewBuilder var content: C
    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { if filled { RoundedRectangle(cornerRadius: 20).fill(Color.panel) } else { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.line) } }
            .contentShape(RoundedRectangle(cornerRadius: 20))
    }
}

struct Header: View {
    let title: String, note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.h1).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Text(note).font(.small).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Section2: View {
    let title: String
    init(_ t: String) { title = t }
    var body: some View { Text(title).font(.h2).foregroundStyle(Color.ink).padding(.top, 14).accessibilityAddTraits(.isHeader) }
}

struct Line: View { var body: some View { Rectangle().fill(Color.line).frame(height: 1) } }

struct Empty: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.main).foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 16) }
}

struct Stat: View {
    let label: String, value: String
    var color = Color.ink, size: CGFloat = 17, below = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !below { Text(label).font(.small).foregroundStyle(Color.soft) }
            Text(value).font(.b612(size, bold: true)).foregroundStyle(color)
            if below { Text(label).font(.small).foregroundStyle(Color.soft) }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct Big: ButtonStyle {
    enum Kind { case go, quiet, outline }
    var kind = Kind.go
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.bold)
            .foregroundStyle(kind == .go ? Color.ground : kind == .outline ? .go : .ink)
            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background { if kind == .outline { Capsule().strokeBorder(Color.edge) } else { Capsule().fill(kind == .go ? Color.go : .panel) } }
            .contentShape(Capsule())
            .opacity(c.isPressed ? 0.7 : on ? 1 : 0.4)
    }
}

/// A round icon button. `on` fills it, as when rain is showing.
struct Round: View {
    let icon: String, label: String
    var on = false, plain = false
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(on ? Color.ground : .ink)
                .frame(width: 48, height: 48).background(Circle().fill(on ? Color.go : plain ? .clear : .panel)).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Segments<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var pick: T
    var wide = true
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { o in
                Button { pick = o.0 } label: {
                    Text(o.1).font(.b612(14, bold: pick == o.0)).foregroundStyle(pick == o.0 ? Color.ground : .ink)
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 12)
                        .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
                        .background(Capsule().fill(pick == o.0 ? Color.go : .clear)).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(pick == o.0 ? .isSelected : [])
            }
        }
        .padding(2).background(Capsule().fill(Color.panel))
    }
}

struct Switch: View {
    let title: String, note: String
    @Binding var on: Bool
    var body: some View {
        Toggle(isOn: $on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.bold).foregroundStyle(Color.ink)
                Text(note).font(.small).foregroundStyle(Color.soft)
            }
        }
        .tint(Color.edge).padding(.vertical, 12)
    }
}

struct Field: View {
    let hint: String
    @Binding var text: String
    var keys = UIKeyboardType.default
    var done: () -> Void = {}
    var body: some View {
        TextField("", text: $text, prompt: Text(hint).foregroundColor(.soft)).accessibilityLabel(hint)
            .font(.main).foregroundStyle(Color.ink).autocorrectionDisabled().keyboardType(keys).submitLabel(.done).onSubmit(done)
            .padding(.horizontal, 14).frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.bar)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.ring))
    }
}

struct PlaneIcon: View {
    let plane: Plane
    var size: CGFloat = 28
    var body: some View {
        PlaneShape().fill(Color.height(plane.alt)).frame(width: size, height: size).rotationEffect(.degrees(plane.hdg ?? 0)).accessibilityHidden(true)
    }
}

/// A plain screen: dark ground, scrolling content, even margins.
struct Screen<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.ground.ignoresSafeArea())
    }
}

/// Lays chips out in rows.
struct Flow: Layout {
    var gap: CGFloat = 8
    private func place(_ w: CGFloat, _ views: Subviews) -> ([CGRect], CGFloat) {
        var out: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.init(width: w, height: nil))
            if x > 0 && x + s.width > w { x = 0; y += row + gap; row = 0 }
            out.append(CGRect(origin: CGPoint(x: x, y: y), size: s))
            x += s.width + gap
            row = max(row, s.height)
        }
        return (out, y + row)
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews v: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: p.width ?? 320, height: place(p.width ?? 320, v).1)
    }
    func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews v: Subviews, cache: inout ()) {
        for (s, r) in zip(v, place(b.width, v).0) { s.place(at: CGPoint(x: b.minX + r.minX, y: b.minY + r.minY), proposal: .init(r.size)) }
    }
}

struct Chip: View {
    let text: String
    var on = false
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Text(text).font(.b612(14, bold: on)).foregroundStyle(on ? Color.ground : .ink).padding(.horizontal, 16).frame(minHeight: 44)
                .background(Capsule().fill(on ? Color.go : .panel)).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

enum Words {
    /// "Tonight", "Tomorrow", or "Wed 30 Dec".
    static func day(_ d: Date, now: Date = Date()) -> String {
        let cal = Calendar.current, night = cal.component(.hour, from: d) >= 17
        if cal.isDate(d, inSameDayAs: now) { return night ? "Tonight" : "Today" }
        if let next = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: next) { return night ? "Tomorrow night" : "Tomorrow" }
        return Core.stamp(d, "EEE d MMM")
    }
    static func lower(_ day: String) -> String { day.hasPrefix("T") && !day.hasPrefix("Tue ") && !day.hasPrefix("Thu ") ? day.lowercased() : "on " + day }
    /// The time for today, otherwise the date.
    static func when(_ d: Date) -> String { Calendar.current.isDateInToday(d) ? Core.clock(d) : Core.stamp(d, "d MMM") }
    static func soon(_ min: Double) -> String { min < 1 ? "under 1 min" : "\(Int(min.rounded())) min" }
    static func times(_ n: Int) -> String { n == 1 ? "Seen once." : "Seen \(Core.whole(Double(n))) times." }
}
