import SwiftUI

/// Ready-made and custom vocabulary packs as checkboxes (with a preview of their terms), plus the pack editor sheet.
struct VocabularyPacksField: View {
    @Bindable var settings: SettingsStore
    @State private var editingPack: CustomVocabularyPack?

    var body: some View {
        ForEach(VocabularyPack.allCases) { pack in
            packToggle(id: pack.rawValue, title: pack.title, terms: pack.terms)
        }

        ForEach(settings.customVocabularyPacks) { pack in
            LabeledContent {
                Button(L10n.settingsTranscriptionPacksEdit) { editingPack = pack }
            } label: {
                packToggle(id: pack.id, title: pack.name, terms: pack.terms)
            }
            .contextMenu {
                Button(L10n.settingsTranscriptionPacksDelete, role: .destructive) {
                    settings.deleteCustomPack(id: pack.id)
                }
            }
        }

        Button(L10n.settingsTranscriptionPacksNew) {
            editingPack = CustomVocabularyPack()
        }
        .sheet(item: $editingPack) { pack in
            VocabularyPackEditor(
                pack: pack,
                isNew: !settings.customVocabularyPacks.contains { $0.id == pack.id },
                onSave: { settings.saveCustomPack($0) },
                onDelete: { settings.deleteCustomPack(id: pack.id) }
            )
        }
    }

    private func packToggle(id: String, title: String, terms: [String]) -> some View {
        Toggle(isOn: packBinding(id)) {
            HStack(spacing: Theme.Spacing.s) {
                Text(title).layoutPriority(1)
                Text(terms.joined(separator: ", "))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel(title)
        .accessibilityHint(terms.joined(separator: ", "))
    }

    private func packBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { settings.vocabularyPacks.contains(id) },
            set: { isOn in
                if isOn {
                    settings.vocabularyPacks.insert(id)
                } else {
                    settings.vocabularyPacks.remove(id)
                }
            }
        )
    }
}
