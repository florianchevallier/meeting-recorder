import SwiftUI

/// Namespace of the settings window's tabs (the window itself is `SettingsWindowController`).
enum SettingsWindow {
    /// In toolbar order.
    enum SettingsTab: CaseIterable {
        case general
        case transcription
        case calendar
        case mcp
        case permissions

        var title: String {
            switch self {
            case .general: L10n.settingsTabGeneral
            case .transcription: L10n.settingsTabTranscription
            case .calendar: L10n.settingsTabCalendar
            case .mcp: L10n.settingsTabMcp
            case .permissions: L10n.settingsTabPermissions
            }
        }

        var icon: String {
            switch self {
            case .general: "gearshape"
            case .transcription: "waveform"
            case .calendar: "calendar"
            case .mcp: "sparkles"
            case .permissions: "lock.shield"
            }
        }
    }
}

extension View {
    /// Fixed width; the window takes the tab's height, capped (the grouped form scrolls past it).
    func settingsTabFrame() -> some View {
        frame(width: Constants.UI.settingsWidth).frame(maxHeight: Constants.UI.settingsMaxHeight)
    }
}
