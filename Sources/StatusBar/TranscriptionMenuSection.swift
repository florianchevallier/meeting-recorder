import SwiftUI

/// Popover row for the WhisperX job: "Weekly sync · 42 %" over a thin progress bar while
/// transcribing, the failed recording with Retry after a failure, nothing otherwise.
struct TranscriptionMenuSection: View {
    let transcription: TranscriptionCoordinator

    var body: some View {
        Group {
            if transcription.state.isTranscribing {
                running
            } else if let error = transcription.state.error {
                MenuBanner(
                    icon: "exclamationmark.triangle.fill",
                    tint: .meetyWarning,
                    title: transcription.lastFailed.map { L10n.menuTranscriptionFailed(Self.recordingName($0)) }
                        ?? L10n.menuTranscriptionError,
                    detail: error,
                    action: transcription.lastFailed == nil
                        ? nil : BannerAction(title: L10n.menuTranscriptionRetry) { transcription.retry() },
                    onDismiss: { transcription.dismissError() }
                )
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .transition(.opacity)
    }

    private var running: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.s) {
                Text(title)
                    .font(.callout.monospacedDigit())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if transcription.current != nil {
                    Button(L10n.menuTranscriptionCancel) { transcription.cancel() }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .foregroundStyle(.secondary)
                }
            }

            if let percent = transcription.state.percent {
                ProgressView(value: Double(percent), total: 100)
                    .controlSize(.small)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                    .controlSize(.small)
            }

            let details =
                [transcription.state.progress]
                + (transcription.queue.isEmpty ? [] : [L10n.menuTranscriptionQueued(transcription.queue.count)])
            let detail = details.filter { !$0.isEmpty }.joined(separator: " · ")
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    /// "Weekly sync · 42 %", the meeting alone before the server reports a percentage.
    private var title: String {
        let name = transcription.current.map(Self.recordingName) ?? L10n.menuTranscriptionRunning
        return transcription.state.percent.map { L10n.menuTranscriptionPercent(name, $0) } ?? name
    }

    /// The recording's title, else its start date, else its file name. Pure.
    nonisolated static func recordingName(_ audio: URL) -> String {
        let filename = audio.lastPathComponent
        return RecordingLibrary.titleFromFilename(filename)
            ?? CalendarMatcher.recordingDate(fromFilename: filename)?.formatted(date: .abbreviated, time: .shortened)
            ?? audio.deletingPathExtension().lastPathComponent
    }
}
