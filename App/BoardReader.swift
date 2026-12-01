import Vision
import CoreGraphics
import Foundation

/// Board geometry in pixel coordinates of the captured frame (top-left origin).
struct Grid {
    let n: Int
    let xs: [CGFloat]
    let ys: [CGFloat]
    let pitch: CGFloat
    let size: CGSize

    func center(_ i: Int) -> CGPoint { CGPoint(x: xs[i % n], y: ys[i / n]) }
}

struct OCRChar {
    let ch: Character
    let rect: CGRect
}

enum BoardReader {
    private static func avg(_ a: [CGFloat]) -> CGFloat {
        a.isEmpty ? 0 : a.reduce(0, +) / CGFloat(a.count)
    }

    /// Board tiles are uppercase. Fix common OCR confusions.
    static func mapChar(_ c: Character) -> Character? {
        switch c {
        case "A"..."Z": return c
        case "a"..."k", "m"..."z": return Character(c.uppercased())
        case "0": return "O"
        case "1", "|", "l": return "I"
        case "8": return "B"
        default: return nil
        }
    }

    /// Runs Vision text recognition and returns every letter with its own box.
    static func recognize(_ image: CGImage, minTextHeight: Float, fast: Bool = false) -> [OCRChar] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = minTextHeight
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do { try handler.perform([request]) } catch { return [] }

        let W = CGFloat(image.width), H = CGFloat(image.height)
        var out: [OCRChar] = []
        for obs in request.results ?? [] {
            guard let cand = obs.topCandidates(1).first else { continue }
            let s = cand.string
            var idx = s.startIndex
            while idx < s.endIndex {
                let next = s.index(after: idx)
                if let m = mapChar(s[idx]),
                   let box = try? cand.boundingBox(for: idx..<next) {
                    let r = box.boundingBox
                    out.append(OCRChar(ch: m, rect: CGRect(x: r.minX * W, y: (1 - r.maxY) * H,
                                                           width: r.width * W, height: r.height * H)))
                }
                idx = next
            }
        }
        return out
    }

    /// Finds an evenly spaced n×n block of letters (tries 5×5, 4×4, 3×3).
    static func detectGrid(_ chars: [OCRChar], size: CGSize) -> Grid? {
        let cs = chars.filter { $0.rect.height > size.height * 0.012 }
        guard cs.count >= 6 else { return nil }
        let heights = cs.map { $0.rect.height }.sorted()
        let medH = heights[heights.count / 2]

        var rows: [[OCRChar]] = []
        for c in cs.sorted(by: { $0.rect.midY < $1.rect.midY }) {
            if let last = rows.last, abs(c.rect.midY - avg(last.map { $0.rect.midY })) < medH * 0.6 {
                rows[rows.count - 1].append(c)
            } else {
                rows.append([c])
            }
        }
        let rowYs = rows.map { row in avg(row.map { $0.rect.midY }) }

        var best: Grid?
        for n in [5, 4, 3] {
            guard rows.count >= n else { continue }
            for s in 0...(rows.count - n) {
                let window = Array(rows[s..<(s + n)])
                guard window.allSatisfy({ $0.count >= max(1, n / 2) }) else { continue }
                let ys = Array(rowYs[s..<(s + n)])
                let diffs = zip(ys.dropFirst(), ys).map { $0 - $1 }
                let pitch = avg(diffs)
                guard pitch > 0, diffs.allSatisfy({ abs($0 - pitch) < pitch * 0.2 }) else { continue }
                let members = window.flatMap { $0 }
                let mh = avg(members.map { $0.rect.height })
                guard mh > pitch * 0.18, mh < pitch * 0.8 else { continue }

                var cols: [[CGFloat]] = []
                for c in members.sorted(by: { $0.rect.midX < $1.rect.midX }) {
                    if let last = cols.last, abs(c.rect.midX - avg(last)) < pitch * 0.3 {
                        cols[cols.count - 1].append(c.rect.midX)
                    } else {
                        cols.append([c.rect.midX])
                    }
                }
                let xs = cols.map { avg($0) }
                guard xs.count == n else { continue }
                let xd = zip(xs.dropFirst(), xs).map { $0 - $1 }
                guard xd.allSatisfy({ abs($0 - pitch) < pitch * 0.25 }) else { continue }
                // the game board is the biggest letter grid on screen (bigger than our floating window)
                if best == nil || pitch > best!.pitch * 1.1 || (n > best!.n && pitch > best!.pitch * 0.9) {
                    best = Grid(n: n, xs: xs, ys: ys, pitch: pitch, size: size)
                }
            }
        }
        return best
    }

    // MARK: colour-based tile finder

    /// Finds the wooden tiles by colour (tan tiles on a dark green board).
    static func detectTiles(_ image: CGImage) -> Grid? {
        let w = image.width, h = image.height
        guard w > 50, h > 50 else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = buf.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        func isTile(_ x: Int, _ y: Int) -> Bool {
            let o = (y * w + x) * 4
            let r = Int(buf[o]), g = Int(buf[o + 1]), b = Int(buf[o + 2])
            return r > 150 && g * 100 > r * 68 && g * 100 < r * 98 && b * 100 > g * 35 && b * 100 < g * 90
        }

        func bands(_ on: [Bool], minLen: Int) -> [(Int, Int)] {
            var out: [(Int, Int)] = []
            var start = -1, lastOn = -10
            for (i, v) in on.enumerated() where v {
                if start < 0 { start = i } else if i - lastOn > 3 { out.append((start, lastOn)); start = i }
                lastOn = i
            }
            if start >= 0 { out.append((start, lastOn)) }
            return out.filter { $0.1 - $0.0 + 1 >= minLen }
        }

        // rows that are mostly tile-coloured
        var rowOn = [Bool](repeating: false, count: h)
        let samplesPerRow = w / 2
        for y in 0..<h {
            var c = 0
            var x = 0
            while x < w { if isTile(x, y) { c += 1 }; x += 2 }
            rowOn[y] = c > samplesPerRow / 8
        }
        let rowBands = bands(rowOn, minLen: max(8, h / 60))

        var best: Grid?
        for n in [5, 4, 3] where rowBands.count >= n {
            for s in 0...(rowBands.count - n) {
                let win = Array(rowBands[s..<(s + n)])
                let heights = win.map { CGFloat($0.1 - $0.0 + 1) }
                let mh = avg(heights)
                guard heights.allSatisfy({ abs($0 - mh) < mh * 0.3 }) else { continue }
                let ys = win.map { CGFloat($0.0 + $0.1) / 2 }
                let dy = zip(ys.dropFirst(), ys).map { $0 - $1 }
                let pitch = avg(dy)
                guard pitch > mh, dy.allSatisfy({ abs($0 - pitch) < pitch * 0.2 }) else { continue }

                // columns inside those rows
                var colCount = [Int](repeating: 0, count: w)
                var sampled = 0
                for band in win {
                    var y = band.0
                    while y <= band.1 {
                        sampled += 1
                        for x in 0..<w where isTile(x, y) { colCount[x] += 1 }
                        y += 2
                    }
                }
                let colBands = bands(colCount.map { $0 > sampled * 3 / 10 }, minLen: Int(mh * 0.5))
                guard colBands.count == n else { continue }
                let widths = colBands.map { CGFloat($0.1 - $0.0 + 1) }
                guard widths.allSatisfy({ abs($0 - mh) < mh * 0.35 }) else { continue }
                let xs = colBands.map { CGFloat($0.0 + $0.1) / 2 }
                let dx = zip(xs.dropFirst(), xs).map { $0 - $1 }
                guard dx.allSatisfy({ abs($0 - pitch) < pitch * 0.25 }) else { continue }
                if best == nil || pitch > best!.pitch {
                    best = Grid(n: n, xs: xs, ys: ys, pitch: pitch, size: CGSize(width: w, height: h))
                }
            }
        }
        return best
    }

    /// Reads the game's "WORDS: N" counter from the area above the board.
    static func readWordCount(_ image: CGImage, grid: Grid) -> Int? {
        let bottom = Int(grid.ys[0] - grid.pitch)
        guard bottom > 40,
              let crop = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: bottom)) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: crop, options: [:]).perform([request]) } catch { return nil }
        for obs in request.results ?? [] {
            for cand in obs.topCandidates(2) {
                let s = cand.string.uppercased()
                // Only the game's own label: our floating window never shows the word "WORDS".
                guard let r = s.range(of: "WORDS") ?? s.range(of: "W0RDS") else { continue }
                let tail = String(s[r.upperBound...])
                    .replacingOccurrences(of: "O", with: "0")
                    .replacingOccurrences(of: "I", with: "1")
                    .replacingOccurrences(of: "L", with: "1")
                let digits = tail.drop { !$0.isNumber }.prefix { $0.isNumber }
                if let n = Int(digits) { return n }
            }
        }
        return nil
    }

    /// Short text for the status line: how many letters were seen, roughly row by row.
    static func describe(_ chars: [OCRChar]) -> String {
        let big = chars.filter { $0.rect.height > 8 }.sorted {
            abs($0.rect.midY - $1.rect.midY) < 10 ? $0.rect.midX < $1.rect.midX : $0.rect.midY < $1.rect.midY
        }
        return "saw \(big.count) letters: " + String(big.prefix(40).map { $0.ch })
    }

    /// The captured frame with every recognised letter boxed, for troubleshooting.
    static func debugImage(_ image: CGImage, chars: [OCRChar], grid: Grid?) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // flip so we can draw in top-left coordinates
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setStrokeColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.setLineWidth(2)
        for c in chars { ctx.stroke(c.rect) }
        if let g = grid {
            ctx.setStrokeColor(CGColor(red: 0, green: 0.8, blue: 0, alpha: 1))
            ctx.setLineWidth(3)
            for i in 0..<(g.n * g.n) {
                let p = g.center(i)
                ctx.stroke(CGRect(x: p.x - g.pitch * 0.4, y: p.y - g.pitch * 0.4, width: g.pitch * 0.8, height: g.pitch * 0.8))
            }
        }
        return ctx.makeImage()
    }

    /// Letter for every tile. Uses the full-screen OCR where it hit a tile, and
    /// re-reads the rest by pasting tile crops side by side into one strip.
    static func readLetters(grid: Grid, chars: [OCRChar]?, image: CGImage) -> [Character?] {
        let count = grid.n * grid.n
        var result = LetterMatcher.readTiles(grid: grid, image: image)
        if result.count != count { result = [Character?](repeating: nil, count: count) }
        if let chars {
            for i in 0..<count where result[i] == nil {
                let c = grid.center(i)
                let near = chars.filter {
                    hypot($0.rect.midX - c.x, $0.rect.midY - c.y) < grid.pitch * 0.3 &&
                    $0.rect.height > grid.pitch * 0.15
                }
                let best = near.min { a, b in
                    hypot(a.rect.midX - c.x, a.rect.midY - c.y) < hypot(b.rect.midX - c.x, b.rect.midY - c.y)
                }
                result[i] = best?.ch
            }
        }
        for r in 0..<grid.n {
            let missing = (r * grid.n..<(r + 1) * grid.n).filter { result[$0] == nil }
            guard !missing.isEmpty else { continue }
            let got = stripRead(grid: grid, cells: missing, image: image)
            for (k, i) in missing.enumerated() where k < got.count { result[i] = got[k] }
        }
        // anything still missing: try each tile on its own, bigger
        for i in 0..<count where result[i] == nil {
            result[i] = stripRead(grid: grid, cells: [i], image: image).first ?? nil
        }
        return result
    }

    static func stripRead(grid: Grid, cells: [Int], image: CGImage) -> [Character?] {
        var out = [Character?](repeating: nil, count: cells.count)
        guard !cells.isEmpty else { return out }
        let slot: CGFloat = 120, tile: CGFloat = 90, margin: CGFloat = 15
        let W = Int(slot * CGFloat(cells.count) + margin * 2), H = Int(tile + 40)
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return out }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        let half = grid.pitch * 0.36
        for (k, i) in cells.enumerated() {
            let c = grid.center(i)
            let crop = CGRect(x: c.x - half, y: c.y - half, width: half * 2, height: half * 2).integral
            guard let sub = image.cropping(to: crop) else { continue }
            ctx.draw(sub, in: CGRect(x: margin + CGFloat(k) * slot + (slot - tile) / 2, y: 20,
                                     width: tile, height: tile))
        }
        guard let strip = ctx.makeImage() else { return out }
        for ch in recognize(strip, minTextHeight: 0.15) {
            let k = Int((ch.rect.midX - margin) / slot)
            if k >= 0, k < cells.count, out[k] == nil { out[k] = ch.ch }
        }
        return out
    }
}

/// Average tile colour (sampled near each tile's corners, away from the letter).
/// Used to see which tiles are lit up while you swipe.
enum PixelSampler {
    static func colors(image: CGImage, grid: Grid) -> [SIMD3<Float>] {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = buf.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return [] }
        let offsets: [(CGFloat, CGFloat)] = [(-0.3, -0.3), (0.3, -0.3), (-0.3, 0.3), (0.3, 0.3)]
        var out: [SIMD3<Float>] = []
        for i in 0..<(grid.n * grid.n) {
            let c = grid.center(i), p = grid.pitch
            var sum = SIMD3<Float>(0, 0, 0)
            var cnt: Float = 0
            for (ox, oy) in offsets {
                for dy in -2...2 {
                    for dx in -2...2 {
                        let x = Int(c.x + ox * p) + dx, y = Int(c.y + oy * p) + dy
                        guard x >= 0, y >= 0, x < w, y < h else { continue }
                        let o = (y * w + x) * 4
                        sum += SIMD3<Float>(Float(buf[o]), Float(buf[o + 1]), Float(buf[o + 2]))
                        cnt += 1
                    }
                }
            }
            out.append(cnt > 0 ? sum / cnt : sum)
        }
        return out
    }
}
