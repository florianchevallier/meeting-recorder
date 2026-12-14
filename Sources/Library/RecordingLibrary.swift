import AVFoundation
import Foundation

/// One recording with the text of its sidecars, as the Library window shows and searches it.
struct LibraryEntry: Identifiable, Sendable, Equatable {
    var id: URL { audio }
    let audio: URL
    /// Start of the recording, from its filename.
    let date: Date?
    /// Calendar event title, else the title in the filename; nil for untitled recordings.
    let title: String?
    /// Calendar event from `.meeting.json` (participants, edited copies included).
    let event: CalendarEvent?
    /// Rendered WhisperX transcript (`.txt`).
    let transcript: String?
    /// On-device transcript written while recording (`.live.md`).
    let live: String?
    /// Meeting notes (`.notes.md`).
    let notes: String?
    /// Length of the audio, read from its header at load; nil when unreadable.
    let duration: TimeInterval?
    /// Pin and client chosen in the Library (`.library.json`).
    let state: LibraryState
    /// The transcript still shows "Speaker 2"-style names.
    let hasUnnamedSpeakers: Bool
    /// Searchable fields folded (case, accents) once, at load.
    let folded: [RecordingLibrary.Field: String]

    var participants: [String] { event?.expectedParticipants.map(\.displayName) ?? [] }

    init(
        audio: URL, date: Date?, title: String?, event: CalendarEvent?, transcript: String?, live: String?,
        notes: String? = nil, duration: TimeInterval? = nil, state: LibraryState = LibraryState()
    ) {
        self.audio = audio
        self.date = date
        self.title = title
        self.event = event
        self.transcript = transcript
        self.live = live
        self.notes = notes
        self.duration = duration
        self.state = state
        hasUnnamedSpeakers = transcript.map(RecordingLibrary.hasUnnamedSpeakers) ?? false
        // Emails too: searching "acme" finds every meeting with someone from acme.com.
        let participants = event?.expectedParticipants.map { [$0.displayName, $0.email ?? ""].joined(separator: " ") }
            .joined(separator: ", ")
        folded = [.title: title, .participants: participants, .transcript: transcript, .live: live, .notes: notes]
            .compactMapValues { $0.map(RecordingLibrary.fold) }
    }

    /// The same entry with another Library state (pin, client), without reading the disk again.
    func with(_ state: LibraryState) -> LibraryEntry {
        LibraryEntry(
            audio: audio, date: date, title: title, event: event, transcript: transcript, live: live,
            notes: notes, duration: duration, state: state)
    }

    /// The same entry with other notes (`.notes.md` re-read after a write).
    func with(notes: String?) -> LibraryEntry {
        LibraryEntry(
            audio: audio, date: date, title: title, event: event, transcript: transcript, live: live,
            notes: notes, duration: duration, state: state)
    }
}

/// Pure loading and full-text search over the recordings folder. No index: a few
/// hundred text files fit in memory and scan in milliseconds.
/// ponytail: switch to Core Spotlight or SQLite FTS if searching ever lags.
enum RecordingLibrary {

    enum Field: Sendable, Equatable {
        case title, participants, transcript, live, notes
    }

    struct Hit: Identifiable, Sendable, Equatable {
        var id: URL { entry.audio }
        let entry: LibraryEntry
        /// Where the first query word was found (nil for an empty query).
        let field: Field?
        /// Who said the snippet and when: "Claire Martin · 00:18".
        var snippetLabel: String?
        /// Text around the first match in the transcript or live text.
        let snippet: String?
    }

    /// Reads the sidecars of `recordings`, newest first. Blocking I/O: call off the main actor.
    /// `withDuration: false` skips opening every audio file (popover, MCP: no duration shown).
    static func load(_ recordings: [URL], withDuration: Bool = true) -> [LibraryEntry] {
        recordings
            .map { audio in
                let files = RecordingFiles(audio: audio)
                let event = (try? MeetingMetadata.read(forRecording: audio))?.event
                return LibraryEntry(
                    audio: audio,
                    date: CalendarMatcher.recordingDate(fromFilename: audio.lastPathComponent),
                    title: event.map(\.title).flatMap { $0.isEmpty ? nil : $0 }
                        ?? titleFromFilename(audio.lastPathComponent),
                    event: event,
                    transcript: try? String(contentsOf: files.transcriptText, encoding: .utf8),
                    live: try? String(contentsOf: files.liveTranscript, encoding: .utf8),
                    notes: try? String(contentsOf: files.notes, encoding: .utf8),
                    duration: (withDuration ? (try? AVAudioFile(forReading: audio)) : nil).map {
                        Double($0.length) / $0.fileFormat.sampleRate
                    },
                    state: LibraryState.read(for: audio)
                )
            }
            // By start date, not by filename: `meeting_unified_…` (pre-0.6) would sort above every newer name.
            .sorted {
                ($0.date ?? .distantPast, $0.audio.lastPathComponent) > (
                    $1.date ?? .distantPast, $1.audio.lastPathComponent
                )
            }
    }

    /// `meeting_<timestamp>_<title>.m4a` → `<title>`.
    static func titleFromFilename(_ filename: String) -> String? {
        guard
            let body = CalendarMatcher.nameAfterPrefix(
                URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent)
        else { return nil }
        let rest = body.dropFirst(Constants.DateFormat.timestamp.count)
        guard rest.hasPrefix("_") else { return nil }
        let title = rest.dropFirst().trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
    }

    /// Case and diacritic folding used by every Library search.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Entries containing every word of `query` (case and diacritic insensitive)
    /// in their title, participants, transcript, live text or notes. Empty query: everything.
    static func search(_ entries: [LibraryEntry], query: String) -> [Hit] {
        let words = query.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
        guard let first = words.first else {
            return entries.map { Hit(entry: $0, field: nil, snippet: nil) }
        }
        let order: [Field] = [.transcript, .live, .notes, .title, .participants]
        return entries.compactMap { entry in
            let fields = order.compactMap { field in entry.folded[field].map { (field, $0) } }
            guard words.allSatisfy({ word in fields.contains { $0.1.contains(word) } }),
                let field = fields.first(where: { $0.1.contains(first) })?.0
            else { return nil }
            return hit(entry, field: field, word: first)
        }
    }

    /// The snippet comes from the matching speaker turn, so no Markdown or raw `[mm:ss]` shows.
    private static func hit(_ entry: LibraryEntry, field: Field, word: String) -> Hit {
        let text =
            switch field {
            case .transcript: entry.transcript
            case .live: entry.live
            case .notes: entry.notes
            case .title, .participants: String?.none
            }
        guard let text else { return Hit(entry: entry, field: field, snippet: nil) }
        if field == .notes { return Hit(entry: entry, field: field, snippet: snippet(of: text, around: word)) }
        let turns =
            field == .transcript
            ? LibraryTranscript.turns(fromText: text) : LibraryTranscript.turns(fromLiveMarkdown: text)
        guard let turn = turns.first(where: { $0.folded.contains(word) }) else {
            return Hit(entry: entry, field: field, snippet: snippet(of: text, around: word))
        }
        let label = [turn.speaker, turn.start.map(TranscriptRenderer.timestamp)].compactMap(\.self)
        return Hit(
            entry: entry, field: field, snippetLabel: label.isEmpty ? nil : label.joined(separator: " · "),
            snippet: snippet(of: turn.text, around: word))
    }

    /// Section title of a day: "Today", "Yesterday", then "Mon 7 Dec" (year only when not this year).
    static func dayTitle(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return L10n.libraryToday }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(day, inSameDayAs: yesterday)
        {
            return L10n.libraryYesterday
        }
        let style = Date.FormatStyle(calendar: calendar).weekday(.abbreviated).day().month(.abbreviated)
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: now)
        return day.formatted(sameYear ? style : style.year())
    }

    /// About 120 characters around the first match of `word`, on one line, cut between words.
    static func snippet(of text: String, around word: String) -> String? {
        guard let range = text.localizedStandardRange(of: word) else { return nil }
        var start = text.index(range.lowerBound, offsetBy: -50, limitedBy: text.startIndex) ?? text.startIndex
        var end = text.index(range.upperBound, offsetBy: 70, limitedBy: text.endIndex) ?? text.endIndex
        if start > text.startIndex, let space = text[start..<range.lowerBound].firstIndex(where: \.isWhitespace) {
            start = text.index(after: space)
        }
        if end < text.endIndex, let space = text[range.upperBound..<end].lastIndex(where: \.isWhitespace) {
            end = space
        }
        let body = text[start..<end].split(whereSeparator: \.isNewline).joined(separator: " ")
        return (start > text.startIndex ? "…" : "") + body + (end < text.endIndex ? "…" : "")
    }

    // MARK: - Views (sidebar)

    /// True when the `.txt` still has a turn by an unnamed diarized voice ("Speaker 2", "Intervenant 2").
    static func hasUnnamedSpeakers(_ text: String) -> Bool {
        // Both languages: the file keeps the language it was rendered in.
        LibraryTranscript.turns(fromText: text).contains {
            $0.speaker?.wholeMatch(of: /(Speaker|Intervenant) \d+/) != nil
        }
    }

    static func isToProcess(_ entry: LibraryEntry) -> Bool {
        entry.transcript == nil || entry.hasUnnamedSpeakers
    }

    static func matches(
        _ entry: LibraryEntry, _ scope: LibraryScope, userDomain: String?, now: Date, calendar: Calendar
    ) -> Bool {
        switch scope {
        case .all: true
        case .pinned: entry.state.pinned
        case .thisWeek:
            entry.date.map { calendar.dateInterval(of: .weekOfYear, for: now)?.contains($0) == true } ?? false
        case .toProcess: isToProcess(entry)
        case .openActions: !openActions(of: entry).isEmpty
        case .client(let name): client(of: entry, userDomain: userDomain) == name
        case .series(let key): seriesKey(of: entry) == key
        }
    }

    static func filter(
        _ entries: [LibraryEntry], _ scope: LibraryScope, now: Date = .now, calendar: Calendar = .current
    ) -> [LibraryEntry] {
        let domain = userDomain(entries)
        return entries.filter { matches($0, scope, userDomain: domain, now: now, calendar: calendar) }
    }

    /// The user's email domain, from the first `isCurrentUser` participant of the whole Library: an
    /// event without the user (a forwarded invite) must not make colleagues a client.
    static func userDomain(_ entries: [LibraryEntry]) -> String? {
        entries.lazy.compactMap { $0.event?.expectedParticipants.first(where: \.isCurrentUser) }
            .compactMap(domain).first
    }

    private static func domain(_ participant: Participant) -> String? {
        participant.email.flatMap { $0.split(separator: "@").last.map { $0.lowercased() } }
    }

    /// Webmail domains say nothing about the company.
    static let publicDomains: Set<String> = [
        "gmail.com", "googlemail.com", "outlook.com", "outlook.fr", "hotmail.com", "hotmail.fr", "live.com",
        "live.fr", "msn.com", "icloud.com", "me.com", "mac.com", "yahoo.com", "yahoo.fr", "orange.fr", "free.fr",
        "wanadoo.fr", "sfr.fr", "laposte.net", "proton.me", "protonmail.com", "gmx.fr", "gmx.com",
    ]

    /// The client set in `.library.json`, else the most frequent participant email domain that is
    /// neither the user's (`userDomain`, else this event's `isCurrentUser`) nor a webmail one.
    static func client(of entry: LibraryEntry, userDomain: String?) -> String? {
        if let client = entry.state.client { return client }
        let participants = entry.event?.expectedParticipants ?? []
        let own = userDomain ?? participants.first(where: \.isCurrentUser).flatMap(domain)
        let external = participants.compactMap(domain).filter { $0 != own && !publicDomains.contains($0) }
        let counts = Dictionary(external.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    /// Occurrences of one recurring event share the part of `event.id` before "@"
    /// (`calendarItemIdentifier`); without an event, the folded title groups them.
    static func seriesKey(of entry: LibraryEntry) -> String? {
        if let id = entry.event?.id, let at = id.firstIndex(of: "@") { return String(id[..<at]) }
        return entry.title.map { fold($0).split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    }

    /// Clients of the sidebar, sorted by name.
    static func clients(_ entries: [LibraryEntry]) -> [String] {
        let domain = userDomain(entries)
        return Set(entries.compactMap { client(of: $0, userDomain: domain) }).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    /// Series of recordings started on at least two different dates, titled after their newest one (`entries` are newest first).
    static func series(_ entries: [LibraryEntry]) -> [(key: String, title: String)] {
        let grouped = Dictionary(grouping: entries.filter { $0.title != nil }) { seriesKey(of: $0) ?? "" }
        return grouped.compactMap { key, group in
            // Two files of the same start (a split recording) aren't a series yet.
            guard !key.isEmpty, Set(group.compactMap(\.date)).count >= 2, let title = group.first?.title else {
                return nil
            }
            return (key: key, title: title)
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: - Notes actions

    /// Unchecked `- [ ]` items of the entry's notes.
    static func openActions(of entry: LibraryEntry) -> [NoteTask] {
        entry.notes.map { LibraryNotes.tasks(in: $0).filter { !$0.done } } ?? []
    }

    /// Every open action of `entries`, with the recording it comes from (entries' order kept).
    static func openActions(_ entries: [LibraryEntry]) -> [(entry: LibraryEntry, task: NoteTask)] {
        entries.flatMap { entry in openActions(of: entry).map { (entry: entry, task: $0) } }
    }

    /// The last recording of the same series as `event` (else of the same client) started before it,
    /// with the actions still open across that series or client. Nil when the meeting is new.
    static func lastTime(before event: CalendarEvent, in entries: [LibraryEntry]) -> LastTime? {
        let cutoff = event.start.addingTimeInterval(-Constants.Calendar.earlyStartTolerance)
        let earlier = entries.filter { $0.date.map { $0 < cutoff } ?? false }
        // The event as an entry, so it gets the same series key and client as a recording of it.
        let upcoming = LibraryEntry(
            audio: URL(fileURLWithPath: "/"), date: event.start, title: event.title.isEmpty ? nil : event.title,
            event: event, transcript: nil, live: nil)
        let domain = userDomain(entries)
        var group: [LibraryEntry] = []
        if let key = seriesKey(of: upcoming) { group = earlier.filter { seriesKey(of: $0) == key } }
        if group.isEmpty, let client = client(of: upcoming, userDomain: domain) {
            group = earlier.filter { self.client(of: $0, userDomain: domain) == client }
        }
        guard let last = group.max(by: { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }), let date = last.date
        else { return nil }
        return LastTime(audio: last.audio, date: date, openActions: openActions(group).count)
    }
}

/// "Last time: <date> · N open actions" under an upcoming meeting of the popover.
struct LastTime: Equatable, Sendable {
    let audio: URL
    let date: Date
    let openActions: Int
}

/// A view of the Library's sidebar.
enum LibraryScope: Hashable, Sendable {
    case all, pinned, thisWeek, toProcess, openActions
    case client(String)
    case series(String)
}

/// What the user set on a recording in the Library: `<rec>.library.json`.
struct LibraryState: Codable, Sendable, Equatable {
    var pinned = false
    /// Overrides the client guessed from the participants; nil = guessed.
    var client: String?
    /// Language spoken, picked in the live panel or the Library; nil = guessed (`RecordingLanguage`).
    var language: String?

    static func read(for audio: URL) -> LibraryState {
        (try? JSONDecoder().decode(Self.self, from: Data(contentsOf: RecordingFiles(audio: audio).libraryState)))
            ?? LibraryState()
    }

    /// The default state removes the file: no sidecar for recordings never touched.
    func write(for audio: URL) throws {
        let url = RecordingFiles(audio: audio).libraryState
        if self == LibraryState() {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        } else {
            try JSONEncoder().encode(self).write(to: url, options: .atomic)
        }
    }
}
