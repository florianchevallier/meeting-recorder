import Foundation
import Observation
import os
import UserNotifications

/// Runs live transcription alongside a recording: one on-device transcriber per
/// source ("me" = microphone, "them" = system audio), the transcript shown in the
/// live panel, and final segments appended to `<recording>.live.md` as they come
/// (so a crash keeps everything already finalized).
@MainActor
@Observable
final class LiveTranscriptionCoordinator {

    enum Status: Equatable {
        case idle
        /// Resolving the language / downloading the on-device model.
        case preparing
        case running
        /// `languageUnsupported`: the panel offers to change the language instead of generic settings.
        case unavailable(String, languageUnsupported: Bool = false)
    }

    private(set) var status: Status = .idle
    private(set) var transcript = LiveTranscript()
    /// Bumped at every session start (the panel opens itself on change).
    private(set) var sessionCount = 0
    /// When the current session began (the panel shows the elapsed time); nil between sessions.
    private(set) var sessionStart: Date?
    /// Title of the recording's calendar event (nil without one).
    private(set) var meetingTitle: String?
    /// Segments where the others said the user's name (highlighted in the panel).
    private(set) var mentionedSegmentIDs: Set<Int> = []

    private let settings: SettingsStore
    private let prepareLocale: (String) async throws -> Locale
    private let notifyMention: @MainActor (_ name: String) -> Void
    private var session: Session?
    /// Respells names and jargon on screen; kept after the session so the panel still shows them.
    private var corrector: LiveTermCorrector?

    /// `prepareLocale` and `notifyMention` are injected for tests (no model, no notification).
    init(
        settings: SettingsStore,
        prepareLocale: @escaping (String) async throws -> Locale = {
            try await LiveSpeechTranscriber.prepare(languageCode: $0)
        },
        notifyMention: @escaping @MainActor (_ name: String) -> Void = LiveTranscriptionCoordinator
            .postMentionNotification
    ) {
        self.settings = settings
        self.prepareLocale = prepareLocale
        self.notifyMention = notifyMention
    }

    // MARK: - Session

    /// One recording's worth of state. Audio flows in through the sink before the
    /// transcribers exist (model download), buffered by the bounded streams.
    private final class Session {
        let fileURL: URL
        let audio: [LiveSpeaker: AsyncStream<[Float]>]
        let continuations: [LiveSpeaker: AsyncStream<[Float]>.Continuation]
        var transcribers: [LiveSpeaker: LiveSpeechTranscriber] = [:]
        var feeders: [Task<Void, Never>] = []
        var consumers: [Task<Void, Never>] = []
        var setupTask: Task<Void, Never>?
        var file: FileHandle?
        var mentions: LiveMentionDetector

        init(fileURL: URL, mentions: LiveMentionDetector) {
            self.fileURL = fileURL
            self.mentions = mentions
            var audio: [LiveSpeaker: AsyncStream<[Float]>] = [:]
            var continuations: [LiveSpeaker: AsyncStream<[Float]>.Continuation] = [:]
            for speaker in LiveSpeaker.allCases {
                let (stream, continuation) = AsyncStream<[Float]>.makeStream(
                    bufferingPolicy: .bufferingNewest(Constants.Live.maxBufferedChunks))
                audio[speaker] = stream
                continuations[speaker] = continuation
            }
            self.audio = audio
            self.continuations = continuations
        }
    }

    /// Starts a session for the recording at `recordingURL` and returns the sink to
    /// hand to the capture engine, or `nil` when live transcription is off. The calendar `event`
    /// gives the title, the terms to respell and the user's name.
    func begin(recordingURL: URL, event: CalendarEvent?) -> LiveAudioSink? {
        guard settings.liveTranscriptionEnabled, session == nil else { return nil }
        let language = settings.language
        let lexicon = LiveTermCorrector.spellCheckerLexicon(language: language)
        let mentions = LiveMentionDetector(
            names: LiveMentionDetector.names(
                event: event, fullUserName: NSFullUserName(), nicknames: settings.liveMentionNicknames,
                isCommonWord: lexicon))
        // The corrector's phonetic key is French: other languages are left as transcribed.
        let terms =
            language.hasPrefix("fr")
            ? TranscriptionHints.terms(
                event: event, glossary: settings.transcriptionGlossary,
                packTerms: VocabularyPack.terms(for: settings.vocabularyPacks, custom: settings.customVocabularyPacks)
            ).filter { !mentions.isUserName($0) } : []
        let session = Session(fileURL: RecordingFiles(audio: recordingURL).liveTranscript, mentions: mentions)
        self.session = session
        corrector = LiveTermCorrector(terms: terms, isCommonWord: lexicon)
        transcript = LiveTranscript()
        mentionedSegmentIDs = []
        status = .preparing
        sessionStart = .now
        meetingTitle = event?.title
        sessionCount += 1

        session.setupTask = Task { [weak self] in
            await self?.startTranscribers(for: session, languageCode: language)
        }

        let me = session.continuations[.me]!
        let them = session.continuations[.them]!
        return { system, microphone in
            if !system.isEmpty { them.yield(system) }
            if !microphone.isEmpty { me.yield(microphone) }
        }
    }

    private func startTranscribers(for session: Session, languageCode: String) async {
        do {
            let locale = try await prepareLocale(languageCode)
            for speaker in LiveSpeaker.allCases {
                let transcriber = try await LiveSpeechTranscriber(speaker: speaker, locale: locale)
                session.transcribers[speaker] = transcriber
                let audio = session.audio[speaker]!
                session.feeders.append(
                    Task {
                        for await chunk in audio { await transcriber.feed(chunk) }
                    })
                session.consumers.append(
                    Task { [weak self] in
                        for await update in transcriber.updates {
                            guard self?.session === session else { return }
                            self?.handle(update)
                        }
                    })
            }
            if Task.isCancelled {
                // The recording ended while we were preparing: release the analyzers.
                for transcriber in session.transcribers.values { await transcriber.cancel() }
                return
            }
            guard self.session === session else { return }
            status = .running
            Log.transcription.info("Live transcription running (\(locale.identifier, privacy: .public))")
        } catch {
            Log.transcription.error("Live transcription unavailable: \(String(describing: error), privacy: .public)")
            if self.session === session { status = Self.unavailableStatus(for: error) }
        }
    }

    /// One result from a transcriber of the current session.
    func handle(_ update: LiveTranscriptUpdate) {
        guard let session else { return }
        // The transcript and `.live.md` keep Apple's text; only the panel shows it respelled (`displayText`).
        let mention = settings.liveMentionAlertEnabled ? session.mentions.mention(in: update) : nil
        transcript.apply(update)
        // A revised volatile result may drop the name: the highlight follows the latest text.
        if let id = transcript.segments.last(where: { $0.speaker == update.speaker && $0.start == update.start })?.id {
            if mention != nil { mentionedSegmentIDs.insert(id) } else { mentionedSegmentIDs.remove(id) }
        }
        if let mention, session.mentions.shouldAlert(at: update.start) { notifyMention(mention) }
        guard update.isFinal,
            let segment = transcript.segments.last(where: { $0.isFinal && $0.speaker == update.speaker })
        else { return }
        append(LiveTranscript.markdownLine(for: segment) + "\n\n", to: session)
    }

    /// A segment's text as the panel shows it: names and jargon respelled (French only).
    func displayText(_ text: String) -> String {
        corrector?.correct(text) ?? text
    }

    private func append(_ text: String, to session: Session) {
        do {
            if session.file == nil {
                FileManager.default.createFile(atPath: session.fileURL.path, contents: nil)
                session.file = try FileHandle(forWritingTo: session.fileURL)
            }
            try session.file?.seekToEnd()
            try session.file?.write(contentsOf: Data(text.utf8))
        } catch {
            Log.transcription.error("Live transcript not written: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Flushes the last results once the capture engine stopped feeding audio.
    /// Bounded by `Constants.Live.finalizationTimeout`: past it the analyzers are
    /// cancelled, which unblocks everything below.
    func end() async {
        guard let session else { return }
        for continuation in session.continuations.values { continuation.finish() }
        if status == .preparing {
            // Still resolving / downloading the model: don't hold the stop hostage to it.
            session.setupTask?.cancel()
        } else {
            await session.setupTask?.value
        }

        let transcribers = Array(session.transcribers.values)
        let feeders = session.feeders
        let consumers = session.consumers
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for feeder in feeders { await feeder.value }
                await withTaskGroup(of: Void.self) { finishing in
                    for transcriber in transcribers { finishing.addTask { await transcriber.finish() } }
                }
                for consumer in consumers { await consumer.value }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(Constants.Live.finalizationTimeout))
                guard !Task.isCancelled else { return }
                Log.transcription.warning("Live transcription finalization timed out")
                for transcriber in transcribers { await transcriber.cancel() }
            }
            await group.next()
            group.cancelAll()
        }

        try? session.file?.close()
        if self.session === session {
            self.session = nil
            sessionStart = nil
            status = .idle
        }
        Log.transcription.info("Live transcription ended (\(self.transcript.segments.count) segments)")
    }

    /// Asked when the mention alert is turned on (Settings), like the reminders, not at the first
    /// mention. Inert without a bundle id (`./.build/debug/MeetingRecorder`): `UNUserNotificationCenter` traps there.
    static func requestMentionAuthorization() async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            Log.transcription.error(
                "Notification authorization failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Short on purpose (the name said and the time), never the meeting's words.
    static func postMentionNotification(name: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = L10n.liveMentionTitle
        content.body = L10n.liveMentionBody(name, Date.now.formatted(date: .omitted, time: .shortened))
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "meety.mention.\(UUID().uuidString)", content: content, trigger: nil)
        Task {
            do {
                try await center.add(request)
            } catch {
                Log.transcription.error("Mention alert not shown: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Helpers

    /// The language is named in the interface's language, not the Mac's region locale.
    static func unavailableStatus(
        for error: any Error,
        interfaceLocale: Locale = Locale(identifier: Bundle.resources.preferredLocalizations.first ?? "en")
    ) -> Status {
        switch error as? LiveTranscriptionFailure {
        case .unsupportedLanguage(let code):
            let language = interfaceLocale.localizedString(forLanguageCode: code) ?? code
            return .unavailable(L10n.liveErrorUnsupportedLanguage(language), languageUnsupported: true)
        case .assetsUnavailable(let detail), .analyzer(let detail):
            return .unavailable(L10n.liveErrorUnavailable(detail))
        case nil: return .unavailable(L10n.liveErrorUnavailable(error.localizedDescription))
        }
    }
}
