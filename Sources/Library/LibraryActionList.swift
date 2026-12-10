import AppKit
import SwiftUI

/// The "Open actions" view: every unchecked `- [ ]` of the notes, grouped by recording. The box
/// ticks it in the file; a click on the row opens its recording.
struct LibraryActionList: View {
    let actions: [(entry: LibraryEntry, task: NoteTask)]
    @Binding var selection: URL?
    /// After a box was ticked in that recording's notes.
    let onToggled: (URL) -> Void

    // `line` is only hashed (row tags), which Periphery can't see.
    private struct ID: Hashable {
        let audio: URL
        // periphery:ignore
        let line: Int
    }

    var body: some View {
        List(
            selection: Binding<ID?>(
                get: { nil },
                set: { if let id = $0 { selection = id.audio } })
        ) {
            ForEach(groups, id: \.entry.audio) { group in
                Section(header(group.entry)) {
                    ForEach(group.tasks, id: \.line) { task in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                            Toggle("", isOn: Binding(get: { false }, set: { _ in toggle(task, of: group.entry) }))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                .accessibilityLabel(LibraryNotes.plainText(task.text))
                            Text(LibraryNotesView.inline(task.text))
                                .lineLimit(3)
                        }
                        .padding(.vertical, 2)
                        .listRowBackground(
                            selection == group.entry.audio ? Color.accentColor.opacity(0.12) : Color.clear
                        )
                        .tag(ID(audio: group.entry.audio, line: task.line))
                    }
                }
            }
        }
    }

    private var groups: [(entry: LibraryEntry, tasks: [NoteTask])] {
        var result: [(entry: LibraryEntry, tasks: [NoteTask])] = []
        for action in actions {
            if result.last?.entry.audio == action.entry.audio {
                result[result.count - 1].tasks.append(action.task)
            } else {
                result.append((action.entry, [action.task]))
            }
        }
        return result
    }

    private func header(_ entry: LibraryEntry) -> String {
        [LibraryFormat.title(entry), entry.date?.formatted(date: .abbreviated, time: .omitted)]
            .compactMap(\.self).joined(separator: " · ")
    }

    private func toggle(_ task: NoteTask, of entry: LibraryEntry) {
        do {
            try LibraryNotes.toggle(task, for: entry.audio)
            onToggled(entry.audio)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
