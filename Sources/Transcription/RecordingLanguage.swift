import Foundation
import NaturalLanguage

/// The language spoken in one recording, for the live transcriber and WhisperX: the one picked for it
/// (live panel or Library, kept in `.library.json`), else a guess from its calendar event's title,
/// else the Transcription setting.
enum RecordingLanguage {
    /// Languages WhisperX and the live transcriber are used with here.
    static let supported = ["fr", "en", "es", "de"]

    /// Prior given to the setting's language, and the confidence another language needs to win.
    /// Measured on real titles (Dec 2026): without the prior "Point managers" reads as English at 0.98;
    /// with it only a plainly English title passes (0.95), mixed French titles stay at most 0.82.
    private static let prior = 0.97
    private static let threshold = 0.9

    static func resolve(for audio: URL, fallback: String) -> String {
        resolve(
            chosen: LibraryState.read(for: audio).language,
            title: (try? MeetingMetadata.read(forRecording: audio))?.event.title, fallback: fallback)
    }

    static func resolve(chosen: String?, title: String?, fallback: String) -> String {
        chosen ?? title.map { guess(title: $0, fallback: fallback) } ?? fallback
    }

    /// Conservative on purpose: forcing the wrong language makes WhisperX translate the meeting.
    static func guess(title: String, fallback: String) -> String {
        let languages = supported.map(NLLanguage.init(rawValue:))
        let others = (1 - prior) / Double(languages.count - 1)
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = languages
        recognizer.languageHints = Dictionary(
            uniqueKeysWithValues: languages.map { ($0, $0.rawValue == fallback ? prior : others) })
        recognizer.processString(title)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= threshold else {
            return fallback
        }
        return best.key.rawValue
    }

    /// "English" / "Anglais", in the interface language.
    static func name(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }
}
