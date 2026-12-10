import Foundation

/// Status bar popover and menu bar icon strings (the L10n parity test reads this file too).
extension L10n {
    static let menuNewRecording = "menu.now.new_recording".localized
    static let menuJoin = "menu.now.join".localized
    static let menuQuitConfirmTitle = "menu.quit.confirm.title".localized
    static let menuQuitConfirmMessage = "menu.quit.confirm.message".localized
    static let menuBlockedMicrophone = "menu.blocked.microphone".localized
    static let menuBlockedSystemAudio = "menu.blocked.system_audio".localized
    static func menuStartsIn(_ title: String, _ minutes: Int) -> String {
        L10n.string("menu.now.starts_in", title, minutes)
    }
    static func menuTranscriptionPercent(_ name: String, _ percent: Int) -> String {
        L10n.string("menu.transcription.percent", name, percent)
    }
    static let menuNoMeeting = "menu.now.no_meeting".localized
    static let menuClickToRecord = "menu.now.click_to_record".localized
    static let menuAllowMicrophone = "menu.blocked.microphone.allow".localized
    static func menuRecordingElapsed(_ elapsed: String) -> String {
        L10n.string("menu.now.recording_elapsed", elapsed)
    }
    static func menuReconnectingElapsed(_ elapsed: String) -> String {
        L10n.string("menu.now.reconnecting_elapsed", elapsed)
    }
    static func menuTranscriptionFailed(_ name: String) -> String {
        L10n.string("menu.transcription.failed", name)
    }
    static let menuBannerDismiss = "menu.banner.dismiss".localized
    static let calendarEmptyOther = "calendar.empty.other".localized
    static let calendarConnectReason = "calendar.connect.reason".localized
    static let transcriptionStepLoadingModel = "transcription.step.loading_model".localized
    static let transcriptionStepPreparingAudio = "transcription.step.preparing_audio".localized
    static let transcriptionStepTranscribing = "transcription.step.transcribing".localized
    static let transcriptionStepAligning = "transcription.step.aligning".localized
    static let transcriptionStepSpeakers = "transcription.step.speakers".localized
    static let transcriptionStepSaving = "transcription.step.saving".localized
}
