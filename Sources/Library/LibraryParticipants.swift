import AppKit
import SwiftUI

/// The Participants tab: the event's people (avatar in their speaker color when they spoke), removable.
struct LibraryParticipantsTab: View {
    let entry: LibraryEntry
    let transcriptTurns: [LibraryTurn]
    let selfName: String?
    let isBusy: Bool
    let onRemove: (Participant) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if let event = entry.event, !event.expectedParticipants.isEmpty {
                ForEach(event.expectedParticipants, id: \.key) { participant in
                    ParticipantRow(
                        participant: participant, isOrganizer: participant.key == event.organizer?.key,
                        color: speakerColor(of: participant)
                    ) { onRemove(participant) }
                    .disabled(isBusy)
                }
                Text(L10n.libraryParticipantsHint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, Theme.Spacing.s)
            } else {
                Text(L10n.libraryParticipantsEmpty).foregroundStyle(.secondary)
            }
        }
    }

    /// The color of their turns when the participant is a named speaker of the transcript.
    private func speakerColor(of participant: Participant) -> Color? {
        guard let turn = transcriptTurns.first(where: { $0.speaker == participant.displayName }) else { return nil }
        return TurnRow.color(of: participant.displayName, index: turn.speakerIndex, selfName: selfName)
    }
}

/// "File Under Client…": asks for the client, known ones offered.
enum LibraryClientPrompt {
    /// A sheet on the Library window; `then` gets the state to write (not called when cancelled).
    /// Empty goes back to the client guessed from the emails.
    @MainActor
    static func ask(
        for entry: LibraryEntry, clients: [String], userDomain: String?, then: @escaping (LibraryState) -> Void
    ) {
        let field = NSComboBox(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
        field.addItems(withObjectValues: clients)
        field.completes = true
        // The guessed client as a placeholder: saving untouched keeps it guessed, not frozen.
        field.placeholderString =
            RecordingLibrary.client(of: entry, userDomain: userDomain) ?? L10n.libraryClientPlaceholder
        field.stringValue = entry.state.client ?? ""
        let alert = NSAlert()
        alert.messageText = L10n.libraryClientAction
        alert.informativeText = L10n.libraryClientHelp
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.libraryClientSave)
        alert.addButton(withTitle: L10n.libraryCancel)
        alert.window.initialFirstResponder = field
        let finish = { (response: NSApplication.ModalResponse) in
            guard response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            var state = entry.state
            state.client = name.isEmpty ? nil : name
            then(state)
        }
        guard let window = NSApp.keyWindow else {
            finish(alert.runModal())
            return
        }
        alert.beginSheetModal(for: window, completionHandler: finish)
    }
}

struct ParticipantRow: View {
    let participant: Participant
    let isOrganizer: Bool
    /// Their speaker color when they spoke in the transcript; nil = neutral avatar.
    let color: Color?
    let onRemove: () -> Void

    @State private var isHovered = false
    @State private var confirmsRemoval = false

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Text(initials)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color == nil ? Color.secondary : .white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.quaternary)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(participant.displayName).font(.body.weight(.medium))
                    if participant.isCurrentUser { badge(L10n.libraryParticipantMe) }
                    if isOrganizer { badge(L10n.libraryParticipantOrganizer) }
                }
                if let email = participant.email, email != participant.displayName {
                    Text(email).font(.caption).foregroundStyle(.secondary)
                }
                if let status {
                    Text(status).font(.caption).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            IconButton(icon: "minus.circle", help: L10n.libraryParticipantRemove) { confirmsRemoval = true }
                .opacity(isHovered || confirmsRemoval ? 1 : 0)
                .disabled(!isHovered && !confirmsRemoval)
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .accessibilityAction(named: L10n.libraryParticipantRemove) { confirmsRemoval = true }
        .confirmationDialog(
            L10n.libraryParticipantRemoveConfirm(participant.displayName), isPresented: $confirmsRemoval
        ) {
            Button(L10n.libraryParticipantRemove, role: .destructive, action: onRemove)
            Button(L10n.libraryCancel, role: .cancel) {}
        }
    }

    private var initials: String {
        let words = participant.displayName.split(whereSeparator: { $0.isWhitespace || $0 == "." || $0 == "@" })
        return words.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    private var status: String? {
        switch participant.status {
        case .accepted: L10n.libraryParticipantAccepted
        case .tentative: L10n.libraryParticipantTentative
        case .pending: L10n.libraryParticipantPending
        case .declined, .unknown: nil
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(.quaternary))
    }
}
