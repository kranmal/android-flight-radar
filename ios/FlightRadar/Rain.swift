import UIKit

struct RainPicture {
    let image: UIImage
    let wet: Bool
}

/// Rain pictures for the 50 nm around the centre, from RainViewer, recoloured to match the app.
actor Rain {
    struct Frame { let time: Date, path: String }
    struct Reply { let host: String, frames: [Frame] }

    private var index: Reply?, indexAt = Date.distantPast
    private var cache: [(key: String, pic: RainPicture)] = []

    /// The pictures on offer, oldest first.
    func frames() async throws -> Reply {
        if let index, Date().timeIntervalSince(indexAt) < 120 { return index }
        let d = try await Web.get("https://api.rainviewer.com/public/weather-maps.json")
        guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let host = o["host"] as? String, host.hasPrefix("https://"),
              let past = (o["radar"] as? [String: Any])?["past"] as? [[String: Any]] else { throw Core.BadReply() }
        let r = Reply(host: host, frames: past.compactMap { f in
            guard let t = Core.num(f, "time"), let p = f["path"] as? String else { return nil }
            return Frame(time: Date(timeIntervalSince1970: t), path: p)
        })
        index = r
        indexAt = Date()
        return r
    }

    func picture(_ host: String, _ f: Frame, _ lat: Double, _ lon: Double) async throws -> RainPicture {
        let patch = Core.Patch(lat, lon), key = "\(f.path)/\(patch.left)/\(patch.top)"
        if let hit = cache.first(where: { $0.key == key }) { return hit.pic }
        let size = patch.size
        var out = [UInt32](repeating: 0, count: size * size), wet = false
        let floorDiv = { (a: Int) in Int((Double(a) / Double(Core.tile)).rounded(.down)) }
        for ty in floorDiv(patch.top)...floorDiv(patch.top + size - 1) where ty >= 0 && ty < Core.tiles {
            for tx in floorDiv(patch.left)...floorDiv(patch.left + size - 1) {
                let x = ((tx % Core.tiles) + Core.tiles) % Core.tiles
                let d = try await Web.get("\(host)\(f.path)/512/\(Core.zoom)/\(x)/\(ty)/2/0_0.png")
                try Task.checkCancellation()
                guard let px = Rain.pixels(d) else { throw Core.BadReply() }
                let ox = tx * Core.tile - patch.left, oy = ty * Core.tile - patch.top
                for y in max(0, oy)..<min(size, oy + Core.tile) {
                    for i in max(0, ox)..<min(size, ox + Core.tile) {
                        let p = px[(y - oy) * Core.tile + i - ox]
                        if p >> 24 < 200 { continue }
                        let level = Core.rainLevel(p)
                        if level > 0 { out[y * size + i] = Core.shades[level]; wet = true }
                    }
                }
            }
        }
        guard let image = Rain.image(&out, size) else { throw Core.BadReply() }
        let pic = RainPicture(image: image, wet: wet)
        cache.append((key, pic))
        if cache.count > 26 { cache.removeFirst() }
        return pic
    }

    // 0xAARRGGBB in memory order on a little-endian phone.
    private static let format = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    private static func pixels(_ png: Data) -> [UInt32]? {
        guard let cg = UIImage(data: png)?.cgImage else { return nil }
        let n = Core.tile
        var px = [UInt32](repeating: 0, count: n * n)
        let ok = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: format) else { return false }
            c.interpolationQuality = .none
            c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        if !ok { return nil }
        for i in px.indices {
            let a = px[i] >> 24
            if a == 0 || a == 255 { continue }
            let up = { (s: UInt32) in min(255, ((px[i] >> s & 255) * 255 + a / 2) / a) << s }
            px[i] = a << 24 | up(16) | up(8) | up(0)
        }
        return px
    }

    private static func image(_ px: inout [UInt32], _ size: Int) -> UIImage? {
        px.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: format)?.makeImage().map { UIImage(cgImage: $0) }
        }
    }
}
