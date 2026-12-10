import Foundation

/// Composition root: owns the entire object graph of the app.
/// Created once by the AppDelegate; dependencies flow by initializer injection.
@MainActor
struct AppDependencies {
    let settings: SettingsStore
    let permissionMonitor: PermissionMonitor
    let teamsMonitor: TeamsMonitor
    let calendar: CalendarMonitor
    let reminderScheduler: MeetingReminderScheduler
    let autoJoiner: MeetingAutoJoiner
    let transcription: TranscriptionCoordinator
    let coordinator: RecordingCoordinator
    let live: LiveTranscriptionCoordinator
    let livePanelController: LiveTranscriptPanelController
    let settingsWindowController: SettingsWindowController
    let speakerNamesWindowController: SpeakerNamesWindowController
    let statusBarController: StatusBarController
    let onboardingCoordinator: OnboardingCoordinator

    // swiftlint:disable:next function_body_length
    init() {  // one statement per dependency: splitting it would only hide the graph
        let settings = SettingsStore()
        let permissionMonitor = PermissionMonitor()
        let teamsMonitor = TeamsMonitor()
        let calendar = CalendarMonitor(
            source: EventKitCalendarSource(),
            settings: settings,
            permissionMonitor: permissionMonitor
        )
        let transcription = TranscriptionCoordinator(settings: settings)
        let live = LiveTranscriptionCoordinator(settings: settings)
        let coordinator = RecordingCoordinator(
            settings: settings,
            permissionMonitor: permissionMonitor,
            teamsMonitor: teamsMonitor,
            calendar: calendar,
            transcription: transcription,
            live: live
        )
        let reminderScheduler = MeetingReminderScheduler(
            calendar: calendar,
            settings: settings,
            onRecord: { coordinator.start() }
        )
        let autoJoiner = MeetingAutoJoiner(calendar: calendar, settings: settings)
        let settingsWindowController = SettingsWindowController(
            settings: settings,
            permissionMonitor: permissionMonitor,
            calendar: calendar
        )
        let livePanelController = LiveTranscriptPanelController(
            live: live, settings: settings, onOpenSettings: { settingsWindowController.show(tab: .transcription) })
        let libraryWindowController = LibraryWindowController(
            calendar: calendar, transcription: transcription, settings: settings,
            onOpenAssistantSettings: { settingsWindowController.show(tab: .mcp) })
        let speakerNamesWindowController = SpeakerNamesWindowController(onSaved: libraryWindowController.reload)
        let statusBarController = StatusBarController(
            coordinator: coordinator,
            permissionMonitor: permissionMonitor,
            calendar: calendar,
            settings: settings,
            settingsWindowController: settingsWindowController,
            speakerNamesWindowController: speakerNamesWindowController,
            libraryWindowController: libraryWindowController,
            livePanelController: livePanelController
        )
        let onboardingCoordinator = OnboardingCoordinator(permissionMonitor: permissionMonitor)

        self.settings = settings
        self.permissionMonitor = permissionMonitor
        self.teamsMonitor = teamsMonitor
        self.calendar = calendar
        self.reminderScheduler = reminderScheduler
        self.autoJoiner = autoJoiner
        self.transcription = transcription
        self.coordinator = coordinator
        self.live = live
        self.livePanelController = livePanelController
        self.settingsWindowController = settingsWindowController
        self.speakerNamesWindowController = speakerNamesWindowController
        self.statusBarController = statusBarController
        self.onboardingCoordinator = onboardingCoordinator
    }
}
