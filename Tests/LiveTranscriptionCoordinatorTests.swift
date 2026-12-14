import Foundation
import Testing
@testable import MeetingRecorder

@MainActor
@Suite("LiveTranscriptionCoordinator")
struct LiveTranscriptionCoordinatorTests {
    typealias F = CalendarFixtures

    private struct NoModel: Error {}

    @Test("A mention is highlighted from volatile to final, alerts once, and a respelling never raises one")
    func mentions() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = SettingsStore(defaults: ScratchDefaults.make())
        settings.liveTranscriptionEnabled = true
        settings.liveMentionAlertEnabled = true
        settings.language = "fr"
        var alerts: [String] = []
        let coordinator = LiveTranscriptionCoordinator(
            settings: settings, prepareLocale: { _ in throw NoModel() }, notifyMention: { alerts.append($0) })
        let event = F.event(
            "e", F.date(10), F.date(11), title: "x", organizer: F.person("Gaspard Lemoine"),
            attendees: [F.person("Ophélie Vandermeer", me: true)])
        _ = coordinator.begin(recordingURL: folder.appendingPathComponent("meeting_x.m4a"), event: event)

        coordinator.handle(LiveTranscriptUpdate(speaker: .them, text: "Tu valides Ophélie", start: 5, isFinal: false))
        let id = try #require(coordinator.transcript.segments.last?.id)
        #expect(coordinator.mentionedSegmentIDs == [id])
        coordinator.handle(LiveTranscriptUpdate(speaker: .them, text: "Tu valides, Ophélie ?", start: 5, isFinal: true))
        #expect(coordinator.mentionedSegmentIDs == [id])
        #expect(alerts == ["Ophélie"])

        // A revised volatile result without the name drops the highlight.
        coordinator.handle(LiveTranscriptUpdate(speaker: .them, text: "Ophélie", start: 40, isFinal: false))
        coordinator.handle(LiveTranscriptUpdate(speaker: .them, text: "Au fait", start: 40, isFinal: false))
        #expect(coordinator.mentionedSegmentIDs == [id])
        // The user's own name is no term: "Ophélia" is never respelled into it, so no alert.
        coordinator.handle(LiveTranscriptUpdate(speaker: .them, text: "Merci Ophélia", start: 80, isFinal: true))
        #expect(coordinator.transcript.segments.last?.text == "Merci Ophélia")
        #expect(alerts == ["Ophélie", "Ophélie"])
        await coordinator.end()
    }

    @Test("Respelling is for the panel only: the transcript and .live.md keep Apple's text")
    func respellingDisplayOnly() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = SettingsStore(defaults: ScratchDefaults.make())
        settings.liveTranscriptionEnabled = true
        settings.language = "fr"
        let coordinator = LiveTranscriptionCoordinator(
            settings: settings, prepareLocale: { _ in throw NoModel() }, notifyMention: { _ in })
        let event = F.event(
            "e", F.date(10), F.date(11), title: "x", organizer: F.person("Gaspard Lemoine"),
            attendees: [F.person("Ophélie Vandermeer", me: true)])
        let audio = folder.appendingPathComponent("meeting_x.m4a")
        _ = coordinator.begin(recordingURL: audio, event: event)

        coordinator.handle(LiveTranscriptUpdate(speaker: .them, text: "Merci gaspar", start: 5, isFinal: true))
        #expect(coordinator.transcript.segments.last?.text == "Merci gaspar")
        #expect(coordinator.displayText("Merci gaspar") == "Merci Gaspard")
        let file = try String(contentsOf: RecordingFiles(audio: audio).liveTranscript, encoding: .utf8)
        #expect(file.contains("Merci gaspar") && !file.contains("Gaspard"))
        await coordinator.end()
    }

    @Test("Switching the language keeps it for the recording and prepares that language")
    func switchLanguage() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = SettingsStore(defaults: ScratchDefaults.make())
        settings.liveTranscriptionEnabled = true
        settings.language = "fr"
        var prepared: [String] = []
        let coordinator = LiveTranscriptionCoordinator(
            settings: settings,
            prepareLocale: { code in
                prepared.append(code)
                throw NoModel()
            },
            notifyMention: { _ in })
        let audio = folder.appendingPathComponent("meeting_x.m4a")
        _ = coordinator.begin(recordingURL: audio, event: nil)
        #expect(coordinator.language == "fr")
        while coordinator.status == .preparing { await Task.yield() }

        coordinator.switchLanguage(to: "en")
        #expect(coordinator.language == "en")
        #expect(LibraryState.read(for: audio).language == "en")
        while coordinator.status == .preparing { await Task.yield() }
        #expect(prepared == ["fr", "en"])
        await coordinator.end()
    }
}
