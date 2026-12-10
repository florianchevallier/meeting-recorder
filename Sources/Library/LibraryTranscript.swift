import Foundation

/// One speaker turn as the Library shows it: consecutive turns of the same speaker merged.
struct LibraryTurn: Identifiable, Equatable, Sendable {
    let id: Int
    /// Display name; nil for text that names no speaker.
    let speaker: String?
    /// Order in which the speaker first spoke (0-based): picks a stable color.
    let speakerIndex: Int
    /// Seconds into the recording; nil when the source has no time.
    let start: TimeInterval?
    let text: String
    /// `text` folded (case, accents) once, for search.
    let folded: String
}

/// Turns of a recording from its sidecars: `.transcript.json` first, else the `.txt`, and the
/// `.live.md`. Parsing is pure; `load` reads the files (call off the main actor).
enum LibraryTranscript {

    private struct Raw {
        let speaker: String?
        let start: TimeInterval?
        var text: String
    }

    static func load(_ entry: LibraryEntry) -> (transcript: [LibraryTurn], live: [LibraryTurn]) {
        let json = (try? TranscriptFiles.load(for: entry.audio)).map { turns($0.transcript, names: $0.names) }
        return (
            json ?? entry.transcript.map(turns(fromText:)) ?? [],
            entry.live.map(turns(fromLiveMarkdown:)) ?? []
        )
    }

    /// WhisperX turns, named like the `.txt` (`TranscriptRenderer.render`).
    static func turns(_ transcript: Transcript, names: [String: String]) -> [LibraryTurn] {
        grouped(
            TranscriptRenderer.turns(in: transcript).map { turn in
                Raw(speaker: name(of: turn.speaker, in: transcript, names: names), start: turn.start, text: turn.text)
            })
    }

    /// Name shown for a diarized speaker id: its chosen name, else "Speaker N".
    static func name(of speaker: String?, in transcript: Transcript, names: [String: String]) -> String {
        let order = transcript.speakers
        let index = speaker.flatMap { order.firstIndex(of: $0) } ?? order.count
        return speaker.flatMap { names[$0] } ?? L10n.transcriptUnknownSpeaker(index + 1)
    }

    /// The user's name in the event: their turns take the "me" color.
    static func selfName(in event: CalendarEvent?) -> String? {
        event?.expectedParticipants.first(where: \.isCurrentUser)?.displayName
    }

    /// `[mm:ss] Name: text` lines of a rendered `.txt`; the header before the first turn is skipped.
    static func turns(fromText text: String) -> [LibraryTurn] {
        parse(text, open: "[", separator: ": ")
    }

    /// `**[mm:ss] Name** — text` paragraphs of a `.live.md`.
    static func turns(fromLiveMarkdown text: String) -> [LibraryTurn] {
        parse(text, open: "**[", separator: "** — ")
    }

    /// `mm:ss` or `h:mm:ss` → seconds.
    static func seconds(_ stamp: some StringProtocol) -> TimeInterval? {
        let parts = stamp.split(separator: ":").map { Int($0) }
        guard (2...3).contains(parts.count), !parts.contains(nil) else { return nil }
        return TimeInterval(parts.compactMap(\.self).reduce(0) { $0 * 60 + $1 })
    }

    /// Ids of the turns containing any of the (already folded) `words`.
    static func matches(_ turns: [LibraryTurn], words: [String]) -> [Int] {
        turns.filter { turn in words.contains { turn.folded.contains($0) } }.map(\.id)
    }

    /// The turns as shown, for the clipboard (`.transcript.json` without its `.txt`).
    static func plainText(_ turns: [LibraryTurn]) -> String {
        turns.map { "[\(TranscriptRenderer.timestamp($0.start ?? 0))] \($0.speaker ?? ""): \($0.text)" }
            .joined(separator: "\n\n")
    }

    // MARK: - Helpers

    private static func parse(_ text: String, open: String, separator: String) -> [LibraryTurn] {
        var raw: [Raw] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix(open), let close = line.range(of: "] "),
                let start = seconds(line[line.index(line.startIndex, offsetBy: open.count)..<close.lowerBound]),
                let split = line[close.upperBound...].range(of: separator)
            {
                raw.append(
                    Raw(
                        speaker: String(line[close.upperBound..<split.lowerBound]), start: start,
                        text: String(line[split.upperBound...])))
            } else if !raw.isEmpty {
                // A wrapped line belongs to the turn above it.
                raw[raw.count - 1].text += " " + line
            }
        }
        return grouped(raw)
    }

    private static func grouped(_ raw: [Raw]) -> [LibraryTurn] {
        var merged: [Raw] = []
        for item in raw {
            if let last = merged.last, item.speaker != nil, item.speaker == last.speaker {
                merged[merged.count - 1].text += " " + item.text
            } else {
                merged.append(item)
            }
        }
        var speakers: [String] = []
        return merged.enumerated().map { id, item in
            if let name = item.speaker, !speakers.contains(name) { speakers.append(name) }
            return LibraryTurn(
                id: id, speaker: item.speaker,
                speakerIndex: item.speaker.flatMap { speakers.firstIndex(of: $0) } ?? 0,
                start: item.start, text: item.text, folded: RecordingLibrary.fold(item.text))
        }
    }
}
