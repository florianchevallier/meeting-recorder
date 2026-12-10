import SwiftUI

/// Model and speaker count: the options most people never touch. The compute type is not
/// shown: the server runs on an NVIDIA GPU, where the default (float16) is the right value.
struct TranscriptionAdvancedSection: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Picker(selection: $settings.whisperModel) {
            ForEach(["tiny", "base", "small", "medium", "large-v3"], id: \.self) { Text($0).tag($0) }
        } label: {
            Text(L10n.settingsTranscriptionModelTitle)
            Text(L10n.settingsTranscriptionModelHelp)
        }
        .pickerStyle(.menu)

        LabeledContent {
            Stepper(L10n.settingsTranscriptionSpeakersCount(settings.nbSpeaker), value: $settings.nbSpeaker, in: 1...20)
        } label: {
            Text(L10n.settingsTranscriptionSpeakersTitle)
            Text(L10n.settingsTranscriptionSpeakersHelp)
        }

        Button(L10n.settingsTranscriptionReset) {
            settings.resetTranscriptionOptions()
        }
    }
}
