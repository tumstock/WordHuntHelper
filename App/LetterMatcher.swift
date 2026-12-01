import UIKit

/// Recognises a single tile letter by comparing its shape with A–Z drawn in bold fonts.
/// Much more reliable than text recognition for big, isolated letters.
enum LetterMatcher {
    static let side = 32
    private static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    /// (letter, normalised shape) for each font
    private static let templates: [(Character, [Float])] = buildTemplates()

    private static func buildTemplates() -> [(Character, [Float])] {
        let fonts: [UIFont] = [
            UIFont(name: "Helvetica-Bold", size: 120),
            UIFont(name: "Arial-BoldMT", size: 120),
            UIFont.systemFont(ofSize: 120, weight: .bold)
        ].compactMap { $0 }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200), format: format)
        var out: [(Character, [Float])] = []
        for font in fonts {
            for ch in letters {
                let img = renderer.image { _ in
                    UIColor.white.setFill()
                    UIRectFill(CGRect(x: 0, y: 0, width: 200, height: 200))
                    (String(ch) as NSString).draw(at: CGPoint(x: 30, y: 10),
                                                  withAttributes: [.font: font, .foregroundColor: UIColor.black])
                }
                guard let cg = img.cgImage, let gray = grayPixels(cg) else { continue }
                if let v = shape(gray: gray, width: cg.width, x0: 0, y0: 0, w: cg.width, h: cg.height, threshold: 128) {
                    out.append((ch, v))
                }
            }
        }
        return out
    }

    static func grayPixels(_ image: CGImage) -> [UInt8]? {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h)
        let ok: Bool = buf.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? buf : nil
    }

    /// Dark pixels inside the region, cropped to their bounding box, centred in a square,
    /// scaled to side×side, then made zero-mean and unit-length.
    static func shape(gray: [UInt8], width: Int, x0: Int, y0: Int, w: Int, h: Int, threshold: UInt8) -> [Float]? {
        let height = gray.count / max(1, width)
        let xa = max(0, x0), ya = max(0, y0)
        let xb = min(width, x0 + w), yb = min(height, y0 + h)
        guard xb > xa, yb > ya else { return nil }
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1, count = 0
        for y in ya..<yb {
            for x in xa..<xb where gray[y * width + x] < threshold {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                count += 1
            }
        }
        guard count >= 10 else { return nil }
        let bw = maxX - minX + 1, bh = maxY - minY + 1
        let sq = max(bw, bh)
        let offX = minX - (sq - bw) / 2, offY = minY - (sq - bh) / 2
        let scale = Float(sq) / Float(side)
        var v = [Float](repeating: 0, count: side * side)
        for oy in 0..<side {
            let sy0 = offY + Int(Float(oy) * scale), sy1 = max(sy0 + 1, offY + Int(Float(oy + 1) * scale))
            for ox in 0..<side {
                let sx0 = offX + Int(Float(ox) * scale), sx1 = max(sx0 + 1, offX + Int(Float(ox + 1) * scale))
                var on = 0, tot = 0
                for y in sy0..<sy1 {
                    for x in sx0..<sx1 {
                        tot += 1
                        if x >= minX, x <= maxX, y >= minY, y <= maxY, gray[y * width + x] < threshold { on += 1 }
                    }
                }
                v[oy * side + ox] = tot > 0 ? Float(on) / Float(tot) : 0
            }
        }
        let mean = v.reduce(0, +) / Float(v.count)
        var norm: Float = 0
        for i in 0..<v.count { v[i] -= mean; norm += v[i] * v[i] }
        norm = norm.squareRoot()
        guard norm > 0 else { return nil }
        return v.map { $0 / norm }
    }

    /// Best letter and its similarity (1 = identical).
    static func match(_ v: [Float]) -> (Character, Float)? {
        var best: (Character, Float)?
        for (ch, t) in templates {
            var dot: Float = 0
            for i in 0..<v.count { dot += v[i] * t[i] }
            if best == nil || dot > best!.1 { best = (ch, dot) }
        }
        return best
    }

    /// Reads every tile of the grid. Tiles it isn't sure about come back nil.
    static func readTiles(grid: Grid, image: CGImage) -> [Character?] {
        let count = grid.n * grid.n
        guard let gray = grayPixels(image) else { return Array(repeating: nil, count: count) }
        let half = Int(grid.pitch * 0.36)
        return (0..<count).map { i in
            let c = grid.center(i)
            guard let v = shape(gray: gray, width: image.width, x0: Int(c.x) - half, y0: Int(c.y) - half,
                                w: half * 2, h: half * 2, threshold: 90),
                  let m = match(v), m.1 > 0.72 else { return nil }
            return m.0
        }
    }
}
