import XCTest
@testable import FlightRadar

/// The same checks as CoreCheck.java in the Android app, so both apps agree.
final class CoreTests: XCTestCase {
    let la = 51.5, lo = -0.12
    let feed = """
    {"ac":[
    {"hex":"aaa","flight":"EXS47K  ","r":"G-ABCD","t":"B738","lat":51.4,"lon":-0.12,"alt_baro":3900,"gs":180,"track":0,"baro_rate":-850,"squawk":"4671"},
    {"hex":"bbb","lat":51.6,"lon":-0.07,"alt_baro":"ground"},
    {"hex":"ccc","flight":null,"t":null,"lat":51.6,"lon":-0.12,"alt_baro":null,"track":0,"gs":100},
    {"hex":"ddd","alt_baro":100},
    {"hex":"eee","lat":51.55,"lon":-0.07,"seen_pos":90},
    {"hex":"fff","flight":"UAE19","t":"A388","lat":51.3,"lon":-0.36,"alt_baro":9800,"dbFlags":1,"squawk":"7700"},
    {"hex":"999","lat":55.9,"lon":-3.2,"alt_baro":30000}]}
    """
    func planes() throws -> [Plane] { try Core.parse(Data(feed.utf8), la, lo, 50) }
    func plane(_ hex: String) throws -> Plane { try XCTUnwrap(planes().first { $0.hex == hex }) }

    func testGeometry() {
        XCTAssertEqual(Core.distance(51.4775, -0.4614, 55.95, -3.3725), 288, accuracy: 2)
        XCTAssertEqual(Core.bearing(0, 0, 0, 1), 90, accuracy: 0.01)
        XCTAssertEqual(Core.bearing(1, 0, 0, 0), 180, accuracy: 0.01)
        XCTAssertEqual(Core.elevation(3900, 5.1), 7.2, accuracy: 0.2)
        XCTAssertLessThan(Core.elevation(1000, 100), 0)
        XCTAssertEqual(Core.compass(350), "north")
        XCTAssertEqual(Core.compass(140), "south-east")
    }

    func testFeed() throws {
        XCTAssertEqual(Set(try planes().map(\.hex)), ["aaa", "ccc", "fff"])
        let a = try plane("aaa"), c = try plane("ccc")
        XCTAssertEqual(a.call, "EXS47K")
        XCTAssertEqual(try XCTUnwrap(a.cpaNm), 0, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(a.cpaMin), 2, accuracy: 0.05)
        XCTAssertNil(c.alt)
        XCTAssertEqual(c.name, "CCC")
        XCTAssertEqual(c.type, "Unknown type")
        XCTAssertNil(c.cpaMin)
        XCTAssertEqual(try Core.parse(Data(feed.replacingOccurrences(of: "\"ac\"", with: "\"aircraft\"").utf8), la, lo, 50).count, 3)
        XCTAssertThrowsError(try Core.parse(Data("{}".utf8), la, lo, 50))
        XCTAssertEqual(Core.nextOver(try planes())?.hex, "aaa")
        XCTAssertEqual(Core.place(a, 0), "6.0 nm south at 3,900 ft")
    }

    func testAlerts() throws {
        let ps = try planes(), now = Date(timeIntervalSince1970: 1000)
        var fired: [String: Date] = [:]
        XCTAssertEqual(Core.check(Rule.defaults, ps, &fired, now).map(\.rule.id), ["sos"])
        XCTAssertTrue(Core.check(Rule.defaults, ps, &fired, now + 1).isEmpty)
        XCTAssertEqual(Core.check(Rule.defaults, ps, &fired, now + 2 + Core.cooldown).count, 1)
        func rule(_ kind: String, _ value: String) -> Rule { Rule(id: "x", name: "x", kind: kind, value: value, nm: 50, on: true) }
        let a = try plane("aaa"), c = try plane("ccc"), f = try plane("fff")
        XCTAssertTrue(Core.matches(rule("type", "a380"), f))
        XCTAssertFalse(Core.matches(rule("type", "a380"), a))
        XCTAssertTrue(Core.matches(rule("flight", "g abcd"), a))
        XCTAssertFalse(Core.matches(rule("flight", ""), c))
        XCTAssertTrue(Core.matches(rule("airline", "emirates"), f))
        XCTAssertFalse(Core.matches(rule("airline", "emirates"), a))
        XCTAssertFalse(Core.matches(rule("airline", "emirates"), c))
        XCTAssertTrue(Core.matches(rule("airline", "exs"), a))
    }

    func airport(_ code: String, _ city: String, _ lat: Double, _ lon: Double) -> [String: Any] { ["iata": code, "location": city, "lat": lat, "lon": lon] }

    func testRoutesAndSpeech() throws {
        let lcy = airport("LCY", "London", 51.505, 0.055), pmi = airport("PMI", "Palma", 39.55, 2.73)
        let jfk = airport("JFK", "", 40.6, -73.8), mia = airport("MIA", "", 25.8, -80.3), a = try plane("aaa")
        let leg = try XCTUnwrap(Core.leg(Route(["plausible": true, "_airports": [lcy, pmi, lcy]]), a))
        XCTAssertEqual(leg.from, "PMI")
        XCTAssertGreaterThan(leg.done, 0.98)
        XCTAssertNil(Core.leg(Route(["plausible": false, "_airports": [lcy, pmi, lcy]]), a))
        XCTAssertNil(Core.leg(Route(["airport_codes": "unknown", "_airports": [Any]()]), a))
        XCTAssertNil(Core.leg(Route(["_airports": [jfk, mia]]), a))
        XCTAssertNotNil(Core.leg(Route(["_airports": [pmi, lcy]]), a))
        XCTAssertEqual(Core.speech(Rule(id: "", name: "", kind: "low", nm: 5, on: true), a, leg, 0), "Jet2 from Palma to London, Boeing 737-800, passing overhead in 2 minutes.")
        XCTAssertEqual(Core.speech(Rule(id: "", name: "", kind: "squawk", nm: 5, on: true), try plane("fff"), nil, 1), "Emergency code. Emirates, Airbus A380, 17 miles to the south-west.")
    }

    func testRain() {
        let z = Core.Patch(la, lo)
        XCTAssertEqual(Double(z.size) * 360 * 60 * cos(la * .pi / 180) / 65536, 100, accuracy: 0.3)
        XCTAssertEqual((Double(z.left) + Double(z.size) / 2) / 512, 63.957, accuracy: 0.01)
        XCTAssertEqual((Double(z.top) + Double(z.size) / 2) / 512, 42.567, accuracy: 0.01)
        XCTAssertEqual([0xff00a3e0, 0xff005588, 0xffff4400, 0x96cec087, 0, 0xffffee00].map { Core.rainLevel($0) }, [1, 2, 3, 0, 0, 2])
    }

    func testNames() {
        XCTAssertEqual(Names.airline("EXS47K"), "Jet2")
        XCTAssertEqual(Names.airline("GCLTZ"), "")
        XCTAssertEqual(Names.airline(""), "")
        XCTAssertFalse(Names.airline("AAY123").isEmpty)
        XCTAssertEqual(Names.airline("XQZ1"), "")
        XCTAssertEqual(Names.airline("AWC8"), "Titan Airways")
    }

    func testTimes() {
        XCTAssertTrue(Core.quiet(23 * 60, 1320, 420) && Core.quiet(60, 1320, 420) && !Core.quiet(720, 1320, 420))
        XCTAssertTrue(Core.quiet(720, 600, 780) && !Core.quiet(780, 600, 780))
        XCTAssertEqual(Core.minutes("22:30", 0), 1350)
        XCTAssertEqual(Core.minutes("25:00", 7), 7)
        XCTAssertEqual(Core.minutes("", 7), 7)
    }

    func testOrbitAndReceiver() {
        let l1 = "1 25544U 98067A   26358.51041667  .00016717  00000-0  30305-3 0  9990", l2 = "2 25544  51.6312 105.4321 0004321 130.5360 325.0288 15.49578412544326"
        XCTAssertNotNil(Core.orbit("ISS (ZARYA)             \r\n\(l1)\r\n\(l2)\r\n"))
        XCTAssertEqual(Core.orbit("{\"header\":\"ISS (ZARYA)\",\"line1\":\"\(l1)\",\"line2\":\"\(l2)\"}")?[1], l2)
        XCTAssertNil(Core.orbit(l1.replacingOccurrences(of: "26358", with: "26368") + "\n" + l2))
        XCTAssertEqual(Core.receiverUrls("192.168.1.5").first, "http://192.168.1.5/tar1090/data/aircraft.json")
        XCTAssertEqual(Core.receiverUrls("http://pi:8080/").count, 3)
    }

    func testSkyDirections() throws {
        // Upright phone facing north: the point ahead is in the middle, east is off to the right.
        let v = SkyView2(tilt: Compass.Tilt(right: [1, 0, 0], top: [0, 0, 1], out: [0, -1, 0]), size: CGSize(width: 400, height: 800))
        let mid = try XCTUnwrap(v.at(0, 0)), right = try XCTUnwrap(v.at(10, 0)), up = try XCTUnwrap(v.at(0, 10))
        XCTAssertEqual(mid.x, 200, accuracy: 0.01)
        XCTAssertEqual(mid.y, 400, accuracy: 0.01)
        XCTAssertGreaterThan(right.x, 200)
        XCTAssertLessThan(up.y, 400)
        XCTAssertNil(v.at(180, 0))
        XCTAssertEqual(v.guide(90, 45), "Turn right 90°, tilt up 45°")
        XCTAssertEqual(v.guide(2, 3), "Hold steady")
    }
}
