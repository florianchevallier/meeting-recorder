import Testing
import Foundation
@testable import MeetingRecorder

@Suite("TranscriptionHints")
struct TranscriptionHintsTests {
    typealias F = CalendarFixtures

    private var event: CalendarEvent {
        F.event(
            "e", F.date(10), F.date(11), title: "Point \"hebdo\" $(id)",
            organizer: F.person("Florian", me: true),
            attendees: [F.person("Alice"), F.person("Bob"), F.person("Chloé", .declined)])
    }

    @Test("The invitees are an upper bound, not a head count")
    func speakerRange() {
        let hints = TranscriptionHints.make(event: event, glossary: "", maxSpeakers: 2)
        #expect(hints.minSpeakers == 1)
        #expect(hints.maxSpeakers == 3)  // Florian, Alice, Bob (Chloé declined)
    }

    @Test("Without an event, the setting is the upper bound and there is no lower bound")
    func noEvent() {
        let hints = TranscriptionHints.make(event: nil, glossary: "", maxSpeakers: 4)
        #expect(hints.minSpeakers == nil)
        #expect(hints.maxSpeakers == 4)
        #expect(hints.initialPrompt == nil)
    }

    @Test("An oversized setting is clamped to what the server accepts")
    func clamp() {
        #expect(TranscriptionHints.make(event: nil, glossary: "", maxSpeakers: 50).maxSpeakers == 20)
    }

    @Test("The prompt carries title, names and glossary, without shell characters")
    func prompt() {
        let prompt = TranscriptionHints.make(event: event, glossary: "WhisperX, Kubernetes", maxSpeakers: 2)
            .initialPrompt
        #expect(prompt == "Point hebdo (id). Florian, Alice, Bob. WhisperX, Kubernetes")
    }

    @Test("Pack terms come after the glossary, so the cut drops them first")
    func packTerms() {
        let prompt = TranscriptionHints.make(
            event: nil, glossary: "Meety", maxSpeakers: 2, packTerms: ["sprint", "backlog"]
        ).initialPrompt
        #expect(prompt == "Meety. sprint, backlog")

        let glossary = Array(repeating: "mot", count: 99).joined(separator: " ")
        let long =
            TranscriptionHints.make(event: nil, glossary: glossary, maxSpeakers: 2, packTerms: ["sprint"])
            .initialPrompt ?? ""
        #expect(long.hasPrefix(glossary))
        #expect(!long.contains("sprint"))
    }

    @Test("The uncut prompt is what make() cuts, so Settings can count past the limit")
    func uncutPrompt() {
        #expect(TranscriptionHints.uncutPrompt(glossary: "", packTerms: []).isEmpty)
        #expect(
            TranscriptionHints.uncutPrompt(glossary: " Meety\n", packTerms: ["sprint", "backlog"])
                == "Meety. sprint, backlog")

        let glossary = Array(repeating: "mot", count: 200).joined(separator: " ")
        #expect(TranscriptionHints.uncutPrompt(glossary: glossary, packTerms: []).count == 799)
        let cut = TranscriptionHints.make(event: nil, glossary: glossary, maxSpeakers: 2).initialPrompt ?? ""
        #expect(TranscriptionHints.uncutPrompt(glossary: glossary, packTerms: []).hasPrefix(cut))
    }

    @Test("The prompt is cut at a word boundary")
    func promptLength() {
        let glossary = Array(repeating: "mot", count: 200).joined(separator: " ")
        let prompt = TranscriptionHints.make(event: nil, glossary: glossary, maxSpeakers: 2).initialPrompt ?? ""
        #expect(prompt.count <= TranscriptionHints.maxPromptLength)
        #expect(prompt.hasSuffix("mot"))
    }

    @Test("Live terms: name words, capitalized title words, glossary entries and packs, once each")
    func terms() {
        let terms = TranscriptionHints.terms(
            event: event, glossary: "WhisperX, Kubernetes;\nNode.js", packTerms: ["sprint", "kubernetes"])
        // Florian is the current user: a respelling must never produce his name.
        #expect(terms == ["Alice", "Bob", "Point", "WhisperX", "Kubernetes", "Node.js", "sprint"])
        #expect(TranscriptionHints.terms(event: nil, glossary: " ", packTerms: []).isEmpty)
    }

    @Test("Live terms: a directory name loses its company and commas")
    func directoryName() {
        let event = F.event(
            "e", F.date(10), F.date(11), title: "x", organizer: F.person("Lemoine, Gaspard (Acme)"),
            attendees: [F.person("Vandermeer, Ophélie (Globex)", me: true)])
        #expect(TranscriptionHints.terms(event: event, glossary: "", packTerms: []) == ["Lemoine", "Gaspard"])
        #expect(TranscriptionHints.personName("Lemoine,Gaspard  (Acme)") == "Lemoine Gaspard")
    }

    @Test("Control characters and quotes become spaces, whitespace collapses")
    func sanitize() {
        #expect(TranscriptionHints.sanitized("a\"b`c$d\\e\n\tf  g") == "a b c d e f g")
    }
}
