import Foundation

nonisolated struct ReelFrameSelector: Sendable {
    var maxTextFrames: Int
    var spreadFrameCount: Int

    private nonisolated struct Reading {
        let index: Int
        let words: Set<String>
        let quantities: Set<String>
        let score: Int

        init(index: Int, lines: [String]) {
            let text = lines.joined(separator: " ").lowercased()
            let found = Self.quantities(in: text)
            let tokens = text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            self.index = index
            words = Set(tokens)
            quantities = Set(found)
            score = found.count * 3 + (tokens.count >= 8 ? 1 : 0)
        }

        private static func quantities(in text: String) -> [String] {
            let pattern = #"(?:\d+(?:[./]\d+)?|[½⅓⅔¼¾⅛])\s*(?:°\s*[fc]?|(?:kg|g|ml|l|oz|lbs?|cups?|tbsp|tsp|tablespoons?|teaspoons?|grams?|cloves?|eggs?|sticks?|minutes?|mins?|hours?|hrs?)(?![a-z]))"#
            guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
            return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
                Range(match.range, in: text).map { text[$0].filter { !$0.isWhitespace } }
            }
        }

        func repeats(_ other: Reading) -> Bool {
            guard !words.isEmpty, quantities.isSubset(of: other.quantities) else { return false }
            let shared = Double(words.intersection(other.words).count) / Double(words.count)
            return shared >= (quantities.isEmpty ? 0.8 : 0.5)
        }
    }

    func select(from linesPerFrame: [[String]]) -> [Int] {
        let ranked = linesPerFrame.enumerated()
            .map { Reading(index: $0.offset, lines: $0.element) }
            .filter { $0.score > 0 }
            .sorted { ($0.score, $0.words.count, $1.index) > ($1.score, $1.words.count, $0.index) }

        var kept: [Reading] = []
        for reading in ranked where kept.count < maxTextFrames {
            if !kept.contains(where: { reading.repeats($0) }) { kept.append(reading) }
        }

        var chosen = Set(kept.map(\.index))
        let spread = min(spreadFrameCount, linesPerFrame.count)
        for position in 0..<spread {
            chosen.insert((2 * position + 1) * linesPerFrame.count / (2 * spread))
        }
        return chosen.sorted()
    }
}
