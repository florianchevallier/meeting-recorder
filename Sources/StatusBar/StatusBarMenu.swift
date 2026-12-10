import os
import SwiftUI

/// Status bar popover menu. Reads `RecordingCoordinator` (@Observable) and
/// `PermissionMonitor`; transcription state flows through
/// `coordinator.transcription.state` (@Observable struct).
///
/// Layout: a "now" row (record button, current meeting, duration or state), an error banner,
/// the transcription job, today's agenda, a footer. Nothing ticks while idle except the
/// once-a-minute agenda; only the duration is a 1 s `TimelineView`, and only while recording.
struct StatusBarMenu: View {
    let coordinator: RecordingCoordinator
    let permissionMonitor: PermissionMonitor
    let calendar: CalendarMonitor
    let settings: SettingsStore
    let onOpenSettings: () -> Void
    let onEditSpeakers: (URL) -> Void
    let onOpenLiveTranscript: () -> Void
    /// Opens the Library, on that recording when given (`true`: playing it).
    let onOpenLibrary: (URL?, Bool) -> Void

    @State private var isHoveringLibrary = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            nowRow
            errorSection
            TranscriptionMenuSection(transcription: coordinator.transcription)
            CalendarMenuSection(
                calendar: calendar,
                permissionMonitor: permissionMonitor,
                settings: settings,
                transcription: coordinator.transcription,
                // Already the now row's meeting: not listed twice.
                hiddenEvent: { date in
                    blocker == nil ? nowEvent(at: date).map { ($0.id, coordinator.isRecording) } : nil
                },
                onEditSpeakers: onEditSpeakers,
                onOpenInLibrary: { onOpenLibrary($0, $1) }
            )
            footer
        }
        .padding(.top, Theme.Spacing.s)
        .frame(width: Constants.UI.menuWidth)
    }

    // MARK: - Now Row

    private var blocker: PermissionKind? { permissionMonitor.blocker }

    private var nowRow: some View {
        HStack(spacing: Theme.Spacing.m) {
            recordControl
            if let blocker {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(RecordingBlocker.message(for: blocker))
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    // System audio has no query API: only Verify can turn "denied" back into "granted"
                    // (it opens System Settings when it still hears silence).
                    Button(
                        blocker == .systemAudio ? L10n.permissionSystemAudioVerify : L10n.menuAllowMicrophone
                    ) {
                        if blocker == .systemAudio {
                            Task { await permissionMonitor.requestSystemAudio() }
                        } else {
                            permissionMonitor.openSystemSettings(for: blocker)
                        }
                    }
                    .disabled(permissionMonitor.isProbingSystemAudio)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                Spacer(minLength: 0)
            } else {
                TimelineView(.everyMinute) { context in
                    let event = nowEvent(at: context.date)
                    NowSummary(
                        event: event,
                        now: context.date,
                        isRecording: coordinator.isRecording,
                        isTeamsDetected: coordinator.isTeamsMeetingDetected,
                        status: { statusLine(for: event) }
                    )
                }
            }
        }
        .frame(minHeight: Constants.UI.menuNowRowHeight)
        .padding(.horizontal, Theme.Spacing.m)
        .animation(.easeOut(duration: 0.2), value: coordinator.state)
    }

    @ViewBuilder
    private var recordControl: some View {
        if coordinator.isStopping {
            ProgressView()
                .controlSize(.small)
                .frame(width: Constants.UI.menuRecordButtonSize, height: Constants.UI.menuRecordButtonSize)
                .transition(.opacity)
        } else {
            RecordButton(isRecording: coordinator.isRecording, action: toggleRecording)
                .disabled(blocker != nil && !coordinator.isRecording)
                .transition(.opacity)
        }
    }

    /// The meeting being recorded, else the one in progress or starting soon.
    private func nowEvent(at date: Date) -> CalendarEvent? {
        if let startedAt = coordinator.recordingStartedAt {
            return CalendarMatcher.event(forRecordingStartedAt: startedAt, in: calendar.events)
        }
        return calendar.agenda(at: date).nowEvent(at: date)
    }

    @ViewBuilder
    private func statusLine(for event: CalendarEvent?) -> some View {
        Group {
            if let startedAt = coordinator.recordingStartedAt {
                let recovering = coordinator.state.isRecovering
                TimelineView(.periodic(from: startedAt, by: 1.0)) { context in
                    let elapsed = ElapsedTime.format(context.date.timeIntervalSince(startedAt))
                    StatusPill(
                        color: .meetyRecording,
                        label: recovering ? L10n.menuReconnectingElapsed(elapsed) : L10n.menuRecordingElapsed(elapsed),
                        pulsing: true
                    )
                }
            } else if coordinator.isStopping {
                Text(L10n.statusFinishing)
            } else if coordinator.isStarting {
                Text(
                    permissionMonitor.systemAudio == .unknownUntilFirstUse
                        ? L10n.statusWaitingSystemAudio : L10n.statusStarting)
            } else if let event {
                Text(coordinator.isTeamsMeetingDetected ? L10n.statusTeamsDetected : NowRowText.detail(of: event))
            } else {
                Text(L10n.menuClickToRecord)
            }
        }
        .font(.callout.monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Button {
                onOpenLibrary(nil, false)
            } label: {
                Label(L10n.actionLibrary, systemImage: "books.vertical")
                    .padding(.horizontal, Theme.Spacing.s)
                    .frame(height: 24)
                    .background(
                        isHoveringLibrary ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                        in: .rect(cornerRadius: Theme.Radius.row)
                    )
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.leading, -Theme.Spacing.s)
            .onHover { isHoveringLibrary = $0 }
            .keyboardShortcut("l")

            Spacer()

            IconButton(icon: "folder", help: L10n.actionFolder, action: openRecordingsFolder)
                .keyboardShortcut("o")
            IconButton(icon: "text.bubble", help: L10n.actionLiveTranscript, action: onOpenLiveTranscript)
                .keyboardShortcut("t")
            IconButton(icon: "gearshape", help: L10n.actionSettings, action: onOpenSettings)
                .keyboardShortcut(",")
            IconButton(icon: "power", help: L10n.actionQuit, action: quit)
                .keyboardShortcut("q")
        }
        .font(.callout)
        .frame(height: Constants.UI.menuFooterHeight)
        .padding(.horizontal, Theme.Spacing.m)
    }

    /// Quitting stops and saves the recording: asked first only while one runs, so a stray click can't end it.
    private func quit() {
        if coordinator.isRecording {
            let alert = NSAlert()
            alert.messageText = L10n.menuQuitConfirmTitle
            alert.informativeText = L10n.menuQuitConfirmMessage
            alert.addButton(withTitle: L10n.actionQuit)
            alert.addButton(withTitle: L10n.actionCancel)
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        NSApp.terminate(nil)
    }

    // MARK: - Error Message

    @ViewBuilder
    private var errorSection: some View {
        // A permission error is already the now row's message.
        if let error = coordinator.error, blocker == nil || !error.isPermission {
            MenuBanner(
                icon: "exclamationmark.triangle.fill",
                tint: .meetyWarning,
                title: error.message,
                action: error.remedy.map { remedy in
                    BannerAction(title: remedy.title, systemImage: remedy.symbolName) { perform(remedy) }
                }
            )
            .padding(.horizontal, Theme.Spacing.m)
            .transition(.opacity)
        }
    }

    // MARK: - Helpers

    private func toggleRecording() {
        guard !coordinator.isStopping else { return }
        if coordinator.isRecording {
            coordinator.stop()
        } else {
            coordinator.start()
        }
    }

    private func perform(_ remedy: RecordingError.Remedy) {
        switch remedy {
        case .openPrivacySettings(let kind):
            permissionMonitor.openSystemSettings(for: kind)
        case .openFolder(let url):
            NSWorkspace.shared.open(url)
        }
    }

    private func openRecordingsFolder() {
        guard let directory = try? FileSystemUtilities.recordingsDirectory() else {
            Log.ui.error("Unable to open the recordings folder")
            return
        }
        NSWorkspace.shared.open(directory)
    }
}

// MARK: - Now Summary

/// Title (meeting or "New recording", "Daily in 4 min") over the status line, and Join.
private struct NowSummary<Status: View>: View {
    let event: CalendarEvent?
    let now: Date
    let isRecording: Bool
    let isTeamsDetected: Bool
    @ViewBuilder let status: () -> Status

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            summary
        }
    }

    @ViewBuilder
    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(NowRowText.title(event: event, now: now, isRecording: isRecording, isTeamsDetected: isTeamsDetected))
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            status()
        }
        Spacer(minLength: 0)
        if !isRecording, let url = event?.meetingURL {
            Button(L10n.menuJoin) { NSWorkspace.shared.open(url) }
                .controlSize(.small)
                .help(L10n.calendarJoin)
        }
    }
}

// MARK: - Now Row Text

enum NowRowText {
    /// The meeting ("Daily in 4 min" ahead of it), else what's going on without one. Pure.
    static func title(event: CalendarEvent?, now: Date, isRecording: Bool, isTeamsDetected: Bool) -> String {
        guard let event else {
            if isRecording { return L10n.menuNewRecording }
            return isTeamsDetected ? L10n.statusTeamsDetected : L10n.menuNoMeeting
        }
        let name = event.title.isEmpty ? L10n.calendarUntitledEvent : event.title
        guard !isRecording, event.start > now else { return name }
        return L10n.menuStartsIn(name, CalendarAgenda.minutesUntilStart(of: event, at: now))
    }

    /// "23:53 – 00:23 · 3 participants" under the meeting's title. Pure.
    static func detail(of event: CalendarEvent) -> String {
        let range =
            "\(event.start.formatted(date: .omitted, time: .shortened)) – "
            + event.end.formatted(date: .omitted, time: .shortened)
        guard let count = event.expectedSpeakerCount else { return range }
        return "\(range) · \(L10n.calendarParticipants(count))"
    }
}

// MARK: - Blocker

/// The permission that keeps a recording from starting: the same gate as
/// `RecordingCoordinator.performStart` (a microphone not asked yet is asked at start). Pure.
enum RecordingBlocker {
    static func permission(microphone: PermissionStatus, systemAudio: PermissionStatus) -> PermissionKind? {
        if microphone == .denied { return .microphone }
        if systemAudio == .denied { return .systemAudio }
        return nil
    }

    static func message(for kind: PermissionKind) -> String {
        kind == .microphone ? L10n.menuBlockedMicrophone : L10n.menuBlockedSystemAudio
    }
}

extension RecordingError {
    /// Fixed in System Settings (the now row already says so when the permission is denied).
    var isPermission: Bool {
        if case .openPrivacySettings = remedy { return true }
        return false
    }
}
