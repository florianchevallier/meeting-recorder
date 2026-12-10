import SwiftUI

// MARK: - Permissions Tab

struct PermissionsSettingsTab: View {
    private let permissionMonitor: PermissionMonitor
    private let openCalendarTab: () -> Void

    init(permissionMonitor: PermissionMonitor, openCalendarTab: @escaping () -> Void) {
        self.permissionMonitor = permissionMonitor
        self.openCalendarTab = openCalendarTab
    }

    var body: some View {
        Form {
            Section(L10n.onboardingSectionRequired) {
                PermissionRow.microphone(permissionMonitor)
                PermissionRow.systemAudio(permissionMonitor)
            }
            Section(L10n.onboardingSectionRecommended) {
                PermissionRow.accessibility(permissionMonitor)
                PermissionRow.calendar(
                    permissionMonitor, link: (L10n.settingsPermissionsCalendarLink, openCalendarTab))
            }
        }
        .formStyle(.grouped)
    }
}
