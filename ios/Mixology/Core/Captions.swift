import Foundation

/// Word-by-word caption timing. ElevenLabs gives a start time for every word; when a clip has none
/// (old cache, on-device voice), words are spread across the clip by length.
enum CaptionTiming {
    static func words(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// How many words have started by `time` (0 before the first word).
    static func spoken(at time: Double, starts: [Double]) -> Int {
        var lo = 0, hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= time + 0.02 { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// Start times spread over `duration` in proportion to each word's length (plus a beat for punctuation).
    static func estimatedStarts(_ words: [String], duration: Double) -> [Double] {
        guard !words.isEmpty, duration > 0 else { return [] }
        let weights = words.map { w -> Double in
            Double(w.count) + 2 + (w.last.map { ",.;:!?".contains($0) } == true ? 3 : 0)
        }
        let total = weights.reduce(0, +)
        var t = 0.0
        return weights.map { w in defer { t += w / total * duration }; return t }
    }

    /// The word number a character offset falls in (for the on-device voice's word callbacks).
    static func wordIndex(atCharacter offset: Int, in text: String) -> Int {
        let prefix = text.prefix(max(0, offset))
        return words(String(prefix)).count
    }
}
