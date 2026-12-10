import Foundation
import Testing
@testable import MeetingRecorder

@MainActor
@Suite("LiveMentionDetector")
struct LiveMentionDetectorTests {
    typealias F = CalendarFixtures

    private static let lexicon: Set<String> = ["de", "le", "pierre"]

    private func names(event: CalendarEvent?, fullUserName: String, nicknames: String = "") -> [String] {
        LiveMentionDetector.names(
            event: event, fullUserName: fullUserName, nicknames: nicknames, isCommonWord: { Self.lexicon.contains($0) })
    }

    private func them(_ text: String, at start: TimeInterval = 0) -> LiveTranscriptUpdate {
        LiveTranscriptUpdate(speaker: .them, text: text, start: start, isFinal: false)
    }

    @Test("Names come from the event's current user, else the Mac account, plus nicknames")
    func names() {
        let event = F.event(
            "e", F.date(10), F.date(11), organizer: F.person("Gaspard Lemoine"),
            attendees: [F.person("Ophélie Jean de Vandermeer", me: true)])
        #expect(
            names(event: event, fullUserName: "Autre Nom", nicknames: "Ophé, , Lili")
                == ["Ophélie Jean de Vandermeer", "Ophélie", "Vandermeer", "Ophé", "Lili"])
        #expect(names(event: nil, fullUserName: "Gaspard Lemoine") == ["Gaspard Lemoine", "Gaspard", "Lemoine"])
    }

    @Test("A directory name loses company and commas; short or common words don't stand alone; nicknames as typed")
    func directoryNames() {
        #expect(
            names(event: nil, fullUserName: "Lemoine, Gaspard (Acme)") == ["Lemoine Gaspard", "Lemoine", "Gaspard"])
        #expect(names(event: nil, fullUserName: "Pierre Le", nicknames: "Jo") == ["Pierre Le", "Jo"])
        #expect(names(event: nil, fullUserName: "Pierre").isEmpty)
    }

    @Test("A term sharing a word with the user's names is the user's name")
    func userName() {
        let detector = LiveMentionDetector(names: ["Ophélie Vandermeer", "Ophé"])
        #expect(detector.isUserName("ophelie"))
        #expect(detector.isUserName("Vandermeer SA"))
        #expect(!detector.isUserName("Ophéliette"))
    }

    @Test("Whole words only, case and accents ignored, others' speech only")
    func mentions() {
        let detector = LiveMentionDetector(names: ["Ophélie Vandermeer", "Ophélie", "Ophé"])
        #expect(detector.mention(in: them("Tu en penses quoi, ophelie ?")) == "Ophélie")
        #expect(detector.mention(in: them("Ophélie Vandermeer, tu valides ?")) == "Ophélie Vandermeer")
        #expect(detector.mention(in: them("OPHÉ, tu m'entends ?")) == "Ophé")
        #expect(detector.mention(in: them("Ophéliette arrive")) == nil)
        #expect(detector.mention(in: them("Rien à voir")) == nil)
        #expect(
            detector.mention(in: LiveTranscriptUpdate(speaker: .me, text: "Ophélie", start: 0, isFinal: true)) == nil)
    }

    @Test("One alert per mention: volatile, final and repeats within the cooldown are quiet")
    func cooldown() {
        var detector = LiveMentionDetector(names: ["Ophélie"], cooldown: 20)
        // The final of the same utterance repeats the start of its volatile results.
        let alerts = [100, 100, 115, 121].map { detector.shouldAlert(at: $0) }
        #expect(alerts == [true, false, false, true])
    }
}
