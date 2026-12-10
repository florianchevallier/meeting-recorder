import os
import AppKit
import SwiftUI

/// One recording: title (double-click to rename), Notes / Transcript / During the meeting / Participants
/// tabs (only those with content, Notes always), actions in the toolbar and a player pinned at the bottom.
struct LibraryDetail: View {
    enum Tab: Hashable, CaseIterable {
        case notes, transcript, live, participants
    }

    /// An action asked from outside the detail (the list's context menu).
    enum Request: Equatable {
        case play, rename, link, speakers, pin, client
    }

    let entry: LibraryEntry
    let query: String
    let calendar: CalendarMonitor
    let transcription: TranscriptionCoordinator
    let canTranscribe: Bool
    /// Every client of the Library, offered when filing this recording.
    let clients: [String]
    /// The user's email domain across the Library (`RecordingLibrary.userDomain`).
    let userDomain: String?
    let player: LibraryPlayer
    @Binding var request: Request?
    @Binding var notesDraft: LibraryNotesDraft?
    let notesActions: LibraryNotesActions
    /// After a change on disk, with the (possibly renamed) audio URL.
    let onEdited: (URL) -> Void
    /// After a pin or client change, already written to `.library.json`.
    let onStateChanged: (LibraryState) -> Void

    @State private var tab: Tab
    @State private var transcriptTurns: [LibraryTurn] = []
    @State private var liveTurns: [LibraryTurn] = []
    @State private var isRenaming = false
    @State private var draftTitle = ""
    @State private var showsLink = false
    @State private var speakers: SpeakerNamesModel?
    @State private var copied = false
    @State private var matchIndex = 0
    @FocusState private var titleFocused: Bool

    init(
        entry: LibraryEntry,
        query: String,
        calendar: CalendarMonitor,
        transcription: TranscriptionCoordinator,
        canTranscribe: Bool,
        clients: [String],
        userDomain: String?,
        player: LibraryPlayer,
        request: Binding<Request?>,
        notesDraft: Binding<LibraryNotesDraft?>,
        notesActions: LibraryNotesActions,
        onStateChanged: @escaping (LibraryState) -> Void,
        onEdited: @escaping (URL) -> Void
    ) {
        self.entry = entry
        self.query = query
        self.calendar = calendar
        self.transcription = transcription
        self.canTranscribe = canTranscribe
        self.clients = clients
        self.userDomain = userDomain
        self.player = player
        _request = request
        _notesDraft = notesDraft
        self.notesActions = notesActions
        self.onEdited = onEdited
        self.onStateChanged = onStateChanged
        _tab = State(initialValue: .initial(for: entry))
    }

    /// Files move or change under a transcription in flight: no edits meanwhile.
    private var isBusy: Bool { transcription.isPending(entry.audio) }
    private var hasSpeakers: Bool {
        FileManager.default.fileExists(atPath: RecordingFiles(audio: entry.audio).transcriptJSON.path)
    }
    private var words: [String] {
        query.split(whereSeparator: \.isWhitespace).map { RecordingLibrary.fold(String($0)) }
    }
    private var turns: [LibraryTurn] { tab == .live ? liveTurns : tab == .transcript ? transcriptTurns : [] }
    private var matches: [Int] { words.isEmpty ? [] : LibraryTranscript.matches(turns, words: words) }
    private var currentMatch: Int? { matches.isEmpty ? nil : matches[min(matchIndex, matches.count - 1)] }
    private var selfName: String? { LibraryTranscript.selfName(in: entry.event) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                header
                HStack {
                    tabPicker
                    Spacer()
                    if !matches.isEmpty { matchNavigator }
                }
            }
            // Same column as the turns, the title on their text.
            .padding(.leading, TurnRow.textInset)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.l)
            Divider()
            content
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { LibraryPlayerBar(player: player) }
        .toolbar { toolbar }
        .task(id: entry) {
            let entry = entry
            let loaded = await Task.detached { LibraryTranscript.load(entry) }.value
            guard !Task.isCancelled else { return }
            (transcriptTurns, liveTurns) = loaded
        }
        .onAppear { if notesDraft != nil { tab = .notes } }
        .onChange(of: query) { matchIndex = 0 }
        .onChange(of: tab) { matchIndex = 0 }
        .onChange(of: request, initial: true) {
            switch request {
            case .play:
                player.load(entry.audio)
                player.play()
            case .rename: startRename()
            case .link: showsLink = true
            case .speakers: editSpeakers()
            case .pin:
                var state = entry.state
                state.pinned.toggle()
                save(state)
            case .client:
                LibraryClientPrompt.ask(for: entry, clients: clients, userDomain: userDomain, then: save)
            case nil: return
            }
            request = nil
        }
        .sheet(item: $speakers) { model in
            SpeakerNamesView(
                model: model,
                onSave: {
                    guard model.save() else { return }
                    speakers = nil
                    onEdited(entry.audio)
                },
                onCancel: { speakers = nil },
                onPlay: {
                    player.load(entry.audio)
                    player.play(from: $0, for: 5)
                }
            )
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if isRenaming {
                TextField(L10n.libraryRenamePlaceholder, text: $draftTitle)
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                    .focused($titleFocused)
                    .onAppear { titleFocused = true }
                    .onSubmit(commitRename)
                    .onExitCommand { isRenaming = false }
                    // Clicking away keeps the edit; only Escape (onExitCommand) drops it.
                    .onChange(of: titleFocused) { if !titleFocused && isRenaming { commitRename() } }
            } else {
                Text(LibraryFormat.title(entry))
                    .font(.title2.weight(.semibold))
                    .onTapGesture(count: 2) { startRename() }
                    .help(L10n.libraryRenameHint)
                    .accessibilityAction(named: L10n.libraryRename) { startRename() }
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(metadata)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                if entry.transcript == nil && !isBusy {
                    Text(verbatim: "· " + L10n.libraryNotTranscribed)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .sheet(isPresented: $showsLink) {
                LibraryLinkList(
                    entry: entry, calendar: calendar,
                    onPick: { event in
                        showsLink = false
                        edit { try RecordingEditor.link(entry.audio, to: event) }
                    },
                    onCancel: { showsLink = false })
            }
        }
    }

    private var metadata: String {
        [
            entry.date.map(LibraryFormat.longDate),
            LibraryFormat.duration(entry.duration),
            entry.participants.isEmpty ? nil : L10n.libraryParticipantCount(entry.participants.count),
        ]
        .compactMap(\.self).joined(separator: " · ")
    }

    private var tabPicker: some View {
        Picker(
            "",
            selection: Binding(get: { tab }, set: { if isAvailable($0) { tab = $0 } })
        ) {
            // Tabs without content are left out rather than greyed.
            ForEach(Tab.allCases.filter(isAvailable), id: \.self) { tab in
                Text(label(of: tab)).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    private var matchNavigator: some View {
        HStack(spacing: Theme.Spacing.xs) {
            let index = min(matchIndex, matches.count - 1) + 1
            Text("\(index) / \(matches.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel(L10n.libraryMatchCount(index, matches.count))
            IconButton(icon: "chevron.up", help: L10n.libraryMatchPrevious) { step(-1) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            IconButton(icon: "chevron.down", help: L10n.libraryMatchNext) { step(1) }
                .keyboardShortcut("g", modifiers: .command)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button(L10n.libraryCopy, systemImage: copied ? "checkmark" : "doc.on.doc", action: copy)
                .help(L10n.libraryCopy)
                // ⌘C stays the system copy of the selected text.
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Menu {
                LibraryActions(
                    entry: entry, player: player, hasSpeakers: hasSpeakers, isBusy: isBusy,
                    onRequest: { request = $0 })
                if canTranscribe && !isBusy && entry.transcript != nil {
                    Divider()
                    Button(L10n.calendarRetranscribe, systemImage: "arrow.clockwise") {
                        transcription.enqueue(entry.audio)
                    }
                }
            } label: {
                Label(L10n.libraryMore, systemImage: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .help(L10n.libraryMore)
            if isBusy {
                TranscriptionProgressBadge(
                    percent: transcription.current == entry.audio ? transcription.state.percent : nil)
            } else if canTranscribe && entry.transcript == nil {
                Button(L10n.calendarTranscribe, systemImage: "waveform") { transcription.enqueue(entry.audio) }
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

extension LibraryDetail {
    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .notes:
            LibraryNotesView(entry: entry, draft: $notesDraft, actions: notesActions)
        case .transcript, .live:
            if turns.isEmpty {
                // Text that didn't parse as turns: shown as is rather than hidden.
                ScrollView {
                    Text(
                        AttributedString(highlighting: words, in: (tab == .live ? entry.live : entry.transcript) ?? "")
                    )
                    .textSelection(.enabled)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(Theme.Spacing.xl)
                }
            } else {
                LibraryTurnList(
                    turns: turns, words: words, selfName: selfName, audio: entry.audio, player: player,
                    currentMatch: currentMatch)
            }
        case .participants:
            ScrollView {
                LibraryParticipantsTab(
                    entry: entry, transcriptTurns: transcriptTurns, selfName: selfName, isBusy: isBusy
                ) { participant in
                    edit {
                        try RecordingEditor.remove(participant, from: entry.audio)
                        return entry.audio
                    }
                }
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(Theme.Spacing.xl)
            }
        }
    }

    // MARK: Helpers

    private func isAvailable(_ tab: Tab) -> Bool {
        switch tab {
        case .notes: true
        case .transcript: entry.transcript != nil || !transcriptTurns.isEmpty
        case .live: entry.live != nil
        case .participants: true
        }
    }

    private func label(of tab: Tab) -> String {
        switch tab {
        case .notes: L10n.libraryTabNotes
        case .transcript: L10n.libraryTabTranscript
        case .live: L10n.libraryTabLive
        case .participants: L10n.libraryTabParticipants
        }
    }

    private func step(_ delta: Int) {
        guard !matches.isEmpty else { return }
        matchIndex = (min(matchIndex, matches.count - 1) + delta + matches.count) % matches.count
    }

    private func startRename() {
        guard !isBusy else { return }
        draftTitle = entry.title ?? ""
        isRenaming = true
    }

    private func commitRename() {
        isRenaming = false
        let title = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != entry.title else { return }
        edit { try RecordingEditor.rename(entry.audio, to: title) }
    }

    private func editSpeakers() {
        do {
            speakers = SpeakerNamesModel(document: try TranscriptFiles.load(for: entry.audio))
        } catch {
            Log.transcription.error("Speakers not editable: \(error.localizedDescription, privacy: .public)")
            let alert = NSAlert()
            alert.messageText = L10n.speakersUnavailable
            alert.runModal()
        }
    }

    /// The tab on screen, whole: the transcript already carries its title / date / participants header.
    private var copyableText: String {
        switch tab {
        case .notes: entry.notes ?? ""
        case .transcript: entry.transcript ?? LibraryTranscript.plainText(transcriptTurns)
        case .live: entry.live ?? ""
        case .participants: entry.participants.joined(separator: "\n")
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(copyableText, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }

    private func save(_ state: LibraryState) {
        do {
            try state.write(for: entry.audio)
            onStateChanged(state)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Runs a file edit, reports failures, then tells the list (new URL after a rename).
    private func edit(_ change: () throws -> URL) {
        do {
            onEdited(try change())
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
