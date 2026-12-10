import os
import Cocoa
import SwiftUI

/// Owns the settings NSWindow: a toolbar-style `NSTabViewController` (one hosting controller
/// per tab), which titles the window after the tab and resizes it to the tab's content.
@MainActor
final class SettingsWindowController {

    private var window: NSWindow?
    private var tabViewController: NSTabViewController?

    private let settings: SettingsStore
    private let permissionMonitor: PermissionMonitor
    private let calendar: CalendarMonitor

    static let windowIdentifier = NSUserInterfaceItemIdentifier("settingsWindow")

    init(settings: SettingsStore, permissionMonitor: PermissionMonitor, calendar: CalendarMonitor) {
        self.settings = settings
        self.permissionMonitor = permissionMonitor
        self.calendar = calendar
    }

    func show(tab: SettingsWindow.SettingsTab = .general) {
        Log.settings.debug("Opening settings window (tab: \(String(describing: tab)))")
        if window == nil { makeWindow() }
        if let index = SettingsWindow.SettingsTab.allCases.firstIndex(of: tab) {
            tabViewController?.selectedTabViewItemIndex = index
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func makeWindow() {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for tab in SettingsWindow.SettingsTab.allCases {
            let hosting = NSHostingController(rootView: AnyView(content(for: tab).settingsTabFrame()))
            hosting.sizingOptions = [.preferredContentSize]
            hosting.title = tab.title
            let item = NSTabViewItem(viewController: hosting)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.icon, accessibilityDescription: tab.title)
            tabs.addTabViewItem(item)
        }

        let newWindow = NSWindow(contentViewController: tabs)
        newWindow.styleMask = [.titled, .closable]
        newWindow.toolbarStyle = .preference
        newWindow.identifier = Self.windowIdentifier
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        window = newWindow
        tabViewController = tabs
        if let index = SettingsWindow.SettingsTab.allCases.firstIndex(of: .permissions) {
            observeBlockers(item: tabs.tabViewItems[index])
        }
    }

    @ViewBuilder
    private func content(for tab: SettingsWindow.SettingsTab) -> some View {
        switch tab {
        case .general:
            GeneralSettingsTab(settings: settings)
        case .transcription:
            TranscriptionSettingsTab(settings: settings)
        case .calendar:
            CalendarSettingsTab(settings: settings, permissionMonitor: permissionMonitor, calendar: calendar)
        case .mcp:
            MCPSettingsTab()
        case .permissions:
            PermissionsSettingsTab(permissionMonitor: permissionMonitor) { [weak self] in
                self?.show(tab: .calendar)
            }
        }
    }

    /// Badges the Permissions toolbar item while recording is blocked (`PermissionMonitor.blocker`, as the popover).
    private func observeBlockers(item: NSTabViewItem) {
        let monitor = permissionMonitor
        Task {  // lives as long as the app, like this controller
            for await blocked in Observations({ monitor.blocker != nil }) {
                let symbol =
                    blocked ? "lock.trianglebadge.exclamationmark" : SettingsWindow.SettingsTab.permissions.icon
                item.image = NSImage(
                    systemSymbolName: symbol,
                    accessibilityDescription: blocked ? L10n.settingsTabPermissionsBlocked : item.label)
            }
        }
    }
}
