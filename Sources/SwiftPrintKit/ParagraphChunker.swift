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

    /// Whether what is left after `end` is shorter than two lines. A prefix of the remainder that already reaches two lines settles
    /// it without laying out all of it (height never falls as text is added), so only a remainder that really is short is measured
    /// in full.
    private func remainderIsShort(from end: Int) -> Bool {
        let total = count
        let probe = min(total, end + Self.shortLookahead)
        if probe < total, height(end, probe) >= minimumHeight - Self.epsilon { return false }
        return height(end, total) < minimumHeight - Self.epsilon
    }

    /// The characters a lone-line check looks at before measuring the whole remainder.
    static let shortLookahead = 600

    /// The end of the longest prefix of `start..<count` whose height is within `budget`, given that one character fits and the
    /// whole remainder (`remainder` tall) does not.
    ///
    /// Height grows with length, so the answer is a boundary that a bisection finds; this one starts from where the budget says the
    /// boundary should be (the remainder's height spread evenly over its characters) and widens by about a line at a time until it
    /// brackets the boundary, so the probes are short pieces near the answer rather than the whole paragraph again and again.
    private func longestFittingPrefix(from start: Int, budget: Double, remainder: Double) -> Int {
        let total = count
        // The remainder is taller than a budget that one character fits, so it is positive; a measurer that says otherwise
        // gets the one character known to fit rather than a division by zero.
        guard remainder > 0, remainder.isFinite, budget.isFinite else { return start + 1 }
        var low = start + 1  // fits
        var high = total  // does not fit
        let span = Double(total - start)
        let guess = start + (Int(exactly: (span * budget / remainder).rounded(.down)) ?? 0)
        let line = max(minimumHeight / 2, Self.epsilon)
        var step = max(8, Int(exactly: (span * line / remainder).rounded(.down)) ?? 8)  // about one line of characters
        func fits(_ end: Int) -> Bool { height(start, end) <= budget + Self.epsilon }
        let first = min(max(guess, low), high - 1)
        if fits(first) {
            low = first
            var probe = first + step
            while probe < high, fits(probe) {
                low = probe
                step *= 2
                probe = low + step
            }
            if probe < high { high = probe }
        } else {
            high = first
            var probe = first - step
            while probe > low, !fits(probe) {
                high = probe
                step *= 2
                probe = high - step
            }
            if probe > low { low = probe }
        }
        while high - low > 1 {
            let middle = low + (high - low) / 2
            if fits(middle) { low = middle } else { high = middle }
        }
        return low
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
        let remainder = height(start, total)
        if remainder <= budget + Self.epsilon { return Chunk(end: total, endsMidWord: false) }
        guard height(start, start + 1) <= budget + Self.epsilon else { return nil }
        let low = longestFittingPrefix(from: start, budget: budget, remainder: remainder)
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
        while end < total, remainderIsShort(from: end) {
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
