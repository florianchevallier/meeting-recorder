import SwiftUI

/// Live panel header: the language spoken in the meeting being recorded (`switchLanguage`).
struct LiveLanguageMenu: View {
    let live: LiveTranscriptionCoordinator

    var body: some View {
        if live.status != .idle, let language = live.language {
            Menu {
                Picker(
                    L10n.liveLanguage,
                    selection: Binding(get: { language }, set: { live.switchLanguage(to: $0) })
                ) {
                    ForEach(RecordingLanguage.supported, id: \.self) { code in
                        Text(RecordingLanguage.name(code)).tag(code)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Text(verbatim: language.uppercased()).font(.caption.weight(.semibold))
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize()
            .help(L10n.liveLanguageHelp)
            .accessibilityLabel(L10n.liveLanguage)
            .accessibilityValue(RecordingLanguage.name(language))
            .disabled(live.status == .preparing)
        }
    }
}
