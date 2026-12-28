import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let ground = Color(hex: 0x0B1618), panel = Color(hex: 0x15292B), bar = Color(hex: 0x101F21), line = Color(hex: 0x223B3D)
    static let ink = Color(hex: 0xE8F0EC), soft = Color(hex: 0x9DB3AF), go = Color(hex: 0x6FE0C8), edge = Color(hex: 0x4FBEA8)
    static let low = Color(hex: 0xFF9A3D), mid = Color(hex: 0xF6E3A1), high = Color(hex: 0x8CCBF2)
    static let dish = Color(hex: 0x0F2224), deskDish = Color(hex: 0x0B1A1B), ring = Color(hex: 0x35595A), town = Color(hex: 0xA9BEBA)
    static let warnFill = Color(hex: 0x3A2A14), warn = Color(hex: 0xFFD9AE), danger = Color(hex: 0xFFB98A), column = Color(hex: 0x35706A)

    static func height(_ alt: Int?) -> Color {
        guard let alt else { return .soft }
        return alt < 5000 ? .low : alt < 20000 ? .mid : .high
    }
}

extension Font {
    static func b612(_ size: CGFloat, bold: Bool = false, _ style: TextStyle = .body) -> Font { .custom(bold ? "B612-Bold" : "B612", size: size, relativeTo: style) }
    /// For text that must fit a drawing, so it does not grow with the reader's text size.
    static func fixed(_ size: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "B612-Bold" : "B612", fixedSize: size) }
    static let h1 = b612(24, bold: true, .title), h2 = b612(16, bold: true, .headline), main = b612(15), bold = b612(15, bold: true), small = b612(13, .footnote), tiny = b612(12, .caption)
}

/// The aircraft symbol, nose up.
struct PlaneShape: Shape {
    private static let points: [(Double, Double)] = [
        (12, 1.5), (13.7, 8.5), (22.5, 13.8), (22.5, 15.8), (13.7, 13.2), (13.1, 18.8), (15.8, 20.8), (15.8, 22.3),
        (12, 21.2), (8.2, 22.3), (8.2, 20.8), (10.9, 18.8), (10.3, 13.2), (1.5, 15.8), (1.5, 13.8), (10.3, 8.5)]
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addLines(PlaneShape.points.map { CGPoint(x: r.minX + $0.0 / 24 * r.width, y: r.minY + $0.1 / 24 * r.height) })
        p.closeSubpath()
        return p
    }
}

/// Numbers as the reader wants them: nautical, miles or metric.
struct Units: Equatable {
    let id: Int
    init(_ id: Int) { self.id = id }
    var perNm: Double { Core.scaleOf(id) }
    var distance: String { ["nm", "mi", "km"][id] }
    static let ranges = [10, 25, 50]

    func dist(_ nm: Double) -> String {
        let v = nm * perNm
        return (v < 100 ? v.formatted(.number.precision(.fractionLength(1)).locale(Core.british)) : Core.whole(v)) + " " + distance
    }
    func near(_ nm: Double) -> String { Core.whole(nm * perNm) + " " + distance }
    func feet(_ ft: Int) -> String { Core.whole(Double(ft) * (id == 2 ? 0.3048 : 1)) }
    func height(_ ft: Int?) -> String { ft.map { feet($0) + (id == 2 ? " m" : " ft") } ?? "Unknown" }
    func speed(_ kt: Double?) -> String { kt.map { Core.whole($0 * perNm) + [" kt", " mph", " km/h"][id] } ?? "Unknown" }
}

extension Plane {
    var arrow: String { (rate ?? 0) > 250 ? "↑" : (rate ?? 0) < -250 ? "↓" : "" }
    var who: String { [airline, type].filter { !$0.isEmpty }.joined(separator: ", ") }
    var trip: String { leg.map { $0.fromCity + " to " + $0.toCity } ?? (special ? "Military or rare type" : "Route not known") }
}
