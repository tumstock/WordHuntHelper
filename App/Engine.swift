import Foundation
import CoreGraphics
import QuartzCore

/// Turns incoming screen frames into a board, solves it, and tracks which word is next.
final class Engine {
    static let shared = Engine()

    struct Snapshot {
        var n = 4
        var letters: [Character] = []
        var queue: [FoundWord] = []
        var index = 0
        var earned = 0
        var totalPossible = 0
        var lit: [Bool] = []
        var status = "Step 1: start screen reading"
        var current: FoundWord? { index < queue.count ? queue[index] : nil }
    }

    var onSnapshot: ((Snapshot) -> Void)?

    private let q = DispatchQueue(label: "whh.engine")
    private let ocrQ = DispatchQueue(label: "whh.ocr", qos: .userInitiated)

    // settings
    private var rage = false
    private var commonOnly = true
    private var swipeAdvance = true

    // board state
    private var snap = Snapshot()
    private var grid: Grid?
    private var candidate: String?
    private var locked = false
    private var ocrBusy = false
    private var lastOCR: CFTimeInterval = 0
    private var mismatchCount = 0
    private var emptyCount = 0
    private var found: [FoundWord] = []
    private var done: Set<String> = []

    // swipe detection
    private var baseline: [SIMD3<Float>] = []
    private var litSince: [CFTimeInterval] = []
    private var sawSwipe = false
    private var swipeCells: Set<Int> = []
    private var lastSwipeCells: Set<Int> = []
    private var lastSwipeEnd: CFTimeInterval = 0
    private var anySwipeSeen = false
    private var pendingCount: Int?

    // the game's own "WORDS: N" counter
    private var wordCount: Int?
    private var countMisses = 0
    private var lastBoardCheck: CFTimeInterval = 0
    private var counterWorks: Bool { wordCount != nil && countMisses < 8 }

    // troubleshooting
    private var lastImage: CGImage?
    private var lastChars: [OCRChar] = []
    private var lastSeen = ""

    private init() {
        q.async {
            Solver.shared.load()
            self.publish()
        }
    }

    // MARK: settings & controls

    func configure(rage: Bool, commonOnly: Bool, swipeAdvance: Bool) {
        q.async {
            let resolve = commonOnly != self.commonOnly
            let requeue = rage != self.rage
            self.rage = rage
            self.commonOnly = commonOnly
            self.swipeAdvance = swipeAdvance
            guard self.locked else { return }
            if resolve {
                self.solveCurrent(keepEarned: true)
            } else if requeue {
                self.snap.queue = Solver.buildQueue(self.found.filter { !self.done.contains($0.word) }, rage: rage)
                self.snap.index = 0
            }
            self.publish()
        }
    }

    func next(accepted: Bool) { q.async { self.advance(accepted: accepted) } }

    func previous() {
        q.async {
            guard self.snap.index > 0 else { return }
            self.snap.index -= 1
            let w = self.snap.queue[self.snap.index]
            self.done.remove(w.word)
            self.snap.earned = max(0, self.snap.earned - w.points)
            self.publish()
        }
    }

    func rescan() { q.async { self.unlock(status: "Reading the board again…") } }

    /// Last captured frame with the letters it recognised boxed in red and the board in green.
    func debugImage(_ done: @escaping (CGImage?) -> Void) {
        q.async {
            let img = self.lastImage.flatMap { BoardReader.debugImage($0, chars: self.lastChars, grid: self.grid) }
            DispatchQueue.main.async { done(img) }
        }
    }

    func handle(frame image: CGImage) { q.async { self.process(image) } }

    // MARK: frame processing

    private func process(_ image: CGImage) {
        let now = CACurrentMediaTime()
        lastImage = image
        let size = CGSize(width: image.width, height: image.height)
        if !locked && snap.status.hasPrefix("Step 1") { setStatus("Looking for the board…") }

        if locked, let g = grid, g.size == size { detectSwipe(image, g, now) }

        let interval: CFTimeInterval = 0.4
        guard !ocrBusy, now - lastOCR > interval else { return }
        ocrBusy = true
        lastOCR = now
        let currentGrid = grid
        let wasLocked = locked

        // While a board is locked: read the WORDS counter often, re-check the board now and then.
        if wasLocked, let g = currentGrid, g.size == size {
            let boardCheck = now - lastBoardCheck > 2
            if boardCheck { lastBoardCheck = now }
            ocrQ.async {
                let count = BoardReader.readWordCount(image, grid: g)
                let letters = boardCheck ? LetterMatcher.readTiles(grid: g, image: image) : []
                self.q.async {
                    self.ocrBusy = false
                    guard self.locked else { return }
                    self.handleCount(count)
                    if boardCheck { self.handleRead(grid: g, letters: letters) }
                }
            }
            return
        }

        ocrQ.async {
            var g = currentGrid
            var chars: [OCRChar]? = nil
            if !wasLocked || g == nil || g!.size != size, let tg = BoardReader.detectTiles(image) {
                g = tg
            } else if !wasLocked || g == nil || g!.size != size {
                var all = BoardReader.recognize(image, minTextHeight: 0.01)
                g = BoardReader.detectGrid(all, size: size)
                if g == nil {
                    let fastChars = BoardReader.recognize(image, minTextHeight: 0.01, fast: true)
                    if let fg = BoardReader.detectGrid(fastChars, size: size) {
                        g = fg
                        all = fastChars
                    } else if fastChars.count > all.count {
                        all = fastChars
                    }
                }
                chars = all
            }
            var letters: [Character?] = []
            if let g { letters = BoardReader.readLetters(grid: g, chars: chars, image: image) }
            self.q.async {
                self.ocrBusy = false
                if let chars {
                    self.lastChars = chars
                    self.lastSeen = BoardReader.describe(chars)
                }
                self.handleRead(grid: g, letters: letters)
            }
        }
    }

    private func handleRead(grid g: Grid?, letters: [Character?]) {
        guard let g else {
            if !locked { setStatus("Looking for the board… (\(lastSeen))") }
            return
        }
        let str = String(letters.map { $0 ?? "?" })
        if locked {
            let known = letters.compactMap { $0 }.count
            emptyCount = known < letters.count / 2 ? emptyCount + 1 : 0
            let diff = zip(str, snap.letters).filter { $0 != "?" && $0 != $1 }.count
            mismatchCount = diff >= 3 ? mismatchCount + 1 : 0
            if mismatchCount >= 2 { unlock(status: "New board, reading…") }
            else if emptyCount >= 3 { unlock(status: "Looking for the board…") }
            return
        }
        grid = g
        let complete = letters.count == g.n * g.n && !str.contains("?")
        guard complete else {
            candidate = nil
            setStatus("Reading letters… \(letters.compactMap { $0 }.count)/\(g.n * g.n)")
            return
        }
        if candidate == str {
            lock(g, str)
        } else {
            candidate = str
            setStatus("Checking letters…")
        }
    }

    private func lock(_ g: Grid, _ str: String) {
        locked = true
        grid = g
        mismatchCount = 0
        emptyCount = 0
        baseline = []
        litSince = []
        sawSwipe = false
        swipeCells = []
        lastSwipeCells = []
        lastSwipeEnd = 0
        anySwipeSeen = false
        pendingCount = nil
        wordCount = nil
        countMisses = 0
        lastBoardCheck = CACurrentMediaTime()
        snap.n = g.n
        snap.letters = Array(str)
        solveCurrent(keepEarned: false)
        publish()
    }

    private func solveCurrent(keepEarned: Bool) {
        let bytes = Array(String(snap.letters).lowercased().utf8)
        found = Solver.shared.solve(letters: bytes, n: snap.n, commonOnly: commonOnly)
        if !keepEarned { done = [] ; snap.earned = 0 }
        snap.totalPossible = found.reduce(0) { $0 + $1.points }
        snap.queue = Solver.buildQueue(found.filter { !done.contains($0.word) }, rage: rage)
        snap.index = 0
        snap.status = "\(found.count) words on this board"
    }

    private func unlock(status: String) {
        locked = false
        candidate = nil
        grid = nil
        snap.queue = []
        snap.letters = []
        snap.lit = []
        snap.index = 0
        snap.status = status
        publish()
    }

    // MARK: swipe detection

    private func detectSwipe(_ image: CGImage, _ g: Grid, _ now: CFTimeInterval) {
        let colors = PixelSampler.colors(image: image, grid: g)
        guard colors.count == g.n * g.n else { return }
        if baseline.count != colors.count {
            let m = median(colors)
            baseline = Array(repeating: m, count: colors.count)
            litSince = Array(repeating: 0, count: colors.count)
        }
        var lit = [Bool](repeating: false, count: colors.count)
        for i in 0..<colors.count {
            let d = colors[i] - baseline[i]
            let dist = (d * d).sum().squareRoot()
            if dist > 45 {
                lit[i] = true
                if litSince[i] == 0 {
                    litSince[i] = now
                } else if now - litSince[i] > 4 {
                    // lit for too long: something is covering it, treat as the new normal
                    baseline[i] = colors[i]
                    litSince[i] = 0
                    lit[i] = false
                }
            } else {
                litSince[i] = 0
                baseline[i] = baseline[i] * 0.9 + colors[i] * 0.1
            }
        }
        let litCount = lit.filter { $0 }.count
        let changed = lit != snap.lit
        snap.lit = lit
        if litCount >= 1 {
            if litCount >= 2 { sawSwipe = true }
            for i in 0..<lit.count where lit[i] { swipeCells.insert(i) }
        } else if litCount == 0 && sawSwipe {
            sawSwipe = false
            let cells = swipeCells
            swipeCells = []
            lastSwipeCells = cells
            lastSwipeEnd = now
            anySwipeSeen = true
            // Only used when the WORDS counter can't be read: the swipe has to cover the shown tiles.
            if swipeAdvance, !counterWorks, let cur = snap.current, swipeMatches(cells, cur.path) {
                advance(accepted: true)
                return
            }
        } else {
            swipeCells = []
        }
        if changed { publish() }
    }

    /// The swipe covered the suggested tiles (allowing one tile of slack either way).
    private func swipeMatches(_ cells: Set<Int>, _ path: [Int]) -> Bool {
        let p = Set(path)
        return cells.intersection(p).count >= p.count - 1 && cells.count <= p.count + 1
    }

    private func handleCount(_ c: Int?) {
        guard let c else { countMisses += 1; return }
        countMisses = 0
        // Only trust a number once it has been read twice in a row (avoids misreads).
        guard pendingCount == c else { pendingCount = c; return }
        defer { wordCount = c }
        guard let old = wordCount, c > old, c - old <= 3, swipeAdvance, let cur = snap.current else { return }
        // The counter went up. Move on only if that word was the one we showed:
        // if you found a different word, the current suggestion stays.
        let recent = CACurrentMediaTime() - lastSwipeEnd < 3
        if !anySwipeSeen || (recent && swipeMatches(lastSwipeCells, cur.path)) {
            advance(accepted: true)
        }
    }

    private func median(_ colors: [SIMD3<Float>]) -> SIMD3<Float> {
        func med(_ v: [Float]) -> Float { let s = v.sorted(); return s[s.count / 2] }
        return SIMD3<Float>(med(colors.map { $0.x }), med(colors.map { $0.y }), med(colors.map { $0.z }))
    }

    // MARK: helpers

    private func advance(accepted: Bool) {
        guard snap.index < snap.queue.count else { return }
        let w = snap.queue[snap.index]
        if accepted { snap.earned += w.points }
        done.insert(w.word)
        snap.index += 1
        publish()
    }

    private func setStatus(_ s: String) {
        guard snap.status != s else { return }
        snap.status = s
        publish()
    }

    private func publish() {
        let s = snap
        DispatchQueue.main.async { self.onSnapshot?(s) }
    }
}
