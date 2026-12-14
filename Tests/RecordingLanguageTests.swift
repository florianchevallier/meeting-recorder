import Foundation
import Testing
@testable import MeetingRecorder

@Suite("RecordingLanguage")
struct RecordingLanguageTests {

    @Test("Only a plainly foreign title changes the language; mixed titles keep the setting")
    func guess() {
        #expect(
            RecordingLanguage.guess(title: "Security incident follow-up call with the vendor team", fallback: "fr")
                == "en")
        for title in ["Point managers", "Point Data", "Point Com I workflow editorial", "Synchro service client"] {
            #expect(RecordingLanguage.guess(title: title, fallback: "fr") == "fr", "\(title)")
        }
    }

    @Test("A language picked for the recording beats the title, the title beats the setting")
    func resolve() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = folder.appendingPathComponent("meeting_x.m4a")
        #expect(RecordingLanguage.resolve(for: audio, fallback: "fr") == "fr")

        let event = CalendarFixtures.event(
            "e", CalendarFixtures.date(10), CalendarFixtures.date(11),
            title: "Security incident follow-up call with the vendor team")
        try MeetingMetadata(recordingStartedAt: CalendarFixtures.date(10), event: event).write(nextTo: audio)
        #expect(RecordingLanguage.resolve(for: audio, fallback: "fr") == "en")

        try LibraryState(language: "de").write(for: audio)
        #expect(RecordingLanguage.resolve(for: audio, fallback: "fr") == "de")
    }
}
