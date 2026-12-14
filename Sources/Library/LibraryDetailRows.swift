import AppKit
import SwiftUI

/// The recording's secondary actions: in the detail's "…" menu and the list's context menu.
struct LibraryActions: View {
    let entry: LibraryEntry
    let player: LibraryPlayer
    let hasSpeakers: Bool
    let isBusy: Bool
    let onRequest: (LibraryDetail.Request) -> Void

    var body: some View {
        let isCurrent = player.url == entry.audio && player.isPlaying
        Button(isCurrent ? L10n.libraryPause : L10n.libraryPlay, systemImage: isCurrent ? "pause" : "play") {
            if isCurrent {
                player.pause()
            } else {
                // Through the detail, so a row's context menu selects that recording first.
                onRequest(.play)
            }
        }
        Button(L10n.calendarShowInFinder, systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([entry.audio])
        }
        Divider()
        Button(L10n.libraryRename, systemImage: "pencil") { onRequest(.rename) }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(isBusy)
        Button(L10n.libraryLinkEvent, systemImage: "calendar.badge.clock") { onRequest(.link) }
            .disabled(isBusy)
        Button(
            entry.state.pinned ? L10n.libraryUnpin : L10n.libraryPin,
            systemImage: entry.state.pinned ? "pin.slash" : "pin"
        ) { onRequest(.pin) }
        .disabled(isBusy)
        Button(L10n.libraryClientAction, systemImage: "building.2") { onRequest(.client) }
            .disabled(isBusy)
        if hasSpeakers {
            Button(L10n.calendarEditSpeakers, systemImage: "person.crop.circle.badge.questionmark") {
                onRequest(.speakers)
            }
            .disabled(isBusy)
        }
    }
}

/// Durations of the Library ("42 min", "1 h 5 min") and titles.
/// "Transcribe Again" in a language: the recording's own is checked; the one picked is kept for it.
struct RetranscribeMenu: View {
    let entry: LibraryEntry
    let transcription: TranscriptionCoordinator
    let save: (LibraryState) -> Void

    var body: some View {
        let current = RecordingLanguage.resolve(
            chosen: entry.state.language, title: entry.event?.title, fallback: transcription.defaultLanguage)
        Menu(L10n.calendarRetranscribe, systemImage: "arrow.clockwise") {
            ForEach(RecordingLanguage.supported, id: \.self) { code in
                Button {
                    var state = entry.state
                    state.language = code
                    save(state)
                    transcription.enqueue(entry.audio)
                } label: {
                    if code == current {
                        Label(RecordingLanguage.name(code), systemImage: "checkmark")
                    } else {
                        Text(RecordingLanguage.name(code))
                    }
                }
            }
        }
    }
}

enum LibraryFormat {
    /// "Thursday 10 December at 23:46", with the year only when it isn't this year.
    static func longDate(_ date: Date) -> String {
        let style = Date.FormatStyle().weekday(.wide).day().month(.wide).hour().minute()
        let sameYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(sameYear ? style : style.year())
    }

    /// The title, else "Recording at 23:46" (no event, no title in the filename).
    static func title(_ entry: LibraryEntry) -> String {
        entry.title ?? entry.date.map { L10n.libraryRecordingAt($0.formatted(date: .omitted, time: .shortened)) }
            ?? L10n.calendarUntitledEvent
    }

    static func duration(_ seconds: TimeInterval?) -> String? {
        guard let seconds, seconds >= 1 else { return nil }
        return Duration.seconds(max(seconds, 60)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

extension AttributedString {
    /// `text` with every occurrence of each (folded) word highlighted, readable in dark mode too.
    init(highlighting words: [String], in text: String) {
        self.init(text)
        for word in words {
            var start = startIndex
            while let range = self[start...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                self[range].backgroundColor = Color.accentColor.opacity(0.25)
                start = range.upperBound
            }
        }
    }
}

/// One speaker turn: timestamp (click = play from there), speaker name, text.
struct TurnRow: View {
    /// No red, pink or magenta: red means recording.
    static let palette: [Color] = [.meetyThem, .indigo, .brown, .mint, .cyan, .purple]
    /// Turn text starts this far from the row's leading edge (padding, timestamp column, spacing).
    static let textInset = Theme.Spacing.s + 56 + Theme.Spacing.m
    // Both languages: a file written in French keeps "Moi" after switching the app to English.
    private static let selfNames: Set<String> = ["Moi", "Me", L10n.transcriptSelfSpeaker, L10n.liveSpeakerMe]
    private static let themNames: Set<String> = ["Eux", "Them", L10n.liveSpeakerThem]

    let turn: LibraryTurn
    /// The user's name in the calendar event: their turns take the "me" color too.
    let selfName: String?
    let words: [String]
    /// Start of the next turn: this one is "playing" in [start, end).
    let end: TimeInterval?
    let audio: URL
    let player: LibraryPlayer
    let isCurrentMatch: Bool
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
            Group {
                if let start = turn.start {
                    TimestampButton(start: start) { onSeek(start) }
                } else {
                    Text(verbatim: "")
                }
            }
            .font(.caption.monospacedDigit())
            .frame(width: 56, alignment: .trailing)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if let speaker = turn.speaker {
                    Text(speaker)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Self.color(of: speaker, index: turn.speakerIndex, selfName: selfName))
                }
                Text(AttributedString(highlighting: words, in: turn.text))
                    .font(.body)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(Theme.Spacing.s)
        .background {
            if isCurrentMatch {
                RoundedRectangle(cornerRadius: Theme.Radius.row).fill(Color.accentColor.opacity(0.12))
            } else if let start = turn.start {
                PlayingHighlight(player: player, audio: audio, range: start..<max(start, end ?? .infinity))
            }
        }
    }

    /// "Me" and "Them" like the live panel, the others from a small palette.
    static func color(of speaker: String, index: Int, selfName: String?) -> Color {
        if speaker == selfName || selfNames.contains(speaker) { return .meetyMe }
        if themNames.contains(speaker) { return .meetyThem }
        return palette[index % palette.count]
    }
}

/// `mm:ss` of a turn: secondary, underlined with a link cursor on hover (click = play from there).
private struct TimestampButton: View {
    let start: TimeInterval
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(TranscriptRenderer.timestamp(start), action: action)
            .buttonStyle(.plain)
            .foregroundStyle(isHovered ? .primary : .secondary)
            .underline(isHovered)
            .pointerStyle(.link)
            .onHover { isHovered = $0 }
            .help(L10n.libraryPlayFromHere)
            .accessibilityHint(L10n.libraryPlayFromHere)
    }
}

/// The only view that reads `player.time`, so playback redraws one background per row, not the detail.
private struct PlayingHighlight: View {
    let player: LibraryPlayer
    let audio: URL
    let range: Range<TimeInterval>

    var body: some View {
        if player.url == audio, player.isPlaying || player.time > 0, range.contains(player.time) {
            RoundedRectangle(cornerRadius: Theme.Radius.row).fill(.quaternary)
        }
    }
}

/// The day's calendar meetings, closest first, read when the sheet opens (not at every selection).
/// A sheet, not a popover: reopening a popover from the header crashed on macOS 27.
struct LibraryLinkList: View {
    let entry: LibraryEntry
    let calendar: CalendarMonitor
    let onPick: (CalendarEvent) -> Void
    let onCancel: () -> Void

    @State private var dayEvents: [CalendarEvent] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(L10n.libraryLinkEvent)
                .font(.headline)
                .padding(Theme.Spacing.s)
            if dayEvents.isEmpty {
                Text(L10n.libraryLinkEventNone).foregroundStyle(.secondary).padding(Theme.Spacing.s)
            }
            ForEach(dayEvents) { event in
                Button {
                    onPick(event)
                } label: {
                    Label {
                        Text("\(event.start.formatted(date: .omitted, time: .shortened))  \(event.title)")
                    } icon: {
                        Image(systemName: event.id == entry.event?.id ? "checkmark" : "calendar")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Theme.Spacing.s)
                .padding(.vertical, Theme.Spacing.xs)
            }
            HStack {
                Spacer()
                Button(L10n.libraryCancel, action: onCancel).keyboardShortcut(.cancelAction)
            }
            .padding(Theme.Spacing.s)
        }
        .padding(Theme.Spacing.m)
        .frame(minWidth: 360, alignment: .leading)
        .task { dayEvents = entry.date.map { calendar.events(onDayOf: $0) } ?? [] }
    }
}

/// One recording in the Library list: title, time · duration · participants, search snippet.
struct LibraryRow: View {
    let hit: RecordingLibrary.Hit
    let words: [String]
    let isTranscribing: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(LibraryFormat.title(hit.entry))
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if hit.entry.state.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(L10n.libraryScopePinned)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                    Text(metadata)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if hit.entry.transcript == nil && !isTranscribing {
                        Text(verbatim: "· " + L10n.libraryNotTranscribed)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .lineLimit(1)
                if let snippet = hit.snippet {
                    VStack(alignment: .leading, spacing: 1) {
                        if let label = hit.snippetLabel {
                            Text(label)
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(AttributedString(highlighting: words, in: snippet))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            if isTranscribing {
                ProgressView()
                    .controlSize(.mini)
                    .help(L10n.calendarTranscriptionPending)
                    .accessibilityLabel(L10n.calendarTranscriptionPending)
            }
        }
        .padding(.vertical, 2)
    }

    private var metadata: String {
        [
            hit.entry.date?.formatted(date: .omitted, time: .shortened),
            LibraryFormat.duration(hit.entry.duration),
            hit.entry.participants.isEmpty ? nil : L10n.libraryParticipantCount(hit.entry.participants.count),
        ]
        .compactMap(\.self).joined(separator: " · ")
    }
}
