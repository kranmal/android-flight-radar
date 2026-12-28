import Foundation

struct HttpError: Error {
    let code: Int, retry: TimeInterval
}

enum Web {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 30
        c.httpAdditionalHeaders = ["User-Agent": "FlightRadarHobbyApp/1.0 (iOS; personal use)", "Accept": "application/json, image/png"]
        return URLSession(configuration: c)
    }()

    static func get(_ url: String, post: Data? = nil) async throws -> Data {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var r = URLRequest(url: u)
        if let post {
            r.httpMethod = "POST"
            r.httpBody = post
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (d, reply) = try await session.data(for: r)
        guard let h = reply as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if h.statusCode != 200 {
            throw HttpError(code: h.statusCode, retry: min(Double(h.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0, 24 * 3600))
        }
        if d.count > 8 * 1024 * 1024 { throw URLError(.dataLengthExceedsMaximum) }
        return d
    }
}

/// Where the aircraft come from: adsb.fi, then adsb.lol as a backup, or a receiver at home. Also looks up routes.
actor Feed {
    static let reachNm = 50.0
    /// adsb.lol allows 500 requests a day without a key, so as a backup it is asked sparingly.
    private static let backupGap: TimeInterval = 3 * 60

    enum Trouble: String, Error { case limit, feed, offline, receiver }

    private var mainPause = Date.distantPast, backupPause = Date.distantPast
    private var bulkPause = Date.distantPast, singlePause = Date.distantPast
    private var routes: [String: Route] = [:]
    private var receiverUrl: String?

    func planes(_ s: Settings) async throws -> (source: String, planes: [Plane]) {
        do {
            let (source, body) = s.receiverOn ? ("your receiver", try await receiver(s.receiver)) : try await online(s.lat, s.lon)
            return (source, try Core.parse(body, s.lat, s.lon, Feed.reachNm).map(withLeg))
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch {
            if s.receiverOn { throw Trouble.receiver }
            if let e = error as? HttpError { throw e.code == 429 ? Trouble.limit : Trouble.feed }
            throw error is URLError ? Trouble.offline : Trouble.feed
        }
    }

    private func withLeg(_ p: Plane) -> Plane {
        var p = p
        p.leg = Core.leg(routes[p.call], p)
        return p
    }

    private func online(_ lat: Double, _ lon: Double) async throws -> (String, Data) {
        // Two decimals is about 1 km: enough for a 50 nm circle without sending an exact address.
        let la = String(format: "%.2f", lat), lo = String(format: "%.2f", lon), now = Date()
        var problem: Error?
        if now >= mainPause {
            do {
                return ("adsb.fi", try await Web.get("https://opendata.adsb.fi/api/v3/lat/\(la)/lon/\(lo)/dist/50"))
            } catch {
                if let e = error as? HttpError { mainPause = now + max(e.retry, 60) }
                problem = error
            }
            try Task.checkCancellation()
        }
        if now >= backupPause {
            backupPause = now + Feed.backupGap
            do {
                return ("adsb.lol", try await Web.get("https://api.adsb.lol/v2/point/\(la)/\(lo)/50"))
            } catch {
                if let e = error as? HttpError { backupPause = now + max(e.retry, Feed.backupGap) }
                problem = problem ?? error
            }
        }
        throw problem ?? HttpError(code: 429, retry: 0)
    }

    private func receiver(_ typed: String) async throws -> Data {
        let urls = Core.receiverUrls(typed)
        if let known = receiverUrl, urls.contains(known) { return try await Web.get(known) }
        for u in urls {
            guard let b = try? await Web.get(u), b.range(of: Data("\"aircraft\"".utf8)) != nil else { continue }
            receiverUrl = u
            return b
        }
        throw URLError(.cannotFindHost)
    }

    /// Asks for routes of flights not seen before. Returns the planes again if anything new came back.
    func lookUp(_ planes: [Plane]) async -> [Plane]? {
        var ask: [Plane] = []
        for p in planes where ask.count < 100 {
            if p.airline.isEmpty && p.call.prefixMatch(of: /[A-Z]{3}\d/) == nil { continue }
            if routes[p.call] == nil && !ask.contains(where: { $0.call == p.call }) { ask.append(p) }
        }
        if ask.isEmpty { return nil }
        if routes.count > 2000 { routes = [:] }
        let now = Date()
        if now >= bulkPause {
            let body: [String: Any] = ["planes": ask.map { ["callsign": $0.call, "lat": $0.lat, "lng": $0.lon] as [String: Any] }]
            if let post = try? JSONSerialization.data(withJSONObject: body),
               let d = try? await Web.get("https://api.adsb.lol/api/0/routeset", post: post),
               let got = try? JSONSerialization.jsonObject(with: d) as? [Any] {
                // Remember the question even if there is no answer, so it is asked once and not every few seconds.
                for p in ask { routes[p.call] = Route() }
                for case let r as [String: Any] in got { routes[Core.str(r, "callsign")] = Route(r) }
                return planes.map(withLeg)
            }
            if Task.isCancelled { return nil }
            bulkPause = now + 10 * 60
        }
        return await single(ask.prefix(8).map(\.call), now) ? planes.map(withLeg) : nil
    }

    /// Backup: the same routes one file at a time, nearest aircraft first.
    private func single(_ calls: [String], _ now: Date) async -> Bool {
        if now < singlePause { return false }
        var any = false
        for c in calls {
            let safe = c.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? c
            do {
                let d = try await Web.get("https://vrs-standing-data.adsb.lol/routes/\(c.prefix(2))/\(safe).json")
                routes[c] = (try? JSONSerialization.jsonObject(with: d) as? [String: Any]).map(Route.init) ?? Route()
                any = true
            } catch let e as HttpError {
                if e.code == 404 { routes[c] = Route(); continue }
                singlePause = now + 5 * 60
                break
            } catch {
                if !Task.isCancelled { singlePause = now + 60 }
                break
            }
        }
        return any
    }
}
