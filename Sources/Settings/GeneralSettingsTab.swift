import os
import AppKit
import ServiceManagement
import SwiftUI

// MARK: - General Tab

struct GeneralSettingsTab: View {
    @Bindable private var settings: SettingsStore
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    /// `SMAppService.mainApp` needs an app bundle: a bare `swift build` binary hides the toggle.
    private let isAppBundle = Bundle.main.bundleURL.pathExtension == "app"

    init(settings: SettingsStore) {
        self.settings = settings
    }

    var body: some View {
        Form {
            Section(L10n.settingsGeneralSectionRecording) {
                Toggle(isOn: $settings.autoRecordingEnabled) {
                    Text(L10n.settingsGeneralAutoRecordingTitle)
                    Text(L10n.settingsGeneralAutoRecordingSubtitle)
                }
                Toggle(L10n.settingsGeneralAutoJoinTitle, isOn: $settings.autoJoinMeetings)
                if isAppBundle {
                    openAtLogin
                }
            }

            Section(L10n.settingsGeneralSectionTranscription) {
                Toggle(isOn: $settings.liveTranscriptionEnabled) {
                    Text(L10n.settingsGeneralLiveTitle)
                    Text(L10n.settingsGeneralLiveSubtitle)
                }
                Toggle(isOn: $settings.liveMentionAlertEnabled) {
                    Text(L10n.settingsGeneralMentionTitle)
                    Text(L10n.settingsGeneralMentionSubtitle)
                }
                .disabled(!settings.liveTranscriptionEnabled)
                .onChange(of: settings.liveMentionAlertEnabled) { _, enabled in
                    if enabled { Task { await LiveTranscriptionCoordinator.requestMentionAuthorization() } }
                }
                if settings.liveTranscriptionEnabled && settings.liveMentionAlertEnabled {
                    TextField(
                        L10n.settingsGeneralMentionNicknames, text: $settings.liveMentionNicknames,
                        prompt: Text(L10n.settingsGeneralMentionNicknamesPrompt))
                }
                Toggle(isOn: $settings.transcriptionEnabled) {
                    Text(L10n.settingsGeneralTranscriptionTitle)
                    Text(L10n.settingsGeneralTranscriptionSubtitle)
                }
                Toggle(isOn: $settings.transcriptionOnlyWithMeeting) {
                    Text(L10n.settingsGeneralTranscriptionOnlyMeetingTitle)
                    Text(L10n.settingsGeneralTranscriptionOnlyMeetingSubtitle)
                }
                .disabled(!settings.transcriptionEnabled)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Open at login

    @ViewBuilder
    private var openAtLogin: some View {
        Toggle(
            isOn: Binding(
                get: { loginStatus != .notRegistered && loginStatus != .notFound }, set: { setOpenAtLogin($0) })
        ) {
            Text(L10n.settingsGeneralLoginTitle)
            Text(L10n.settingsGeneralLoginSubtitle)
        }
        // Coming back from System Settings (login item approved there).
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
        }

        if loginStatus == .requiresApproval {
            LabeledContent(L10n.settingsGeneralLoginPending) {
                Button(L10n.onboardingButtonOpenPreferences) { SMAppService.openSystemSettingsLoginItems() }
            }
        }
        if let loginError {
            Text(loginError).foregroundStyle(.meetyWarning)
        }
    }

    private func setOpenAtLogin(_ isOn: Bool) {
        do {
            if isOn {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            Log.settings.error("Open at login: \(error.localizedDescription, privacy: .public)")
            loginError = L10n.settingsGeneralLoginError(error.localizedDescription)
        }
        loginStatus = SMAppService.mainApp.status
    }
}
