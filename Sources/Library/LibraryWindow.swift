import AppKit
import SwiftUI

/// What the Library shows: sidebar view, search, selected recording. Owned by the controller so
/// the popover can open the window on one recording.
@MainActor
@Observable
final class LibraryNavigation {
    var scope = LibraryScope.all
    var query = ""
    var selection: URL?
    /// Notes being edited, per recording: kept here so a tab or recording change doesn't lose them.
    var notesDrafts: [URL: LibraryNotesDraft] = [:]
    /// Bumped after a change the folder listing can't see (an edit, speaker names): reloads the entries.
    var edits = 0
}

/// Owns the Library NSWindow (created once): every recording, searchable, with
/// its transcript, live transcript and meeting info.
@MainActor
final class LibraryWindowController: NSObject, NSWindowDelegate {

    private let calendar: CalendarMonitor
    private let transcription: TranscriptionCoordinator
    private let settings: SettingsStore
    private let player = LibraryPlayer()
    private let navigation = LibraryNavigation()
    private let onOpenAssistantSettings: () -> Void
    private var window: NSWindow?

    init(
        calendar: CalendarMonitor, transcription: TranscriptionCoordinator, settings: SettingsStore,
        onOpenAssistantSettings: @escaping () -> Void
    ) {
        self.calendar = calendar
        self.transcription = transcription
        self.settings = settings
        self.onOpenAssistantSettings = onOpenAssistantSettings
        super.init()
    }

    /// `recording`: selected in "All recordings" with the search cleared, so it is in the list.
    func show(selecting recording: URL? = nil, playing: Bool = false) {
        if let recording {
            navigation.scope = .all
            navigation.query = ""
            navigation.selection = recording
            if playing {
                player.load(recording)
                player.play()
            }
        }
        let window = self.window ?? makeWindow()
        // A regular app while the window is open (Dock icon, ⌘-Tab), back to the menu bar when
        // it closes. The cooperative `activate()` is declined after a popover click: the window
        // showed up but the keyboard stayed in the previous app (dead search field).
        NSApp.setActivationPolicy(.regular)
        (NSApp as any ForceActivating).forceActivate()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        // Open first: the refresh reads the folder and the calendar.
        Task { calendar.refresh() }
    }

    /// Re-reads every entry, e.g. after speaker names were saved from the popover.
    func reload() {
        navigation.edits += 1
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            player.pause()
            _ = NSApp.setActivationPolicy(.accessory)
        }
    }

    private func makeWindow() -> NSWindow {
        let rootView = LibraryView(
            calendar: calendar,
            transcription: transcription,
            settings: settings,
            player: player,
            navigation: navigation,
            onOpenAssistantSettings: onOpenAssistantSettings
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.sceneBridgingOptions = [.toolbars]
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hosting
        window.title = L10n.libraryWindowTitle
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 1080, height: 640))
        window.setFrameAutosaveName("MeetyLibrary")
        if window.frame.origin == .zero { window.center() }
        return window
    }
}

// MARK: - Views

private struct LibraryView: View {
    let calendar: CalendarMonitor
    let transcription: TranscriptionCoordinator
    let settings: SettingsStore
    let player: LibraryPlayer
    @Bindable var navigation: LibraryNavigation
    let onOpenAssistantSettings: () -> Void

    @State private var entries: [LibraryEntry]?
    @State private var hits: [RecordingLibrary.Hit] = []
    @State private var request: LibraryDetail.Request?

    // The keys' fields are only read by the synthesized `Equatable` that `.task(id:)`
    // compares, which Periphery can't see: hence the ignores.

    /// Reload when a recording appears, a transcription finishes (its `.txt` changes) or after an edit
    /// (`LibraryNavigation.edits`).
    private struct ReloadKey: Equatable {
        // periphery:ignore
        let recordings: [URL]
        // periphery:ignore
        let transcribing: URL?
        // periphery:ignore
        let edits: Int
    }

    private struct SearchKey: Equatable {
        // periphery:ignore
        let query: String
        // periphery:ignore
        let scope: LibraryScope
        // periphery:ignore
        let entries: [LibraryEntry]?
    }

    private var words: [String] { navigation.query.split(whereSeparator: \.isWhitespace).map(String.init) }

    var body: some View {
        NavigationSplitView {
            LibrarySidebar(entries: entries ?? [], scope: $navigation.scope)
                .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } content: {
            Group {
                if navigation.scope == .openActions {
                    LibraryActionList(
                        actions: RecordingLibrary.openActions(hits.map(\.entry)),
                        selection: $navigation.selection,
                        onToggled: notesChanged)
                } else {
                    List(selection: $navigation.selection) {
                        ForEach(days, id: \.day) { section in
                            Section(RecordingLibrary.dayTitle(section.day)) {
                                ForEach(section.hits) { hit in
                                    LibraryRow(
                                        hit: hit, words: words, isTranscribing: transcription.isPending(hit.entry.audio)
                                    )
                                    .tag(hit.entry.audio)
                                    .contextMenu { contextMenu(for: hit.entry) }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $navigation.query, prompt: L10n.librarySearchPrompt)
            .overlay { emptyState }
            .navigationSplitViewColumnWidth(min: 260, ideal: 320)
        } detail: {
            if let entry = entries?.first(where: { $0.audio == navigation.selection }) {
                LibraryDetail(
                    entry: entry,
                    query: navigation.query,
                    calendar: calendar,
                    transcription: transcription,
                    canTranscribe: !settings.apiBaseURL.isEmpty,
                    clients: RecordingLibrary.clients(entries ?? []),
                    userDomain: RecordingLibrary.userDomain(entries ?? []),
                    player: player,
                    request: $request,
                    notesDraft: $navigation.notesDrafts[entry.audio],
                    notesActions: notesActions,
                    onStateChanged: { state in
                        // Pin / client only touch `.library.json`: no reload of the whole folder.
                        if let index = entries?.firstIndex(where: { $0.audio == entry.audio }) {
                            entries?[index] = entry.with(state)
                        }
                    },
                    onEdited: { audio in
                        // A rename moves the notes draft along with the files.
                        if audio != entry.audio, let draft = navigation.notesDrafts.removeValue(forKey: entry.audio) {
                            navigation.notesDrafts[audio] = draft
                        }
                        navigation.selection = audio
                        navigation.edits += 1
                        calendar.refresh()
                    }
                )
                .id(entry.audio)
            } else if !hits.isEmpty {
                // Only when the list has something to pick: an empty list says it once, itself.
                ContentUnavailableView(L10n.libraryNoSelection, systemImage: "waveform")
            }
        }
        .onChange(of: navigation.selection, initial: true) { player.load(navigation.selection) }
        .onKeyPress(.space) {
            // A text field (search, title being renamed) keeps its spaces.
            guard navigation.selection != nil, !(NSApp.keyWindow?.firstResponder is NSText) else { return .ignored }
            player.toggle()
            return .handled
        }
        .task(
            id: ReloadKey(recordings: calendar.recordings, transcribing: transcription.current, edits: navigation.edits)
        ) {
            let recordings = calendar.recordings
            entries = await Task.detached { RecordingLibrary.load(recordings) }.value
        }
        .task(id: SearchKey(query: navigation.query, scope: navigation.scope, entries: entries)) {
            guard let entries else { return }
            let query = navigation.query
            let scope = navigation.scope
            if !query.isEmpty {
                guard (try? await Task.sleep(for: .milliseconds(150))) != nil else { return }
            }
            let found = await Task.detached {
                RecordingLibrary.search(RecordingLibrary.filter(entries, scope), query: query)
            }.value
            guard !Task.isCancelled else { return }
            hits = found
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if entries == nil {
            ProgressView(L10n.libraryLoading)
        } else if entries?.isEmpty == true {
            ContentUnavailableView(
                L10n.libraryEmpty, systemImage: "waveform", description: Text(L10n.libraryEmptyHelp))
        } else if hits.isEmpty && navigation.query.isEmpty {
            ContentUnavailableView(L10n.libraryScopeEmpty, systemImage: "tray")
        } else if hits.isEmpty {
            ContentUnavailableView.search(text: navigation.query)
        }
    }

    @ViewBuilder
    private func contextMenu(for entry: LibraryEntry) -> some View {
        let isBusy = transcription.isPending(entry.audio)
        if let text = entry.transcript ?? entry.live {
            Button(L10n.libraryCopyTranscript, systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
        LibraryActions(
            entry: entry, player: player,
            hasSpeakers: FileManager.default.fileExists(atPath: RecordingFiles(audio: entry.audio).transcriptJSON.path),
            isBusy: isBusy,
            onRequest: { action in
                navigation.selection = entry.audio
                request = action
            })
        if !settings.apiBaseURL.isEmpty && !isBusy {
            Divider()
            Button(
                entry.transcript != nil ? L10n.calendarRetranscribe : L10n.calendarTranscribe, systemImage: "waveform"
            ) { transcription.enqueue(entry.audio) }
        }
    }

    private var notesActions: LibraryNotesActions {
        LibraryNotesActions(openAssistantSettings: onOpenAssistantSettings, changed: notesChanged)
    }

    /// A notes write touches one small file: re-read it into that entry, not the whole folder.
    private func notesChanged(_ audio: URL) {
        guard let index = entries?.firstIndex(where: { $0.audio == audio }), let entry = entries?[index] else { return }
        entries?[index] = entry.with(notes: LibraryNotes.read(for: audio))
    }

    private var days: [(day: Date, hits: [RecordingLibrary.Hit])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: hits) { calendar.startOfDay(for: $0.entry.date ?? .distantPast) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0] ?? []) }
    }
}

/// Smart views, then the clients and the recurring meetings found in the recordings.
private struct LibrarySidebar: View {
    let entries: [LibraryEntry]
    @Binding var scope: LibraryScope

    var body: some View {
        List(selection: Binding(get: { scope }, set: { if let new = $0 { scope = new } })) {
            Section {
                Label(L10n.libraryScopeAll, systemImage: "tray.full").tag(LibraryScope.all)
                Label(L10n.libraryScopePinned, systemImage: "pin").tag(LibraryScope.pinned)
                Label(L10n.libraryScopeThisWeek, systemImage: "calendar").tag(LibraryScope.thisWeek)
                Label(L10n.libraryScopeToProcess, systemImage: "checklist")
                    .badge(entries.filter(RecordingLibrary.isToProcess).count)
                    .help(L10n.libraryScopeToProcessHelp)
                    .tag(LibraryScope.toProcess)
                Label(L10n.libraryScopeOpenActions, systemImage: "checkmark.circle")
                    .badge(RecordingLibrary.openActions(entries).count)
                    .tag(LibraryScope.openActions)
            }
            let clients = RecordingLibrary.clients(entries)
            if !clients.isEmpty {
                Section(L10n.librarySectionClients) {
                    ForEach(clients, id: \.self) { client in
                        Label(client, systemImage: "building.2").tag(LibraryScope.client(client))
                    }
                }
            }
            let series = RecordingLibrary.series(entries)
            if !series.isEmpty {
                Section(L10n.librarySectionSeries) {
                    ForEach(series, id: \.key) { item in
                        Label(item.title, systemImage: "repeat").tag(LibraryScope.series(item.key))
                    }
                }
            }
        }
    }
}

/// `activate(ignoringOtherApps:)` is deprecated since macOS 14 but is the only call that brings an
/// LSUIElement app forward from its status item (measured on macOS 27). Called through a protocol
/// so the deprecation stays local and `-warnings-as-errors` builds pass.
private protocol ForceActivating {
    func forceActivate()
}

extension NSApplication: ForceActivating {
    @available(macOS, deprecated: 14.0, message: "Only for windows that need the keyboard from the menu bar")
    fileprivate func forceActivate() {
        activate(ignoringOtherApps: true)
    }
}
