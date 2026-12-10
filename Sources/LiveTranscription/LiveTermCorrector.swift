import AppKit

/// Respells names and jargon the on-device transcriber mishears ("Alisse" → "Alice"), after
/// the fact. Pure: terms in, text out.
///
/// Each run of 1–3 words is compared with every term through a simple French phonetic key
/// (Levenshtein similarity ≥ `threshold`); longer runs first, so a name split in two
/// ("chez valier") is caught whole. Conservative on purpose: a word the lexicon knows (as written,
/// so "Laurence" never becomes "Laurent", or lowercased) is never rewritten, nor a run made only of
/// such words; a run led by a common word yields to the run after it unless it scores higher ("ou
/// Le Roy" keeps "ou"); a word already spelled like a term is left alone, and terms made only of
/// common words are dropped. The phonetic key is French: the caller only corrects French. Measured on 45 real meetings: name
/// recall 0.67 → 0.76, at the cost of more false positives.
struct LiveTermCorrector {
    private struct Term {
        let text: String
        let folded: String
        let key: String
    }

    private struct Match {
        let term: Term
        let count: Int
        let score: Double
    }

    // ponytail: unbounded, a few thousand short keys per meeting; cap it if sessions ever run for days.
    /// Best match per run of up to 3 words (as written): a volatile result repeats the words of
    /// the previous one, so each is matched once per session.
    private final class Cache {
        var matches: [String: Match?] = [:]
    }

    private let terms: [Term]
    private let threshold: Double
    private let isCommonWord: @MainActor (String) -> Bool
    private let cache = Cache()

    /// - Parameter isCommonWord: Whether a word belongs to the language as written (see `spellCheckerLexicon`).
    @MainActor
    init(terms: [String], threshold: Double = 0.8, isCommonWord: @escaping @MainActor (String) -> Bool) {
        var seen = Set<String>()
        self.terms = terms.compactMap { text in
            let folded = Self.fold(text)
            let words = Self.wordRanges(in: text).map { text[$0].lowercased() }
            guard folded.count >= 4, !words.allSatisfy({ isCommonWord($0) }), seen.insert(folded).inserted else {
                return nil
            }
            return Term(text: text, folded: folded, key: Self.phoneticKey(folded))
        }
        self.threshold = threshold
        self.isCommonWord = isCommonWord
    }

    /// The default lexicon: the system spell checker in `language` ("fr").
    @MainActor
    static func spellCheckerLexicon(language: String) -> @MainActor (String) -> Bool {
        let checker = NSSpellChecker.shared
        return { word in
            checker.checkSpelling(
                of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
            ).location == NSNotFound
        }
    }

    @MainActor
    func correct(_ text: String) -> String {
        guard !terms.isEmpty else { return text }
        let words = Self.wordRanges(in: text)
        var result = ""
        var cursor = text.startIndex
        var index = 0
        while index < words.count {
            guard let found = cachedMatch(at: index, words: words, in: text),
                // "ou Le Roy": a run led by a common word yields to the run after it unless it scores higher.
                found.count == 1 || !isKnown(text[words[index]])
                    || found.score > cachedMatch(at: index + 1, words: words, in: text)?.score ?? 0
            else {
                index += 1
                continue
            }
            let count = found.count
            let range = words[index].lowerBound..<words[index + count - 1].upperBound
            result += text[cursor..<range.lowerBound]
            result += Self.cased(found.term.text, like: text[range])
            cursor = range.upperBound
            index += count
        }
        return result + text[cursor...]
    }

    // MARK: - Matching

    @MainActor
    private func cachedMatch(at index: Int, words: [Range<String.Index>], in text: String) -> Match? {
        guard index < words.count else { return nil }
        // The run's words with what separates them: all `match` reads.
        let key = String(text[words[index].lowerBound..<words[min(index + 2, words.count - 1)].upperBound])
        if let cached = cache.matches[key] { return cached }
        let found = match(at: index, words: words, in: text)
        cache.matches[key] = found
        return found
    }

    /// Known to the lexicon as written ("Laurence", a name) or lowercased ("Tomate" at a sentence start).
    @MainActor
    private func isKnown(_ word: Substring) -> Bool {
        isCommonWord(String(word)) || isCommonWord(word.lowercased())
    }

    @MainActor
    private func match(at index: Int, words: [Range<String.Index>], in text: String) -> Match? {
        var folded: [String] = []
        for offset in 0..<min(3, words.count - index) {
            // A run only spans words separated by spaces or hyphens, never punctuation.
            if offset > 0,
                !text[words[index + offset - 1].upperBound..<words[index + offset].lowerBound]
                    .allSatisfy({ $0.isWhitespace || $0 == "-" })
            {
                break
            }
            let word = Self.fold(String(text[words[index + offset]]))
            // A word already spelled like a term stays, and no longer run swallows it.
            if terms.contains(where: { $0.folded == word }) { break }
            folded.append(word)
        }

        // The best-scoring run wins, the longer one on a tie: "gaspar et" must not beat "gaspar".
        var best: Match?
        var bestScore = 0.0
        for count in stride(from: folded.count, through: 1, by: -1) {
            let joined = folded[0..<count].joined()
            let key = Self.phoneticKey(joined)
            var candidate: (term: Term, score: Double)?
            for term in terms {
                let score: Double
                if joined == term.folded {
                    score = 1
                } else {
                    guard !term.key.isEmpty, abs(key.count - term.key.count) <= 2 else { continue }
                    score = Self.similarity(key, term.key)
                }
                if score >= threshold, score > max(candidate?.score ?? 0, bestScore) {
                    candidate = (term, score)
                }
            }
            // The lexicon (a spell checker) is only asked about runs that would be rewritten.
            guard let candidate,
                !(index..<index + count).allSatisfy({ isKnown(text[words[$0]]) })
            else { continue }
            best = Match(term: candidate.term, count: count, score: candidate.score)
            bestScore = candidate.score
        }
        return best
    }

    /// A lowercase term at a capitalized spot (sentence start) takes the capital.
    private static func cased(_ term: String, like original: Substring) -> String {
        guard let first = term.first, first.isLowercase, original.first?.isUppercase == true else { return term }
        return first.uppercased() + term.dropFirst()
    }

    // MARK: - Text helpers (shared with `LiveMentionDetector`)

    /// Runs of letters and digits; apostrophes, hyphens and punctuation separate words.
    static func wordRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        for index in text.indices {
            let isWordCharacter = text[index].isLetter || text[index].isNumber
            if isWordCharacter, start == nil { start = index }
            if !isWordCharacter, let begin = start {
                ranges.append(begin..<index)
                start = nil
            }
        }
        if let start { ranges.append(start..<text.endIndex) }
        return ranges
    }

    /// Lowercased, accents dropped, letters and digits only.
    static func fold(_ text: String) -> String {
        String(
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
                .filter { $0.isLetter || $0.isNumber })
    }

    /// A rough French phonetic key of a folded string (what was measured: `ph` → f, `qu` → k, silent
    /// h, nasal vowels merged, doubled letters collapsed, a silent final e/s/t/d/x dropped).
    static func phoneticKey(_ folded: String) -> String {
        let rules = [
            ("ph", "f"), ("qu", "k"), ("gu", "g"), ("ck", "k"), ("th", "t"), ("h", ""), ("y", "i"), ("eau", "o"),
            ("au", "o"), ("ai", "e"), ("ei", "e"), ("ou", "u"), ("oi", "wa"), ("en", "an"), ("em", "an"),
            ("am", "an"), ("w", "v"), ("z", "s"), ("x", "ks"),
        ]
        var key = rules.reduce(folded) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        key = key.replacing(/c(?=[ei])/, with: "s").replacingOccurrences(of: "c", with: "k")
        key = key.reduce(into: "") { result, character in
            if result.last != character { result.append(character) }
        }
        if let last = key.last, "estdx".contains(last) { key.removeLast() }
        return key
    }

    /// 1 − Levenshtein distance / longer length.
    static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let (a, b) = (Array(lhs), Array(rhs))
        let longest = max(a.count, b.count)
        guard longest > 0 else { return 1 }
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (x == y ? 0 : 1))
                diagonal = above
            }
        }
        return 1 - Double(row[b.count]) / Double(longest)
    }
}
