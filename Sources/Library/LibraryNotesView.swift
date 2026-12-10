import AppKit
import SwiftUI

/// What the notes views ask of the Library.
struct LibraryNotesActions {
    /// Settings → AI assistants, offered when there are no notes yet.
    let openAssistantSettings: () -> Void
    /// After a write to `<rec>.notes.md`: the Library re-reads that one entry.
    let changed: (URL) -> Void
}

extension LibraryDetail.Tab {
    /// Notes when there are some, else the first tab with content.
    static func initial(for entry: LibraryEntry) -> Self {
        entry.notes != nil ? .notes : entry.transcript != nil ? .transcript : entry.live != nil ? .live : .participants
    }
}

/// Notes being edited, and the notes as they were when the editor opened (to spot a change made
/// meanwhile, by MCP).
struct LibraryNotesDraft: Equatable {
    var text: String
    let base: String?
}

/// The Notes tab: `<rec>.notes.md` rendered line by line (checkboxes tick and rewrite the file),
/// Edit switches to a plain editor saved on Done. Without notes: how to get some.
struct LibraryNotesView: View {
    let entry: LibraryEntry
    /// nil when reading; owned by the window so it survives a tab or recording change.
    @Binding var draft: LibraryNotesDraft?
    let actions: LibraryNotesActions

    @State private var confirmsDiscard = false
    @State private var confirmsReplace = false

    var body: some View {
        if draft != nil {
            editor
        } else if let notes = entry.notes {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack {
                        Spacer()
                        Button(L10n.libraryNotesEdit, systemImage: "pencil") { startEditing() }
                    }
                    ForEach(Array(LibraryNotes.blocks(notes).enumerated()), id: \.offset) { _, block in
                        row(block)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(Theme.Spacing.xl)
            }
        } else {
            ContentUnavailableView {
                Label(L10n.libraryNotesEmpty, systemImage: "note.text")
            } description: {
                Text(L10n.libraryNotesEmptyHelp)
            } actions: {
                Button(L10n.libraryNotesWrite) { startEditing() }
                    .buttonStyle(.borderedProminent)
                Button(L10n.libraryNotesAssistant, action: actions.openAssistantSettings)
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.s) {
            TextEditor(text: Binding(get: { draft?.text ?? "" }, set: { draft?.text = $0 }))
                .font(.body.monospaced())
                .scrollContentBackground(.hidden)
                .accessibilityLabel(L10n.libraryTabNotes)
            HStack {
                Button(L10n.libraryCancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(L10n.libraryNotesDone, action: done)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.xl)
        .confirmationDialog(L10n.libraryNotesDiscard, isPresented: $confirmsDiscard) {
            Button(L10n.libraryNotesDiscardConfirm, role: .destructive) { draft = nil }
        }
        .alert(L10n.libraryNotesChanged, isPresented: $confirmsReplace) {
            Button(L10n.libraryNotesReplace, role: .destructive) { save() }
            Button(L10n.libraryCancel, role: .cancel) {}
        } message: {
            Text(L10n.libraryNotesChangedHelp)
        }
    }

    @ViewBuilder
    private func row(_ block: LibraryNotes.Block) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Self.inline(text))
                .font(level == 1 ? .title2.weight(.semibold) : level == 2 ? .title3.weight(.semibold) : .headline)
                .padding(.top, Theme.Spacing.s)
                .accessibilityAddTraits(.isHeader)
        case .bullet(let indent, let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                // VoiceOver says "list item" by itself; a number stays, it carries the order.
                Text(verbatim: marker ?? "•").foregroundStyle(.secondary).monospacedDigit()
                    .accessibilityHidden(marker == nil)
                Text(Self.inline(text))
            }
            .padding(.leading, CGFloat(indent) * Theme.Spacing.l)
        case .task(let indent, let task):
            Toggle(isOn: Binding(get: { task.done }, set: { _ in toggle(task) })) {
                Text(Self.inline(task.text))
                    .strikethrough(task.done)
                    .foregroundStyle(task.done ? .secondary : .primary)
            }
            .toggleStyle(.checkbox)
            .accessibilityLabel(LibraryNotes.plainText(task.text))
            .padding(.leading, CGFloat(indent) * Theme.Spacing.l)
        case .code(let line):
            Text(verbatim: line).font(.body.monospaced())
        case .paragraph(let text):
            Text(Self.inline(text))
        case .blank:
            Spacer().frame(height: Theme.Spacing.xs)
        }
    }

    /// Bold, italics, code and links of one line; the raw text when it isn't valid Markdown.
    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    private func startEditing() {
        draft = LibraryNotesDraft(text: entry.notes ?? "", base: entry.notes)
    }

    /// Escape or Cancel: a changed draft is only dropped after a confirmation.
    private func cancel() {
        if (draft?.text ?? "") == (draft?.base ?? "") { draft = nil } else { confirmsDiscard = true }
    }

    private func done() {
        if LibraryNotes.changedElsewhere(base: draft?.base, onDisk: LibraryNotes.read(for: entry.audio)) {
            confirmsReplace = true
        } else {
            save()
        }
    }

    private func save() {
        do {
            try LibraryNotes.write(draft?.text ?? "", for: entry.audio)
            draft = nil
            actions.changed(entry.audio)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func toggle(_ task: NoteTask) {
        do {
            try LibraryNotes.toggle(task, for: entry.audio)
            actions.changed(entry.audio)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
