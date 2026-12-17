import Foundation

/// Cuts one paragraph that is too long for a page into chunks that each fit the room they are given.
///
/// The cut is made at a sentence end when one is in reach and the chunk it leaves is at least half the room; otherwise at a word
/// boundary; and only when a single word is longer than a line, inside the word (a hard break, reported). A chunk is never
/// fewer than two lines unless the room is a fresh page, and a chunk never leaves a remainder of fewer than two lines behind it,
/// so a page never begins or ends with a lone line of the paragraph.
///
/// The chunker owns offsets, not text: a chunk is a range of Character offsets, so putting the ranges end to end reproduces the
/// paragraph exactly. Heights come from `measure`, which gives the height of a piece of text laid out at the content width;
/// white space at the end of a piece is not measured, since it never wraps onto a line of its own.
struct ParagraphChunker {
    /// One chunk: `start..<end` of the paragraph's Characters.
    struct Chunk: Equatable {
        var end: Int
        /// Whether the cut fell inside a word.
        var endsMidWord: Bool
    }

    /// A sentence-end cut is taken only when the chunk it leaves fills at least this fraction of the room. Below it, a word
    /// boundary further on wastes less of the page.
    static let sentenceFill = 0.5
    /// Tolerance for comparing heights computed by measurement.
    static let epsilon = 1e-9

    let characters: [Character]
    /// The height of a piece of text, unscaled.
    let measure: (String) -> Double
    /// The height of two lines, unscaled: the smallest chunk, and the smallest remainder, that is allowed.
    let minimumHeight: Double
    /// Offsets just after a sentence-ending mark and the white space that follows it.
    private let sentenceEnds: [Int]
    /// Offsets of the first character of each word after the first, and the paragraph's end.
    private let wordEnds: [Int]

    init(text: String, minimumHeight: Double, measure: @escaping (String) -> Double) {
        let characters = Array(text)
        self.characters = characters
        self.measure = measure
        self.minimumHeight = minimumHeight
        var sentences: [Int] = []
        var words: [Int] = []
        var index = 1
        while index < characters.count {
            if characters[index - 1].isWhitespace, !characters[index].isWhitespace {
                words.append(index)
                if Self.endsSentence(characters, before: index) { sentences.append(index) }
            }
            index += 1
        }
        self.sentenceEnds = sentences
        self.wordEnds = words
    }

    /// Whether the text before `boundary`, ignoring white space and closing quotes or brackets, ends in `.`, `?`, `!` or `…`.
    private static func endsSentence(_ characters: [Character], before boundary: Int) -> Bool {
        var cursor = boundary - 1
        while cursor >= 0, characters[cursor].isWhitespace { cursor -= 1 }
        while cursor >= 0, "\"'”’)]}»".contains(characters[cursor]) { cursor -= 1 }
        guard cursor >= 0 else { return false }
        return ".?!…".contains(characters[cursor])
    }

    var count: Int { characters.count }

    /// The height of `start..<end`, white space at the end not counted.
    func height(_ start: Int, _ end: Int) -> Double {
        var last = end
        while last > start, characters[last - 1].isWhitespace { last -= 1 }
        return measure(String(characters[start..<last]))
    }

    /// The next chunk from `start`, no taller than `budget`.
    ///
    /// - Parameters:
    ///   - start: Where the chunk begins, a Character offset below ``count``.
    ///   - budget: The most height the chunk may have, unscaled.
    ///   - allowShort: Whether a chunk of fewer than two lines is acceptable (a fresh page has nowhere better to go).
    /// - Returns: The chunk, or `nil` when none fits the budget (or the only one that fits is shorter than two lines and
    ///   `allowShort` is `false`): the caller should start a new page and ask again.
    func chunk(from start: Int, budget: Double, allowShort: Bool) -> Chunk? {
        let total = count
        guard start < total else { return nil }
        if height(start, total) <= budget + Self.epsilon { return Chunk(end: total, endsMidWord: false) }
        guard height(start, start + 1) <= budget + Self.epsilon else { return nil }
        // The longest prefix that fits. Height grows with length, so a bisection finds it.
        var low = start + 1
        var high = total
        while high - low > 1 {
            let middle = low + (high - low) / 2
            if height(start, middle) <= budget + Self.epsilon { low = middle } else { high = middle }
        }
        var reach = low
        while reach < total, characters[reach].isWhitespace { reach += 1 }  // trailing white space costs nothing
        var end = reach
        var hard = false
        if let sentence = sentenceEnds.last(where: { $0 > start && $0 <= reach }),
           height(start, sentence) >= Self.sentenceFill * budget {
            end = sentence
        } else if let word = wordEnds.last(where: { $0 > start && $0 <= reach }) {
            end = word
        } else {
            hard = true
        }
        // Never leave a lone line behind: give back words (or characters, inside a hard-broken word) until two lines remain.
        while end < total, height(end, total) < minimumHeight - Self.epsilon {
            guard let earlier = hard ? (end - 1 > start ? end - 1 : nil) : wordEnds.last(where: { $0 > start && $0 < end }) else {
                break
            }
            end = earlier
        }
        if !allowShort, height(start, end) < minimumHeight - Self.epsilon { return nil }
        let inside = end < total && !characters[end - 1].isWhitespace && !characters[end].isWhitespace
        return Chunk(end: end, endsMidWord: inside)
    }
}
