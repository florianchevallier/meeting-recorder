import AppKit
import SwiftUI

/// The first-launch window: welcome, permissions, where to find Meety.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let permissionMonitor: PermissionMonitor

    /// Invoked when the window closes, whichever way.
    var onClose: (() -> Void)?

    init(permissionMonitor: PermissionMonitor) {
        self.permissionMonitor = permissionMonitor
    }

    func show() {
        if window == nil {
            let view = OnboardingView(permissionMonitor: permissionMonitor) { [weak self] in self?.window?.close() }
            let newWindow = NSWindow(contentViewController: NSHostingController(rootView: view))
            newWindow.styleMask = [.titled, .closable, .fullSizeContentView]
            newWindow.titlebarAppearsTransparent = true
            newWindow.titleVisibility = .hidden
            newWindow.title = L10n.onboardingWelcome
            newWindow.isReleasedWhenClosed = false
            newWindow.delegate = self
            newWindow.center()
            window = newWindow
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated { onClose?() }
    }
}

struct OnboardingView: View {
    enum Step: Int, CaseIterable {
        case welcome = 1, permissions, ready
    }

    let permissionMonitor: PermissionMonitor
    let finish: () -> Void
    @State private var step = Step.welcome

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            header
            switch step {
            case .welcome: welcome
            case .permissions: permissions
            case .ready: ready
            }
        }
        .padding(Theme.Spacing.xl)
        .padding(.top, Theme.Spacing.l)  // under the transparent title bar
        .frame(width: 520, height: 640)
    }

    /// Back (from the second step on) and "Step n of 3".
    private var header: some View {
        ZStack {
            Text(L10n.onboardingStep(step.rawValue, Step.allCases.count))
                .font(.callout)
                .foregroundStyle(.secondary)
            if let previous = Step(rawValue: step.rawValue - 1) {
                Button(L10n.onboardingButtonBack, systemImage: "chevron.left") { step = previous }
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: Theme.Spacing.l) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text(L10n.onboardingWelcome)
                .font(.largeTitle.weight(.semibold))
            Text(L10n.onboardingDescription)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            primaryButton(L10n.onboardingButtonContinue) { step = .permissions }
        }
    }

    private var permissions: some View {
        VStack(spacing: Theme.Spacing.m) {
            Text(L10n.onboardingTitle)
                .font(.title2.weight(.semibold))
            Text(L10n.onboardingPermissionsSubtitle)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Form {
                Section(L10n.onboardingSectionRequired) {
                    PermissionRow.microphone(permissionMonitor)
                    PermissionRow.systemAudio(permissionMonitor, explainsBeep: false)
                }
                Section(L10n.onboardingSectionRecommended) {
                    PermissionRow.accessibility(permissionMonitor)
                    PermissionRow.calendar(permissionMonitor)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            VStack(spacing: Theme.Spacing.s) {
                primaryButton(L10n.onboardingButtonContinue) { step = .ready }
                Button(L10n.onboardingButtonSkip) { step = .ready }
                    .buttonStyle(.link)
            }
        }
    }

    private var ready: some View {
        VStack(spacing: Theme.Spacing.l) {
            Spacer()
            Image(systemName: "menubar.arrow.up.rectangle")
                .font(.system(size: 64))  // illustration, not text
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.onboardingReadyTitle)
                .font(.largeTitle.weight(.semibold))
            Text(L10n.onboardingReadyBody)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            primaryButton(L10n.onboardingButtonStart, action: finish)
        }
    }

    /// Centered, fixed width: the same button on every step.
    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(width: 240)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.extraLarge)
        .keyboardShortcut(.defaultAction)
    }
}
