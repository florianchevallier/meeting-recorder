import Testing
@testable import MeetingRecorder

@MainActor
@Suite("LiveTermCorrector")
struct LiveTermCorrectorTests {
    /// Names a spell checker knows only capitalized, like "Laurence".
    private static let lexicon: Set<String> = [
        "au", "et", "il", "a", "dit", "tomate", "le", "moine", "une", "est", "là", "ou", "Laurence", "Danielle",
    ]

    private func corrector(_ terms: [String]) -> LiveTermCorrector {
        LiveTermCorrector(terms: terms, isCommonWord: { Self.lexicon.contains($0) })
    }

    @Test("A misheard name is respelled, punctuation and the rest of the text kept")
    func respells() {
        #expect(corrector(["Gaspard"]).correct("Merci gaspar, à toi.") == "Merci Gaspard, à toi.")
    }

    @Test("A name split in two words is caught whole")
    func splitName() {
        #expect(corrector(["Ophélie"]).correct("Bonjour au félie !") == "Bonjour Ophélie !")
    }

    @Test("A lowercase term takes the capital at a sentence start")
    func casing() {
        #expect(corrector(["kubernetes"]).correct("Cubernetes est là") == "Kubernetes est là")
    }

    @Test("Common words are never rewritten, alone or as a run")
    func commonWords() {
        #expect(corrector(["Thaumat"]).correct("une tomate") == "une tomate")
        #expect(corrector(["Lemoine"]).correct("le moine") == "le moine")
    }

    @Test("A name the lexicon knows as written is never turned into a close term")
    func knownNames() {
        let corrector = corrector(["Laurent", "Daniel"])
        #expect(corrector.correct("Laurence et Danielle") == "Laurence et Danielle")
        #expect(corrector.correct("Merci laurant") == "Merci Laurent")
    }

    @Test("A run led by a common word yields to the run after it: \"ou\" stays")
    func commonLead() {
        #expect(corrector(["Leroy"]).correct("Leroi ou le roy") == "Leroy ou Leroy")
        #expect(corrector(["Ophélie"]).correct("au félie") == "Ophélie")
    }

    @Test("A term made only of common words is dropped")
    func commonTerm() {
        #expect(corrector(["Tomate"]).correct("tomat") == "tomat")
    }

    @Test("Correct spellings stay, and correcting twice changes nothing more")
    func noDoubleReplacement() {
        let corrector = corrector(["Gaspard", "Ophélie"])
        #expect(corrector.correct("gaspard et Ophélie") == "gaspard et Ophélie")
        let once = corrector.correct("gaspar et au félie")
        #expect(once == "Gaspard et Ophélie")
        #expect(corrector.correct(once) == once)
    }

    @Test("A run never spans punctuation")
    func punctuation() {
        #expect(corrector(["Gaspard"]).correct("gas pard") == "Gaspard")
        #expect(corrector(["Gaspard"]).correct("gas. pard") == "gas. pard")
    }

    @Test("Text without any term is unchanged")
    func unchanged() {
        let text = "Il a dit : on reprend à 14 h, d'accord ?"
        #expect(corrector(["Gaspard", "Ophélie", "kubernetes"]).correct(text) == text)
        #expect(corrector([]).correct(text) == text)
    }

    @Test("The phonetic key merges French spellings of one sound")
    func phoneticKey() {
        #expect(LiveTermCorrector.phoneticKey("ophelie") == LiveTermCorrector.phoneticKey("aufelie"))
        #expect(LiveTermCorrector.phoneticKey("gaspard") == "gaspar")
        #expect(LiveTermCorrector.similarity("pome", "pomel") == 0.8)
    }
}
