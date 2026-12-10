import AppKit
import SwiftUI

/// Today's meetings in the popover. The agenda is recomputed from the
/// monitor's snapshot once a minute (upcoming → past, "in N min"); the
/// calendar itself is only re-read on events (see `CalendarMonitor`).
struct CalendarMenuSection: View {
    let calendar: CalendarMonitor
    let permissionMonitor: PermissionMonitor
    let settings: SettingsStore
    let transcription: TranscriptionCoordinator
    /// The meeting the now row already shows at a given time (see `CalendarAgenda`'s `hiding`).
    let hiddenEvent: (Date) -> (id: String, isRecording: Bool)?
    let onEditSpeakers: (URL) -> Void
    /// Opens the Library on the recording; `true` also starts playing it.
    let onOpenInLibrary: (URL, Bool) -> Void

    /// Every recording with its sidecars, for "Last time" under upcoming meetings.
    @State private var library: [LibraryEntry] = []

    var body: some View {
        if settings.calendarEnabled {
            content
                .padding(.horizontal, Theme.Spacing.xs)
                // A finished job writes the .txt: re-read the sidecars the rows show.
                .onChange(of: transcription.current) { calendar.refresh() }
                .task(id: calendar.recordings) {
                    let recordings = calendar.recordings
                    // Sidecars only, no audio header. ponytail: notes saved by MCP show up with the next
                    // recording or relaunch; re-key on popover opening if that turns out to matter.
                    let loaded = await Task.detached { RecordingLibrary.load(recordings, withDuration: false) }.value
                    guard !Task.isCancelled else { return }
                    library = loaded
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch permissionMonitor.calendar {
        case .granted:
            TimelineView(.everyMinute) { context in
                AgendaList(
                    agenda: calendar.agenda(at: context.date, hiding: hiddenEvent(context.date)),
                    now: context.date,
                    lastTime: { RecordingLibrary.lastTime(before: $0, in: library) },
                    actions: RecordingActions(
                        canTranscribe: !settings.apiBaseURL.isEmpty,
                        isPending: transcription.isPending,
                        isTranscribing: { transcription.current == $0 },
                        transcribe: transcription.enqueue,
                        editSpeakers: onEditSpeakers,
                        openInLibrary: onOpenInLibrary
                    )
                )
            }
        case .denied:
            ConnectRow { permissionMonitor.openSystemSettings(for: .calendar) }
        case .notDetermined, .unknownUntilFirstUse:
            ConnectRow { Task { await permissionMonitor.requestCalendar() } }
        }
    }
}

// MARK: - Connect

private struct ConnectRow: View {
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button(action: action) {
                Label(L10n.calendarConnect, systemImage: "calendar.badge.plus")
                    .font(.callout)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            Text(L10n.calendarConnectReason)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: Constants.UI.menuAgendaRowHeight, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.s)
    }
}

// MARK: - Agenda

/// What a past meeting row can do with its recording.
private struct RecordingActions {
    let canTranscribe: Bool
    let isPending: (URL) -> Bool
    /// Being transcribed now (queued ones are pending, not running).
    let isTranscribing: (URL) -> Bool
    let transcribe: (URL) -> Void
    let editSpeakers: (URL) -> Void
    let openInLibrary: (URL, Bool) -> Void
}

private struct AgendaList: View {
    let agenda: CalendarAgenda
    let now: Date
    let lastTime: (CalendarEvent) -> LastTime?
    let actions: RecordingActions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: L10n.calendarSectionTitle)

            if agenda.upcoming.isEmpty {
                Text(agenda.hidesEntry ? L10n.calendarEmptyOther : L10n.calendarEmpty)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: Constants.UI.menuAgendaRowHeight)
                    .padding(.horizontal, Theme.Spacing.s)
            }
            ForEach(agenda.upcoming) { entry in
                EventRow(
                    entry: entry, now: now, isPast: false, lastTime: lastTime(entry.event), recordingActions: actions)
            }

            if !agenda.past.isEmpty {
                SectionTitle(title: L10n.calendarPastTitle)
                    .padding(.top, Theme.Spacing.s)
                ForEach(agenda.past) { entry in
                    EventRow(entry: entry, now: now, isPast: true, lastTime: nil, recordingActions: actions)
                }
            }
        }
    }
}

private struct SectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xs)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One meeting: time, title, one visible action (Join ahead, Play after); the others on hover
/// and in the context menu.
private struct EventRow: View {
    let entry: CalendarAgenda.Entry
    let now: Date
    let isPast: Bool
    /// The previous meeting of the series or client (upcoming rows only).
    let lastTime: LastTime?
    let recordingActions: RecordingActions

    @State private var isHovering = false

    private var event: CalendarEvent { entry.event }
    private var recording: AgendaRecording? { entry.recordings.last }

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Text(event.start.formatted(date: .omitted, time: .shortened))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(event.title.isEmpty ? L10n.calendarUntitledEvent : event.title)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle {
                    Text(subtitle.text)
                        .font(.caption)
                        .foregroundStyle(subtitle.isLive ? Color.meetyRecording : Color.secondary)
                        .lineLimit(1)
                }
                if let lastTime {
                    Button {
                        recordingActions.openInLibrary(lastTime.audio, false)
                    } label: {
                        Text(L10n.calendarLastTime(lastTime))
                            .font(.caption)
                            .lineLimit(1)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .help(L10n.libraryOpenRecording)
                }
            }
            .help(participantsTooltip)

            Spacer(minLength: Theme.Spacing.xs)

            HStack(spacing: 0) {
                if isHovering { secondaryActions }
                primaryAction
            }
        }
        .frame(minHeight: Constants.UI.menuAgendaRowHeight)
        .padding(.horizontal, Theme.Spacing.s)
        .background {
            if isHovering {
                RoundedRectangle(cornerRadius: Theme.Radius.row).fill(.quaternary)
            }
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        // A past meeting opens on its recording in the Library (the icons keep their own action).
        .onTapGesture { if isPast, let recording { recordingActions.openInLibrary(recording.url, false) } }
        .accessibilityAction(named: L10n.libraryOpenRecording) {
            if let recording { recordingActions.openInLibrary(recording.url, false) }
        }
        .contextMenu { menuActions }
    }

    // MARK: Subtitle

    private var subtitle: (text: String, isLive: Bool)? {
        var parts: [String] = []
        var isLive = false
        if !isPast {
            if event.contains(now) {
                parts.append(L10n.calendarInProgress)
                isLive = true
            } else {
                let minutes = CalendarAgenda.minutesUntilStart(of: event, at: now)
                if minutes <= 60 { parts.append(L10n.calendarStartsIn(minutes)) }
            }
        }
        if let count = event.expectedSpeakerCount {
            parts.append(L10n.calendarParticipants(count))
        }
        return parts.isEmpty ? nil : (parts.joined(separator: " · "), isLive)
    }

    private var participantsTooltip: String {
        event.expectedParticipants.map(\.displayName).joined(separator: "\n")
    }

    // MARK: Actions

    @ViewBuilder
    private var primaryAction: some View {
        if !isPast, let url = event.meetingURL {
            IconButton(icon: "video", help: L10n.calendarJoin) { NSWorkspace.shared.open(url) }
        } else if let recording {
            if recordingActions.isTranscribing(recording.url) {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 24, height: 24)
                    .help(L10n.calendarTranscriptionPending)
            }
            IconButton(icon: "play", help: L10n.calendarPlayRecording) {
                recordingActions.openInLibrary(recording.url, true)
            }
        }
    }

    /// Everything but the primary action, as icons (on hover).
    @ViewBuilder
    private var secondaryActions: some View {
        if let recording {
            let files = RecordingFiles(audio: recording.url)
            if !isPast, event.meetingURL != nil {  // Join is the primary action: Play goes here
                IconButton(icon: "play", help: L10n.calendarPlayRecording) {
                    recordingActions.openInLibrary(recording.url, true)
                }
            }
            if recording.hasTranscript {
                IconButton(icon: "doc.text", help: L10n.calendarOpenTranscript) {
                    NSWorkspace.shared.open(files.transcriptText)
                }
            } else if recording.hasLiveTranscript {
                IconButton(icon: "captions.bubble", help: L10n.calendarOpenLiveTranscript) {
                    NSWorkspace.shared.open(files.liveTranscript)
                }
            }
            if recording.hasTranscriptJSON {
                IconButton(icon: "person.2", help: L10n.calendarEditSpeakers) {
                    recordingActions.editSpeakers(recording.url)
                }
            }
            if canTranscribe(recording) {
                IconButton(
                    icon: recording.hasTranscript ? "arrow.clockwise" : "waveform", help: transcribeTitle(recording)
                ) {
                    recordingActions.transcribe(recording.url)
                }
            }
            IconButton(icon: "folder", help: L10n.calendarShowInFinder) {
                NSWorkspace.shared.activateFileViewerSelecting([recording.url])
            }
        }
    }

    @ViewBuilder
    private var menuActions: some View {
        if !isPast, let url = event.meetingURL {
            Button(L10n.calendarJoin, systemImage: "video") { NSWorkspace.shared.open(url) }
        }
        if let recording {
            let files = RecordingFiles(audio: recording.url)
            Button(L10n.calendarPlayRecording, systemImage: "play") {
                recordingActions.openInLibrary(recording.url, true)
            }
            if recording.hasTranscript {
                Button(L10n.calendarOpenTranscript, systemImage: "doc.text") {
                    NSWorkspace.shared.open(files.transcriptText)
                }
            }
            if recording.hasLiveTranscript {
                Button(L10n.calendarOpenLiveTranscript, systemImage: "captions.bubble") {
                    NSWorkspace.shared.open(files.liveTranscript)
                }
            }
            if recording.hasTranscriptJSON {
                Button(L10n.calendarEditSpeakers, systemImage: "person.2") {
                    recordingActions.editSpeakers(recording.url)
                }
            }
            if canTranscribe(recording) {
                Button(transcribeTitle(recording), systemImage: "waveform") {
                    recordingActions.transcribe(recording.url)
                }
            }
            Divider()
            Button(L10n.calendarShowInFinder, systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([recording.url])
            }
        }
    }

    private func canTranscribe(_ recording: AgendaRecording) -> Bool {
        recordingActions.canTranscribe && !recordingActions.isPending(recording.url)
    }

    private func transcribeTitle(_ recording: AgendaRecording) -> String {
        recording.hasTranscript ? L10n.calendarRetranscribe : L10n.calendarTranscribe
    }
}
