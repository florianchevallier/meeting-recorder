import SwiftUI

// MARK: - Calendar Tab

struct CalendarSettingsTab: View {
    @Bindable private var settings: SettingsStore
    private let permissionMonitor: PermissionMonitor
    private let calendar: CalendarMonitor

    init(settings: SettingsStore, permissionMonitor: PermissionMonitor, calendar: CalendarMonitor) {
        self.settings = settings
        self.permissionMonitor = permissionMonitor
        self.calendar = calendar
    }

    /// Calendars grouped by account, in the source's order.
    private var accounts: [(name: String, calendars: [CalendarInfo])] {
        var result: [(name: String, calendars: [CalendarInfo])] = []
        for info in calendar.calendars {
            if result.last?.name == info.account {
                result[result.count - 1].calendars.append(info)
            } else {
                result.append((info.account, [info]))
            }
        }
        return result
    }

    private var isGranted: Bool { permissionMonitor.calendar == .granted }

    /// Reminder leads offered, plus a stored value from the old stepper (0…30) so the picker never shows blank.
    private var leadChoices: [Int] {
        Set([0, 1, 2, 5, 10, 15, settings.calendarReminderLeadMinutes]).sorted()
    }

    var body: some View {
        Form {
            if !isGranted {
                Section {
                    MenuBanner(
                        icon: "calendar.badge.exclamationmark",
                        tint: .meetyWarning,
                        title: L10n.settingsCalendarPermissionTitle,
                        detail: L10n.permissionCalendarDescription,
                        action: BannerAction(
                            title: permissionMonitor.calendar == .denied
                                ? L10n.onboardingButtonOpenPreferences : L10n.onboardingButtonAuthorize,
                            perform: { Task { await permissionMonitor.requestCalendar() } }
                        )
                    )
                }
            }

            Group {
                Section {
                    Toggle(isOn: $settings.calendarEnabled) {
                        Text(L10n.settingsCalendarEnabledTitle)
                        Text(L10n.settingsCalendarEnabledSubtitle)
                    }
                    Toggle(isOn: $settings.calendarRemindersEnabled) {
                        Text(L10n.settingsCalendarRemindersTitle)
                        Text(L10n.settingsCalendarRemindersSubtitle)
                    }
                    .disabled(!settings.calendarEnabled)
                    if settings.calendarRemindersEnabled {
                        Picker(L10n.settingsCalendarLeadTitle, selection: $settings.calendarReminderLeadMinutes) {
                            ForEach(leadChoices, id: \.self) { minutes in
                                Text(
                                    minutes == 0
                                        ? L10n.settingsCalendarLeadOnTime : L10n.settingsCalendarLeadMinutes(minutes)
                                )
                                .tag(minutes)
                            }
                        }
                        .disabled(!settings.calendarEnabled)
                    }
                }

                if settings.calendarEnabled, !calendar.calendars.isEmpty {
                    calendarPicker
                }
            }
            .disabled(!isGranted)
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var calendarPicker: some View {
        Section {
            ForEach(accounts, id: \.name) { account in
                // One section, accounts as captions: a header can't hold both them and the button.
                if accounts.count > 1 {
                    Text(account.name.isEmpty ? L10n.settingsCalendarPickerOtherAccount : account.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(account.calendars) { info in
                    Toggle(
                        isOn: Binding(
                            get: { calendar.isSelected(info) },
                            set: { _ in calendar.toggle(info) }
                        )
                    ) {
                        Label {
                            Text(info.title)
                        } icon: {
                            Image(systemName: "circle.fill")
                                .foregroundStyle(
                                    info.color.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? .gray)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
        } header: {
            HStack {
                Text(L10n.settingsCalendarPickerTitle)
                Spacer()
                Button(
                    calendar.allSelected
                        ? L10n.settingsCalendarPickerDeselectAll : L10n.settingsCalendarPickerSelectAll
                ) {
                    calendar.setAllSelected(!calendar.allSelected)
                }
                .buttonStyle(.link)
            }
        } footer: {
            Text(L10n.settingsCalendarPickerHelp)
        }
    }
}
