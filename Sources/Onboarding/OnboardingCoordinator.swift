import os
import Foundation

/// First-launch onboarding window, shown until the user goes through it or closes it, even when
/// permissions are already granted (reinstall). Nothing is required to go through it: a missing
/// permission is asked again at the first recording.
@MainActor
final class OnboardingCoordinator {

    enum Decision: Equatable, Sendable {
        case alreadyComplete
        case present
    }

    private let defaults: UserDefaults
    private let permissionMonitor: PermissionMonitor
    private let windowController: OnboardingWindowController

    init(
        permissionMonitor: PermissionMonitor,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        self.permissionMonitor = permissionMonitor
        self.windowController = OnboardingWindowController(permissionMonitor: permissionMonitor)
    }

    /// Pure decision, testable.
    nonisolated static func decide(hasCompleted: Bool) -> Decision {
        hasCompleted ? .alreadyComplete : .present
    }

    func presentIfNeeded() {
        permissionMonitor.refresh()
        switch Self.decide(hasCompleted: defaults.bool(for: .hasCompletedOnboarding)) {
        case .alreadyComplete:
            return
        case .present:
            Log.permissions.info("First launch — presenting permissions onboarding")
            windowController.onClose = { [weak self] in self?.markCompleted() }
            windowController.show()
        }
    }

    func markCompleted() {
        guard !defaults.bool(for: .hasCompletedOnboarding) else { return }
        defaults.set(true, for: .hasCompletedOnboarding)
        windowController.onClose = nil
        Log.permissions.info("Onboarding marked complete")
    }
}
