import SwiftUI

/// One permission in a grouped `Form` (Settings → Permissions, onboarding): title, explanation
/// and the actions that move it forward on the left, the status pill on the right.
struct PermissionRow: View {
    let title: String
    let description: String
    let status: PermissionStatus
    /// Extra line under the description (what Verify does…).
    var note: String?
    var requestTitle: String = L10n.onboardingButtonAuthorize
    /// Work in progress outside the row (the system audio probe).
    var isBusy = false
    /// Keeps the request button once denied (system audio: Verify again after turning it on).
    var allowsRetry = false
    /// An extra link after the actions (Permissions → the Calendar tab).
    var link: (title: String, action: () -> Void)?
    let request: () async -> Void
    let openSettings: () -> Void

    @State private var isRequesting = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(title)
                Text(description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                actions
                    .padding(.top, Theme.Spacing.xs)
            }
            Spacer(minLength: 0)
            StatusPill(color: status.swiftUIColor, label: status.displayName)
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: Theme.Spacing.s) {
            if isBusy || isRequesting {
                ProgressView().controlSize(.small)
                if isBusy {
                    Text(L10n.permissionSystemAudioListening).foregroundStyle(.secondary)
                }
            } else {
                switch status {
                case .granted:
                    EmptyView()
                case .denied:
                    Button(L10n.onboardingButtonOpenPreferences, action: openSettings)
                    if allowsRetry { requestButton }
                case .notDetermined, .unknownUntilFirstUse:
                    requestButton
                }
            }
            if let link {
                Button(link.title, action: link.action).buttonStyle(.link)
            }
        }
    }

    private var requestButton: some View {
        Button(requestTitle) {
            isRequesting = true
            Task {
                await request()
                isRequesting = false
            }
        }
    }
}

extension PermissionRow {
    /// System audio: Verify plays a short beep (said in Settings, not in onboarding); when denied,
    /// says what to turn on.
    static func systemAudio(_ monitor: PermissionMonitor, explainsBeep: Bool = true) -> PermissionRow {
        PermissionRow(
            title: L10n.permissionSystemAudioTitle,
            description: monitor.systemAudio == .denied
                ? L10n.permissionSystemAudioDeniedHelp : L10n.permissionSystemAudioDescription,
            status: monitor.systemAudio,
            note: explainsBeep && monitor.systemAudio != .granted ? L10n.permissionSystemAudioBeep : nil,
            requestTitle: L10n.permissionSystemAudioVerify,
            isBusy: monitor.isProbingSystemAudio,
            allowsRetry: true,
            request: { await monitor.requestSystemAudio() },
            openSettings: { monitor.openSystemSettings(for: .systemAudio) }
        )
    }

    static func microphone(_ monitor: PermissionMonitor) -> PermissionRow {
        PermissionRow(
            title: L10n.permissionMicrophoneTitle,
            description: L10n.permissionMicrophoneDescription,
            status: monitor.microphone,
            request: { await monitor.requestMicrophone() },
            openSettings: { monitor.openSystemSettings(for: .microphone) }
        )
    }

    static func accessibility(_ monitor: PermissionMonitor) -> PermissionRow {
        PermissionRow(
            title: L10n.permissionAccessibilityTitle,
            description: L10n.permissionAccessibilityDescription,
            status: monitor.accessibility,
            request: { monitor.requestAccessibility() },
            openSettings: { monitor.openSystemSettings(for: .accessibility) }
        )
    }

    static func calendar(_ monitor: PermissionMonitor, link: (title: String, action: () -> Void)? = nil)
        -> PermissionRow
    {
        PermissionRow(
            title: L10n.permissionCalendarTitle,
            description: L10n.permissionCalendarDescription,
            status: monitor.calendar,
            link: link,
            request: { await monitor.requestCalendar() },
            openSettings: { monitor.openSystemSettings(for: .calendar) }
        )
    }
}
