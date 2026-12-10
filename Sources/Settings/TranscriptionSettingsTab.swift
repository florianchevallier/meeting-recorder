import SwiftUI

// MARK: - Transcription Tab

struct TranscriptionSettingsTab: View {
    enum ServerTest: Equatable {
        case idle, running, reachable, waking
        case failed(String)
    }

    @Bindable private var settings: SettingsStore
    @State private var glossaryDraft: String
    @State private var showsAdvanced = false
    @State private var isEditingServer = false
    @State private var hasAPIKey = Self.storedAPIKey.isEmpty == false
    @State private var serverTest = ServerTest.idle
    @State private var testTask: Task<Void, Never>?

    /// Languages WhisperX and the live transcriber are used with here.
    private static let languages = ["fr", "en", "es", "de"]

    init(settings: SettingsStore) {
        self.settings = settings
        self._glossaryDraft = State(initialValue: settings.transcriptionGlossary)
    }

    private static var storedAPIKey: String {
        KeychainStore.string(for: KeychainStore.transcriptionAPIKeyAccount) ?? ""
    }

    /// Length of the vocabulary prompt before the 400-character cut (the meeting adds its title and names).
    private var promptLength: Int {
        TranscriptionHints.uncutPrompt(
            glossary: glossaryDraft,
            packTerms: VocabularyPack.terms(for: settings.vocabularyPacks, custom: settings.customVocabularyPacks)
        ).count
    }

    /// The server comes first while transcription can't work yet: invalid URL, or the default
    /// server (which requires a key) without one. A self-hosted server may need no key.
    private var needsServer: Bool {
        !SettingsStore.isValidAPIURL(settings.apiBaseURL)
            || (!hasAPIKey && settings.apiBaseURL == SettingsStore.Defaults.apiBaseURL)
    }

    var body: some View {
        Form {
            if needsServer { server }

            Section {
                Picker(selection: $settings.language) {
                    ForEach(Self.languages, id: \.self) { code in
                        Text(Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code)
                            .tag(code)
                    }
                } label: {
                    Text(L10n.settingsTranscriptionLanguageTitle)
                    Text(L10n.settingsTranscriptionLanguageHelp)
                }
                .pickerStyle(.menu)
            }

            Section {
                TextField(
                    L10n.settingsTranscriptionGlossaryTitle, text: $glossaryDraft,
                    prompt: Text(L10n.settingsTranscriptionGlossaryPlaceholder), axis: .vertical
                )
                .labelsHidden()
                .lineLimit(2...4)
                .task(id: glossaryDraft) {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled, glossaryDraft != settings.transcriptionGlossary else { return }
                    settings.transcriptionGlossary = glossaryDraft
                }
            } header: {
                Text(L10n.settingsTranscriptionGlossaryTitle)
            } footer: {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                    Text(L10n.settingsTranscriptionGlossaryHelp)
                    Spacer(minLength: 0)
                    Text(L10n.settingsTranscriptionPromptCount(promptLength, TranscriptionHints.maxPromptLength))
                        .monospacedDigit()
                        .foregroundStyle(promptLength > TranscriptionHints.maxPromptLength ? .meetyWarning : .secondary)
                }
            }

            Section {
                VocabularyPacksField(settings: settings)
            } header: {
                Text(L10n.settingsTranscriptionPacksTitle)
            } footer: {
                Text(L10n.settingsTranscriptionPacksHelp)
            }

            Section {
                DisclosureGroup(L10n.settingsTranscriptionAdvancedTitle, isExpanded: $showsAdvanced) {
                    TranscriptionAdvancedSection(settings: settings)
                }
            }

            if !needsServer { server }
        }
        .formStyle(.grouped)
        // Switching tabs removes the view before the debounce fires.
        .onDisappear {
            testTask?.cancel()
            if glossaryDraft != settings.transcriptionGlossary { settings.transcriptionGlossary = glossaryDraft }
        }
        // Reset changes the glossary behind the draft.
        .onChange(of: settings.transcriptionGlossary) { _, newValue in
            if newValue != glossaryDraft { glossaryDraft = newValue }
        }
        .sheet(
            isPresented: $isEditingServer,
            onDismiss: {
                hasAPIKey = !Self.storedAPIKey.isEmpty
                serverTest = .idle
            },
            content: { ServerEditor(settings: settings, apiKey: Self.storedAPIKey) })
    }

    // MARK: Server

    private var server: some View {
        Section(L10n.settingsTranscriptionServerTitle) {
            LabeledContent(L10n.settingsTranscriptionApiTitle) {
                HStack(spacing: Theme.Spacing.s) {
                    Text(serverHost).textSelection(.enabled)
                    Button(L10n.settingsTranscriptionServerEdit) { isEditingServer = true }
                }
            }
            LabeledContent(
                L10n.settingsTranscriptionApiKeyTitle,
                value: hasAPIKey ? L10n.settingsTranscriptionServerKeySet : L10n.settingsTranscriptionServerNoKey)
            LabeledContent {
                Button(L10n.settingsTranscriptionServerTest) {
                    testTask?.cancel()
                    testTask = Task { await testConnection() }
                }
                .disabled(serverTest == .running || !SettingsStore.isValidAPIURL(settings.apiBaseURL))
            } label: {
                testResult
            }
        }
    }

    private var serverHost: String {
        guard SettingsStore.isValidAPIURL(settings.apiBaseURL) else { return L10n.settingsTranscriptionServerNotSet }
        return URL(string: settings.apiBaseURL)?.host() ?? settings.apiBaseURL
    }

    @ViewBuilder
    private var testResult: some View {
        switch serverTest {
        case .idle:
            Text(verbatim: "")
        case .running:
            ProgressView().controlSize(.small)
        case .reachable:
            Label(L10n.settingsTranscriptionServerTestOK, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .waking:
            Label(L10n.settingsTranscriptionServerTestWaking, systemImage: "moon.zzz.fill")
                .foregroundStyle(.secondary)
        case .failed(let detail):
            Label(L10n.settingsTranscriptionServerTestFailed(detail), systemImage: "xmark.circle.fill")
                .foregroundStyle(.meetyWarning)
        }
    }

    private func testConnection() async {
        serverTest = .running
        let client = WhisperAPIClient(baseURL: settings.apiBaseURL, apiKey: Self.storedAPIKey)
        do {
            try await client.checkStatus()
            serverTest = .reachable
        } catch is CancellationError {
            serverTest = .idle
        } catch {
            guard !Task.isCancelled else {
                serverTest = .idle
                return
            }
            serverTest = WhisperAPIClient.isAsleep(error) ? .waking : .failed(error.localizedDescription)
        }
    }
}

// MARK: - Server editor sheet

private struct ServerEditor: View {
    @Bindable var settings: SettingsStore
    @State private var urlDraft: String
    @State private var keyDraft: String
    @Environment(\.dismiss) private var dismiss

    init(settings: SettingsStore, apiKey: String) {
        self.settings = settings
        self._urlDraft = State(initialValue: settings.apiBaseURL)
        self._keyDraft = State(initialValue: apiKey)
    }

    private var trimmedURL: String { urlDraft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isURLValid: Bool { SettingsStore.isValidAPIURL(trimmedURL) }
    /// Empty = back to the default server (what `SettingsStore` does with an empty URL at launch).
    private var canSave: Bool { trimmedURL.isEmpty || isURLValid }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField(
                        L10n.settingsTranscriptionApiTitle, text: $urlDraft,
                        prompt: Text(L10n.settingsTranscriptionApiPlaceholder))
                    SecureField(
                        L10n.settingsTranscriptionApiKeyTitle, text: $keyDraft,
                        prompt: Text(L10n.settingsTranscriptionApiKeyPlaceholder))
                } footer: {
                    // Swapped in place, so an invalid URL doesn't move the layout.
                    if canSave {
                        Text(L10n.settingsTranscriptionApiHelp)
                    } else {
                        Text(L10n.settingsTranscriptionApiInvalid).foregroundStyle(.meetyWarning)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(L10n.actionCancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.settingsTranscriptionServerDone) {
                    settings.apiBaseURL = trimmedURL.isEmpty ? SettingsStore.Defaults.apiBaseURL : trimmedURL
                    let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if key != KeychainStore.string(for: KeychainStore.transcriptionAPIKeyAccount) ?? "" {
                        KeychainStore.set(key, for: KeychainStore.transcriptionAPIKeyAccount)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding([.horizontal, .bottom], Theme.Spacing.xl)
        }
        .frame(width: 480)
    }
}
