import Foundation

/// Spots the user's name in what the others say ("Them" only, volatile text included, before any
/// term correction so a respelling can't raise a false alert), for the
/// "someone said your name" alert. Pure: one alert per mention, then quiet for `cooldown`
/// seconds of recording time (the volatile results and the final of one utterance repeat it).
struct LiveMentionDetector {
    /// Each name variant as written and as folded words ("Jean Dupont" → ["jean", "dupont"]).
    private let names: [(text: String, words: [String])]
    private let cooldown: TimeInterval
    private var lastAlert: TimeInterval?

    init(names: [String], cooldown: TimeInterval = Constants.Live.mentionCooldown) {
        self.names = names.map { ($0, Self.foldedWords($0)) }.filter { !$0.words.isEmpty }
        self.cooldown = cooldown
    }

    /// The user's name (the event's `isCurrentUser` participant, else the Mac account's full name),
    /// its first and last words alone, and the nicknames from the settings (comma-separated, as
    /// typed). A directory name loses its "(Company)" and commas ("Dupont, Jean (Acme)"); a word alone
    /// is kept only with 3 letters or more and when the lexicon doesn't know it lowercased ("Le", "Pierre").
    @MainActor
    static func names(
        event: CalendarEvent?, fullUserName: String, nicknames: String, isCommonWord: @MainActor (String) -> Bool
    ) -> [String] {
        let participants = [event?.organizer].compactMap(\.self) + (event?.attendees ?? [])
        let fullName = TranscriptionHints.personName(participants.first(where: \.isCurrentUser)?.name ?? fullUserName)
        let allWords = fullName.split(whereSeparator: \.isWhitespace).map(String.init)
        let words = allWords.filter { LiveTermCorrector.fold($0).count >= 3 && !isCommonWord($0.lowercased()) }
        let others = nicknames.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        var seen = Set<String>()
        return ((allWords.count > 1 ? [fullName] : []) + [words.first, words.last].compactMap(\.self) + others)
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// The name `update` says (whole words) when it comes from the others, else nil.
    func mention(in update: LiveTranscriptUpdate) -> String? {
        guard update.speaker == .them else { return nil }
        let words = Self.foldedWords(update.text)
        return names.first { name in
            words.count >= name.words.count
                && (0...(words.count - name.words.count)).contains {
                    Array(words[$0..<$0 + name.words.count]) == name.words
                }
        }?.text
    }

    /// Whether `term` shares a word with one of the names: a respelling must never produce the user's name.
    func isUserName(_ term: String) -> Bool {
        let nameWords = Set(names.flatMap(\.words))
        return Self.foldedWords(term).contains(where: nameWords.contains)
    }

    private static func foldedWords(_ text: String) -> [String] {
        LiveTermCorrector.wordRanges(in: text).map { LiveTermCorrector.fold(String(text[$0])) }
    }

    /// Whether a mention at `start` (recording time) deserves an alert; records it if so.
    mutating func shouldAlert(at start: TimeInterval) -> Bool {
        if let lastAlert, abs(start - lastAlert) < cooldown { return false }
        lastAlert = start
        return true
    }
}
