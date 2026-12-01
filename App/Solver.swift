import Foundation

struct FoundWord {
    let word: String
    let path: [Int]
    var points: Int { Solver.score(word.count) }
}

/// Dictionary + board solver. Only touched from the Engine's queue.
final class Solver {
    static let shared = Solver()

    private var common: [[UInt8]] = []
    private var all: [[UInt8]] = []
    private(set) var loaded = false

    func load() {
        guard !loaded else { return }
        func read(_ name: String) -> [[UInt8]] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
            return text.split(separator: "\n").map { Array($0.utf8) }
        }
        let c = read("common").sorted { $0.lexicographicallyPrecedes($1) }
        let r = read("rare")
        common = c
        all = (c + r).sorted { $0.lexicographicallyPrecedes($1) }
        loaded = true
    }

    /// Word Hunt style scoring.
    static func score(_ n: Int) -> Int {
        switch n {
        case ..<3: return 0
        case 3: return 100
        case 4: return 400
        case 5: return 800
        case 6: return 1400
        case 7: return 1800
        default: return 2200 + (n - 8) * 400
        }
    }

    /// letters: lowercase ASCII bytes, row by row.
    func solve(letters: [UInt8], n: Int, commonOnly: Bool) -> [FoundWord] {
        let dict = commonOnly ? common : all
        let count = n * n
        guard letters.count == count, !dict.isEmpty else { return [] }

        var neighbors = [[Int]](repeating: [], count: count)
        for i in 0..<count {
            let r = i / n, c = i % n
            for dr in -1...1 {
                for dc in -1...1 where !(dr == 0 && dc == 0) {
                    let rr = r + dr, cc = c + dc
                    if rr >= 0, cc >= 0, rr < n, cc < n { neighbors[i].append(rr * n + cc) }
                }
            }
        }

        func lowerBound(_ s: [UInt8]) -> Int {
            var lo = 0, hi = dict.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if dict[mid].lexicographicallyPrecedes(s) { lo = mid + 1 } else { hi = mid }
            }
            return lo
        }

        var used = [Bool](repeating: false, count: count)
        var path: [Int] = []
        var current: [UInt8] = []
        var found: [String: [Int]] = [:]

        func dfs(_ i: Int) {
            let idx = lowerBound(current)
            guard idx < dict.count, dict[idx].starts(with: current) else { return }
            if current.count >= 3, dict[idx] == current {
                let w = String(decoding: current, as: UTF8.self)
                if found[w] == nil { found[w] = path }
            }
            if current.count >= 12 { return }
            for j in neighbors[i] where !used[j] {
                used[j] = true
                path.append(j)
                current.append(letters[j])
                dfs(j)
                current.removeLast()
                path.removeLast()
                used[j] = false
            }
        }

        for i in 0..<count {
            used[i] = true
            path = [i]
            current = [letters[i]]
            dfs(i)
            used[i] = false
        }
        return found.map { FoundWord(word: $0.key, path: $0.value) }
    }

    /// Rage: everything, best first. Legit: a natural mix of short and long words.
    static func buildQueue(_ words: [FoundWord], rage: Bool) -> [FoundWord] {
        if rage {
            return words.sorted { $0.points != $1.points ? $0.points > $1.points : $0.word < $1.word }
        }
        var short = words.filter { $0.word.count <= 4 }.shuffled()
        var long = words.filter { $0.word.count > 4 }.shuffled()
        short = Array(short.prefix(Int((Double(short.count) * 0.55).rounded(.up))))
        long = Array(long.prefix(Int((Double(long.count) * 0.6).rounded(.up))))
        var out: [FoundWord] = []
        while !short.isEmpty || !long.isEmpty {
            let takeShort = !short.isEmpty && (long.isEmpty || Double.random(in: 0..<1) < 0.62)
            out.append(takeShort ? short.removeFirst() : long.removeFirst())
        }
        return out
    }
}
