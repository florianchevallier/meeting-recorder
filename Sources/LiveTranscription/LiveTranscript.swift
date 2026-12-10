import Foundation

/// Who is speaking: the microphone is "me", the system tap is everyone else.
enum LiveSpeaker: String, CaseIterable, Sendable {
    case me
    case them

    var label: String {
        switch self {
        case .me: return L10n.liveSpeakerMe
        case .them: return L10n.liveSpeakerThem
        }
    }
}

/// One result from a speech transcriber, in recording time (seconds).
struct LiveTranscriptUpdate: Equatable, Sendable {
    let speaker: LiveSpeaker
    let text: String
    let start: TimeInterval
    let isFinal: Bool
}

/// When the live panel keeps following the newest line. Pure and testable.
enum LiveFollowTail {
    struct Metrics: Equatable {
        var offset: CGFloat
        var contentHeight: CGFloat
        var containerHeight: CGFloat
    }

    /// Back on at the bottom (24 pt slack); off only when the user moves up: a trackpad gesture,
    /// or (a wheel emits no scroll phase) an upward move while neither the text nor the window
    /// changed size. A volatile replaced by a shorter final, or a resize, never stops following.
    static func following(_ current: Bool, from old: Metrics, to new: Metrics, userScrolling: Bool) -> Bool {
        if new.offset + new.containerHeight >= new.contentHeight - 24 { return true }
        let sameSize = old.contentHeight == new.contentHeight && old.containerHeight == new.containerHeight
        return new.offset < old.offset - 1 && (userScrolling || sameSize) ? false : current
    }
}

/// The live transcript as shown in the panel. Pure and testable.
///
/// Apple's `SpeechTranscriber` sends volatile results (the current guess for the
/// utterance in progress, each one replacing the previous) and then one final
/// result for that stretch of audio. So each speaker has at most one volatile
/// segment, and a final result replaces it.
struct LiveTranscript: Equatable, Sendable {

    struct Segment: Identifiable, Equatable, Sendable {
        let id: Int
        let speaker: LiveSpeaker
        let start: TimeInterval
        var text: String
        var isFinal: Bool
    }

    /// Chronological by start time; volatile segments included.
    private(set) var segments: [Segment] = []
    private var nextID = 0

    var isEmpty: Bool { segments.isEmpty }

    mutating func apply(_ update: LiveTranscriptUpdate) {
        let text = update.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The utterance keeps its id from first volatile to final, so the panel animates it in place.
        let replaced = segments.first { $0.speaker == update.speaker && !$0.isFinal }?.id
        segments.removeAll { $0.speaker == update.speaker && !$0.isFinal }
        guard !text.isEmpty else { return }
        let id = replaced ?? nextID
        if replaced == nil { nextID += 1 }
        let segment = Segment(id: id, speaker: update.speaker, start: update.start, text: text, isFinal: update.isFinal)
        let index = segments.lastIndex { $0.start <= update.start }.map { $0 + 1 } ?? 0
        segments.insert(segment, at: index)
    }

    /// Whether the segment at `index` starts a speaker turn (the panel labels only those).
    func startsTurn(at index: Int) -> Bool {
        index == 0 || segments[index - 1].speaker != segments[index].speaker
    }

    /// Markdown for one segment, e.g. `**[01:05] Moi** — Bonjour à tous.`
    static func markdownLine(for segment: Segment) -> String {
        "**[\(timestamp(segment.start))] \(segment.speaker.label)** — \(segment.text)"
    }

    /// Final segments only, one paragraph each (what the `.live.md` file holds).
    var markdown: String {
        segments.filter(\.isFinal).map(Self.markdownLine).joined(separator: "\n\n")
    }

    /// Plain text for the clipboard: every final segment (`lastMinutes == nil`) or those that
    /// started within the last N minutes of speech (relative to the latest final segment).
    func plainText(lastMinutes: Int? = nil) -> String {
        let finals = segments.filter(\.isFinal)
        let latest = finals.map(\.start).max() ?? 0
        let cutoff = lastMinutes.map { latest - TimeInterval($0 * 60) } ?? -.infinity
        return finals.filter { $0.start >= cutoff }
            .map { "[\(Self.timestamp($0.start))] \($0.speaker.label) : \($0.text)" }
            .joined(separator: "\n")
    }

    static func timestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%02d:%02d", minutes, secs)
    }
}
