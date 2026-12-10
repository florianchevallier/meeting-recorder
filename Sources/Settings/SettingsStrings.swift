import Foundation

/// Strings of the settings and onboarding windows (`L10nParityTests` reads this file too).
extension L10n {
    static let settingsGeneralSectionRecording = "settings.general.section.recording".localized
    static let settingsGeneralSectionTranscription = "settings.general.section.transcription".localized
    static let settingsGeneralLoginTitle = "settings.general.login.title".localized
    static let settingsGeneralLoginSubtitle = "settings.general.login.subtitle".localized
    static let settingsGeneralLoginPending = "settings.general.login.pending".localized
    static func settingsGeneralLoginError(_ detail: String) -> String {
        L10n.string("settings.general.login.error", detail)
    }
    static let settingsTranscriptionServerNotSet = "settings.transcription.server.not_set".localized
    static let settingsTranscriptionServerTest = "settings.transcription.server.test".localized
    static let settingsTranscriptionServerTestOK = "settings.transcription.server.test_ok".localized
    static let settingsTranscriptionServerTestWaking = "settings.transcription.server.test_waking".localized
    static func settingsTranscriptionServerTestFailed(_ detail: String) -> String {
        L10n.string("settings.transcription.server.test_failed", detail)
    }
    static let permissionSystemAudioBeep = "permission.system_audio.beep".localized
    static let permissionSystemAudioListening = "permission.system_audio.listening".localized
    static let permissionSystemAudioDeniedHelp = "permission.system_audio.denied_help".localized
    static let settingsPermissionsCalendarLink = "settings.permissions.calendar_link".localized
    static let settingsCalendarPermissionTitle = "settings.calendar.permission.title".localized
    static let onboardingButtonContinue = "onboarding.button.continue".localized
    static let onboardingPermissionsSubtitle = "onboarding.permissions.subtitle".localized
    static let onboardingSectionRequired = "onboarding.section.required".localized
    static let onboardingSectionRecommended = "onboarding.section.recommended".localized
    static let onboardingReadyTitle = "onboarding.ready.title".localized
    static let onboardingReadyBody = "onboarding.ready.body".localized
    static let actionCancel = "action.cancel".localized
    static let settingsTabPermissionsBlocked = "settings.tab.permissions.blocked".localized
    static func onboardingStep(_ step: Int, _ total: Int) -> String {
        L10n.string("onboarding.step", step, total)
    }
    static let onboardingButtonBack = "onboarding.button.back".localized
    static let settingsCalendarLeadOnTime = "settings.calendar.lead.on_time".localized
    static func settingsTranscriptionPromptCount(_ length: Int, _ limit: Int) -> String {
        L10n.string("settings.transcription.prompt_count", length, limit)
    }
    static let settingsMcpPrivacy = "settings.mcp.privacy".localized
}
