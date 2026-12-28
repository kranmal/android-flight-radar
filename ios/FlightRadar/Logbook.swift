import Foundation
import SQLite3

/// Every aircraft that has come within 5 nm, kept only on this phone.
actor Logbook {
    static let closeNm = 5.0
    private static let visitMs: Int64 = 60 * 60 * 1000

    struct Day: Equatable { let label: String, count: Int }
    struct Top: Equatable { let type: String, count: Int }
    struct Rare: Equatable { let type: String, count: Int, last: Date, name: String, airline: String }
    struct Entry: Equatable, Identifiable {
        let id: Int, last: Date, name: String, airline: String, type: String, route: String, nm: Double, alt: Int?
        let newType: Bool, newAirline: Bool
    }
    struct Summary: Equatable {
        var all = 0, types = 0, airlines = 0, today = 0
        var rarest: Rare?, days: [Day] = [], top: [Top] = [], recent: [Entry] = []
    }

    private var db: OpaquePointer?

    init(_ path: String? = nil) {
        let file = path ?? URL.applicationSupportDirectory.appending(path: "logbook.db").path(percentEncoded: false)
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        guard sqlite3_open(file, &db) == SQLITE_OK else { db = nil; return }
        sqlite3_exec(db, """
            CREATE TABLE IF NOT EXISTS seen (id INTEGER PRIMARY KEY, hex TEXT, day TEXT, first INTEGER, last INTEGER, name TEXT, airline TEXT,
            code TEXT, type TEXT, route TEXT, nm REAL, alt INTEGER, new_type INTEGER, new_airline INTEGER);
            CREATE INDEX IF NOT EXISTS seen_hex ON seen (hex, last);
            """, nil, nil, nil)
    }

    deinit { sqlite3_close(db) }

    /// Runs one statement and hands back its rows. A nil argument is stored as NULL.
    @discardableResult
    private func run<T>(_ sql: String, _ args: [Any?] = [], _ row: (OpaquePointer) -> T = { _ in () }) -> [T] {
        var st: OpaquePointer?
        guard let db, sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return [] }
        defer { sqlite3_finalize(st) }
        for (i, a) in args.enumerated() {
            let n = Int32(i + 1)
            switch a {
            case let v as String: sqlite3_bind_text(st, n, v, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case let v as Int64: sqlite3_bind_int64(st, n, v)
            case let v as Int: sqlite3_bind_int64(st, n, Int64(v))
            case let v as Double: sqlite3_bind_double(st, n, v)
            default: sqlite3_bind_null(st, n)
            }
        }
        var out: [T] = []
        while sqlite3_step(st) == SQLITE_ROW { out.append(row(st)) }
        return out
    }

    private static func text(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    private static func int(_ s: OpaquePointer, _ i: Int32) -> Int { Int(sqlite3_column_int64(s, i)) }
    private static func date(_ s: OpaquePointer, _ i: Int32) -> Date { Date(timeIntervalSince1970: Double(sqlite3_column_int64(s, i)) / 1000) }

    /// One line per visit: an aircraft seen again within the hour updates its line instead of adding another.
    func record(_ planes: [Plane], _ now: Date = Date()) {
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        for p in planes where p.nm <= Logbook.closeNm {
            let route = p.leg.map { $0.fromCity + " to " + $0.toCity } ?? ""
            let visit = run("SELECT id, nm FROM seen WHERE hex = ? AND last > ? ORDER BY last DESC LIMIT 1", [p.hex, ms - Logbook.visitMs]) {
                (Logbook.int($0, 0), sqlite3_column_double($0, 1))
            }.first
            if let (id, nm) = visit {
                run("UPDATE seen SET last = ? WHERE id = ?", [ms, id])
                if !route.isEmpty { run("UPDATE seen SET route = ? WHERE id = ?", [route, id]) }
                if p.nm < nm { run("UPDATE seen SET nm = ?, alt = ? WHERE id = ?", [p.nm, p.alt, id]) }
                if !p.call.isEmpty { run("UPDATE seen SET name = ?, airline = ? WHERE id = ?", [p.name, p.airline, id]) }
                continue
            }
            let fresh = { (column: String, value: String) -> Int in
                value.isEmpty || !self.run("SELECT 1 FROM seen WHERE \(column) = ? LIMIT 1", [value], { _ in 1 }).isEmpty ? 0 : 1
            }
            run("INSERT INTO seen (hex, day, first, last, name, airline, code, type, route, nm, alt, new_type, new_airline) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",
                [p.hex, Core.stamp(now, "yyyy-MM-dd"), ms, ms, p.name, p.airline, p.code, p.type, route, p.nm, p.alt,
                 fresh("code", p.code), fresh("airline", p.airline)])
        }
    }

    func summary(_ now: Date = Date()) -> Summary {
        var s = Summary()
        let today = Core.stamp(now, "yyyy-MM-dd")
        run("SELECT COUNT(*), COUNT(DISTINCT NULLIF(code,'')), COUNT(DISTINCT NULLIF(airline,'')), COALESCE(SUM(day = ?),0) FROM seen", [today]) {
            s.all = Logbook.int($0, 0); s.types = Logbook.int($0, 1); s.airlines = Logbook.int($0, 2); s.today = Logbook.int($0, 3)
        }
        s.rarest = run("SELECT type, COUNT(*) n, MAX(last), name, airline FROM seen WHERE code <> '' GROUP BY code ORDER BY n, MAX(last) DESC LIMIT 1") {
            Rare(type: Logbook.text($0, 0), count: Logbook.int($0, 1), last: Logbook.date($0, 2), name: Logbook.text($0, 3), airline: Logbook.text($0, 4))
        }.first
        s.top = run("SELECT type, COUNT(*) n FROM seen WHERE code <> '' GROUP BY code ORDER BY n DESC, type LIMIT 6") { Top(type: Logbook.text($0, 0), count: Logbook.int($0, 1)) }
        s.recent = run("SELECT id, last, name, airline, type, route, nm, alt, new_type, new_airline FROM seen ORDER BY last DESC LIMIT 60") {
            Entry(id: Logbook.int($0, 0), last: Logbook.date($0, 1), name: Logbook.text($0, 2), airline: Logbook.text($0, 3), type: Logbook.text($0, 4), route: Logbook.text($0, 5),
                  nm: sqlite3_column_double($0, 6), alt: sqlite3_column_type($0, 7) == SQLITE_NULL ? nil : Logbook.int($0, 7),
                  newType: Logbook.int($0, 8) == 1, newAirline: Logbook.int($0, 9) == 1)
        }
        for back in stride(from: 6, through: 0, by: -1) {
            let d = Calendar.current.date(byAdding: .day, value: -back, to: now)!
            let n = run("SELECT COUNT(*) FROM seen WHERE day = ?", [Core.stamp(d, "yyyy-MM-dd")]) { Logbook.int($0, 0) }.first ?? 0
            s.days.append(Day(label: Core.stamp(d, "EEE"), count: n))
        }
        return s
    }

    func clear() { run("DELETE FROM seen") }
}
