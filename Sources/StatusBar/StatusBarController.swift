import Cocoa
import SwiftUI
import Observation

/// Pure mapping from coordinator state to the status-bar icon. Testable.
enum IconState: CaseIterable, Sendable {
    case ready
    case teamsDetected
    case transcribing
    case recording
    case recovering
    case finishing

    init(
        isStopping: Bool, isRecovering: Bool, isRecording: Bool, isTranscribing: Bool, isTeamsMeetingDetected: Bool
    ) {
        if isStopping {
            self = .finishing
        } else if isRecovering {
            self = .recovering
        } else if isRecording {
            self = .recording
        } else if isTeamsMeetingDetected {
            self = .teamsDetected
        } else if isTranscribing {
            self = .transcribing
        } else {
            self = .ready
        }
    }

    var symbolName: String {
        switch self {
        case .ready: return "waveform"
        case .teamsDetected: return "video"
        case .transcribing: return "text.bubble"
        case .recording: return "circle.fill"
        // Still the red recording dot, with an orange badge: the recording goes on.
        case .recovering: return "circle.badge.exclamationmark.fill"
        case .finishing: return "hourglass"
        }
    }

    /// The recording dot is red (with its badge while reconnecting); every other state follows
    /// the menu bar's appearance.
    var isTemplate: Bool { self != .recording && self != .recovering }

    var description: String {
        switch self {
        case .ready: return L10n.statusReady
        case .teamsDetected: return L10n.statusTeamsDetected
        case .transcribing: return L10n.menuTranscriptionRunning
        case .recording: return L10n.statusRecording
        case .recovering: return L10n.statusReconnecting
        case .finishing: return L10n.statusFinishing
        }
    }
}

/// `mm:ss`, or `h:mm:ss` past an hour: the recording duration in the popover.
enum ElapsedTime {
    static func format(_ duration: TimeInterval) -> String {
        let total = max(0, Int(duration))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%02d:%02d", minutes, seconds)
    }
}

/// Owns the NSStatusItem and its popover. Pure AppKit glue:
/// all recording state lives in `RecordingCoordinator`.
@MainActor
final class StatusBarController {

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var icons: [IconState: NSImage] = [:]
    private var iconTask: Task<Void, Never>?
    private var applied: IconState?

    private let coordinator: RecordingCoordinator
    private let permissionMonitor: PermissionMonitor
    private let calendar: CalendarMonitor
    private let settings: SettingsStore
    private let settingsWindowController: SettingsWindowController
    private let speakerNamesWindowController: SpeakerNamesWindowController
    private let libraryWindowController: LibraryWindowController
    private let livePanelController: LiveTranscriptPanelController

    init(
        coordinator: RecordingCoordinator,
        permissionMonitor: PermissionMonitor,
        calendar: CalendarMonitor,
        settings: SettingsStore,
        settingsWindowController: SettingsWindowController,
        speakerNamesWindowController: SpeakerNamesWindowController,
        libraryWindowController: LibraryWindowController,
        livePanelController: LiveTranscriptPanelController
    ) {
        self.coordinator = coordinator
        self.permissionMonitor = permissionMonitor
        self.calendar = calendar
        self.settings = settings
        self.settingsWindowController = settingsWindowController
        self.speakerNamesWindowController = speakerNamesWindowController
        self.libraryWindowController = libraryWindowController
        self.livePanelController = livePanelController
    }

    // MARK: - Setup

    func setup() {
        icons = Dictionary(
            uniqueKeysWithValues: IconState.allCases.map { state in
                let image = NSImage(systemSymbolName: state.symbolName, accessibilityDescription: state.description)?
                    .withSymbolConfiguration(Self.symbolConfiguration(for: state))
                image?.isTemplate = state.isTemplate
                return (state, image ?? NSImage())
            })

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.action = #selector(statusBarButtonClicked)
            button.target = self
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }

        // Let SwiftUI drive the popover size. A fixed `contentSize` taller than
        // the view makes AppKit anchor a 360 pt window under the status item and
        // then shrink it from the top, leaving a gap between the bar and the arrow.
        let hosting = NSHostingController(rootView: makeMenu())
        hosting.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = hosting
        self.popover = popover

        let coordinator = self.coordinator
        iconTask = Task { [weak self] in
            for await state in Observations({
                IconState(
                    isStopping: coordinator.isStopping,
                    isRecovering: coordinator.state.isRecovering,
                    isRecording: coordinator.isRecording,
                    isTranscribing: coordinator.transcription.state.isTranscribing,
                    isTeamsMeetingDetected: coordinator.isTeamsMeetingDetected
                )
            }) {
                self?.apply(state)
            }
        }
    }

    /// Menu bar glyphs at the bar's text size; the recording dot smaller, in red.
    private static func symbolConfiguration(for state: IconState) -> NSImage.SymbolConfiguration {
        switch state {
        case .recording:
            NSImage.SymbolConfiguration(pointSize: 10, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.systemRed]))
        case .recovering:
            // Layers: badge first, then the dot.
            NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.systemOrange, .systemRed]))
        default:
            NSImage.SymbolConfiguration(textStyle: .body, scale: .large)
        }
    }

    private func makeMenu() -> StatusBarMenu {
        StatusBarMenu(
            coordinator: coordinator,
            permissionMonitor: permissionMonitor,
            calendar: calendar,
            settings: settings,
            onOpenSettings: { [weak self] in
                self?.settingsWindowController.show(tab: .general)
            },
            onEditSpeakers: { [weak self] recording in
                self?.popover?.performClose(nil)
                self?.speakerNamesWindowController.show(for: recording)
            },
            onOpenLiveTranscript: { [weak self] in
                self?.popover?.performClose(nil)
                self?.livePanelController.show()
            },
            onOpenLibrary: { [weak self] recording, play in
                self?.popover?.performClose(nil)
                self?.libraryWindowController.show(selecting: recording, playing: play)
            }
        )
    }

    func tearDown() {
        iconTask?.cancel()
        iconTask = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
        popover = nil
    }

    // MARK: - Popover

    @objc private func statusBarButtonClicked() {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Show first: the refresh reads EventKit and the recordings folder.
            let calendar = self.calendar
            Task { calendar.refresh() }
        }
    }

    // MARK: - Icon

    private func apply(_ state: IconState) {
        guard let button = statusItem?.button else { return }
        // Discreet: icon only, no ticking duration (it lives in the popover).
        guard applied != state else { return }
        applied = state
        button.image = icons[state]
        button.toolTip = state.description
    }
}
