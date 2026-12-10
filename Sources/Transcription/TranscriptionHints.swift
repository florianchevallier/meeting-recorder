import Foundation

/// What the calendar tells WhisperX about a recording: how many people may
/// speak, and the words it should expect (title, participant names, glossary).
struct TranscriptionHints: Sendable, Equatable {
    var minSpeakers: Int?
    var maxSpeakers: Int?
    var initialPrompt: String?

    /// Whisper only reads the last ~224 tokens of its prompt.
    static let maxPromptLength = 400

    /// - Parameters:
    ///   - event: The meeting the recording belongs to, if known.
    ///   - glossary: Free-form vocabulary from the settings.
    ///   - maxSpeakers: Upper bound from the settings, used without an event.
    ///   - packTerms: Terms of the selected vocabulary packs; last, so the cut drops them first.
    static func make(
        event: CalendarEvent?, glossary: String, maxSpeakers: Int, packTerms: [String] = []
    ) -> TranscriptionHints {
        // The invitee count is an upper bound, not a head count: some people never speak.
        let upperBound = event?.expectedSpeakerCount ?? maxSpeakers
        let clamped = min(max(upperBound, 1), Constants.Transcription.maxSpeakers)

        let names = (event?.expectedParticipants ?? []).compactMap(\.name)
        let prompt = sanitizedPrompt(
            uncutPrompt(title: event?.title, names: names, glossary: glossary, packTerms: packTerms))

        return TranscriptionHints(
            minSpeakers: event?.expectedSpeakerCount == nil ? nil : 1,
            maxSpeakers: clamped,
            initialPrompt: prompt.isEmpty ? nil : prompt
        )
    }

    /// Title, names, glossary and pack terms, sanitized, before the `maxPromptLength` cut
    /// (Settings shows its length against the limit).
    static func uncutPrompt(
        title: String? = nil, names: [String] = [], glossary: String, packTerms: [String]
    ) -> String {
        [
            title ?? "", names.filter { !$0.isEmpty }.joined(separator: ", "), glossary,
            packTerms.joined(separator: ", "),
        ]
        .map { sanitized($0) }
        .filter { !$0.isEmpty }
        .joined(separator: ". ")
    }

    /// Words the live transcript should spell right (`LiveTermCorrector`): each word of the other
    /// participants' names (`personName`; the user's own is left out, a respelling must never
    /// produce it), the title's capitalized words, glossary entries (comma, semicolon or line
    /// separated) and pack terms, without duplicates.
    static func terms(event: CalendarEvent?, glossary: String, packTerms: [String]) -> [String] {
        let isSeparator: (Character) -> Bool = { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "'" }
        let names = (event?.expectedParticipants ?? []).filter { !$0.isCurrentUser }.compactMap(\.name)
            .flatMap { personName($0).split(whereSeparator: isSeparator) }
        let title = (event?.title ?? "").split(whereSeparator: isSeparator).filter { $0.first?.isUppercase == true }
        let entries = glossary.split(whereSeparator: { ",;\n".contains($0) })
        var seen = Set<String>()
        return (names.map(String.init) + title.map(String.init) + entries.map(String.init) + packTerms)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// A directory name without its "(Company)" parts and commas: "Dupont, Jean (Acme)" → "Dupont Jean".
    static func personName(_ name: String) -> String {
        name.replacing(/\([^)]*\)/, with: " ").replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Drops control characters and the characters a shell would interpret
    /// (the server no longer uses a shell, but older deployments did), and
    /// collapses whitespace.
    static func sanitized(_ text: String) -> String {
        let forbidden = CharacterSet(charactersIn: "\"`$\\").union(.controlCharacters)
        let cleaned = String(text.unicodeScalars.map { forbidden.contains($0) ? " " : Character($0) })
        return cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Cut at a word boundary under `maxPromptLength`.
    private static func sanitizedPrompt(_ prompt: String) -> String {
        guard prompt.count > maxPromptLength else { return prompt }
        let head = prompt.prefix(maxPromptLength)
        guard let lastSpace = head.lastIndex(of: " ") else { return String(head) }
        return String(head[..<lastSpace])
    }
}
