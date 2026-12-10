import os
import Cocoa
import SwiftUI

/// Names the diarized speakers of one recording, then re-renders its `.txt`.
@MainActor
@Observable
final class SpeakerNamesModel: Identifiable {
    struct Speaker: Identifiable, Equatable {
        let id: String
        /// Longest thing this speaker said, to recognize the voice.
        let sample: String
        /// Where that turn starts in the recording (seconds), to listen to it.
        let sampleStart: Double
        let index: Int
        /// Name and slot the Library colors this voice with (`TurnRow.color`).
        let colorName: String
        let colorIndex: Int
    }

    let audioURL: URL
    let title: String
    let speakers: [Speaker]
    let participants: [String]
    /// The user's name in the event, colored like "me".
    let selfName: String?
    var names: [String: String]
    /// Why the last save failed, shown under the list.
    var saveError: String?

    init(document: TranscriptFiles.Document) {
        audioURL = document.files.audio
        title = document.event?.title ?? document.files.audio.deletingPathExtension().lastPathComponent
        participants = document.event?.expectedParticipants.map(\.displayName) ?? []
        names = document.names
        selfName = LibraryTranscript.selfName(in: document.event)

        let transcript = document.transcript
        let turns = TranscriptRenderer.turns(in: transcript)
        // Same numbering as the Library's turns, so each voice keeps its color in both places.
        let shown = LibraryTranscript.turns(transcript, names: document.names)
        speakers = transcript.speakers.enumerated().map { index, id in
            let longest = turns.filter { $0.speaker == id }.max { $0.text.count < $1.text.count }
            let name = LibraryTranscript.name(of: id, in: transcript, names: document.names)
            return Speaker(
                id: id, sample: Self.excerpt(longest?.text ?? ""), sampleStart: longest?.start ?? 0, index: index + 1,
                colorName: name, colorIndex: shown.first { $0.speaker == name }?.speakerIndex ?? index)
        }
    }

    /// At most about 160 characters, cut between two words.
    nonisolated static func excerpt(_ text: String, limit: Int = 160) -> String {
        guard text.count > limit else { return text }
        let head = text.prefix(limit)
        return String(head[..<(head.lastIndex(where: \.isWhitespace) ?? head.endIndex)]) + "…"
    }

    /// Saves the names and re-renders the `.txt`; on failure keeps the error for the view.
    func save() -> Bool {
        do {
            try TranscriptFiles.saveNames(names, for: audioURL)
            Log.transcription.info("Speaker names saved for \(self.audioURL.lastPathComponent, privacy: .public)")
            saveError = nil
            return true
        } catch {
            Log.transcription.error("Speaker names not saved: \(error.localizedDescription, privacy: .public)")
            saveError = error.localizedDescription
            return false
        }
    }

    func binding(for id: String) -> Binding<String> {
        Binding(get: { self.names[id] ?? "" }, set: { self.names[id] = $0 })
    }
}

struct SpeakerNamesView: View {
    @Bindable var model: SpeakerNamesModel
    let onSave: () -> Void
    let onCancel: () -> Void
    /// Plays a few seconds from the given time; nil hides the play buttons.
    var onPlay: ((Double) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(model.title)
                    .font(.headline)
                Text(L10n.speakersHelp)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding([.horizontal, .top], Theme.Spacing.xl)

            // As tall as the voices, scrolling only past the window's height (no empty block below).
            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
            }

            HStack {
                if let error = model.saveError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(Color.meetyWarning)
                }
                Spacer()
                Button(L10n.speakersCancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(L10n.speakersDone, action: onSave)
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], Theme.Spacing.xl)
        }
        .frame(minWidth: 480, idealWidth: 520)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            ForEach(model.speakers) { speaker in
                row(speaker)
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.s)
    }

    private func row(_ speaker: SpeakerNamesModel.Speaker) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.s) {
                let label = L10n.transcriptUnknownSpeaker(speaker.index)
                Circle()
                    .fill(TurnRow.color(of: speaker.colorName, index: speaker.colorIndex, selfName: model.selfName))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.callout.weight(.semibold))
                    .frame(minWidth: 90, alignment: .leading)
                // Participants come up as suggestions while typing, instead of a separate menu.
                TextField(label, text: model.binding(for: speaker.id), prompt: Text(L10n.speakersNamePlaceholder))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .frame(minWidth: 200)
                    .textInputSuggestions {
                        ForEach(suggestions(for: speaker), id: \.self) { name in
                            Text(name).textInputCompletion(name)
                        }
                    }
                if let onPlay {
                    IconButton(icon: "play.circle", help: L10n.speakersPlaySample) { onPlay(speaker.sampleStart) }
                }
            }

            Text(L10n.speakersSample(speaker.sample))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .padding(.leading, Theme.Spacing.m + 2)
        }
    }

    /// Participants matching what is typed (all of them on an empty field).
    private func suggestions(for speaker: SpeakerNamesModel.Speaker) -> [String] {
        let typed = RecordingLibrary.fold(model.names[speaker.id] ?? "")
        return model.participants.filter { typed.isEmpty || RecordingLibrary.fold($0).contains(typed) }
    }
}

/// Owns the speaker-naming NSWindow (created once, content replaced per recording).
@MainActor
final class SpeakerNamesWindowController: NSObject {

    private var window: NSWindow?
    /// After names were saved (the Library re-reads its entries).
    private let onSaved: () -> Void

    init(onSaved: @escaping () -> Void) {
        self.onSaved = onSaved
    }

    func show(for audioURL: URL) {
        let document: TranscriptFiles.Document
        do {
            document = try TranscriptFiles.load(for: audioURL)
        } catch {
            Log.transcription.error("Speakers not editable: \(error.localizedDescription, privacy: .public)")
            let alert = NSAlert()
            alert.messageText = L10n.speakersUnavailable
            alert.runModal()
            return
        }

        let model = SpeakerNamesModel(document: document)
        let rootView = SpeakerNamesView(
            model: model,
            onSave: { [weak self] in
                guard model.save() else { return }
                self?.window?.close()
                self?.onSaved()
            },
            onCancel: { [weak self] in self?.window?.close() }
        )

        let window = self.window ?? makeWindow()
        window.contentViewController = NSHostingController(rootView: rootView)
        window.setContentSize(NSSize(width: 520, height: 420))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.window = window
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.speakersWindowTitle
        window.isReleasedWhenClosed = false
        return window
    }
}
