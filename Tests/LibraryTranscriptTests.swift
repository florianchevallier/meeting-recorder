import Testing
import Foundation
import SwiftUI
@testable import MeetingRecorder

@Suite("LibraryTranscript")
struct LibraryTranscriptTests {

    @Test("Rendered .txt: header skipped, same speaker merged, speaker order kept")
    func fromText() {
        let text = """
            Point hebdo
            22 septembre 2026 à 10:00
            Participants : Alice, Bob

            [00:05] Alice: Bonjour.

            [00:09] Alice: On commence ?

            [01:02:03] Bob: Oui.
            """
        let turns = LibraryTranscript.turns(fromText: text)
        #expect(turns.map(\.speaker) == ["Alice", "Bob"])
        #expect(turns.map(\.start) == [5, 3723])
        #expect(turns[0].text == "Bonjour. On commence ?")
        #expect(turns.map(\.speakerIndex) == [0, 1])
    }

    @Test("Live Markdown: bold speaker, em dash, wrapped line joins its turn")
    func fromLiveMarkdown() {
        let markdown = "**[00:01] Moi** — Salut\nça va\n\n**[00:04] Eux** — Très bien.\n\n**[00:08] Moi** — Parfait."
        let turns = LibraryTranscript.turns(fromLiveMarkdown: markdown)
        #expect(turns.map(\.speaker) == ["Moi", "Eux", "Moi"])
        #expect(turns[0].text == "Salut ça va")
        #expect(turns.map(\.speakerIndex) == [0, 1, 0])
    }

    @Test("Timestamps and matches (folded words)")
    func secondsAndMatches() {
        #expect(LibraryTranscript.seconds("01:05") == 65)
        #expect(LibraryTranscript.seconds("x:05") == nil)
        let turns = LibraryTranscript.turns(fromText: "[00:01] A: Le budget\n\n[00:02] B: L'équipe\n\n[00:03] A: rien")
        #expect(LibraryTranscript.matches(turns, words: ["equipe", "budget"]) == [0, 1])
    }

    @Test("JSON path: manual names, unknown speakers numbered, unlabeled segment joins the turn")
    func fromJSON() {
        let transcript = Transcript(segments: [
            TranscriptFixtures.segment("SPEAKER_00", 1, 2, "Bonjour."),
            TranscriptFixtures.segment(nil, 2, 3, "Hum."),
            TranscriptFixtures.segment("SPEAKER_01", 70, 72, "Salut."),
        ])
        let turns = LibraryTranscript.turns(transcript, names: ["SPEAKER_00": "Alice"])
        #expect(turns.map(\.speaker) == ["Alice", L10n.transcriptUnknownSpeaker(2)])
        #expect(turns.map(\.start) == [1, 70])
        #expect(turns[0].text == "Bonjour. Hum.")
    }

    @Test("Duration: nothing under a second, at least a minute, hours shown")
    func duration() {
        #expect(LibraryFormat.duration(nil) == nil)
        #expect(LibraryFormat.duration(0.5) == nil)
        #expect(LibraryFormat.duration(20) == LibraryFormat.duration(60))
        #expect(LibraryFormat.duration(42 * 60)?.contains("42") == true)
        let long = LibraryFormat.duration(3600 + 5 * 60)
        #expect(long?.contains("1") == true && long?.contains("5") == true && long != LibraryFormat.duration(5 * 60))
    }

    @Test("Highlight: every occurrence, accents and case ignored")
    func highlight() {
        let text = AttributedString(highlighting: ["equipe"], in: "Équipe A et EQUIPE B")
        let highlighted = text.runs.filter { $0.backgroundColor != nil }.map { String(text[$0.range].characters) }
        #expect(highlighted == ["Équipe", "EQUIPE"])
    }

    @Test("Speaker sample starts at that speaker's longest turn")
    @MainActor
    func sampleStart() {
        let transcript = Transcript(segments: [
            TranscriptFixtures.segment("SPEAKER_00", 1, 2, "Oui."),
            TranscriptFixtures.segment("SPEAKER_01", 3, 9, "Une phrase bien plus longue."),
            TranscriptFixtures.segment("SPEAKER_00", 12, 20, "Ma réponse la plus longue de toutes."),
        ])
        let document = TranscriptFiles.Document(
            files: RecordingFiles(audio: URL(fileURLWithPath: "/R/meeting_2026-09-22_10-00-00.m4a")),
            transcript: transcript, event: nil, activity: nil, manualNames: [:])
        let model = SpeakerNamesModel(document: document)
        #expect(model.speakers.map(\.sampleStart) == [12, 3])
    }
}
